"""
Turning a submitted paper into an updated model of the student.

Mastery per concept is an exponentially-weighted estimate of the probability
that this student answers a question on that concept correctly. Recent evidence
counts for more than old evidence, and a hard question carries more information
than an easy one -- getting an easy question right tells you almost nothing.

Everything the twin claims to know about a student ultimately traces back to
this function running over rows in `quiz_attempts`.
"""

from __future__ import annotations

from dataclasses import dataclass, field
from datetime import datetime, timezone
from typing import Any, Optional

from core.config import settings
from services import memory

# How much a single new answer moves the estimate. Low so that one lucky guess
# does not flip a concept from weak to mastered.
BASE_LEARNING_RATE = 0.28

# An easy question you got right is weak evidence of mastery; a hard one you got
# right is strong evidence. Wrong answers invert this.
DIFFICULTY_EVIDENCE = {"easy": 0.7, "medium": 1.0, "hard": 1.35}


@dataclass
class GradedQuestion:
    index: int
    question_id: Optional[str]
    topic: str
    subject: str
    difficulty: str
    text: str
    options: list[str]
    correct_index: int
    chosen_index: int
    is_correct: bool
    chosen_option: str = ""
    correct_option: str = ""
    # What the student's specific wrong choice reveals, taken from the question's
    # distractor_rationale. This is what makes a score diagnostic.
    diagnosis: str = ""
    explanation: str = ""

    def to_json(self) -> dict[str, Any]:
        return {
            "index": self.index,
            "question_id": self.question_id,
            "topic": self.topic,
            "subject": self.subject,
            "difficulty": self.difficulty,
            "text": self.text,
            "options": self.options,
            "correct_index": self.correct_index,
            "chosen_index": self.chosen_index,
            "is_correct": self.is_correct,
            "chosen_option": self.chosen_option,
            "correct_option": self.correct_option,
            "diagnosis": self.diagnosis,
            "explanation": self.explanation,
        }


@dataclass
class GradedPaper:
    graded: list[GradedQuestion]
    score: int
    total: int
    subject: str
    duration_seconds: int = 0
    per_concept: dict[tuple[str, str], dict[str, int]] = field(default_factory=dict)

    @property
    def accuracy(self) -> float:
        return self.score / self.total if self.total else 0.0


def grade(
    questions: list[dict[str, Any]],
    answers: list[int],
    *,
    subject: str = "Mixed",
    duration_seconds: int = 0,
) -> GradedPaper:
    """Mark the paper and, for every wrong answer, say what the choice reveals."""
    graded: list[GradedQuestion] = []
    per_concept: dict[tuple[str, str], dict[str, int]] = {}

    for index, question in enumerate(questions):
        options = list(question.get("options") or [])
        correct_index = int(question.get("correct_index", -1))
        chosen = int(answers[index]) if index < len(answers) else -1
        is_correct = chosen == correct_index

        topic = str(question.get("topic") or "General")
        q_subject = str(question.get("subject") or subject or "General")
        difficulty = str(question.get("difficulty") or "medium")

        rationale = question.get("distractor_rationale") or {}
        diagnosis = ""
        if not is_correct and 0 <= chosen < len(options):
            # Rationale keys arrive as strings from JSONB.
            diagnosis = str(
                rationale.get(str(chosen)) or rationale.get(chosen) or ""
            )
        elif chosen < 0:
            diagnosis = "Left unanswered — may signal low confidence or running out of time."

        graded.append(
            GradedQuestion(
                index=index,
                question_id=question.get("id"),
                topic=topic,
                subject=q_subject,
                difficulty=difficulty,
                text=str(question.get("text") or ""),
                options=options,
                correct_index=correct_index,
                chosen_index=chosen,
                is_correct=is_correct,
                chosen_option=options[chosen] if 0 <= chosen < len(options) else "",
                correct_option=(
                    options[correct_index] if 0 <= correct_index < len(options) else ""
                ),
                diagnosis=diagnosis,
                explanation=str(question.get("explanation") or ""),
            )
        )

        key = (q_subject, topic)
        bucket = per_concept.setdefault(key, {"attempts": 0, "correct": 0})
        bucket["attempts"] += 1
        if is_correct:
            bucket["correct"] += 1

    score = sum(1 for g in graded if g.is_correct)
    return GradedPaper(
        graded=graded,
        score=score,
        total=len(questions),
        subject=subject,
        duration_seconds=duration_seconds,
        per_concept=per_concept,
    )


