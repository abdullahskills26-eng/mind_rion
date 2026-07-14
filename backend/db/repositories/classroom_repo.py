"""
Classes, topics, assignments, submissions.

Every method is a thin, typed wrapper over one PostgREST call. Routes never build
queries themselves — that is what keeps authorisation logic in one place and
stops a teacher endpoint from accidentally reading another teacher's class.
"""

from __future__ import annotations

from datetime import datetime, timezone
from typing import Any, Optional

from db.supabase_client import SupabaseError, supabase


def _now() -> str:
    return datetime.now(timezone.utc).isoformat()


class ClassRepo:
    table = "classes"

    async def create(
        self,
        *,
        teacher_id: str,
        name: str,
        subject: str,
        description: str | None,
        grade_level: str | None,
    ) -> dict[str, Any]:
        code = await supabase.rpc("generate_join_code", {"subject": subject})
        rows = await supabase.insert(
            self.table,
            {
                "teacher_id": teacher_id,
                "name": name,
                "subject": subject,
                "description": description,
                "grade_level": grade_level,
                "join_code": str(code).strip('"'),
            },
        )
        return rows[0]

    async def update(
        self, class_id: str, teacher_id: str, patch: dict[str, Any]
    ) -> Optional[dict[str, Any]]:
        clean = {k: v for k, v in patch.items() if v is not None}
        if not clean:
            return await self.get(class_id)
        rows = await supabase.update(
            self.table,
            clean,
            filters={"id": f"eq.{class_id}", "teacher_id": f"eq.{teacher_id}"},
        )
        return rows[0] if rows else None

    async def get(self, class_id: str) -> Optional[dict[str, Any]]:
        return await supabase.select_one(self.table, filters={"id": f"eq.{class_id}"})

    async def by_code(self, join_code: str) -> Optional[dict[str, Any]]:
        return await supabase.select_one(
            self.table,
            filters={
                "join_code": f"eq.{join_code.strip().upper()}",
                "archived": "is.false",
            },
        )

    async def for_teacher(self, teacher_id: str) -> list[dict[str, Any]]:
        """Class list with live counts, in one round trip rather than N+1."""
        try:
            rows = await supabase.rpc("teacher_classes", {"p_teacher": teacher_id})
        except SupabaseError:
            return []
        return rows if isinstance(rows, list) else []

    async def owns(self, class_id: str, teacher_id: str) -> bool:
        row = await supabase.select_one(
            self.table,
            columns="id",
            filters={"id": f"eq.{class_id}", "teacher_id": f"eq.{teacher_id}"},
        )
        return row is not None

    async def delete(self, class_id: str, teacher_id: str) -> None:
        await supabase.delete(
            self.table,
            filters={"id": f"eq.{class_id}", "teacher_id": f"eq.{teacher_id}"},
        )

    async def teaches_student(self, teacher_id: str, student_id: str) -> bool:
        rows = await supabase.select(
            "enrollments",
            columns="class_id,classes!inner(teacher_id)",
            filters={
                "student_id": f"eq.{student_id}",
                "classes.teacher_id": f"eq.{teacher_id}",
            },
            limit=1,
        )
        return bool(rows)


class EnrollmentRepo:
    table = "enrollments"

    async def join(self, class_id: str, student_id: str) -> dict[str, Any]:
        rows = await supabase.upsert(
            self.table,
            {"class_id": class_id, "student_id": student_id},
            on_conflict="class_id,student_id",
        )
        return rows[0] if rows else {}

    async def leave(self, class_id: str, student_id: str) -> None:
        await supabase.delete(
            self.table,
            filters={"class_id": f"eq.{class_id}", "student_id": f"eq.{student_id}"},
        )

    async def classes_of(self, student_id: str) -> list[dict[str, Any]]:
        rows = await supabase.select(
            self.table,
            columns=(
                "joined_at,"
                "classes(id,name,subject,description,grade_level,join_code,teacher_id,"
                "teacher:teacher_id(name))"
            ),
            filters={"student_id": f"eq.{student_id}"},
        )
        out: list[dict[str, Any]] = []
        for row in rows:
            klass = row.get("classes") or {}
            if not klass:
                continue
            teacher = klass.pop("teacher", None) or {}
            out.append(
                {
                    **klass,
                    "teacher_name": teacher.get("name", ""),
                    "joined_at": row.get("joined_at"),
                }
            )
        return out

    async def roster(self, class_id: str) -> list[dict[str, Any]]:
        rows = await supabase.select(
            self.table,
            columns="joined_at,student:student_id(id,name,email,avatar_url,grade_level)",
            filters={"class_id": f"eq.{class_id}"},
        )
        return [
            {**(r.get("student") or {}), "joined_at": r.get("joined_at")}
            for r in rows
            if r.get("student")
        ]

    async def is_enrolled(self, class_id: str, student_id: str) -> bool:
        row = await supabase.select_one(
            self.table,
            columns="id",
            filters={"class_id": f"eq.{class_id}", "student_id": f"eq.{student_id}"},
        )
        return row is not None


