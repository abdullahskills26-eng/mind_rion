"""
The parent's product.

Link a child → see their assignments, progress and assessments → get Gemma's
plain-language summary of what it all means and what to do at home.

Deliberately the narrowest of the three. A parent never sees the child's tutor
chat: a student has to be able to ask a stupid question without their parent
reading it.

Access is enforced through parent_links, checked on every single request.
"""

from __future__ import annotations

import logging
from typing import Any

from fastapi import APIRouter, Depends, HTTPException, status

from ai.service import AIUnavailable, ai
from core.deps import require_parent
from core.security import AuthUser
from db.repositories.learning_repo import (
    assessment_repo,
    report_repo,
    student_overview,
)
from db.repositories.user_repo import parent_link_repo, user_repo
from models.schemas import (
    AssessmentSummary,
    ChildOut,
    ChildProgressOut,
    LinkChildRequest,
    ParentSummaryOut,
    ReportRequest,
    UserOut,
)

logger = logging.getLogger(__name__)
router = APIRouter()


async def _guard(parent_id: str, student_id: str) -> dict[str, Any]:
    """Every child-scoped route goes through here. No exceptions."""
    if not await parent_link_repo.is_guardian(parent_id, student_id):
        raise HTTPException(status_code=403, detail="You are not linked to this student")
    profile = await user_repo.get(student_id)
    if not profile:
        raise HTTPException(status_code=404, detail="Student not found")
    return profile


@router.get("/dashboard")
async def dashboard(user: AuthUser = Depends(require_parent)) -> dict[str, Any]:
    profile = await user_repo.get(user.id)
    children = await parent_link_repo.children_of(user.id)

    return {
        "user": UserOut(**_user_fields(profile, user)).model_dump(),
        "children": [ChildOut(**_child_fields(c)).model_dump() for c in children],
    }


# ===========================================================================
# Children
# ===========================================================================


@router.get("/children", response_model=list[ChildOut])
async def children(user: AuthUser = Depends(require_parent)) -> list[ChildOut]:
    rows = await parent_link_repo.children_of(user.id)
    return [ChildOut(**_child_fields(c)) for c in rows]


@router.post("/children", response_model=ChildOut, status_code=status.HTTP_201_CREATED)
async def link_child(
    req: LinkChildRequest, user: AuthUser = Depends(require_parent)
) -> ChildOut:
    """Link by the child's account email. The child must have signed up first."""
    student = await user_repo.get_by_email(req.student_email)
    if not student:
        raise HTTPException(
            status_code=404,
            detail="No student account with that email. Ask them to sign up first.",
        )
    if student.get("role") != "student":
        raise HTTPException(
            status_code=422, detail="That account is not a student account."
        )

    await parent_link_repo.link(
        parent_id=user.id,
        student_id=str(student["id"]),
        relationship=req.relationship,
    )
    return ChildOut(**_child_fields({**student, "relationship": req.relationship}))


@router.delete("/children/{student_id}", status_code=status.HTTP_204_NO_CONTENT)
async def unlink_child(
    student_id: str, user: AuthUser = Depends(require_parent)
) -> None:
    await parent_link_repo.unlink(user.id, student_id)


# ===========================================================================
# Progress
# ===========================================================================


@router.get("/children/{student_id}/progress", response_model=ChildProgressOut)
async def child_progress(
    student_id: str, user: AuthUser = Depends(require_parent)
) -> ChildProgressOut:
    """The facts. Assignments, scores, assessments — no interpretation."""
    profile = await _guard(user.id, student_id)

    overview = await student_overview(student_id)
    assessments = await assessment_repo.history(student_id, limit=10)

    return ChildProgressOut(
        child=ChildOut(**_child_fields(profile)),
        classes=overview.get("classes") or [],
        assignments_total=int(overview.get("assignments_total") or 0),
        submitted_count=int(overview.get("submitted_count") or 0),
        average_score=float(overview.get("average_score") or 0),
        recent_submissions=overview.get("recent_submissions") or [],
        assessments=[
            AssessmentSummary(
                id=str(a["id"]),
                subject=a["subject"],
                asked=int(a.get("asked") or 0),
                correct=int(a.get("correct") or 0),
                status=a["status"],
                profile=a.get("profile"),
                summary=a.get("summary") or "",
                started_at=str(a.get("started_at") or ""),
                completed_at=str(a["completed_at"]) if a.get("completed_at") else None,
            )
            for a in assessments
        ],
        latest_profile=overview.get("latest_profile"),
    )


# ===========================================================================
# Gemma's plain-language summary — the point of the parent dashboard
# ===========================================================================


@router.get("/children/{student_id}/summary", response_model=ParentSummaryOut)
async def get_summary(
    student_id: str,
    period: str = "week",
    user: AuthUser = Depends(require_parent),
) -> ParentSummaryOut:
    """The last summary generated. Cheap — does not call the model."""
    await _guard(user.id, student_id)

    row = await report_repo.latest_parent_summary(student_id, period)
    if not row:
        raise HTTPException(
            status_code=404,
            detail="No summary yet. Generate one to see how your child is doing.",
        )

    return ParentSummaryOut(
        **(row.get("report") or {}),
        created_at=str(row.get("created_at") or ""),
    )


@router.post("/children/{student_id}/summary", response_model=ParentSummaryOut)
async def generate_summary(
    student_id: str,
    req: ReportRequest,
    user: AuthUser = Depends(require_parent),
) -> ParentSummaryOut:
    """Ask Gemma to translate the child's performance into plain language.

    Not marks. What it means, and one thing to do at home this week.
    """
    profile = await _guard(user.id, student_id)

    overview = await student_overview(student_id)

    if not overview.get("submitted_count") and not overview.get("assessments"):
        raise HTTPException(
            status_code=422,
            detail=(
                f"{profile['name'].split()[0]} has not submitted any work or taken an "
                "assessment yet, so there is nothing honest to report."
            ),
        )

    try:
        summary = await ai.parent_summary(
            child_name=profile["name"].split()[0],
            period=req.period,
            overview=overview,
        )
    except AIUnavailable as exc:
        raise HTTPException(
            status_code=503, detail=f"{exc}" + (f" — {exc.hint}" if exc.hint else "")
        ) from exc

    saved = await report_repo.save(
        {
            "kind": "parent_summary",
            "student_id": student_id,
            "requested_by": user.id,
            "period": req.period,
            "report": summary,
            "generated_by": summary.get("generated_by"),
        }
    )

    return ParentSummaryOut(**summary, created_at=str(saved.get("created_at") or ""))


# ===========================================================================


def _child_fields(row: dict[str, Any]) -> dict[str, Any]:
    return {
        "id": str(row["id"]),
        "name": row["name"],
        "email": row["email"],
        "avatar_url": row.get("avatar_url"),
        "grade_level": row.get("grade_level"),
        "school": row.get("school"),
        "relationship": row.get("relationship") or "parent",
    }


def _user_fields(profile: dict[str, Any] | None, user: AuthUser) -> dict[str, Any]:
    profile = profile or {}
    return {
        "id": user.id,
        "email": profile.get("email") or user.email,
        "name": profile.get("name") or user.name,
        "role": profile.get("role") or user.role,
        "avatar_url": profile.get("avatar_url"),
        "grade_level": profile.get("grade_level"),
        "school": profile.get("school"),
        "created_at": str(profile.get("created_at") or ""),
    }
