"""Profiles, classes, enrollments and parent links."""

from __future__ import annotations

from typing import Any, Optional

from db.supabase_client import SupabaseError, supabase


class UserRepo:
    table = "user_profiles"

    async def get(self, user_id: str) -> Optional[dict[str, Any]]:
        try:
            return await supabase.select_one(
                self.table, filters={"id": f"eq.{user_id}"}
            )
        except SupabaseError:
            return None

    async def get_by_email(self, email: str) -> Optional[dict[str, Any]]:
        try:
            return await supabase.select_one(
                self.table, filters={"email": f"eq.{email.lower()}"}
            )
        except SupabaseError:
            return None

    async def ensure(
        self, *, user_id: str, email: str, name: str, role: str, **extra: Any
    ) -> Optional[dict[str, Any]]:
        """Create the profile if the signup trigger has not already done so."""
        payload = {
            "id": user_id,
            "email": email.lower(),
            "name": name,
            "role": role,
            **{k: v for k, v in extra.items() if v is not None},
        }
        try:
            rows = await supabase.upsert(self.table, payload, on_conflict="id")
            return rows[0] if rows else None
        except SupabaseError:
            return await self.get(user_id)

    async def update(self, user_id: str, patch: dict[str, Any]) -> Optional[dict[str, Any]]:
        rows = await supabase.update(
            self.table, patch, filters={"id": f"eq.{user_id}"}
        )
        return rows[0] if rows else None

    async def search_students(self, query: str, limit: int = 10) -> list[dict[str, Any]]:
        """Used by a parent linking their child, or a teacher adding a student."""
        term = query.strip().lower()
        if not term:
            return []
        return await supabase.select(
            self.table,
            columns="id,name,email,avatar_url,grade_level,school",
            filters={"role": "eq.student", "email": f"ilike.*{term}*"},
            limit=limit,
        )


class ClassRepo:
    table = "classes"

    async def for_teacher(self, teacher_id: str) -> list[dict[str, Any]]:
        return await supabase.select(
            self.table,
            filters={"teacher_id": f"eq.{teacher_id}", "archived": "is.false"},
            order="created_at.desc",
        )

    async def get(self, class_id: str) -> Optional[dict[str, Any]]:
        return await supabase.select_one(self.table, filters={"id": f"eq.{class_id}"})

    async def get_by_code(self, join_code: str) -> Optional[dict[str, Any]]:
        return await supabase.select_one(
            self.table, filters={"join_code": f"eq.{join_code.strip().upper()}"}
        )

    async def create(
        self, *, teacher_id: str, name: str, subject: str, grade_level: str | None
    ) -> dict[str, Any]:
        join_code = await supabase.rpc("generate_join_code", {"subject": subject})
        rows = await supabase.insert(
            self.table,
            {
                "teacher_id": teacher_id,
                "name": name,
                "subject": subject,
                "grade_level": grade_level,
                "join_code": str(join_code).strip('"'),
            },
        )
        return rows[0]

    async def archive(self, class_id: str, teacher_id: str) -> None:
        await supabase.update(
            self.table,
            {"archived": True},
            filters={"id": f"eq.{class_id}", "teacher_id": f"eq.{teacher_id}"},
        )

    async def owns(self, class_id: str, teacher_id: str) -> bool:
        row = await supabase.select_one(
            self.table,
            columns="id",
            filters={"id": f"eq.{class_id}", "teacher_id": f"eq.{teacher_id}"},
        )
        return row is not None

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
        return rows[0] if rows else {"class_id": class_id, "student_id": student_id}

    async def classes_of(self, student_id: str) -> list[dict[str, Any]]:
        rows = await supabase.select(
            self.table,
            columns="joined_at,classes(id,name,subject,grade_level,join_code,teacher_id)",
            filters={"student_id": f"eq.{student_id}"},
        )
        out: list[dict[str, Any]] = []
        for row in rows:
            cls = row.get("classes") or {}
            if cls:
                out.append({**cls, "joined_at": row.get("joined_at")})
        return out

    async def student_ids(self, class_id: str) -> list[str]:
        rows = await supabase.select(
            self.table, columns="student_id", filters={"class_id": f"eq.{class_id}"}
        )
        return [r["student_id"] for r in rows]

    async def leave(self, class_id: str, student_id: str) -> None:
        await supabase.delete(
            self.table,
            filters={"class_id": f"eq.{class_id}", "student_id": f"eq.{student_id}"},
        )


class ParentLinkRepo:
    table = "parent_links"

    async def children_of(self, parent_id: str) -> list[dict[str, Any]]:
        rows = await supabase.select(
            self.table,
            columns=(
                "id,relationship,status,created_at,"
                "student:student_id(id,name,email,avatar_url,grade_level,school)"
            ),
            filters={"parent_id": f"eq.{parent_id}", "status": "eq.accepted"},
        )
        out: list[dict[str, Any]] = []
        for row in rows:
            student = row.get("student") or {}
            if student:
                out.append(
                    {
                        **student,
                        "link_id": row.get("id"),
                        "relationship": row.get("relationship"),
                        "linked_at": row.get("created_at"),
                    }
                )
        return out

    async def link(
        self, *, parent_id: str, student_id: str, relationship: str = "parent"
    ) -> dict[str, Any]:
        rows = await supabase.upsert(
            self.table,
            {
                "parent_id": parent_id,
                "student_id": student_id,
                "relationship": relationship,
                "status": "accepted",
            },
            on_conflict="parent_id,student_id",
        )
        return rows[0] if rows else {}

    async def unlink(self, parent_id: str, student_id: str) -> None:
        await supabase.delete(
            self.table,
            filters={"parent_id": f"eq.{parent_id}", "student_id": f"eq.{student_id}"},
        )

    async def is_guardian(self, parent_id: str, student_id: str) -> bool:
        row = await supabase.select_one(
            self.table,
            columns="id",
            filters={
                "parent_id": f"eq.{parent_id}",
                "student_id": f"eq.{student_id}",
                "status": "eq.accepted",
            },
        )
        return row is not None


user_repo = UserRepo()
class_repo = ClassRepo()
enrollment_repo = EnrollmentRepo()
parent_link_repo = ParentLinkRepo()