def apply_to_mastery(
    paper: GradedPaper,
    existing: list[dict[str, Any]],
    student_id: str,
    *,
    now: Optional[datetime] = None,
) -> tuple[list[dict[str, Any]], list[dict[str, Any]]]:
    """Fold the paper into the student's mastery rows.

    Returns (mastery rows to upsert, concept events to log). The events are what
    the Memory Timeline is drawn from -- 'learned', 'forgot', 'mastered' are
    recorded at the moment they actually happen.
    """
    now = now or datetime.now(timezone.utc)
    index = {(r["subject"], r["concept"]): r for r in existing}

    rows: list[dict[str, Any]] = []
    events: list[dict[str, Any]] = []

    for (subject, concept), counts in paper.per_concept.items():
        prior = index.get((subject, concept))
        previous_mastery = float(prior["mastery"]) if prior else 0.0
        stability = (
            float(prior["stability_days"])
            if prior
            else settings.memory_base_stability_days
        )
        attempts = int(prior["attempts"]) if prior else 0
        correct = int(prior["correct"]) if prior else 0
        is_new = prior is None

        answers_here = [
            g for g in paper.graded if g.subject == subject and g.topic == concept
        ]

        mastery = previous_mastery if prior else _seed_mastery(answers_here)
        for answer in answers_here:
            evidence = DIFFICULTY_EVIDENCE.get(answer.difficulty, 1.0)
            # Confidence grows with evidence: the more attempts we have, the less
            # a single answer should move the estimate.
            rate = BASE_LEARNING_RATE * evidence / (1.0 + attempts * 0.12)
            target = 1.0 if answer.is_correct else 0.0
            mastery += rate * (target - mastery)
            mastery = min(1.0, max(0.0, mastery))

            stability = memory.update_stability(
                stability, was_correct=answer.is_correct, difficulty=answer.difficulty
            )
            attempts += 1
            correct += 1 if answer.is_correct else 0

        got_any_right = any(a.is_correct for a in answers_here)

        rows.append(
            {
                "student_id": student_id,
                "subject": subject,
                "concept": concept,
                "mastery": round(mastery, 4),
                "attempts": attempts,
                "correct": correct,
                "stability_days": round(stability, 3),
                "last_seen_at": now.isoformat(),
                "last_correct_at": (
                    now.isoformat()
                    if got_any_right
                    else (prior or {}).get("last_correct_at")
                ),
            }
        )

        events.extend(
            _events_for(
                student_id=student_id,
                subject=subject,
                concept=concept,
                previous=previous_mastery,
                current=mastery,
                is_new=is_new,
                got_any_right=got_any_right,
                now=now,
            )
        )

    return rows, events


def _seed_mastery(answers: list[GradedQuestion]) -> float:
    """First sighting of a concept: start from what this paper actually showed."""
    if not answers:
        return 0.0
    return sum(1 for a in answers if a.is_correct) / len(answers)


def _events_for(
    *,
    student_id: str,
    subject: str,
    concept: str,
    previous: float,
    current: float,
    is_new: bool,
    got_any_right: bool,
    now: datetime,
) -> list[dict[str, Any]]:
    """Emit only real transitions -- crossing a line, not merely moving."""
    events: list[dict[str, Any]] = []

    def event(kind: str, detail: str) -> dict[str, Any]:
        return {
            "student_id": student_id,
            "subject": subject,
            "concept": concept,
            "event": kind,
            "mastery_after": round(current, 4),
            "detail": detail,
            "occurred_at": now.isoformat(),
        }

    mastered = settings.mastery_threshold
    weak = settings.weakness_threshold

    if is_new:
        events.append(event("learned", f"First assessed on {concept}."))
    else:
        events.append(event("practised", f"Practised {concept}."))

    if previous < mastered <= current:
        events.append(event("mastered", f"Mastery on {concept} passed {int(mastered * 100)}%."))
    elif previous >= weak > current:
        events.append(
            event("forgot", f"{concept} slipped back below {int(weak * 100)}% — it is fading.")
        )
    elif previous < weak <= current and not is_new:
        events.append(event("revised", f"{concept} recovered above {int(weak * 100)}%."))

    return events


def build_review_rows(
    student_id: str, mastery_rows: list[dict[str, Any]]
) -> list[dict[str, Any]]:
    """Recompute the spaced-repetition queue from the current mastery state."""
    forecasts = memory.forecast_all(mastery_rows)
    existing = {(r["subject"], r["concept"]): r for r in mastery_rows}

    rows: list[dict[str, Any]] = []
    for f in forecasts:
        source = existing.get((f.subject, f.concept), {})
        rows.append(
            f.to_row(
                student_id,
                reviews=int(source.get("attempts") or 0),
                last_reviewed=source.get("last_correct_at"),
            )
        )
    return rows
