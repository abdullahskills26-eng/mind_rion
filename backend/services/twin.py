"""
The twin's update loop.

This is the single place where a submitted paper becomes an updated model of a
student. It runs on every submission, in order:

    grade  ->  mastery  ->  misconceptions  ->  forgetting curve  ->  DNA  ->  timeline

Every downstream feature (Dream Exam, study plan, teacher heatmap, parent
report, grade prediction) reads the rows this loop writes. Nothing else in the
codebase is allowed to invent a number about a student.
"""

from __future__ import annotations

import logging
from dataclasses import dataclass
from datetime import datetime, timezone
from typing import Any, Optional

from agents.analyst import analyst
from db.repositories.learning_repo import (
    attempt_repo,
    dna_repo,
    mastery_repo,
    misconception_repo,
    review_repo,
    session_repo,
)
from services import dna_service, mastery, memory

logger = logging.getLogger(__name__)


@dataclass
class TwinContext:
    """Everything an agent needs to reason about one student. Loaded once."""

    student_id: str
    dna: dict[str, Any]
    mastery: list[dict[str, Any]]
    misconceptions: list[dict[str, Any]]
    attempts: list[dict[str, Any]]
    sessions: list[dict[str, Any]]
    forecasts: list[memory.RetentionForecast]


async def load_context(student_id: str) -> TwinContext:
    """One read of the student's whole state. Agents share it rather than re-querying."""
    dna_row = await dna_repo.get(student_id)
    mastery_rows = await mastery_repo.all(student_id)
    misconception_rows = await misconception_repo.active(student_id)
    attempt_rows = await attempt_repo.history(student_id, limit=30)
    session_rows = await session_repo.recent(student_id, limit=60)

    return TwinContext(
        student_id=student_id,
        dna=dna_row or dna_service.default_profile(),
        mastery=mastery_rows,
        misconceptions=misconception_rows,
        attempts=attempt_rows,
        sessions=session_rows,
        forecasts=memory.forecast_all(mastery_rows),
    )


async def submit_attempt(
    *,
    student_id: str,
    questions: list[dict[str, Any]],
    answers: list[int],
    paper_id: Optional[str] = None,
    subject: str = "Mixed",
    paper_type: str = "practice",
    duration_seconds: int = 0,
    now: Optional[datetime] = None,
) -> dict[str, Any]:
    """Mark the paper and rebuild the twin from it."""
    now = now or datetime.now(timezone.utc)

    # 1. Mark it, and work out what each wrong choice reveals.
    paper = mastery.grade(
        questions, answers, subject=subject, duration_seconds=duration_seconds
    )

    # 2. Store the raw evidence. Everything below is derived and can be rebuilt;
    #    this row is the fact.
    attempt = await attempt_repo.create(
        {
            "student_id": student_id,
            "paper_id": paper_id,
            "subject": subject,
            "paper_type": paper_type,
            "score": paper.score,
            "total_questions": paper.total,
            "duration_seconds": duration_seconds,
            "responses": answers,
            "per_question": [g.to_json() for g in paper.graded],
            "completed_at": now.isoformat(),
        }
    )

    # 3. Fold it into per-concept mastery, and record the transitions it caused.
    existing_mastery = await mastery_repo.all(student_id)
    mastery_rows, events = mastery.apply_to_mastery(
        paper, existing_mastery, student_id, now=now
    )
    updated_mastery = await mastery_repo.upsert_many(mastery_rows) or mastery_rows

    # 4. Diagnose: what wrong RULE produced these specific wrong answers?
    known = await misconception_repo.active(student_id)
    diagnosis = await analyst.run(
        paper=paper, student_id=student_id, known_misconceptions=known
    )
    if diagnosis["misconceptions"]:
        await misconception_repo.record(diagnosis["misconceptions"])
        events.extend(
            {
                "student_id": student_id,
                "subject": m.get("subject") or subject,
                "concept": m["concept"],
                "event": "misconception",
                "detail": m["wrong_rule"],
                "occurred_at": now.isoformat(),
            }
            for m in diagnosis["misconceptions"]
        )

    # 5. Recompute when each concept will be forgotten.
    merged_mastery = _merge_mastery(existing_mastery, updated_mastery)
    await review_repo.upsert_many(mastery.build_review_rows(student_id, merged_mastery))

    # 6. Rebuild the DNA from all the evidence, including what just arrived.
    profile = await rebuild_dna(student_id, mastery_rows=merged_mastery, now=now)

    # 7. Write the timeline.
    await dna_repo.log_events(events)

    return {
        "attempt_id": attempt.get("id"),
        "score": paper.score,
        "total": paper.total,
        "accuracy": round(paper.accuracy, 4),
        "per_question": [g.to_json() for g in paper.graded],
        "diagnosis": diagnosis,
        "concepts_updated": [
            {
                "concept": row["concept"],
                "subject": row["subject"],
                "mastery": row["mastery"],
            }
            for row in mastery_rows
        ],
        "events": [
            {"concept": e["concept"], "event": e["event"], "detail": e.get("detail")}
            for e in events
            if e["event"] in ("mastered", "forgot", "revised", "misconception")
        ],
        "dna": profile,
    }


async def rebuild_dna(
    student_id: str,
    *,
    mastery_rows: Optional[list[dict[str, Any]]] = None,
    now: Optional[datetime] = None,
    snapshot: bool = True,
) -> dict[str, Any]:
    """Recompute all ten measures from the student's full history."""
    now = now or datetime.now(timezone.utc)

    attempts = await attempt_repo.history(student_id, limit=50)
    sessions = await session_repo.recent(student_id, limit=90)
    misconceptions = await misconception_repo.active(student_id)
    rows = mastery_rows if mastery_rows is not None else await mastery_repo.all(student_id)

    profile = dna_service.compute(
        attempts=attempts,
        mastery=rows,
        sessions=sessions,
        misconceptions=misconceptions,
        now=now,
    )

    stored = await dna_repo.upsert(student_id, profile)

    if snapshot:
        # The timeline and every "+18% confidence" claim in the parent report are
        # drawn from these; without them, growth cannot be evidenced.
        await dna_repo.snapshot(student_id, profile)

    return stored or profile


def _merge_mastery(
    existing: list[dict[str, Any]], updated: list[dict[str, Any]]
) -> list[dict[str, Any]]:
    index = {(r["subject"], r["concept"]): r for r in existing}
    for row in updated:
        index[(row["subject"], row["concept"])] = row
    return list(index.values())
