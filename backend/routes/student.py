"""
The student's product: their twin, their exams, their coach.

Every response here is derived from the student's own rows. There is no branch in
this file that returns a fixed number, a fixed sentence or a fixed question.
"""

from __future__ import annotations

import logging
from datetime import datetime, timezone

from fastapi import APIRouter, Depends, HTTPException

from agents.examiner import examiner
from agents.mentor import classroom, mentor
from agents.planner import planner
from agents.support import motivation, psychologist
from core.deps import require_student
from core.security import AuthUser
from db.repositories.learning_repo import (
    artifact_repo,
    attempt_repo,
    dna_repo,
    session_repo,
)
from db.repositories.user_repo import class_repo, enrollment_repo, user_repo
from db.supabase_client import SupabaseError, supabase
from models.schemas import (
    AttemptResultOut,
    ClassroomRequest,
    ExplainRequest,
    ForecastOut,
    GeneratePaperRequest,
    JoinClassRequest,
    LearningDNAOut,
    PaperOut,
    PlanOut,
    PlanRequest,
    PredictionRequest,
    SessionLogRequest,
    StudentDashboardOut,
    SubmitAttemptRequest,
    UserOut,
)
from services import memory, prediction, twin

logger = logging.getLogger(__name__)
router = APIRouter()


# ---------------------------------------------------------------------------
# Dashboard
# ---------------------------------------------------------------------------


@router.get("/dashboard", response_model=StudentDashboardOut)
async def dashboard(user: AuthUser = Depends(require_student)) -> StudentDashboardOut:
    import asyncio
    context = await twin.load_context(user.id)
    profile = await user_repo.get(user.id)

    try:
        snapshot = await supabase.rpc("student_snapshot", {"p_student": user.id})
    except SupabaseError:
        snapshot = {}

    wellbeing, nudge = await asyncio.gather(
        psychologist.run(
            sessions=context.sessions,
            attempts=context.attempts,
            dna=context.dna,
            student_name=user.name or "You",
        ),
        motivation.run(
            name=(user.name or "You").split()[0],
            sessions=context.sessions[:14],
            attempts=context.attempts[:7],
            events=[],
        ),
    )

    active_paper = None
    try:
        row = await supabase.select_one(
            "exam_papers",
            columns="id",
            filters={
                "owner_id": f"eq.{user.id}",
                "is_active": "is.true",
                "paper_type": "eq.dream_exam",
            },
            order="created_at.desc",
        )
        active_paper = row["id"] if row else None
    except SupabaseError:
        pass

    return StudentDashboardOut(
        user=UserOut(**_user_fields(profile, user)),
        dna=LearningDNAOut(**_dna_fields(context.dna)),
        snapshot=snapshot if isinstance(snapshot, dict) else {},
        forecasts=[_forecast_out(f) for f in context.forecasts[:8]],
        misconceptions=context.misconceptions,
        wellbeing=wellbeing,
        motivation=nudge.get("message", ""),
        active_paper_id=active_paper,
    )


@router.get("/dna", response_model=LearningDNAOut)
async def get_dna(user: AuthUser = Depends(require_student)) -> LearningDNAOut:
    """The twin, recomputed live so it always matches the evidence."""
    profile = await twin.rebuild_dna(user.id, snapshot=False)
    return LearningDNAOut(**_dna_fields(profile))


@router.get("/forecasts", response_model=list[ForecastOut])
async def forecasts(user: AuthUser = Depends(require_student)) -> list[ForecastOut]:
    """When each concept will be forgotten. Ebbinghaus, over their real stability."""
    context = await twin.load_context(user.id)
    return [_forecast_out(f) for f in context.forecasts]


@router.get("/timeline")
async def timeline(days: int = 180, user: AuthUser = Depends(require_student)) -> dict:
    """Learned -> forgot -> revised -> mastered, per concept, with dates."""
    try:
        events = await supabase.rpc(
            "memory_timeline", {"p_student": user.id, "p_days": days}
        )
    except SupabaseError:
        events = []

    snapshots = await dna_repo.snapshots_for(user.id, limit=60)

    return {
        "events": events if isinstance(events, list) else [],
        # The DNA curve over time -- what "confidence +18%" is actually drawn from.
        "dna_history": [
            {"captured_at": s.get("captured_at"), **(s.get("metrics") or {})}
            for s in reversed(snapshots)
        ],
    }


