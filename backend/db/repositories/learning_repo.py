"""Mastery, misconceptions, review schedule, attempts, DNA, question bank, artefacts."""

from __future__ import annotations

from datetime import datetime, timezone
from typing import Any, Optional

from db.supabase_client import SupabaseError, supabase


def _now() -> str:
    return datetime.now(timezone.utc).isoformat()


class QuestionRepo:
    table = "question_bank"

    async def by_topics(
        self,
        *,
        subject: str | None,
        topics: list[str],
        limit: int = 20,
        difficulty: str | None = None,
    ) -> list[dict[str, Any]]:
        """Pull questions that probe the given topics. Empty topics => whole subject."""
        filters: dict[str, str] = {}
        if subject and subject.lower() != "mixed":
            filters["subject"] = f"eq.{subject}"
        if topics:
            quoted = ",".join(f'"{t}"' for t in topics)
            filters["topic"] = f"in.({quoted})"
        if difficulty:
            filters["difficulty"] = f"eq.{difficulty}"
        try:
            return await supabase.select(
                self.table, filters=filters, order="times_used.asc", limit=limit
            )
        except SupabaseError:
            return []

    async def sample(self, *, subject: str | None = None, limit: int = 10) -> list[dict[str, Any]]:
        filters: dict[str, str] = {}
        if subject and subject.lower() != "mixed":
            filters["subject"] = f"eq.{subject}"
        try:
            return await supabase.select(
                self.table, filters=filters, order="times_used.asc", limit=limit
            )
        except SupabaseError:
            return []

    async def add_generated(self, questions: list[dict[str, Any]]) -> list[dict[str, Any]]:
        """Keep what Gemma writes, so the bank grows instead of being thrown away."""
        if not questions:
            return []
        try:
            return await supabase.insert(self.table, questions)
        except SupabaseError:
            return []

    async def subjects(self) -> list[str]:
        try:
            rows = await supabase.select(self.table, columns="subject", limit=1000)
        except SupabaseError:
            return []
        return sorted({r["subject"] for r in rows if r.get("subject")})


class ConceptRepo:
    table = "concepts"

    async def all(self, subject: str | None = None) -> list[dict[str, Any]]:
        filters = {"subject": f"eq.{subject}"} if subject else None
        try:
            return await supabase.select(self.table, filters=filters, order="subject.asc,name.asc")
        except SupabaseError:
            return []


class AttemptRepo:
    table = "quiz_attempts"

    async def create(self, data: dict[str, Any]) -> dict[str, Any]:
        rows = await supabase.insert(self.table, data)
        return rows[0] if rows else data

    async def history(self, student_id: str, limit: int = 30) -> list[dict[str, Any]]:
        try:
            return await supabase.select(
                self.table,
                filters={"student_id": f"eq.{student_id}"},
                order="completed_at.desc",
                limit=limit,
            )
        except SupabaseError:
            return []

    async def latest(self, student_id: str) -> Optional[dict[str, Any]]:
        try:
            return await supabase.select_one(
                self.table,
                filters={"student_id": f"eq.{student_id}"},
                order="completed_at.desc",
            )
        except SupabaseError:
            return None


class MasteryRepo:
    table = "concept_mastery"

    async def all(self, student_id: str) -> list[dict[str, Any]]:
        try:
            return await supabase.select(
                self.table,
                filters={"student_id": f"eq.{student_id}"},
                order="mastery.asc",
            )
        except SupabaseError:
            return []

    async def get(self, student_id: str, subject: str, concept: str) -> Optional[dict[str, Any]]:
        try:
            return await supabase.select_one(
                self.table,
                filters={
                    "student_id": f"eq.{student_id}",
                    "subject": f"eq.{subject}",
                    "concept": f"eq.{concept}",
                },
            )
        except SupabaseError:
            return None

    async def upsert_many(self, rows: list[dict[str, Any]]) -> list[dict[str, Any]]:
        if not rows:
            return []
        for row in rows:
            row["updated_at"] = _now()
        try:
            return await supabase.upsert(
                self.table, rows, on_conflict="student_id,subject,concept"
            )
        except SupabaseError:
            return []

    async def weak(self, student_id: str, threshold: float, limit: int = 10) -> list[dict[str, Any]]:
        try:
            return await supabase.select(
                self.table,
                filters={"student_id": f"eq.{student_id}", "mastery": f"lt.{threshold}"},
                order="mastery.asc",
                limit=limit,
            )
        except SupabaseError:
            return []

    async def strong(self, student_id: str, threshold: float, limit: int = 20) -> list[dict[str, Any]]:
        try:
            return await supabase.select(
                self.table,
                filters={"student_id": f"eq.{student_id}", "mastery": f"gte.{threshold}"},
                order="mastery.desc",
                limit=limit,
            )
        except SupabaseError:
            return []


