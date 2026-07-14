"""
The three agents that speak to people rather than about content:

  Psychologist -- watches for burnout. Wraps `services.wellbeing`, which does the
                  actual signal detection in code; the model only rewrites the
                  finding into something humane. The *judgement* is never the
                  model's, because a hallucinated "you are at risk" (or worse, a
                  hallucinated "you are fine") is not acceptable here.

  Motivation   -- one honest line about a real week.

  Teacher      -- reads class aggregates and names the intervention.
  Parent       -- writes the guardian's update: growth, never marks, never rank.
"""

from __future__ import annotations

import logging
import statistics
from typing import Any, Optional

from llm import prompts
from services import wellbeing as wellbeing_service
from services.wellbeing import WellbeingAssessment

from agents.base import Agent, GenerativeAgent

logger = logging.getLogger(__name__)


class PsychologistAgent(GenerativeAgent):
    name = "psychologist"
    system_prompt = prompts.PSYCHOLOGIST_SYSTEM

    async def run(
        self,
        *,
        sessions: list[dict[str, Any]],
        attempts: list[dict[str, Any]],
        dna: dict[str, Any] | None = None,
        student_name: str = "You",
    ) -> dict[str, Any]:
        # The status is computed, always. The model never decides it.
        assessment: WellbeingAssessment = wellbeing_service.assess(
            sessions=sessions, attempts=attempts, student_name=student_name
        )

        generated = await self._ask_json(
            prompts.wellbeing_check(
                sessions=[
                    {
                        "started_at": str(s.get("started_at")),
                        "minutes": int(s.get("actual_minutes") or 0),
                        "subject": s.get("subject"),
                        "completed": bool(s.get("completed")),
                    }
                    for s in sessions[:30]
                ],
                score_trend=[
                    {
                        "accuracy": float(a.get("accuracy") or 0),
                        "at": str(a.get("completed_at")),
                    }
                    for a in attempts[:15]
                ],
                profile={k: v for k, v in (dna or {}).items() if isinstance(v, (int, float))},
            ),
            temperature=0.5,
            timeout=12.0,
        )

        result = assessment.to_json()

        # Take the model's words, keep our verdict.
        if generated:
            message = str(generated.get("message") or "").strip()
            action = str(generated.get("recommended_action") or "").strip()
            if message:
                result["message"] = message
            if action:
                result["recommended_action"] = action
            model_signals = generated.get("signals")
            if isinstance(model_signals, list) and model_signals:
                # Merge, do not replace -- the computed signals cite real numbers.
                extra = [str(s) for s in model_signals if str(s).strip()]
                seen = set(result["signals"])
                result["signals"] = result["signals"] + [s for s in extra if s not in seen]
            result["generated_by"] = self.model_tag
        else:
            result["generated_by"] = "engine"

        return result