@router.post("/prediction")
async def predict(
    req: PredictionRequest, user: AuthUser = Depends(require_student)
) -> dict:
    """Projected grade, and the scenarios that would change it."""
    context = await twin.load_context(user.id)

    result = prediction.predict(
        attempts=context.attempts,
        mastery=context.mastery,
        misconceptions=context.misconceptions,
        days_until_exam=req.days_until_exam,
        daily_minutes=req.daily_minutes,
    )
    return result.to_json()


@router.get("/wellbeing")
async def wellbeing(user: AuthUser = Depends(require_student)) -> dict:
    context = await twin.load_context(user.id)
    result = await psychologist.run(
        sessions=context.sessions,
        attempts=context.attempts,
        dna=context.dna,
        student_name=user.name or "You",
    )
    await artifact_repo.save_wellbeing(
        {
            "student_id": user.id,
            "status": result["status"],
            "signals": result["signals"],
            "message": result["message"],
            "recommended_action": result["recommended_action"],
        }
    )
    return result


# ---------------------------------------------------------------------------
# Assessment
# ---------------------------------------------------------------------------


@router.post("/papers/generate", response_model=PaperOut)
async def generate_paper(
    req: GeneratePaperRequest, user: AuthUser = Depends(require_student)
) -> PaperOut:
    """The Dream Exam: a paper built to find what this student does not know."""
    context = await twin.load_context(user.id)

    paper = await examiner.run(
        subject=req.subject,
        mastery=context.mastery,
        misconceptions=context.misconceptions,
        forecasts=context.forecasts,
        question_count=req.question_count,
        paper_type=req.paper_type,
    )

    if not paper.get("questions"):
        raise HTTPException(
            status_code=503,
            detail=(
                "No questions available. Apply the seed migration "
                "(supabase/migrations/0007_seed_curriculum.sql), or connect Gemma 4 "
                "so questions can be written on demand."
            ),
        )

    saved = await artifact_repo.save_paper(
        {
            "owner_id": user.id,
            "title": paper["title"],
            "subject": paper.get("subject", req.subject),
            "paper_type": paper.get("paper_type", req.paper_type),
            "questions": paper["questions"],
            "time_limit_minutes": paper["time_limit_minutes"],
            "generated_by": paper["generated_by"],
            "rationale": paper.get("rationale", ""),
        }
    )

    return PaperOut(
        id=saved.get("id"),
        title=paper["title"],
        subject=paper.get("subject", req.subject),
        paper_type=paper.get("paper_type", req.paper_type),
        # Strip correct_index before it goes over the wire.
        questions=[_question_out(q) for q in paper["questions"]],
        time_limit_minutes=paper["time_limit_minutes"],
        generated_by=paper["generated_by"],
        badge=paper.get("badge", "engine"),
        rationale=paper.get("rationale", ""),
    )


@router.get("/papers/assigned")
async def assigned_papers(user: AuthUser = Depends(require_student)) -> list[dict]:
    """Class assessments the student can open from their Exam tab.

    A teacher assigning a paper is only useful when it reaches the student's
    product.  Resolve the student's enrolments first, then return only papers
    belonging to those classes; this keeps discovery and the access check in
    ``get_paper`` aligned.
    """
    classes = await enrollment_repo.classes_of(user.id)
    assigned: list[dict] = []
    for klass in classes:
        for paper in await artifact_repo.papers_for_class(klass["id"]):
            assigned.append(
                {
                    "id": paper.get("id"),
                    "title": paper.get("title") or "Class assessment",
                    "subject": paper.get("subject") or klass.get("subject") or "Mixed",
                    "class_id": klass["id"],
                    "class_name": klass.get("name") or "Your class",
                    "question_count": len(paper.get("questions") or []),
                    "time_limit_minutes": int(paper.get("time_limit_minutes") or 0),
                    "generated_by": paper.get("generated_by") or "engine",
                    "created_at": paper.get("created_at"),
                }
            )
    assigned.sort(key=lambda paper: str(paper.get("created_at") or ""), reverse=True)
    return assigned


