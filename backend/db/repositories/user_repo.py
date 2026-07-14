"""Profiles and parent–child links."""

from __future__ import annotations

from typing import Any, Optional

from db.supabase_client import SupabaseError, supabase


class UserRepo:
    table = "user_profiles"

    async def get(self, user_id: str) -> Optional[dict[str, Any]]:
        try:
            return await supabase.select_one(self.table, filters={"id": f"eq.{user_id}"})
        except SupabaseError:
            return None

    async def get_by_email(self, email: str) -> Optional[dict[str, Any]]:
        try:
            return await supabase.select_one(
                self.table, filters={"email": f"eq.{email.strip().lower()}"}
            )
        except SupabaseError:
            return None

    async def ensure(
        self, *, user_id: str, email: str, name: str, role: str, **extra: Any
    ) -> Optional[dict[str, Any]]:
        """Create the profile if the signup trigger has not already done so."""
        payload = {
            "id": user_id,
            "email": email.strip().lower(),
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
        clean = {k: v for k, v in patch.items() if v is not None}
        if not clean:
            return await self.get(user_id)
        rows = await supabase.update(self.table, clean, filters={"id": f"eq.{user_id}"})
        return rows[0] if rows else None


class ParentLinkRepo:
    table = "parent_links"

    async def children_of(self, parent_id: str) -> list[dict[str, Any]]:
        rows = await supabase.select(
            self.table,
            columns=(
                "id,relationship,created_at,"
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
                        "relationship": row.get("relationship") or "parent",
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
parent_link_repo = ParentLinkRepo()
