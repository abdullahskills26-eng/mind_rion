"""
Everything Gemma produces: assessments, study plans, the tutor thread, reports.
"""

from __future__ import annotations

from datetime import datetime, timezone
from typing import Any, Optional

from db.supabase_client import SupabaseError, supabase


def _now() -> str:
    return datetime.now(timezone.utc).isoformat()


class AssessmentRepo:
    table = "assessments"
    items = "assessment_items"

    async def start(
        self, *, student_id: str, subject: str, target: int
    ) -> dict[str, Any]:
        rows = await supabase.insert(
            self.table,
            {
                "student_id": student_id,
                "subject": subject,
                "target_questions": target,
                "status": "in_progress",
            },
        )
        return rows[0]

    async def get(self, assessment_id: str) -> Optional[dict[str, Any]]:
        return await supabase.select_one(
            self.table, filters={"id": f"eq.{assessment_id}"}
        )

    async def active_for(self, student_id: str) -> Optional[dict[str, Any]]:
        return await supabase.select_one(
            self.table,
            filters={"student_id": f"eq.{student_id}", "status": "eq.in_progress"},
            order="started_at.desc",
        )

    async def history(self, student_id: str, limit: int = 20) -> list[dict[str, Any]]:
        try:
            return await supabase.select(
                self.table,
                filters={"student_id": f"eq.{student_id}", "status": "eq.completed"},
                order="completed_at.desc",
                limit=limit,
            )
        except SupabaseError:
            return []

    async def latest_profile(self, student_id: str) -> Optional[dict[str, Any]]:
        row = await supabase.select_one(
            self.table,
            columns="profile",
            filters={
                "student_id": f"eq.{student_id}",
                "status": "eq.completed",
                "profile": "not.is.null",
            },
            order="completed_at.desc",
        )
        return (row or {}).get("profile")

    async def complete(
        self,
        assessment_id: str,
        *,
        profile: dict[str, Any],
        summary: str,
        model: str,
    ) -> Optional[dict[str, Any]]:
        rows = await supabase.update(
            self.table,
            {
                "status": "completed",
                "profile": profile,
                "summary": summary,
                "generated_by": model,
                "completed_at": _now(),
            },
            filters={"id": f"eq.{assessment_id}"},
        )
        return rows[0] if rows else None

    async def abandon(self, assessment_id: str, student_id: str) -> None:
        await supabase.update(
            self.table,
            {"status": "abandoned", "completed_at": _now()},
            filters={"id": f"eq.{assessment_id}", "student_id": f"eq.{student_id}"},
        )

    # ---- items ----

    async def add_item(self, data: dict[str, Any]) -> dict[str, Any]:
        rows = await supabase.insert(self.items, data)
        return rows[0]

    async def item_at(self, assessment_id: str, position: int) -> Optional[dict[str, Any]]:
        return await supabase.select_one(
            self.items,
            filters={
                "assessment_id": f"eq.{assessment_id}",
                "position": f"eq.{position}",
            },
        )

    async def items_for(self, assessment_id: str) -> list[dict[str, Any]]:
        return await supabase.select(
            self.items,
            filters={"assessment_id": f"eq.{assessment_id}"},
            order="position.asc",
        )

    async def answer_item(
        self, item_id: str, *, answer_index: int, is_correct: bool
    ) -> Optional[dict[str, Any]]:
        rows = await supabase.update(
            self.items,
            {
                "answer_index": answer_index,
                "is_correct": is_correct,
                "answered_at": _now(),
            },
            filters={"id": f"eq.{item_id}"},
        )
        return rows[0] if rows else None

    async def bump_counts(
        self, assessment_id: str, *, asked: int, correct: int
    ) -> None:
        await supabase.update(
            self.table,
            {"asked": asked, "correct": correct},
            filters={"id": f"eq.{assessment_id}"},
        )


class StudyPlanRepo:
    table = "study_plans"

    async def create(self, data: dict[str, Any]) -> dict[str, Any]:
        rows = await supabase.insert(self.table, data)
        return rows[0]

    async def latest(self, student_id: str) -> Optional[dict[str, Any]]:
        return await supabase.select_one(
            self.table,
            filters={"student_id": f"eq.{student_id}"},
            order="created_at.desc",
        )

    async def history(self, student_id: str, limit: int = 10) -> list[dict[str, Any]]:
        try:
            return await supabase.select(
                self.table,
                filters={"student_id": f"eq.{student_id}"},
                order="created_at.desc",
                limit=limit,
            )
        except SupabaseError:
            return []

    async def delete(self, plan_id: str, student_id: str) -> None:
        await supabase.delete(
            self.table,
            filters={"id": f"eq.{plan_id}", "student_id": f"eq.{student_id}"},
        )


class ChatRepo:
    table = "chat_messages"

    async def history(self, student_id: str, limit: int = 50) -> list[dict[str, Any]]:
        try:
            rows = await supabase.select(
                self.table,
                filters={"student_id": f"eq.{student_id}"},
                order="created_at.desc",
                limit=limit,
            )
        except SupabaseError:
            return []
        return list(reversed(rows))

    async def add(self, student_id: str, role: str, content: str) -> dict[str, Any]:
        rows = await supabase.insert(
            self.table, {"student_id": student_id, "role": role, "content": content}
        )
        return rows[0] if rows else {}

    async def clear(self, student_id: str) -> None:
        await supabase.delete(self.table, filters={"student_id": f"eq.{student_id}"})


class ReportRepo:
    table = "ai_reports"

    async def save(self, data: dict[str, Any]) -> dict[str, Any]:
        rows = await supabase.insert(self.table, data)
        return rows[0] if rows else data

    async def latest_class_report(self, class_id: str) -> Optional[dict[str, Any]]:
        return await supabase.select_one(
            self.table,
            filters={"class_id": f"eq.{class_id}", "kind": "eq.class_report"},
            order="created_at.desc",
        )

    async def latest_parent_summary(
        self, student_id: str, period: str
    ) -> Optional[dict[str, Any]]:
        return await supabase.select_one(
            self.table,
            filters={
                "student_id": f"eq.{student_id}",
                "kind": "eq.parent_summary",
                "period": f"eq.{period}",
            },
            order="created_at.desc",
        )


async def student_overview(student_id: str) -> dict[str, Any]:
    """One call for everything a dashboard, a parent report or the tutor needs."""
    try:
        result = await supabase.rpc("student_overview", {"p_student": student_id})
    except SupabaseError:
        return {}
    return result if isinstance(result, dict) else {}


assessment_repo = AssessmentRepo()
plan_repo = StudyPlanRepo()
chat_repo = ChatRepo()
report_repo = ReportRepo()