class MotivationAgent(GenerativeAgent):
    name = "motivation"
    system_prompt = prompts.MOTIVATION_SYSTEM

    async def run(
        self,
        *,
        name: str,
        sessions: list[dict[str, Any]],
        attempts: list[dict[str, Any]],
        events: list[dict[str, Any]] | None = None,
    ) -> dict[str, Any]:
        week = self._week(sessions, attempts, events or [])

        generated = await self._ask_json(
            prompts.motivation_note(name=name, week=week), temperature=0.85, max_tokens=200, timeout=12.0
        )

        message = str((generated or {}).get("message") or "").strip()
        if message:
            return {"message": message, "week": week, "generated_by": self.model_tag}

        return {
            "message": self._compose(name, week),
            "week": week,
            "generated_by": "engine",
        }

    def _week(
        self,
        sessions: list[dict[str, Any]],
        attempts: list[dict[str, Any]],
        events: list[dict[str, Any]],
    ) -> dict[str, Any]:
        minutes = sum(int(s.get("actual_minutes") or 0) for s in sessions)
        mastered = [e for e in events if e.get("event") == "mastered"]
        accuracies = [float(a.get("accuracy") or 0) for a in attempts]

        improvement = None
        if len(accuracies) >= 2:
            # attempts are newest-first
            improvement = round((accuracies[0] - accuracies[-1]) * 100, 1)

        return {
            "minutes_studied": minutes,
            "sessions": len(sessions),
            "assessments_taken": len(attempts),
            "average_score": (
                round(statistics.fmean(accuracies) * 100, 1) if accuracies else None
            ),
            "score_change": improvement,
            "concepts_mastered": [e.get("concept") for e in mastered],
        }

    def _compose(self, name: str, week: dict[str, Any]) -> str:
        """Cite something true, or say nothing worth saying."""
        if week["concepts_mastered"]:
            concepts = week["concepts_mastered"]
            first = concepts[0]
            if len(concepts) > 1:
                return (
                    f"{name}, you crossed into mastery on {len(concepts)} concepts this week — "
                    f"{first} among them. That is not luck; it is the reviews landing."
                )
            return (
                f"{name}, {first} went from a weak spot to mastered this week. "
                "Whatever you did there, do it again on the next one."
            )

        if week["score_change"] is not None and week["score_change"] > 3:
            return (
                f"{name}, your scores are up {week['score_change']} points across "
                f"{week['assessments_taken']} assessments. The trend is real — keep the pressure on."
            )

        if week["minutes_studied"] > 0:
            return (
                f"{name}, {week['minutes_studied']} minutes across {week['sessions']} sessions this week. "
                "The scores have not moved yet, which usually means the effort is going to the wrong concepts, "
                "not that there is too little of it."
            )

        return (
            f"{name}, nothing logged this week. One 20-minute session on your weakest concept "
            "would do more than a whole weekend of cramming later."
        )


