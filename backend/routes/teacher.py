"""
The teacher's product.

The problem this solves: one teacher cannot hold 200 individual models of 200
students in their head. So we do not ask them to. The heatmap collapses the class
into the one thing that changes what they teach tomorrow -- and when many
students share the same wrong rule, we say so, because that is a teaching gap,
not a class of weak students.
"""

from __future__ import annotations

import logging
from datetime import datetime, timezone
from typing import Any

from fastapi import APIRouter, Depends, HTTPException

from agents.examiner import examiner
from agents.support import teacher_agent
from core.deps import require_teacher
from core.security import AuthUser
from db.repositories.learning_repo import (
    artifact_repo,
    mastery_repo,
    misconception_repo,
)
from db.repositories.user_repo import class_repo, enrollment_repo, user_repo
from db.supabase_client import SupabaseError, supabase
from models.schemas import (
    AssignPaperRequest,
    ClassDetailOut,
    ClassOut,
    CreateClassRequest,
    LessonPlanRequest,
    TeacherDashboardOut,
    UploadAssessmentRequest,
    UserOut,
)
from services import twin

logger = logging.getLogger(__name__)
router = APIRouter()


@router.get("/dashboard", response_model=TeacherDashboardOut)
async def dashboard(user: AuthUser = Depends(require_teacher)) -> TeacherDashboardOut:
    profile = await user_repo.get(user.id)

    try:
        classes = await supabase.rpc("teacher_overview", {"p_teacher": user.id})
    except SupabaseError:
        classes = []

    classes = classes if isinstance(classes, list) else []

    # Insights across the teacher's whole load, not one class.
    heatmap: list[dict] = []
    roster: list[dict] = []
    for klass in classes:
        try:
            heatmap.extend(await supabase.rpc("class_heatmap", {"p_class": klass["id"]}) or [])
            roster.extend(await supabase.rpc("class_roster", {"p_class": klass["id"]}) or [])
        except SupabaseError:
            continue

    insights = await teacher_agent.insights(
        class_name="your classes", heatmap=heatmap, roster=roster
    )

    return TeacherDashboardOut(
        user=UserOut(**_user_fields(profile, user)),
        classes=[_class_out(c) for c in classes],
        total_students=len({s["id"] for s in roster if s.get("id")}),
        insights=insights,
    )


# ---------------------------------------------------------------------------
# Classes
# ---------------------------------------------------------------------------


@router.get("/classes", response_model=list[ClassOut])
async def list_classes(user: AuthUser = Depends(require_teacher)) -> list[ClassOut]:
    try:
        rows = await supabase.rpc("teacher_overview", {"p_teacher": user.id})
    except SupabaseError:
        rows = []
    return [_class_out(c) for c in (rows if isinstance(rows, list) else [])]


@router.post("/classes", response_model=ClassOut, status_code=201)
async def create_class(
    req: CreateClassRequest, user: AuthUser = Depends(require_teacher)
) -> ClassOut:
    klass = await class_repo.create(
        teacher_id=user.id,
        name=req.name,
        subject=req.subject,
        grade_level=req.grade_level,
    )
    return _class_out(klass)


@router.get("/classes/{class_id}", response_model=ClassDetailOut)
async def class_detail(
    class_id: str, user: AuthUser = Depends(require_teacher)
) -> ClassDetailOut:
    """The heatmap view. Concepts sorted worst-first, because that is the news."""
    if not await class_repo.owns(class_id, user.id):
        raise HTTPException(status_code=403, detail="That is not your class")

    klass = await class_repo.get(class_id)
    if not klass:
        raise HTTPException(status_code=404, detail="Class not found")

    try:
        heatmap = await supabase.rpc("class_heatmap", {"p_class": class_id}) or []
        roster = await supabase.rpc("class_roster", {"p_class": class_id}) or []
    except SupabaseError as exc:
        raise HTTPException(status_code=503, detail=str(exc)) from exc

    insights = await teacher_agent.insights(
        class_name=klass["name"],
        heatmap=heatmap if isinstance(heatmap, list) else [],
        roster=roster if isinstance(roster, list) else [],
    )

    return ClassDetailOut(
        class_info=_class_out(klass),
        heatmap=heatmap if isinstance(heatmap, list) else [],
        roster=roster if isinstance(roster, list) else [],
        insights=insights,
    )


@router.delete("/classes/{class_id}")
async def archive_class(class_id: str, user: AuthUser = Depends(require_teacher)) -> dict:
    if not await class_repo.owns(class_id, user.id):
        raise HTTPException(status_code=403, detail="That is not your class")
    await class_repo.archive(class_id, user.id)
    return {"archived": True}


