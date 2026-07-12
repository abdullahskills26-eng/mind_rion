"""
The Analyst: turns a marked paper into a diagnosis.

"Wrong" is not a finding. The finding is the *rule* the student is applying that
produced the wrong answer, because that rule will keep producing wrong answers
until someone names it.

The deterministic track gets this almost for free, and that is by design: every
question in the bank carries a `distractor_rationale` mapping each wrong option
to the specific error that would lead a student to pick it. So when a student
picks option 2, we do not merely know they were wrong -- we know they treated
velocity as a scalar. When the same rationale fires across several questions,
that is a misconception, not a slip.

Gemma 4 improves on this by spotting patterns that span questions and by
articulating rules nobody wrote a rationale for. Both tracks require repetition
before they will call something a misconception.
"""

from __future__ import annotations

from collections import Counter, defaultdict
from typing import Any, Optional

from llm import prompts
from services.mastery import GradedPaper

from agents.base import GenerativeAgent

# One wrong answer is a slip. Two wrong answers driven by the same error is a
# rule the student is actually using.
EVIDENCE_THRESHOLD = 2


class AnalystAgent(GenerativeAgent):
    name = "examiner"  # logged under the examiner channel; it analyses assessments
    system_prompt = prompts.ANALYST_SYSTEM

    async def run(
        self,
        *,
        paper: GradedPaper,
        student_id: str,
        known_misconceptions: list[dict[str, Any]] | None = None,
    ) -> dict[str, Any]:
        known = known_misconceptions or []

        wrong = [g for g in paper.graded if not g.is_correct]
        if not wrong:
            return {
                "misconceptions": [],
                "strengths": sorted({g.topic for g in paper.graded}),
                "summary": "Everything correct. Nothing to diagnose — this paper found no gaps.",
                "generated_by": "engine",
            }

        generated = await self._ask_json(
            prompts.misconception_analysis(
                questions=[
                    {
                        "topic": g.topic,
                        "text": g.text,
                        "options": g.options,
                        "correct_index": g.correct_index,
                    }
                    for g in paper.graded
                ],
                answers=[g.chosen_index for g in paper.graded],
                subject=paper.subject,
            ),
            temperature=0.4,
        )

        found = self._parse(generated, paper, student_id) if generated else None
        if found is not None:
            found["generated_by"] = self.model_tag
            # The model can miss what the rationales state outright, so union the
            # two rather than trusting either alone.
            found["misconceptions"] = self._merge(
                found["misconceptions"],
                self._from_rationales(paper, student_id),
            )
            return found

        return self._deterministic(paper, student_id, known)

    # ------------------------------------------------------------------

    def _deterministic(
        self, paper: GradedPaper, student_id: str, known: list[dict[str, Any]]
    ) -> dict[str, Any]:
        misconceptions = self._from_rationales(paper, student_id)

        strengths = sorted(
            {
                g.topic
                for g in paper.graded
                if g.is_correct and g.difficulty in ("medium", "hard")
            }
        )

        return {
            "misconceptions": misconceptions,
            "strengths": strengths,
            "summary": self._summary(paper, misconceptions),
            "generated_by": "engine",
        }

    def _from_rationales(self, paper: GradedPaper, student_id: str) -> list[dict[str, Any]]:
        """Group wrong answers by the error their chosen distractor encodes."""
        by_concept: dict[str, list[Any]] = defaultdict(list)
        for answer in paper.graded:
            if not answer.is_correct and answer.diagnosis:
                by_concept[answer.topic].append(answer)

        misconceptions: list[dict[str, Any]] = []

        for concept, answers in by_concept.items():
            # The same diagnostic sentence appearing twice is the signal.
            counts = Counter(a.diagnosis for a in answers)
            for diagnosis, times in counts.items():
                if times < EVIDENCE_THRESHOLD and len(answers) < EVIDENCE_THRESHOLD:
                    continue

                sample = next(a for a in answers if a.diagnosis == diagnosis)
                severity = (
                    "high"
                    if times >= 3 or sample.difficulty == "easy"
                    else "medium" if times == 2
                    else "low"
                )

                misconceptions.append(
                    {
                        "student_id": student_id,
                        "subject": sample.subject,
                        "concept": concept,
                        "wrong_rule": diagnosis,
                        "correction": sample.explanation or "",
                        "evidence": (
                            f"Chose \"{sample.chosen_option}\" over \"{sample.correct_option}\""
                            + (f", and made the same error on {times} questions" if times > 1 else "")
                        ),
                        "severity": severity,
                        "times_seen": times,
                        "detected_by": "engine",
                        "status": "active",
                    }
                )

        return misconceptions

    def _parse(
        self, payload: dict[str, Any], paper: GradedPaper, student_id: str
    ) -> Optional[dict[str, Any]]:
        raw = payload.get("misconceptions")
        if raw is None:
            return None
        if not isinstance(raw, list):
            return None

        subject_by_topic = {g.topic: g.subject for g in paper.graded}

        misconceptions: list[dict[str, Any]] = []
        for item in raw:
            if not isinstance(item, dict):
                continue
            concept = str(item.get("concept") or "").strip()
            wrong_rule = str(item.get("wrong_rule") or "").strip()
            if not concept or not wrong_rule:
                continue

            severity = str(item.get("severity") or "medium").lower()
            misconceptions.append(
                {
                    "student_id": student_id,
                    "subject": subject_by_topic.get(concept, paper.subject),
                    "concept": concept,
                    "wrong_rule": wrong_rule,
                    "correction": str(item.get("correction") or ""),
                    "evidence": str(item.get("evidence") or ""),
                    "severity": severity if severity in ("low", "medium", "high") else "medium",
                    "times_seen": 1,
                    "detected_by": self.model_tag,
                    "status": "active",
                }
            )

        strengths = payload.get("strengths")
        return {
            "misconceptions": misconceptions,
            "strengths": [str(s) for s in strengths] if isinstance(strengths, list) else [],
            "summary": str(payload.get("summary") or ""),
        }

    def _merge(
        self, primary: list[dict[str, Any]], secondary: list[dict[str, Any]]
    ) -> list[dict[str, Any]]:
        seen = {(m["concept"], m["wrong_rule"]) for m in primary}
        merged = list(primary)
        for item in secondary:
            if (item["concept"], item["wrong_rule"]) not in seen:
                merged.append(item)
        return merged

    def _summary(self, paper: GradedPaper, misconceptions: list[dict[str, Any]]) -> str:
        pct = int(paper.accuracy * 100)

        if not misconceptions:
            wrong = paper.total - paper.score
            if wrong == 0:
                return "Full marks. Nothing to diagnose."
            return (
                f"You scored {pct}%. The {wrong} you missed look like isolated slips rather than "
                "a pattern — no consistent wrong rule showed up across your answers."
            )

        top = max(misconceptions, key=lambda m: m["times_seen"])
        return (
            f"You scored {pct}%, but the score is not the point. "
            f"Your answers show you are applying this rule: \"{top['wrong_rule']}\" "
            f"on {top['concept']}. That is what is actually costing you marks, "
            "and more practice will not fix it — only unlearning it will."
        )


analyst = AnalystAgent()