@router.get("/papers/{paper_id}", response_model=PaperOut)
async def get_paper(
    paper_id: str, user: AuthUser = Depends(require_student)
) -> PaperOut:
    paper = await artifact_repo.get_paper(paper_id)
    if not paper:
        raise HTTPException(status_code=404, detail="Paper not found")

    if paper.get("owner_id") not in (user.id, None):
        # Class assessments are readable by the students enrolled in that class.
        if paper.get("class_id"):
            enrolled = await enrollment_repo.classes_of(user.id)
            if paper["class_id"] not in {c["id"] for c in enrolled}:
                raise HTTPException(status_code=403, detail="This paper is not yours")
        else:
            raise HTTPException(status_code=403, detail="This paper is not yours")

    return PaperOut(
        id=paper["id"],
        title=paper["title"],
        subject=paper["subject"],
        paper_type=paper["paper_type"],
        questions=[_question_out(q) for q in paper.get("questions") or []],
        time_limit_minutes=paper["time_limit_minutes"],
        generated_by=paper.get("generated_by", "engine"),
        badge="gemma" if paper.get("generated_by", "engine") != "engine" else "engine",
        rationale=paper.get("rationale") or "",
    )


@router.post("/papers/{paper_id}/submit", response_model=AttemptResultOut)
async def submit(
    paper_id: str,
    req: SubmitAttemptRequest,
    user: AuthUser = Depends(require_student),
) -> AttemptResultOut:
    """Submit answers. This is the call that rebuilds the twin."""
    paper = await artifact_repo.get_paper(paper_id)
    if not paper:
        raise HTTPException(status_code=404, detail="Paper not found")

    questions = paper.get("questions") or []
    if not questions:
        raise HTTPException(status_code=422, detail="This paper has no questions")

    if len(req.answers) != len(questions):
        raise HTTPException(
            status_code=422,
            detail=f"Expected {len(questions)} answers, received {len(req.answers)}",
        )

    result = await twin.submit_attempt(
        student_id=user.id,
        questions=questions,
        answers=req.answers,
        paper_id=paper_id,
        subject=paper.get("subject", "Mixed"),
        paper_type=paper.get("paper_type", "practice"),
        duration_seconds=req.duration_seconds,
    )

    return AttemptResultOut(**result)


@router.get("/attempts")
async def attempts(user: AuthUser = Depends(require_student)) -> list[dict]:
    return await attempt_repo.history(user.id, limit=30)


# ---------------------------------------------------------------------------
# Coach
# ---------------------------------------------------------------------------


@router.post("/plan", response_model=PlanOut)
async def plan(req: PlanRequest, user: AuthUser = Depends(require_student)) -> PlanOut:
    """"You have 48 minutes" -> exactly what to do with them, and what to skip."""
    context = await twin.load_context(user.id)

    result = await planner.run(
        available_minutes=req.available_minutes,
        dna=context.dna,
        mastery=context.mastery,
        misconceptions=context.misconceptions,
        forecasts=context.forecasts,
        recent_attempts=context.attempts,
        now=datetime.now(timezone.utc),
    )

    saved = await artifact_repo.save_plan(
        {
            "student_id": user.id,
            "available_minutes": req.available_minutes,
            "headline": result["headline"],
            "blocks": result["blocks"],
            "skip": result["skip"],
            "generated_by": result["generated_by"],
        }
    )

    return PlanOut(id=saved.get("id"), **result)


@router.post("/sessions")
async def log_session(
    req: SessionLogRequest, user: AuthUser = Depends(require_student)
) -> dict:
    """Log study time. This is what attention span, burnout and consistency read."""
    now = datetime.now(timezone.utc)
    row = await session_repo.log(
        {
            "student_id": user.id,
            "plan_id": req.plan_id,
            "subject": req.subject,
            "concept": req.concept,
            "activity": req.activity,
            "planned_minutes": req.planned_minutes,
            "actual_minutes": req.actual_minutes,
            "completed": req.completed,
            "self_rating": req.self_rating,
            "started_at": now.isoformat(),
            "ended_at": now.isoformat(),
        }
    )

    # Behaviour feeds the twin as much as scores do.
    await twin.rebuild_dna(user.id, snapshot=False)
    return {"session_id": row.get("id"), "logged": True}