class MisconceptionRepo:
    table = "misconceptions"

    async def active(self, student_id: str, limit: int = 20) -> list[dict[str, Any]]:
        try:
            return await supabase.select(
                self.table,
                filters={"student_id": f"eq.{student_id}", "status": "eq.active"},
                order="detected_at.desc",
                limit=limit,
            )
        except SupabaseError:
            return []

    async def record(self, rows: list[dict[str, Any]]) -> list[dict[str, Any]]:
        if not rows:
            return []
        try:
            return await supabase.upsert(
                self.table, rows, on_conflict="student_id,concept,wrong_rule"
            )
        except SupabaseError:
            return []

    async def resolve(self, misconception_id: str, student_id: str) -> None:
        await supabase.update(
            self.table,
            {"status": "resolved", "resolved_at": _now()},
            filters={"id": f"eq.{misconception_id}", "student_id": f"eq.{student_id}"},
        )


class ReviewRepo:
    table = "review_schedule"

    async def all(self, student_id: str) -> list[dict[str, Any]]:
        try:
            return await supabase.select(
                self.table,
                filters={"student_id": f"eq.{student_id}"},
                order="retention_now.asc",
            )
        except SupabaseError:
            return []

    async def upsert_many(self, rows: list[dict[str, Any]]) -> list[dict[str, Any]]:
        if not rows:
            return []
        try:
            return await supabase.upsert(
                self.table, rows, on_conflict="student_id,subject,concept"
            )
        except SupabaseError:
            return []


class DNARepo:
    table = "learning_dna"
    snapshots = "dna_snapshots"
    events = "concept_events"

    async def get(self, student_id: str) -> Optional[dict[str, Any]]:
        try:
            return await supabase.select_one(
                self.table, filters={"student_id": f"eq.{student_id}"}
            )
        except SupabaseError:
            return None

    async def upsert(self, student_id: str, metrics: dict[str, Any]) -> dict[str, Any]:
        payload = {**metrics, "student_id": student_id, "updated_at": _now()}
        try:
            rows = await supabase.upsert(self.table, payload, on_conflict="student_id")
            return rows[0] if rows else payload
        except SupabaseError:
            return payload

    async def snapshot(self, student_id: str, metrics: dict[str, Any]) -> None:
        try:
            await supabase.insert(
                self.snapshots, {"student_id": student_id, "metrics": metrics}
            )
        except SupabaseError:
            pass

    async def snapshots_for(self, student_id: str, limit: int = 60) -> list[dict[str, Any]]:
        try:
            return await supabase.select(
                self.snapshots,
                filters={"student_id": f"eq.{student_id}"},
                order="captured_at.desc",
                limit=limit,
            )
        except SupabaseError:
            return []

    async def log_events(self, rows: list[dict[str, Any]]) -> None:
        if not rows:
            return
        try:
            await supabase.insert(self.events, rows)
        except SupabaseError:
            pass


class SessionRepo:
    table = "study_sessions"

    async def recent(self, student_id: str, limit: int = 60) -> list[dict[str, Any]]:
        try:
            return await supabase.select(
                self.table,
                filters={"student_id": f"eq.{student_id}"},
                order="started_at.desc",
                limit=limit,
            )
        except SupabaseError:
            return []

    async def log(self, data: dict[str, Any]) -> dict[str, Any]:
        rows = await supabase.insert(self.table, data)
        return rows[0] if rows else data