class TeacherAgent(Agent):
    """Produces two different artefacts (insights and lesson plans), so it does
    not fit the single-`run` shape of GenerativeAgent."""

    name = "teacher"
    system_prompt = prompts.TEACHER_SYSTEM

    async def insights(
        self,
        *,
        class_name: str,
        heatmap: list[dict[str, Any]],
        roster: list[dict[str, Any]],
    ) -> dict[str, Any]:
        generated = await self._ask_json(
            prompts.teacher_insights(
                class_name=class_name,
                concept_stats=heatmap[:20],
                students=[
                    {
                        "name": s.get("name"),
                        "mastery": float(s.get("average_mastery") or 0),
                        "misconceptions": int(s.get("active_misconceptions") or 0),
                        "wellbeing": s.get("wellbeing"),
                    }
                    for s in roster[:40]
                ],
            ),
            temperature=0.6,
        )

        if generated and str(generated.get("headline") or "").strip():
            return {
                "headline": str(generated["headline"]),
                "reteach": generated.get("reteach") or [],
                "intervention_groups": generated.get("intervention_groups") or [],
                "doing_well": generated.get("doing_well") or [],
                "generated_by": self.model_tag,
            }

        return self._compute_insights(heatmap, roster)

    def _compute_insights(
        self, heatmap: list[dict[str, Any]], roster: list[dict[str, Any]]
    ) -> dict[str, Any]:
        """The aggregation IS the insight -- no model needed to see a class-wide gap."""
        # A concept most of the class fails is a teaching problem, not a learning one.
        reteach = [
            {
                "concept": row.get("concept"),
                "class_mastery": float(row.get("class_mastery") or 0),
                "why_they_are_failing": (
                    row.get("shared_misconception")
                    or "No single shared misconception — the failures look individual."
                ),
                "how_to_reteach": (
                    f"{int(row.get('students_struggling') or 0)} of "
                    f"{int(row.get('students_assessed') or 0)} students are below 55% here. "
                    "When most of a class misses the same concept, re-teaching beats remediation."
                ),
            }
            for row in heatmap
            if float(row.get("class_mastery") or 1) < 0.55
        ][:5]

        struggling = [s for s in roster if float(s.get("average_mastery") or 0) < 0.5]
        misconception_heavy = [
            s for s in roster if int(s.get("active_misconceptions") or 0) >= 3
        ]
        at_risk = [s for s in roster if s.get("wellbeing") == "at_risk"]

        groups: list[dict[str, Any]] = []
        if struggling:
            groups.append(
                {
                    "label": "Below 50% mastery overall",
                    "student_names": [s.get("name") for s in struggling[:10]],
                    "action": "These students need the prerequisites, not the current chapter. Group them and go back a level.",
                }
            )
        if misconception_heavy:
            groups.append(
                {
                    "label": "Carrying three or more active misconceptions",
                    "student_names": [s.get("name") for s in misconception_heavy[:10]],
                    "action": "More practice will drill the errors in deeper. Sit with these students and break the wrong rules first.",
                }
            )
        if at_risk:
            groups.append(
                {
                    "label": "Showing burnout signals",
                    "student_names": [s.get("name") for s in at_risk[:10]],
                    "action": "Effort is up and results are down. Reduce their load before you add to it.",
                }
            )

        strong = [row for row in heatmap if float(row.get("class_mastery") or 0) >= 0.8]

        if reteach:
            headline = (
                f"{reteach[0]['concept']} is the class's real problem — "
                f"average mastery {int(reteach[0]['class_mastery'] * 100)}%. "
                "That many students failing one concept is a teaching gap, not a class of weak students."
            )
        elif at_risk:
            headline = (
                f"{len(at_risk)} student{'s' if len(at_risk) != 1 else ''} showing burnout signals. "
                "That is the thing to deal with before any content."
            )
        elif not heatmap:
            headline = "No assessment data yet. Assign a baseline and the heatmap will fill in."
        else:
            headline = "No class-wide gaps. The weaknesses that remain are individual — see the intervention groups."

        return {
            "headline": headline,
            "reteach": reteach,
            "intervention_groups": groups,
            "doing_well": [
                f"{row.get('concept')} — {int(float(row.get('class_mastery') or 0) * 100)}% class mastery"
                for row in strong[:4]
            ],
            "generated_by": "engine",
        }

    async def lesson_plan(
        self,
        *,
        topic: str,
        class_level: str,
        minutes: int,
        class_weaknesses: list[dict[str, Any]],
    ) -> dict[str, Any]:
        # Build the deterministic plan first — it always works.
        computed = self._computed_lesson_plan(
            topic=topic,
            minutes=minutes,
            class_weaknesses=class_weaknesses,
        )

        # Try the model; if it returns valid segments, merge and upgrade.
        generated = await self._ask_json(
            prompts.lesson_plan(
                topic=topic,
                class_level=class_level,
                minutes=minutes,
                class_weaknesses=class_weaknesses[:3],
            ),
            temperature=0.7,
            max_tokens=600,
        )

        if generated and generated.get("segments"):
            # Model succeeded — use its structure but keep our class_weaknesses.
            return {
                "topic": generated.get("topic") or computed["topic"],
                "objectives": generated.get("objectives") or computed["objectives"],
                "hook": generated.get("hook") or computed["hook"],
                "segments": generated["segments"],
                "misconception_checks": generated.get("misconception_checks") or computed["misconception_checks"],
                "exit_ticket": generated.get("exit_ticket") or computed["exit_ticket"],
                "homework": generated.get("homework") or computed["homework"],
                "generated_by": self.model_tag,
                "class_weaknesses": class_weaknesses[:10],
            }

        # Return the computed plan directly with no alarmist note.
        # The computed plan is evidence-based and perfectly valid.
        # The model note is informational, not an error.
        computed["badge"] = "engine"
        computed["generated_by"] = "engine"
        return computed

    @staticmethod
    def _computed_lesson_plan(
        *, topic: str, minutes: int, class_weaknesses: list[dict[str, Any]]
    ) -> dict[str, Any]:
        primary = class_weaknesses[0] if class_weaknesses else {}
        concept = str(primary.get("concept") or topic)
        misconception = str(primary.get("shared_misconception") or "")
        target = (
            f"{concept}: replace the rule '{misconception}' with a tested method"
            if misconception
            else f"{concept}: make the underlying method visible and test it"
        )

        hook_minutes = max(2, round(minutes * 0.10))
        check_minutes = max(3, round(minutes * 0.20))
        practice_minutes = max(4, round(minutes * 0.35))
        explain_minutes = max(3, minutes - hook_minutes - check_minutes - practice_minutes)
        total = hook_minutes + explain_minutes + practice_minutes + check_minutes
        if total != minutes:
            check_minutes += minutes - total

        return {
            "topic": topic,
            "objectives": [
                f"Explain the method for {concept} in their own words.",
                f"Solve a new {concept} problem and justify each step.",
            ],
            "hook": (
                f"Put up one plausible wrong answer for {concept} and ask: 'What rule "
                "could make this answer seem right?'"
            ),
            "segments": [
                {
                    "minutes": hook_minutes,
                    "title": "Surface the rule",
                    "what_teacher_does": (
                        "Show a short diagnostic example without correcting it yet. "
                        "Collect two or three explanations."
                    ),
                    "what_students_do": "Commit to an answer, then explain the rule they used.",
                    "targets_weakness": target,
                },
                {
                    "minutes": explain_minutes,
                    "title": "Model the method",
                    "what_teacher_does": (
                        f"Work one example of {concept} aloud, naming why each step is needed "
                        "and contrasting it with the tempting wrong rule."
                    ),
                    "what_students_do": "Annotate each step with the reason it is valid.",
                    "targets_weakness": target,
                },
                {
                    "minutes": practice_minutes,
                    "title": "Guided practice",
                    "what_teacher_does": (
                        "Circulate with one probing question: 'Which step proves your answer "
                        "uses the right rule?'"
                    ),
                    "what_students_do": "Solve two matched examples, compare methods, and correct one error.",
                    "targets_weakness": target,
                },
                {
                    "minutes": check_minutes,
                    "title": "Independent check",
                    "what_teacher_does": "Use an exit problem and sort responses by the rule students used.",
                    "what_students_do": "Solve one fresh problem independently and write one sentence of reasoning.",
                    "targets_weakness": target,
                },
            ],
            "misconception_checks": [
                {
                    "ask": f"Which rule did you use to solve this {concept} problem, and why?",
                    "wrong_answer_means": misconception
                    or "The student may be applying a procedure without a secure reason.",
                }
            ],
            "exit_ticket": {
                "text": f"Solve one new {concept} problem and name the step that makes your method valid.",
                "options": ["I solved it using the correct method", "I'm not sure which method to use", "I need more practice", "I understand the concept"],
                "correct_index": 0,
            },
            "homework": f"Complete two short {concept} problems; for each, write the rule that justifies your first step.",
            "class_weaknesses": class_weaknesses[:10],
        }


