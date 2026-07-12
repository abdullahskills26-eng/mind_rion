"""
The parent's product.

Deliberately the narrowest of the three. A parent gets growth, wellbeing and one
thing they can actually do this week. They do NOT get:

  * marks or percentages presented as a verdict
  * any comparison against other children
  * the child's individual quiz answers

That is a product decision, not an oversight: handing a parent a scoreboard is
how a learning tool turns into a source of pressure, and pressure is what the
burnout detector exists to catch.

Access is enforced through parent_links -- a parent can only ever load a child
they are linked to, checked on every request.
"""

from __future__ import annotations

import logging

from fastapi import APIRouter, Depends, HTTPException

from agents.support import parent_agent, psychologist
from core.deps import require_parent
from core.security import AuthUser
from db.repositories.learning_repo import artifact_repo, dna_repo
from db.repositories.user_repo import parent_link_repo, user_repo
from db.supabase_client import SupabaseError, supabase
from models.schemas import (
    ChildOut,
    ChildReportOut,
    LinkChildRequest,
    ParentDashboardOut,
    ReportRequest,
    UserOut,
)
from services import dna_service, twin

logger = logging.getLogger(__name__)
router = APIRouter()


async def _guard(parent_id: str, student_id: str) -> dict:
    """Every child-scoped route goes through here. No exceptions."""
    if not await parent_link_repo.is_guardian(parent_id, student_id):
        raise HTTPException(
            status_code=403, detail="You are not linked to this student"
        )
    profile = await user_repo.get(student_id)
    if not profile:
        raise HTTPException(status_code=404, detail="Student not found")
    return profile


@router.get("/dashboard", response_model=ParentDashboardOut)
async def dashboard(user: AuthUser = Depends(require_parent)) -> ParentDashboardOut:
    profile = await user_repo.get(user.id)
    children = await parent_link_repo.children_of(user.id)

    return ParentDashboardOut(
        user=UserOut(**_user_fields(profile, user)),
        children=[_child_out(c) for c in children],
    )


@router.get("/children", response_model=list[ChildOut])
async def children(user: AuthUser = Depends(require_parent)) -> list[ChildOut]:
    rows = await parent_link_repo.children_of(user.id)
    return [_child_out(c) for c in rows]


@router.post("/children", response_model=ChildOut, status_code=201)
async def link_child(
    req: LinkChildRequest, user: AuthUser = Depends(require_parent)
) -> ChildOut:
    """Link by the child's account email — the child must already have signed up."""
    student = await user_repo.get_by_email(req.student_email)
    if not student:
        raise HTTPException(
            status_code=404,
            detail="No student account with that email. Ask them to sign up first.",
        )
    if student.get("role") != "student":
        raise HTTPException(
            status_code=422,
            detail="That account is not a student account.",
        )

    await parent_link_repo.link(
        parent_id=user.id, student_id=student["id"], relationship=req.relationship
    )

    return _child_out({**student, "relationship": req.relationship})


@router.delete("/children/{student_id}")
async def unlink_child(
    student_id: str, user: AuthUser = Depends(require_parent)
) -> dict:
    await parent_link_repo.unlink(user.id, student_id)
    return {"unlinked": True}


@router.get("/children/{student_id}", response_model=ChildReportOut)
async def child_report(
    student_id: str, user: AuthUser = Depends(require_parent)
) -> ChildReportOut:
    """Growth over the last month, and what to do about it."""
    profile = await _guard(user.id, student_id)

    try:
        summary = await supabase.rpc("child_summary", {"p_student": student_id})
    except SupabaseError:
        summary = {}
    summary = summary if isinstance(summary, dict) else {}

    # Growth is real movement between two snapshots, never a claim we cannot back.
    growth = dna_service.growth_between(
        summary.get("current") or {}, summary.get("baseline") or {}
    )

    report = await parent_agent.run(
        child_name=profile["name"].split()[0],
        period="month",
        summary=summary,
        growth=growth,
    )

    wellbeing = summary.get("wellbeing") or {}

    return ChildReportOut(
        child=_child_out(profile),
        report=report,
        growth=growth,
        summary={
            "minutes_last_7_days": summary.get("minutes_last_7_days", 0),
            "sessions_last_7_days": summary.get("sessions_last_7_days", 0),
            "strong_subjects": summary.get("strong_subjects") or [],
            "weak_subjects": summary.get("weak_subjects") or [],
            "concepts_mastered_30d": summary.get("concepts_mastered_30d", 0),
        },
        wellbeing=wellbeing,
    )


@router.get("/children/{student_id}/growth")
async def child_growth(
    student_id: str, user: AuthUser = Depends(require_parent)
) -> dict:
    """The DNA curve over time — the chart behind 'confidence +18%'."""
    await _guard(user.id, student_id)

    snapshots = await dna_repo.snapshots_for(student_id, limit=60)
    return {
        "history": [
            {"captured_at": s.get("captured_at"), **(s.get("metrics") or {})}
            for s in reversed(snapshots)
        ]
    }


@router.get("/children/{student_id}/wellbeing")
async def child_wellbeing(
    student_id: str, user: AuthUser = Depends(require_parent)
) -> dict:
    """The burnout check — the one thing a parent is genuinely best placed to act on."""
    profile = await _guard(user.id, student_id)
    context = await twin.load_context(student_id)

    return await psychologist.run(
        sessions=context.sessions,
        attempts=context.attempts,
        dna=context.dna,
        student_name=profile["name"].split()[0],
    )


@router.post("/children/{student_id}/report", response_model=ChildReportOut)
async def generate_report(
    student_id: str,
    req: ReportRequest,
    user: AuthUser = Depends(require_parent),
) -> ChildReportOut:
    profile = await _guard(user.id, student_id)

    try:
        summary = await supabase.rpc("child_summary", {"p_student": student_id})
    except SupabaseError:
        summary = {}
    summary = summary if isinstance(summary, dict) else {}

    growth = dna_service.growth_between(
        summary.get("current") or {}, summary.get("baseline") or {}
    )

    report = await parent_agent.run(
        child_name=profile["name"].split()[0],
        period=req.period,
        summary=summary,
        growth=growth,
    )

    await artifact_repo.save_report(
        {
            "parent_id": user.id,
            "student_id": student_id,
            "period": req.period,
            "report": report,
            "generated_by": report.get("generated_by", "engine"),
        }
    )

    return ChildReportOut(
        child=_child_out(profile),
        report=report,
        growth=growth,
        summary=summary,
        wellbeing=summary.get("wellbeing") or {},
    )


# ---------------------------------------------------------------------------


def _child_out(row: dict) -> ChildOut:
    return ChildOut(
        id=row["id"],
        name=row["name"],
        email=row["email"],
        avatar_url=row.get("avatar_url"),
        grade_level=row.get("grade_level"),
        school=row.get("school"),
        relationship=row.get("relationship") or "parent",
    )


def _user_fields(profile, user: AuthUser) -> dict:
    profile = profile or {}
    return {
        "id": user.id,
        "email": profile.get("email") or user.email,
        "name": profile.get("name") or user.name,
        "role": profile.get("role") or user.role,
        "avatar_url": profile.get("avatar_url"),
        "grade_level": profile.get("grade_level"),
        "school": profile.get("school"),
        "onboarded": bool(profile.get("onboarded")),
        "created_at": str(profile.get("created_at") or ""),
    }