# ---------------------------------------------------------------------------
# One student, in depth
# ---------------------------------------------------------------------------


@router.get("/students/{student_id}")
async def student_detail(
    student_id: str, user: AuthUser = Depends(require_teacher)
) -> dict:
    """A teacher may only open a student they actually teach."""
    if not await class_repo.teaches_student(user.id, student_id):
        raise HTTPException(
            status_code=403, detail="This student is not in any of your classes"
        )

    profile = await user_repo.get(student_id)
    if not profile:
        raise HTTPException(status_code=404, detail="Student not found")

    context = await twin.load_context(student_id)

    try:
        snapshot = await supabase.rpc("student_snapshot", {"p_student": student_id})
    except SupabaseError:
        snapshot = {}

    return {
        "student": {
            "id": profile["id"],
            "name": profile["name"],
            "email": profile["email"],
            "grade_level": profile.get("grade_level"),
        },
        "dna": context.dna,
        "snapshot": snapshot if isinstance(snapshot, dict) else {},
        "mastery": context.mastery,
        "misconceptions": context.misconceptions,
        "forecasts": [
            {
                "concept": f.concept,
                "subject": f.subject,
                "retention_now": round(f.retention_now, 4),
                "days_until_forgotten": round(f.days_until_forgotten, 1),
                "urgency": f.urgency,
            }
            for f in context.forecasts[:10]
        ],
        "recent_attempts": context.attempts[:10],
    }


# ---------------------------------------------------------------------------
# Artefacts
# ---------------------------------------------------------------------------


@router.post("/lesson-plan")
async def lesson_plan(
    req: LessonPlanRequest, user: AuthUser = Depends(require_teacher)
) -> dict:
    """A lesson plan aimed at where THIS class is weak, not at a textbook order."""
    weaknesses: list[dict] = []

    if req.class_id:
        if not await class_repo.owns(req.class_id, user.id):
            raise HTTPException(status_code=403, detail="That is not your class")
        try:
            heatmap = await supabase.rpc("class_heatmap", {"p_class": req.class_id}) or []
            weaknesses = [
                row
                for row in heatmap
                if float(row.get("class_mastery") or 1) < 0.65
            ]
        except SupabaseError:
            weaknesses = []

    plan = await teacher_agent.lesson_plan(
        topic=req.topic,
        class_level=req.class_level,
        minutes=req.minutes,
        class_weaknesses=weaknesses,
    )

    saved = await artifact_repo.save_lesson_plan(
        {
            "teacher_id": user.id,
            "class_id": req.class_id,
            "topic": req.topic,
            "minutes": req.minutes,
            "plan": plan,
            "generated_by": plan.get("generated_by", "engine"),
        }
    )

    return {"id": saved.get("id"), **plan}


@router.get("/lesson-plans")
async def lesson_plans(user: AuthUser = Depends(require_teacher)) -> list[dict]:
    return await artifact_repo.lesson_plans_for(user.id)


@router.delete("/lesson-plans/{plan_id}", status_code=204)
async def delete_lesson_plan(
    plan_id: str, user: AuthUser = Depends(require_teacher)
) -> None:
    """Delete one of the teacher's own lesson plans."""
    deleted = await artifact_repo.delete_lesson_plan(plan_id, user.id)
    if not deleted:
        raise HTTPException(status_code=404, detail="Lesson plan not found or not yours")