class TopicRepo:
    table = "topics"

    async def create(self, data: dict[str, Any]) -> dict[str, Any]:
        rows = await supabase.insert(self.table, data)
        return rows[0]

    async def update(
        self, topic_id: str, teacher_id: str, patch: dict[str, Any]
    ) -> Optional[dict[str, Any]]:
        clean = {k: v for k, v in patch.items() if v is not None}
        if not clean:
            return await self.get(topic_id)
        rows = await supabase.update(
            self.table,
            clean,
            filters={"id": f"eq.{topic_id}", "teacher_id": f"eq.{teacher_id}"},
        )
        return rows[0] if rows else None

    async def get(self, topic_id: str) -> Optional[dict[str, Any]]:
        return await supabase.select_one(self.table, filters={"id": f"eq.{topic_id}"})

    async def for_class(self, class_id: str) -> list[dict[str, Any]]:
        return await supabase.select(
            self.table,
            filters={"class_id": f"eq.{class_id}"},
            order="position.asc,created_at.asc",
        )

    async def delete(self, topic_id: str, teacher_id: str) -> None:
        await supabase.delete(
            self.table,
            filters={"id": f"eq.{topic_id}", "teacher_id": f"eq.{teacher_id}"},
        )


class AssignmentRepo:
    table = "assignments"

    async def create(self, data: dict[str, Any]) -> dict[str, Any]:
        rows = await supabase.insert(self.table, data)
        return rows[0]

    async def update(
        self, assignment_id: str, teacher_id: str, patch: dict[str, Any]
    ) -> Optional[dict[str, Any]]:
        clean = {k: v for k, v in patch.items() if v is not None}
        if not clean:
            return await self.get(assignment_id)
        rows = await supabase.update(
            self.table,
            clean,
            filters={"id": f"eq.{assignment_id}", "teacher_id": f"eq.{teacher_id}"},
        )
        return rows[0] if rows else None

    async def get(self, assignment_id: str) -> Optional[dict[str, Any]]:
        """Includes the class and topic, because grading needs both as context."""
        return await supabase.select_one(
            self.table,
            columns=(
                "*,class:class_id(id,name,subject,teacher_id),"
                "topic:topic_id(id,title,content)"
            ),
            filters={"id": f"eq.{assignment_id}"},
        )

    async def for_class(self, class_id: str) -> list[dict[str, Any]]:
        return await supabase.select(
            self.table,
            filters={"class_id": f"eq.{class_id}"},
            order="due_at.asc.nullslast,created_at.desc",
        )

    async def for_student(self, student_id: str) -> list[dict[str, Any]]:
        """Every assignment across every class the student is enrolled in."""
        enrolled = await supabase.select(
            "enrollments", columns="class_id", filters={"student_id": f"eq.{student_id}"}
        )
        class_ids = [r["class_id"] for r in enrolled]
        if not class_ids:
            return []

        quoted = ",".join(f'"{c}"' for c in class_ids)
        return await supabase.select(
            self.table,
            columns="*,class:class_id(id,name,subject)",
            filters={"class_id": f"in.({quoted})", "published": "is.true"},
            order="due_at.asc.nullslast,created_at.desc",
        )

    async def delete(self, assignment_id: str, teacher_id: str) -> None:
        await supabase.delete(
            self.table,
            filters={"id": f"eq.{assignment_id}", "teacher_id": f"eq.{teacher_id}"},
        )


class SubmissionRepo:
    table = "submissions"

    async def upsert(self, data: dict[str, Any]) -> dict[str, Any]:
        """One submission per student per assignment. Re-submitting overwrites."""
        rows = await supabase.upsert(
            self.table, data, on_conflict="assignment_id,student_id"
        )
        return rows[0] if rows else data

    async def set_grade(
        self, submission_id: str, *, score: float, feedback: dict[str, Any], model: str
    ) -> Optional[dict[str, Any]]:
        rows = await supabase.update(
            self.table,
            {
                "status": "graded",
                "ai_score": round(score, 2),
                "ai_feedback": feedback,
                "graded_by": model,
                "graded_at": _now(),
            },
            filters={"id": f"eq.{submission_id}"},
        )
        return rows[0] if rows else None

    async def set_failed(self, submission_id: str, reason: str) -> None:
        await supabase.update(
            self.table,
            {"status": "failed", "ai_feedback": {"error": reason}},
            filters={"id": f"eq.{submission_id}"},
        )

    async def get(self, submission_id: str) -> Optional[dict[str, Any]]:
        return await supabase.select_one(
            self.table,
            columns="*,assignment:assignment_id(id,title,class_id,max_points)",
            filters={"id": f"eq.{submission_id}"},
        )

    async def for_student(self, student_id: str) -> list[dict[str, Any]]:
        return await supabase.select(
            self.table,
            columns="*,assignment:assignment_id(id,title,max_points,due_at,class:class_id(name,subject))",
            filters={"student_id": f"eq.{student_id}"},
            order="submitted_at.desc",
        )

    async def by_student_and_assignment(
        self, student_id: str, assignment_id: str
    ) -> Optional[dict[str, Any]]:
        return await supabase.select_one(
            self.table,
            filters={
                "student_id": f"eq.{student_id}",
                "assignment_id": f"eq.{assignment_id}",
            },
        )

    async def for_assignment(self, assignment_id: str) -> list[dict[str, Any]]:
        return await supabase.select(
            self.table,
            columns="*,student:student_id(id,name,email,avatar_url)",
            filters={"assignment_id": f"eq.{assignment_id}"},
            order="submitted_at.desc",
        )

    async def for_class(self, class_id: str) -> list[dict[str, Any]]:
        """Everything Gemma needs to write the class report."""
        try:
            rows = await supabase.rpc("class_submissions", {"p_class": class_id})
        except SupabaseError:
            return []
        return rows if isinstance(rows, list) else []


class_repo = ClassRepo()
enrollment_repo = EnrollmentRepo()
topic_repo = TopicRepo()
assignment_repo = AssignmentRepo()
submission_repo = SubmissionRepo()
