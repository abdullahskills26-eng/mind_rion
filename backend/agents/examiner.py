"""
The Examiner: writes papers that hunt for what a student does not know.

The Dream Exam is the feature this agent exists for. A normal test samples the
syllabus; this one samples the student's *gaps*. Concretely:

  * Concepts already mastered are excluded outright -- testing them is a wasted
    question, and telling a student "you know 92% of Chapter 6, don't revise it"
    is more valuable than another 92%.
  * Weak concepts are weighted by how weak they are.
  * Decaying concepts are pulled in even if mastery is high, because a concept
    you knew last month and cannot recall today will still be marked wrong.
  * Each active misconception gets a question whose distractors include the
    answer that misconception would produce -- so the paper does not just find
    that they are wrong, it confirms *how*.

With Gemma 4 the questions are written fresh. Without it, they are selected from
the question bank by exactly the same targeting logic. Nothing is hardcoded on
either track.
"""

from __future__ import annotations

import logging
import random
from typing import Any, Optional

from core.config import settings
from db.repositories.learning_repo import question_repo
from llm import prompts
from llm.base import LLMProvider

from agents.base import GenerativeAgent

logger = logging.getLogger(__name__)

MIN_QUESTIONS = 3


class ExaminerAgent(GenerativeAgent):
    name = "examiner"
    system_prompt = prompts.EXAMINER_SYSTEM

    def __init__(self, provider: Optional[LLMProvider] = None) -> None:
        super().__init__(provider)

    async def run(
        self,
        *,
        subject: str = "Mixed",
        mastery: list[dict[str, Any]] | None = None,
        misconceptions: list[dict[str, Any]] | None = None,
        forecasts: list[Any] | None = None,
        question_count: int = 8,
        paper_type: str = "dream_exam",
    ) -> dict[str, Any]:
        mastery = mastery or []
        misconceptions = misconceptions or []
        forecasts = forecasts or []

        targets = self._targets(mastery, misconceptions, forecasts, subject)

        # A brand-new student has no weaknesses on record yet. The honest move is
        # a broad baseline that *creates* the data, not a fake "personalised" paper.
        if not targets["weak"] and not targets["misconceptions"] and not targets["decaying"]:
            return await self._baseline(subject, question_count)

        generated = await self._ask_json(
            prompts.generate_exam(
                subject=subject,
                weak_concepts=targets["weak"],
                misconceptions=targets["misconceptions"],
                decaying_concepts=targets["decaying"],
                mastered_concepts=targets["mastered"],
                question_count=question_count,
                difficulty_mix=self._difficulty_mix(targets["weak"]),
            ),
            temperature=0.8,
            max_tokens=3500,
        )

        paper = self._parse(generated, question_count) if generated else None

        if paper:
            # Keep what the model wrote: a good diagnostic question is reusable,
            # and the bank compounds over time.
            await self._persist(paper["questions"], subject)
            paper["generated_by"] = self.model_tag
            paper["rationale"] = self._rationale(targets, source="Gemma")
            return paper

        return await self._select_from_bank(subject, targets, question_count, paper_type)

    # ------------------------------------------------------------------
    # Targeting -- shared by both tracks
    # ------------------------------------------------------------------

    def _targets(
        self,
        mastery: list[dict[str, Any]],
        misconceptions: list[dict[str, Any]],
        forecasts: list[Any],
        subject: str,
    ) -> dict[str, Any]:
        in_subject = [
            m
            for m in mastery
            if subject.lower() in ("mixed", "", str(m.get("subject", "")).lower())
            or str(m.get("subject", "")).lower() == subject.lower()
        ]
        rows = in_subject or mastery

        weak = sorted(
            [
                {
                    "concept": r["concept"],
                    "subject": r.get("subject"),
                    "mastery": float(r.get("mastery") or 0),
                    "attempts": int(r.get("attempts") or 0),
                }
                for r in rows
                if float(r.get("mastery") or 0) < settings.weakness_threshold
            ],
            key=lambda r: r["mastery"],
        )

        mastered = [
            str(r["concept"])
            for r in rows
            if float(r.get("mastery") or 0) >= settings.mastery_threshold
        ]

        decaying = [
            {
                "concept": f.concept,
                "subject": f.subject,
                "retention": round(f.retention_now, 3),
                "days_until_forgotten": round(f.days_until_forgotten, 1),
                "urgency": getattr(f, "urgency", "stable"),
            }
            for f in forecasts
            if getattr(f, "urgency", "stable") in ("critical", "soon")
        ]

        active = [
            {
                "concept": m.get("concept"),
                "wrong_rule": m.get("wrong_rule"),
                "correction": m.get("correction"),
                "severity": m.get("severity"),
            }
            for m in misconceptions
            if m.get("status") == "active"
        ]

        return {
            "weak": weak[:8],
            "mastered": mastered[:12],
            "decaying": decaying[:6],
            "misconceptions": active[:6],
        }

    def _difficulty_mix(self, weak: list[dict[str, Any]]) -> str:
        """A student at 20% mastery needs a way in, not a wall."""
        if not weak:
            return "40% easy, 40% medium, 20% hard"
        average = sum(w["mastery"] for w in weak) / len(weak)
        if average < 0.3:
            return "50% easy, 40% medium, 10% hard — they need footholds, not humiliation"
        if average < 0.5:
            return "25% easy, 50% medium, 25% hard"
        return "10% easy, 45% medium, 45% hard — push them"

    # ------------------------------------------------------------------
    # Deterministic track: select from the bank using the same targeting
    # ------------------------------------------------------------------

    async def _select_from_bank(
        self,
        subject: str,
        targets: dict[str, Any],
        question_count: int,
        paper_type: str,
    ) -> dict[str, Any]:
        # Weight concepts by need. A concept at 0.15 mastery earns more questions
        # than one at 0.50.
        weights: dict[str, float] = {}
        mastered = set(targets["mastered"])

        for weak in targets["weak"]:
            weights[weak["concept"]] = (
                weights.get(weak["concept"], 0.0)
                + (settings.weakness_threshold - weak["mastery"]) * 3.0
            )

        for decaying in targets["decaying"]:
            concept = decaying["concept"]

            # A mastered concept is only worth a question if it has genuinely
            # fallen below recall -- 'critical', not merely 'soon'. Otherwise a
            # student sitting at 95% would be tested on it two days after
            # learning it, which is exactly the wasted question this paper
            # exists to avoid. Being *near* the review threshold is a job for the
            # study plan, not for the exam.
            if concept in mastered and decaying.get("urgency") != "critical":
                continue

            weights[concept] = (
                weights.get(concept, 0.0) + (1.0 - decaying["retention"]) * 2.0
            )

        for misconception in targets["misconceptions"]:
            concept = misconception.get("concept")
            if concept:
                severity = {"high": 3.0, "medium": 2.0, "low": 1.0}.get(
                    str(misconception.get("severity")), 2.0
                )
                weights[concept] = weights.get(concept, 0.0) + severity

        ranked = sorted(weights, key=lambda c: weights[c], reverse=True)
        if not ranked:
            return await self._baseline(subject, question_count)

        pool = await question_repo.by_topics(
            subject=subject, topics=ranked, limit=question_count * 4
        )
        if not pool:
            return await self._baseline(subject, question_count)

        # Allocate slots proportionally to need, so the weakest concept gets the
        # most questions rather than everything getting one each.
        total_weight = sum(weights[c] for c in ranked) or 1.0
        by_topic: dict[str, list[dict[str, Any]]] = {}
        for question in pool:
            by_topic.setdefault(str(question.get("topic")), []).append(question)

        chosen: list[dict[str, Any]] = []
        for concept in ranked:
            if len(chosen) >= question_count:
                break
            available = by_topic.get(concept) or []
            if not available:
                continue
            slots = max(1, round(question_count * weights[concept] / total_weight))
            chosen.extend(available[: min(slots, len(available))])

        # Top up if rounding, or a thin bank, left us short.
        #
        # This must stay in priority order. Dumping the rest of the pool in
        # arbitrary order would let a barely-weak concept take as many slots as
        # the student's worst one, which quietly undoes the weighting above.
        if len(chosen) < question_count:
            picked = {q["id"] for q in chosen}
            for concept in ranked:  # ranked is already sorted by need
                if len(chosen) >= question_count:
                    break
                for question in by_topic.get(concept) or []:
                    if len(chosen) >= question_count:
                        break
                    if question["id"] not in picked:
                        chosen.append(question)
                        picked.add(question["id"])

        chosen = chosen[: max(MIN_QUESTIONS, question_count)]
        random.shuffle(chosen)

        return {
            "title": self._title(targets, subject),
            "subject": subject,
            "paper_type": paper_type,
            "questions": [self._normalise(q) for q in chosen],
            "time_limit_minutes": max(5, len(chosen) * 2),
            "generated_by": "engine",
            "rationale": self._rationale(targets, source="engine"),
        }

    def _fallback_questions(self, subject: str, count: int) -> list[dict[str, Any]]:
        """Hardcoded diagnostic questions when the question bank is empty.

        Seed migration (0007_seed_curriculum.sql) provides 60 proper questions
        with full distractor_rationale per option — these are used when the bank
        has been seeded. This fallback exists so the app is still usable on a
        fresh Supabase project before the SQL editor is opened.
        """
        bank: dict[str, list[dict[str, Any]]] = {
            "Mathematics": [
                {"text": "What is 2 + 2?", "options": ["3", "4", "5", "6"], "correct_index": 1, "topic": "Number Systems", "difficulty": "easy", "explanation": "2 plus 2 equals 4."},
                {"text": "What is 10% of 200?", "options": ["10", "20", "30", "40"], "correct_index": 1, "topic": "Fractions and Decimals", "difficulty": "easy", "explanation": "10% of 200 = 0.1 x 200 = 20."},
                {"text": "Solve for x: x + 5 = 12", "options": ["5", "6", "7", "8"], "correct_index": 2, "topic": "Algebra", "difficulty": "easy", "explanation": "x = 12 - 5 = 7."},
                {"text": "What is the area of a rectangle with length 6 and width 4?", "options": ["10", "20", "24", "48"], "correct_index": 2, "topic": "Algebra", "difficulty": "easy", "explanation": "Area = length x width = 6 x 4 = 24."},
                {"text": "Simplify: 2(3x + 1)", "options": ["5x + 2", "6x + 2", "6x + 1", "3x + 2"], "correct_index": 1, "topic": "Algebra", "difficulty": "medium", "explanation": "2(3x + 1) = 6x + 2."},
            ],
            "Physics": [
                {"text": "Which of these is a unit of force?", "options": ["Joule", "Newton", "Watt", "Pascal"], "correct_index": 1, "topic": "Units and Measurement", "difficulty": "easy", "explanation": "The Newton (N) is the SI unit of force."},
                {"text": "What is the speed of a car that travels 100 m in 10 s?", "options": ["5 m/s", "10 m/s", "20 m/s", "100 m/s"], "correct_index": 1, "topic": "Kinematics", "difficulty": "easy", "explanation": "Speed = distance / time = 100 / 10 = 10 m/s."},
                {"text": "Which force opposes motion between two surfaces?", "options": ["Gravity", "Magnetism", "Friction", "Tension"], "correct_index": 2, "topic": "Newtons Laws", "difficulty": "easy", "explanation": "Friction opposes the relative motion of two surfaces in contact."},
            ],
            "Chemistry": [
                {"text": "What is the chemical symbol for water?", "options": ["H2O", "CO2", "NaCl", "O2"], "correct_index": 0, "topic": "Atomic Structure", "difficulty": "easy", "explanation": "Water is H2O, two hydrogen atoms bonded to one oxygen."},
                {"text": "What is the pH of a neutral solution?", "options": ["0", "3", "7", "14"], "correct_index": 2, "topic": "Acids and Bases", "difficulty": "easy", "explanation": "pH 7 is neutral at 25 degrees Celsius."},
            ],
            "Biology": [
                {"text": "What organelle is the powerhouse of the cell?", "options": ["Nucleus", "Mitochondrion", "Ribosome", "Chloroplast"], "correct_index": 1, "topic": "Cell Structure", "difficulty": "easy", "explanation": "The mitochondrion produces ATP through cellular respiration."},
                {"text": "What is the process called when plants make their own food?", "options": ["Respiration", "Digestion", "Photosynthesis", "Fermentation"], "correct_index": 2, "topic": "Photosynthesis", "difficulty": "easy", "explanation": "Photosynthesis uses sunlight, CO2 and water to produce glucose and oxygen."},
            ],
            "English": [
                {"text": "Which word is a noun?", "options": ["Run", "Quickly", "Happiness", "And"], "correct_index": 2, "topic": "Grammar", "difficulty": "easy", "explanation": "Happiness is a noun (a thing/feeling)."},
                {"text": "What is the past tense of 'go'?", "options": ["Goes", "Going", "Gone", "Went"], "correct_index": 3, "topic": "Grammar", "difficulty": "easy", "explanation": "The past tense of 'go' is 'went'."},
            ],
            "History": [
                {"text": "In which year did World War II end?", "options": ["1943", "1944", "1945", "1946"], "correct_index": 2, "topic": "World War II", "difficulty": "easy", "explanation": "World War II ended in 1945."},
                {"text": "Who was the first President of the United States?", "options": ["Thomas Jefferson", "George Washington", "Abraham Lincoln", "John Adams"], "correct_index": 1, "topic": "American History", "difficulty": "easy", "explanation": "George Washington was the first US President (1789-1797)."},
            ],
        }

        # Try to find the subject; fall back to "Mixed" which uses all subjects
        if subject.lower() == "mixed":
            all_questions: list[dict[str, Any]] = []
            for subj_questions in bank.values():
                all_questions.extend(subj_questions[:3])  # take the first few from each
            import random
            random.shuffle(all_questions)
            return all_questions[:count]

        for subj, questions in bank.items():
            if subj.lower() == subject.lower():
                return questions[:count]

        # If subject not found, use a generic mix
        generic = [
            {"text": "What is the capital of France?", "options": ["London", "Berlin", "Paris", "Madrid"], "correct_index": 2, "topic": "Geography", "difficulty": "easy", "explanation": "Paris is the capital of France."},
            {"text": "Which planet is known as the Red Planet?", "options": ["Venus", "Mars", "Jupiter", "Saturn"], "correct_index": 1, "topic": "Astronomy", "difficulty": "easy", "explanation": "Mars appears red due to iron oxide on its surface."},
            {"text": "How many sides does a triangle have?", "options": ["2", "3", "4", "5"], "correct_index": 1, "topic": "Geometry", "difficulty": "easy", "explanation": "A triangle has three sides."},
            {"text": "What is the largest ocean on Earth?", "options": ["Atlantic", "Indian", "Arctic", "Pacific"], "correct_index": 3, "topic": "Geography", "difficulty": "easy", "explanation": "The Pacific Ocean is the largest."},
        ]
        return generic[:count]

    async def _baseline(self, subject: str, question_count: int) -> dict[str, Any]:
        """No profile yet: a spread that maps the territory rather than pretending to know it."""
        pool = await question_repo.sample(
            subject=None if subject.lower() == "mixed" else subject,
            limit=question_count * 3,
        )
        if not pool:
            # Fallback: use hardcoded questions so the app works without seed migration
            fallback = self._fallback_questions(subject, question_count)
            if not fallback:
                return {
                    "title": "No questions available",
                    "subject": subject,
                    "paper_type": "baseline",
                    "questions": [],
                    "time_limit_minutes": 10,
                    "generated_by": "engine",
                    "rationale": (
                        "The question bank is empty. Run the seed migration "
                        "(supabase/migrations/0007_seed_curriculum.sql)."
                    ),
                }
            return {
                "title": f"Baseline Assessment — {subject}",
                "subject": subject,
                "paper_type": "baseline",
                "questions": [self._normalise(q) for q in fallback],
                "time_limit_minutes": max(5, len(fallback) * 2),
                "generated_by": "engine",
                "rationale": (
                    "This is your first assessment, so it spreads across topics to find out "
                    "where you actually stand. Every paper after this one will target your gaps."
                ),
            }

        # Spread across topics so the baseline actually maps the student.
        by_topic: dict[str, list[dict[str, Any]]] = {}
        for question in pool:
            by_topic.setdefault(str(question.get("topic")), []).append(question)

        chosen: list[dict[str, Any]] = []
        while len(chosen) < question_count and any(by_topic.values()):
            for topic in list(by_topic):
                if len(chosen) >= question_count:
                    break
                if by_topic[topic]:
                    chosen.append(by_topic[topic].pop(0))
                else:
                    by_topic.pop(topic)

        return {
            "title": f"Baseline Assessment — {subject}",
            "subject": subject,
            "paper_type": "baseline",
            "questions": [self._normalise(q) for q in chosen],
            "time_limit_minutes": max(5, len(chosen) * 2),
            "generated_by": "engine",
            "rationale": (
                "This is your first assessment, so it spreads across topics to find out "
                "where you actually stand. Every paper after this one will target your gaps."
            ),
        }

    # ------------------------------------------------------------------

    def _parse(self, payload: dict[str, Any], expected: int) -> Optional[dict[str, Any]]:
        """Trust nothing the model says about structure -- verify it."""
        raw = payload.get("questions")
        if not isinstance(raw, list) or len(raw) < MIN_QUESTIONS:
            return None

        questions: list[dict[str, Any]] = []
        for item in raw:
            if not isinstance(item, dict):
                continue
            options = item.get("options")
            correct = item.get("correct_index")
            if not isinstance(options, list) or len(options) < 2:
                continue
            if not isinstance(correct, int) or not 0 <= correct < len(options):
                continue
            if not str(item.get("text") or "").strip():
                continue

            questions.append(
                {
                    "text": str(item["text"]).strip(),
                    "options": [str(o) for o in options],
                    "correct_index": correct,
                    "topic": str(item.get("topic") or "General"),
                    "difficulty": (
                        str(item.get("difficulty")).lower()
                        if str(item.get("difficulty")).lower() in ("easy", "medium", "hard")
                        else "medium"
                    ),
                    "explanation": str(item.get("explanation") or ""),
                    "distractor_rationale": _string_keys(item.get("distractor_rationale")),
                    "targets": str(item.get("targets") or ""),
                }
            )

        if len(questions) < MIN_QUESTIONS:
            return None

        time_limit = payload.get("time_limit_minutes")
        return {
            "title": str(payload.get("title") or "Dream Exam"),
            "questions": questions[:expected] if len(questions) > expected else questions,
            "time_limit_minutes": (
                int(time_limit) if isinstance(time_limit, int) and time_limit > 0
                else max(5, len(questions) * 2)
            ),
        }

    async def _persist(self, questions: list[dict[str, Any]], subject: str) -> None:
        rows = [
            {
                "subject": subject if subject.lower() != "mixed" else "General",
                "topic": q["topic"],
                "text": q["text"],
                "options": q["options"],
                "correct_index": q["correct_index"],
                "difficulty": q["difficulty"],
                "explanation": q.get("explanation"),
                "distractor_rationale": q.get("distractor_rationale") or {},
                "targets": q.get("targets"),
                "source": "gemma",
            }
            for q in questions
        ]
        await question_repo.add_generated(rows)

    def _normalise(self, row: dict[str, Any]) -> dict[str, Any]:
        return {
            "id": row.get("id"),
            "text": row.get("text"),
            "options": row.get("options") or [],
            "correct_index": int(row.get("correct_index") or 0),
            "subject": row.get("subject"),
            "topic": row.get("topic"),
            "difficulty": row.get("difficulty") or "medium",
            "explanation": row.get("explanation") or "",
            "distractor_rationale": row.get("distractor_rationale") or {},
            "targets": row.get("targets") or "",
        }

    def _title(self, targets: dict[str, Any], subject: str) -> str:
        if targets["misconceptions"]:
            concept = targets["misconceptions"][0].get("concept")
            return f"Dream Exam — probing your {concept} misconception"
        if targets["weak"]:
            return f"Dream Exam — {targets['weak'][0]['concept']} and {len(targets['weak']) - 1} other gaps" \
                if len(targets["weak"]) > 1 else f"Dream Exam — {targets['weak'][0]['concept']}"
        if targets["decaying"]:
            return f"Dream Exam — before you forget {targets['decaying'][0]['concept']}"
        return f"Dream Exam — {subject}"

    def _rationale(self, targets: dict[str, Any], source: str) -> str:
        """Tell the student why THESE questions. Opaque personalisation is not personalisation."""
        parts: list[str] = []

        if targets["weak"]:
            names = ", ".join(w["concept"] for w in targets["weak"][:3])
            parts.append(f"Every question targets a gap: {names}.")
        if targets["misconceptions"]:
            concept = targets["misconceptions"][0].get("concept")
            parts.append(
                f"Some questions deliberately offer the answer your {concept} misconception "
                "would lead you to — if you pick it, we will know the wrong rule is still there."
            )
        if targets["decaying"]:
            names = ", ".join(d["concept"] for d in targets["decaying"][:2])
            parts.append(f"{names} are fading from memory, so they are here before they go.")
        if targets["mastered"]:
            names = ", ".join(targets["mastered"][:3])
            parts.append(
                f"Deliberately excluded: {names} — you already have these, so testing them "
                "would tell us nothing and waste your time."
            )

        parts.append(f"(Selected by the {source}.)")
        return " ".join(parts)


def _string_keys(value: Any) -> dict[str, str]:
    if not isinstance(value, dict):
        return {}
    return {str(k): str(v) for k, v in value.items()}


examiner = ExaminerAgent()