@router.post("/papers/assign")
async def assign_paper(
    req: AssignPaperRequest, user: AuthUser = Depends(require_teacher)
) -> dict:
    """Generate a paper for a whole class, aimed at the CLASS's measured gaps.

    Same Examiner, different target: instead of one student's weaknesses, it is
    fed the concepts the class as a whole is failing.
    """
    if not await class_repo.owns(req.class_id, user.id):
        raise HTTPException(status_code=403, detail="That is not your class")

    student_ids = await enrollment_repo.student_ids(req.class_id)
    if not student_ids:
        raise HTTPException(
            status_code=422,
            detail="No students in this class yet — share the join code first.",
        )

    class_mastery: list[dict] = []
    class_misconceptions: list[dict] = []

    if req.target_class_weaknesses:
        # Aggregate the class into a single pseudo-profile, then hand it to the
        # Examiner exactly as if it were one student.
        try:
            heatmap = await supabase.rpc("class_heatmap", {"p_class": req.class_id}) or []
        except SupabaseError:
            heatmap = []

        class_mastery = [
            {
                "subject": row.get("subject") or req.subject,
                "concept": row.get("concept"),
                "mastery": float(row.get("class_mastery") or 0),
                "attempts": int(row.get("total_attempts") or 0),
            }
            for row in heatmap
        ]
        class_misconceptions = [
            {
                "concept": row.get("concept"),
                "subject": row.get("subject"),
                "wrong_rule": row.get("shared_misconception"),
                "correction": "",
                "severity": "high",
                "status": "active",
            }
            for row in heatmap
            if row.get("shared_misconception")
        ]

    paper = await examiner.run(
        subject=req.subject,
        mastery=class_mastery,
        misconceptions=class_misconceptions,
        forecasts=[],
        question_count=req.question_count,
        paper_type="class_assessment",
    )

    if not paper.get("questions"):
        raise HTTPException(status_code=503, detail="Could not build a paper — the question bank is empty.")

    saved = await artifact_repo.save_paper(
        {
            "owner_id": None,
            "class_id": req.class_id,
            "title": req.title or paper["title"],
            "subject": req.subject,
            "paper_type": "class_assessment",
            "questions": paper["questions"],
            "time_limit_minutes": paper["time_limit_minutes"],
            "generated_by": paper["generated_by"],
            "rationale": paper.get("rationale", ""),
        }
    )

    return {
        "id": saved.get("id"),
        "title": saved.get("title"),
        "question_count": len(paper["questions"]),
        "assigned_to": len(student_ids),
        "generated_by": paper["generated_by"],
        "rationale": paper.get("rationale", ""),
    }


@router.post("/papers/upload")
async def upload_assessment(
    req: UploadAssessmentRequest, user: AuthUser = Depends(require_teacher)
) -> dict:
    """Upload a teacher-authored assessment to a class.

    Unlike /papers/assign which generates questions via the examiner, this
    endpoint accepts questions the teacher wrote themselves — for pop quizzes,
    end-of-topic tests, or any assessment the teacher wants full control over.
    Each question must have text, four options, and the correct index.
    The assessment appears on every student's exam tab under "From your classes".
    """
    if not await class_repo.owns(req.class_id, user.id):
        raise HTTPException(status_code=403, detail="That is not your class")

    if len(req.questions) < 1:
        raise HTTPException(status_code=422, detail="At least one question is required.")

    for i, q in enumerate(req.questions):
        if not q.text.strip():
            raise HTTPException(status_code=422, detail=f"Question {i + 1} has no text.")
        if len(q.options) < 2:
            raise HTTPException(status_code=422, detail=f"Question {i + 1} needs at least 2 options.")
        if q.correct_index < 0 or q.correct_index >= len(q.options):
            raise HTTPException(status_code=422, detail=f"Question {i + 1} has an invalid correct_index.")

    student_ids = await enrollment_repo.student_ids(req.class_id)

    saved = await artifact_repo.save_paper(
        {
            "owner_id": None,
            "class_id": req.class_id,
            "title": req.title,
            "subject": req.subject,
            "paper_type": "class_assessment",
            "questions": [q.model_dump() for q in req.questions],
            "time_limit_minutes": req.time_limit_minutes,
            "generated_by": "teacher",
            "rationale": req.rationale or f"Assessment created by teacher for {req.subject}.",
        }
    )

    return {
        "id": saved.get("id"),
        "title": saved.get("title"),
        "question_count": len(req.questions),
        "assigned_to": len(student_ids),
        "generated_by": "teacher",
        "rationale": saved.get("rationale", ""),
    }


@router.get("/classes/{class_id}/papers")
async def class_papers(
    class_id: str, user: AuthUser = Depends(require_teacher)
) -> list[dict]:
    if not await class_repo.owns(class_id, user.id):
        raise HTTPException(status_code=403, detail="That is not your class")
    papers = await artifact_repo.papers_for_class(class_id)
    return [
        {
            "id": p["id"],
            "title": p["title"],
            "subject": p["subject"],
            "question_count": len(p.get("questions") or []),
            "generated_by": p.get("generated_by"),
            "created_at": p.get("created_at"),
        }
        for p in papers
    ]


# ---------------------------------------------------------------------------


def _class_out(row: dict) -> ClassOut:
    return ClassOut(
        id=row["id"],
        name=row["name"],
        subject=row["subject"],
        grade_level=row.get("grade_level"),
        join_code=row["join_code"],
        student_count=int(row.get("student_count") or 0),
        average_mastery=float(row.get("average_mastery") or 0),
        struggling_count=int(row.get("struggling_count") or 0),
        active_misconceptions=int(row.get("active_misconceptions") or 0),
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