class ParentAgent(GenerativeAgent):
    name = "parent"
    system_prompt = prompts.PARENT_SYSTEM

    async def run(
        self,
        *,
        child_name: str,
        period: str,
        summary: dict[str, Any],
        growth: dict[str, float],
    ) -> dict[str, Any]:
        generated = await self._ask_json(
            prompts.parent_report(
                child_name=child_name,
                period=period,
                growth=growth,
                concepts={
                    "strong": summary.get("strong_subjects") or [],
                    "weak": summary.get("weak_subjects") or [],
                    "mastered_recently": summary.get("concepts_mastered_30d") or 0,
                },
                wellbeing=summary.get("wellbeing") or {},
            ),
            temperature=0.7,
        )

        if generated and str(generated.get("headline") or "").strip():
            return {
                "headline": str(generated["headline"]),
                "progress": _strings(generated.get("progress")),
                "focus_area": str(generated.get("focus_area") or ""),
                "how_you_can_help": str(generated.get("how_you_can_help") or ""),
                "wellbeing_note": str(generated.get("wellbeing_note") or ""),
                "growth": growth,
                "generated_by": self.model_tag,
            }

        return self._compose(child_name, summary, growth)

    def _compose(
        self, child_name: str, summary: dict[str, Any], growth: dict[str, float]
    ) -> dict[str, Any]:
        improved = sorted(
            [(k, v) for k, v in growth.items() if v > 2],
            key=lambda kv: kv[1],
            reverse=True,
        )

        readable = {
            "confidence": "confidence",
            "memory_retention": "how well things stick",
            "attention_span": "focus",
            "critical_thinking": "reasoning through unfamiliar problems",
            "consistency": "steady work habits",
            "motivation": "self-motivation",
            "learning_speed": "how quickly new ideas land",
            "exam_readiness": "exam readiness",
            "revision_quality": "getting value out of revision",
            "resilience": "bouncing back after a bad result",
        }

        progress = [
            f"{readable.get(key, key)} is up {int(value)}%" for key, value in improved[:3]
        ]

        mastered = int(summary.get("concepts_mastered_30d") or 0)
        if mastered:
            progress.append(
                f"{child_name} fully mastered {mastered} new topic{'s' if mastered != 1 else ''} this month"
            )

        weak = summary.get("weak_subjects") or []
        focus = (
            f"{weak[0].get('subject')} is the area that needs attention — "
            f"around {int(float(weak[0].get('mastery') or 0) * 100)}% of the material is solid so far."
            if weak
            else "Nothing is falling behind at the moment."
        )

        wellbeing = summary.get("wellbeing") or {}
        status = str(wellbeing.get("status") or "healthy")
        minutes = int(summary.get("minutes_last_7_days") or 0)

        wellbeing_note = {
            "at_risk": (
                f"{child_name} has been studying long hours and the results are slipping. "
                "This is the point to encourage a break, not more work."
            ),
            "watch": (
                f"The workload has crept up this week ({minutes} minutes). Worth keeping an eye on."
            ),
            "healthy": (
                f"The workload looks healthy — about {minutes} minutes over the past week."
                if minutes
                else "No study logged this week."
            ),
        }[status if status in ("at_risk", "watch", "healthy") else "healthy"]

        headline = (
            f"{child_name} is making real progress."
            if progress
            else f"{child_name} is holding steady — no big movement this period, in either direction."
        )

        return {
            "headline": headline,
            "progress": progress or ["Not enough activity this period to measure growth."],
            "focus_area": focus,
            "how_you_can_help": self._suggestion(weak, status, child_name),
            "wellbeing_note": wellbeing_note,
            "growth": growth,
            "generated_by": "engine",
        }

    def _suggestion(self, weak: list[dict[str, Any]], status: str, name: str) -> str:
        if status == "at_risk":
            return (
                f"Ask {name} to take one evening completely off this week. "
                "Extra hours right now will make things worse, not better."
            )
        if weak:
            subject = weak[0].get("subject")
            return (
                f"Ask {name} to explain one {subject} idea to you, out loud, as if you knew nothing. "
                "Being unable to explain it is exactly where the gap is — and it will show up in 5 minutes."
            )
        return (
            f"Ask {name} what they found hardest this week. The answer tells you more than any grade."
        )


def _strings(raw: Any) -> list[str]:
    if not isinstance(raw, list):
        return []
    return [str(item) for item in raw if str(item).strip()]


psychologist = PsychologistAgent()
motivation = MotivationAgent()
teacher_agent = TeacherAgent()
parent_agent = ParentAgent()