class ArtifactRepo:
    """Papers, plans, notes, lesson plans, reports, wellbeing, classroom scripts."""

    async def save_paper(self, data: dict[str, Any]) -> dict[str, Any]:
        if data.get("owner_id") and data.get("paper_type") == "dream_exam":
            try:
                await supabase.update(
                    "exam_papers",
                    {"is_active": False},
                    filters={
                        "owner_id": f"eq.{data['owner_id']}",
                        "paper_type": "eq.dream_exam",
                    },
                )
            except SupabaseError:
                pass
        rows = await supabase.insert("exam_papers", data)
        return rows[0] if rows else data

    async def get_paper(self, paper_id: str) -> Optional[dict[str, Any]]:
        try:
            return await supabase.select_one(
                "exam_papers", filters={"id": f"eq.{paper_id}"}
            )
        except SupabaseError:
            return None

    async def papers_for_class(self, class_id: str) -> list[dict[str, Any]]:
        try:
            return await supabase.select(
                "exam_papers",
                filters={"class_id": f"eq.{class_id}"},
                order="created_at.desc",
            )
        except SupabaseError:
            return []

    async def save_plan(self, data: dict[str, Any]) -> dict[str, Any]:
        rows = await supabase.insert("study_plans", data)
        return rows[0] if rows else data

    async def latest_plan(self, student_id: str) -> Optional[dict[str, Any]]:
        try:
            return await supabase.select_one(
                "study_plans",
                filters={"student_id": f"eq.{student_id}"},
                order="created_at.desc",
            )
        except SupabaseError:
            return None

    async def save_note(self, data: dict[str, Any]) -> dict[str, Any]:
        rows = await supabase.insert("notes", data)
        return rows[0] if rows else data

    async def notes_for(self, student_id: str, limit: int = 20) -> list[dict[str, Any]]:
        try:
            return await supabase.select(
                "notes",
                filters={"student_id": f"eq.{student_id}"},
                order="created_at.desc",
                limit=limit,
            )
        except SupabaseError:
            return []

    async def save_lesson_plan(self, data: dict[str, Any]) -> dict[str, Any]:
        rows = await supabase.insert("lesson_plans", data)
        return rows[0] if rows else data

    async def lesson_plans_for(self, teacher_id: str, limit: int = 20) -> list[dict[str, Any]]:
        try:
            return await supabase.select(
                "lesson_plans",
                filters={"teacher_id": f"eq.{teacher_id}"},
                order="created_at.desc",
                limit=limit,
            )
        except SupabaseError:
            return []

    async def delete_lesson_plan(self, plan_id: str, teacher_id: str) -> bool:
        """Delete a lesson plan — only if the teacher owns it."""
        try:
            await supabase.delete(
                "lesson_plans",
                filters={"id": f"eq.{plan_id}", "teacher_id": f"eq.{teacher_id}"},
            )
            return True
        except SupabaseError:
            return False

    async def save_report(self, data: dict[str, Any]) -> dict[str, Any]:
        rows = await supabase.insert("parent_reports", data)
        return rows[0] if rows else data

    async def save_wellbeing(self, data: dict[str, Any]) -> dict[str, Any]:
        rows = await supabase.insert("wellbeing_logs", data)
        return rows[0] if rows else data

    async def latest_wellbeing(self, student_id: str) -> Optional[dict[str, Any]]:
        try:
            return await supabase.select_one(
                "wellbeing_logs",
                filters={"student_id": f"eq.{student_id}"},
                order="created_at.desc",
            )
        except SupabaseError:
            return None

    async def save_classroom(self, data: dict[str, Any]) -> dict[str, Any]:
        rows = await supabase.insert("classroom_sessions", data)
        return rows[0] if rows else data

    async def log_agent_message(self, data: dict[str, Any]) -> None:
        try:
            await supabase.insert("agent_messages", data)
        except SupabaseError:
            pass

    async def agent_history(
        self, student_id: str, agent: str, limit: int = 30
    ) -> list[dict[str, Any]]:
        try:
            rows = await supabase.select(
                "agent_messages",
                filters={"student_id": f"eq.{student_id}", "agent": f"eq.{agent}"},
                order="created_at.desc",
                limit=limit,
            )
        except SupabaseError:
            return []
        return list(reversed(rows))


question_repo = QuestionRepo()
concept_repo = ConceptRepo()
attempt_repo = AttemptRepo()
mastery_repo = MasteryRepo()
misconception_repo = MisconceptionRepo()
review_repo = ReviewRepo()
dna_repo = DNARepo()
session_repo = SessionRepo()
artifact_repo = ArtifactRepo()