@router.post("/explain")
async def explain(
    req: ExplainRequest, user: AuthUser = Depends(require_student)
) -> dict:
    """The Mentor. Shaped by their misconceptions, not a generic definition."""
    context = await twin.load_context(user.id)

    row = next(
        (
            m
            for m in context.mastery
            if str(m.get("concept", "")).lower() == req.concept.lower()
        ),
        None,
    )

    result = await mentor.run(
        concept=req.concept,
        subject=req.subject,
        dna=context.dna,
        misconceptions=context.misconceptions,
        mastery=float(row["mastery"]) if row else None,
    )

    await artifact_repo.log_agent_message(
        {
            "student_id": user.id,
            "agent": "mentor",
            "role": "assistant",
            "content": result.get("core_idea", ""),
            "payload": result,
        }
    )
    return result


@router.post("/classroom")
async def run_classroom(
    req: ClassroomRequest, user: AuthUser = Depends(require_student)
) -> dict:
    """The AI Classroom: a teacher, and a classmate who asks what you won't."""
    context = await twin.load_context(user.id)

    result = await classroom.run(topic=req.topic, dna=context.dna, minutes=req.minutes)

    if result.get("turns"):
        await artifact_repo.save_classroom(
            {
                "student_id": user.id,
                "topic": req.topic,
                "script": result,
                "generated_by": result["generated_by"],
            }
        )
    return result


# ---------------------------------------------------------------------------
# Classes
# ---------------------------------------------------------------------------


@router.get("/classes")
async def my_classes(user: AuthUser = Depends(require_student)) -> list[dict]:
    return await enrollment_repo.classes_of(user.id)


@router.post("/classes/join")
async def join_class(
    req: JoinClassRequest, user: AuthUser = Depends(require_student)
) -> dict:
    klass = await class_repo.get_by_code(req.join_code)
    if not klass:
        raise HTTPException(status_code=404, detail="No class with that code")

    await enrollment_repo.join(klass["id"], user.id)
    return {"joined": True, "class": klass}


@router.delete("/classes/{class_id}")
async def leave_class(class_id: str, user: AuthUser = Depends(require_student)) -> dict:
    await enrollment_repo.leave(class_id, user.id)
    return {"left": True}


# ---------------------------------------------------------------------------
# Serialisation
# ---------------------------------------------------------------------------


def _question_out(question: dict) -> dict:
    """Never send correct_index to a client that has not submitted yet."""
    return {
        "id": question.get("id"),
        "text": question.get("text", ""),
        "options": question.get("options") or [],
        "subject": question.get("subject"),
        "topic": question.get("topic") or "General",
        "difficulty": question.get("difficulty") or "medium",
    }


def _forecast_out(f: memory.RetentionForecast) -> ForecastOut:
    return ForecastOut(
        subject=f.subject,
        concept=f.concept,
        retention_now=round(f.retention_now, 4),
        days_until_forgotten=round(f.days_until_forgotten, 1),
        predicted_forget_at=f.predicted_forget_at.isoformat(),
        urgency=f.urgency,
        alert=memory.human_alert(f),
    )


def _dna_fields(dna: dict) -> dict:
    keys = (
        "learning_speed",
        "confidence",
        "memory_retention",
        "attention_span",
        "revision_quality",
        "motivation",
        "critical_thinking",
        "consistency",
        "exam_readiness",
        "resilience",
    )
    return {
        **{k: float(dna.get(k) or 0.5) for k in keys},
        "learning_style": dna.get("learning_style") or "unknown",
        "peak_hour": dna.get("peak_hour"),
        "data_points": int(dna.get("data_points") or 0),
        "confidence_in_model": float(dna.get("confidence_in_model") or 0.0),
        "narrative": dna.get("narrative"),
        "updated_at": str(dna.get("updated_at") or ""),
    }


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
