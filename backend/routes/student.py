"""
The student's product.

Join a class with a code → read the topics → submit an assignment and get real
feedback from Gemma → take an adaptive assessment → get a study plan → ask the
tutor anything.
"""

from __future__ import annotations

import logging
from typing import Any

from fastapi import APIRouter, Depends, HTTPException, status

from ai.service import AIUnavailable, ai

from core.deps import require_student
from core.security import AuthUser
from db.repositories.classroom_repo import (
    assignment_repo,
    class_repo,
    enrollment_repo,
    submission_repo,
    topic_repo,
)
from db.repositories.learning_repo import (
    assessment_repo,
    chat_repo,
    plan_repo,
    student_overview,
)
from db.repositories.user_repo import user_repo
from models.schemas import (
    AssessmentAnswer,
    AssessmentAnswerOut,
    AssessmentQuestion,
    AssessmentResultOut,
    AssessmentStart,
    AssessmentSummary,
    AssignmentOut,
    ChatMessage,
    ChatRequest,
    ChatResponse,
    JoinClassRequest,
    StudentClassOut,
    StudentDashboardOut,
    StudyPlanOut,
    StudyPlanRequest,
    SubmissionCreate,
    SubmissionOut,
    TopicOut,
    UserOut,
)

logger = logging.getLogger(__name__)
router = APIRouter()


def _ai_error(exc: AIUnavailable) -> HTTPException:
    return HTTPException(
        status_code=503, detail=f"{exc}" + (f" — {exc.hint}" if exc.hint else "")
    )


async def _enrolled_in(class_id: str, student_id: str) -> None:
    if not await enrollment_repo.is_enrolled(class_id, student_id):
        raise HTTPException(status_code=403, detail="You are not in that class")


# ===========================================================================
# Dashboard
# ===========================================================================


@router.get("/dashboard", response_model=StudentDashboardOut)
async def dashboard(user: AuthUser = Depends(require_student)) -> StudentDashboardOut:
    profile = await user_repo.get(user.id)
    overview = await student_overview(user.id)
    classes = await enrollment_repo.classes_of(user.id)

    assignments = await assignment_repo.for_student(user.id)
    submissions = await submission_repo.for_student(user.id)
    submitted_ids = {str(s["assignment_id"]) for s in submissions}

    # "Upcoming" means: still not handed in. A done assignment is not upcoming,
    # however close its deadline.
    upcoming = [
        AssignmentOut(**_assignment_fields(a))
        for a in assignments
        if str(a["id"]) not in submitted_ids
    ][:10]

    active = await assessment_repo.active_for(user.id)

    return StudentDashboardOut(
        user=UserOut(**_user_fields(profile, user)),
        classes=[StudentClassOut(**_student_class_fields(c)) for c in classes],
        upcoming=upcoming,
        recent_submissions=[
            SubmissionOut(**_submission_fields(s)) for s in submissions[:5]
        ],
        latest_profile=overview.get("latest_profile"),
        assignments_total=int(overview.get("assignments_total") or 0),
        submitted_count=int(overview.get("submitted_count") or 0),
        average_score=float(overview.get("average_score") or 0),
        has_active_assessment=active is not None,
    )


# ===========================================================================
# Classes
# ===========================================================================


@router.get("/classes", response_model=list[StudentClassOut])
async def my_classes(user: AuthUser = Depends(require_student)) -> list[StudentClassOut]:
    rows = await enrollment_repo.classes_of(user.id)
    return [StudentClassOut(**_student_class_fields(c)) for c in rows]


@router.post("/classes/join", response_model=StudentClassOut, status_code=201)
async def join_class(
    req: JoinClassRequest, user: AuthUser = Depends(require_student)
) -> StudentClassOut:
    """Enrol with the code the teacher gave out."""
    klass = await class_repo.by_code(req.join_code)
    if not klass:
        raise HTTPException(
            status_code=404,
            detail=f"No class with the code {req.join_code}. Check it with your teacher.",
        )

    await enrollment_repo.join(str(klass["id"]), user.id)

    teacher = await user_repo.get(str(klass["teacher_id"]))
    return StudentClassOut(
        id=str(klass["id"]),
        name=klass["name"],
        subject=klass["subject"],
        description=klass.get("description"),
        teacher_name=(teacher or {}).get("name", ""),
    )


@router.delete("/classes/{class_id}", status_code=status.HTTP_204_NO_CONTENT)
async def leave_class(class_id: str, user: AuthUser = Depends(require_student)) -> None:
    await enrollment_repo.leave(class_id, user.id)


@router.get("/classes/{class_id}/topics", response_model=list[TopicOut])
async def class_topics(
    class_id: str, user: AuthUser = Depends(require_student)
) -> list[TopicOut]:
    await _enrolled_in(class_id, user.id)
    rows = await topic_repo.for_class(class_id)
    return [
        TopicOut(
            id=str(t["id"]),
            class_id=str(t["class_id"]),
            title=t["title"],
            content=t.get("content") or "",
            resource_url=t.get("resource_url"),
            position=int(t.get("position") or 0),
            published=bool(t.get("published", True)),
            created_at=str(t.get("created_at") or ""),
        )
        for t in rows
        if t.get("published", True)
    ]


# ===========================================================================
# Assignments and submissions
# ===========================================================================


@router.get("/assignments", response_model=list[AssignmentOut])
async def my_assignments(
    user: AuthUser = Depends(require_student),
) -> list[AssignmentOut]:
    """Every assignment across every class, with my submission state attached."""
    assignments = await assignment_repo.for_student(user.id)
    submissions = await submission_repo.for_student(user.id)

    mine = {str(s["assignment_id"]): s for s in submissions}

    out: list[AssignmentOut] = []
    for a in assignments:
        submission = mine.get(str(a["id"]))
        out.append(
            AssignmentOut(
                **_assignment_fields(a),
                submission_id=str(submission["id"]) if submission else None,
                submission_status=submission.get("status") if submission else None,
                ai_score=(
                    float(submission["ai_score"])
                    if submission and submission.get("ai_score") is not None
                    else None
                ),
            )
        )
    return out


@router.get("/assignments/{assignment_id}")
async def assignment_detail(
    assignment_id: str, user: AuthUser = Depends(require_student)
) -> dict[str, Any]:
    assignment = await assignment_repo.get(assignment_id)
    if not assignment:
        raise HTTPException(status_code=404, detail="Assignment not found")

    await _enrolled_in(str(assignment["class_id"]), user.id)

    submission = await submission_repo.by_student_and_assignment(user.id, assignment_id)
    topic = assignment.get("topic")

    return {
        "assignment": _assignment_fields(assignment),
        "topic": (
            {
                "id": str(topic["id"]),
                "title": topic.get("title"),
                "content": topic.get("content"),
            }
            if topic
            else None
        ),
        "submission": _submission_fields(submission) if submission else None,
    }


@router.post("/assignments/{assignment_id}/submit", response_model=SubmissionOut)
async def submit_assignment(
    assignment_id: str,
    req: SubmissionCreate,
    user: AuthUser = Depends(require_student),
) -> SubmissionOut:
    """Hand in an answer. Gemma reads it and grades it before this call returns.

    Grading is synchronous on purpose: a student who submits and is told "come
    back later" for their feedback mostly never comes back. The wait is a few
    seconds and the UI shows it.
    """
    assignment = await assignment_repo.get(assignment_id)
    if not assignment:
        raise HTTPException(status_code=404, detail="Assignment not found")

    klass = assignment.get("class") or {}
    await _enrolled_in(str(assignment["class_id"]), user.id)

    # Store the answer first. If Gemma then fails, the student's work is safe and
    # the submission simply sits in 'grading' until they retry.
    submission = await submission_repo.upsert(
        {
            "assignment_id": assignment_id,
            "student_id": user.id,
            "content": req.content,
            "status": "grading",
            "ai_score": None,
            "ai_feedback": {},
            "graded_by": None,
            "graded_at": None,
        }
    )
    submission_id = str(submission["id"])

    topic = assignment.get("topic") or {}

    try:
        feedback = await ai.grade_submission(
            assignment_title=assignment["title"],
            instructions=assignment.get("instructions") or "",
            max_points=int(assignment.get("max_points") or 100),
            subject=klass.get("subject") or "General",
            student_answer=req.content,
            topic_title=topic.get("title"),
            topic_content=topic.get("content"),
        )
    except AIUnavailable as exc:
        await submission_repo.set_failed(submission_id, str(exc))
        raise HTTPException(
            status_code=503,
            detail=(
                f"Your answer was saved, but it could not be marked: {exc}"
                + (f" — {exc.hint}" if exc.hint else "")
            ),
        ) from exc

    graded = await submission_repo.set_grade(
        submission_id,
        score=float(feedback["score"]),
        feedback=feedback,
        model=str(feedback.get("generated_by") or ""),
    )

    return SubmissionOut(
        **_submission_fields(
            graded or {**submission, "ai_feedback": feedback},
            assignment_title=assignment["title"],
        )
    )


@router.get("/submissions", response_model=list[SubmissionOut])
async def my_submissions(
    user: AuthUser = Depends(require_student),
) -> list[SubmissionOut]:
    rows = await submission_repo.for_student(user.id)
    return [SubmissionOut(**_submission_fields(s)) for s in rows]


# ===========================================================================
# Adaptive assessment
# ===========================================================================


@router.post("/assessment/start", response_model=AssessmentQuestion, status_code=201)
async def start_assessment(
    req: AssessmentStart, user: AuthUser = Depends(require_student)
) -> AssessmentQuestion:
    """Begin an adaptive assessment. Gemma writes the first question."""
    # Never leave two assessments open at once — the second would overwrite the
    # first one's profile.
    existing = await assessment_repo.active_for(user.id)
    if existing:
        await assessment_repo.abandon(str(existing["id"]), user.id)

    assessment = await assessment_repo.start(
        student_id=user.id, subject=req.subject, target=req.question_count
    )
    assessment_id = str(assessment["id"])

    profile = await user_repo.get(user.id)

    try:
        question = await ai.next_question(
            subject=req.subject,
            position=1,
            target=req.question_count,
            history=[],
            grade_level=(profile or {}).get("grade_level"),
        )
    except AIUnavailable as exc:
        await assessment_repo.abandon(assessment_id, user.id)
        raise _ai_error(exc) from exc

    item = await assessment_repo.add_item(
        {"assessment_id": assessment_id, "position": 1, **question}
    )

    return AssessmentQuestion(
        assessment_id=assessment_id,
        item_id=str(item["id"]),
        position=1,
        total=req.question_count,
        question=question["question"],
        options=question["options"],
        difficulty=question["difficulty"],
        concept=question["concept"],
    )


@router.post("/assessment/{assessment_id}/answer", response_model=AssessmentAnswerOut)
async def answer_assessment(
    assessment_id: str,
    req: AssessmentAnswer,
    user: AuthUser = Depends(require_student),
) -> AssessmentAnswerOut:
    """Answer a question. Gemma sees the result and writes the next one.

    This is what makes it adaptive: the next question does not exist until the
    previous one has been answered.
    """
    assessment = await assessment_repo.get(assessment_id)
    if not assessment or str(assessment["student_id"]) != user.id:
        raise HTTPException(status_code=404, detail="Assessment not found")
    if assessment["status"] != "in_progress":
        raise HTTPException(status_code=409, detail="This assessment is already finished")

    items = await assessment_repo.items_for(assessment_id)
    item = next((i for i in items if str(i["id"]) == req.item_id), None)
    if not item:
        raise HTTPException(status_code=404, detail="Question not found")
    if item.get("answered_at"):
        raise HTTPException(status_code=409, detail="You already answered that question")

    correct_index = int(item["correct_index"])
    is_correct = req.answer_index == correct_index

    await assessment_repo.answer_item(
        str(item["id"]), answer_index=req.answer_index, is_correct=is_correct
    )

    asked = int(assessment["asked"]) + 1
    correct = int(assessment["correct"]) + (1 if is_correct else 0)
    await assessment_repo.bump_counts(assessment_id, asked=asked, correct=correct)

    total = int(assessment["target_questions"])
    finished = asked >= total

    result = AssessmentAnswerOut(
        is_correct=is_correct,
        correct_index=correct_index,
        explanation=item.get("explanation") or "",
        asked=asked,
        correct=correct,
        total=total,
        finished=finished,
    )

    if finished:
        return result

    # Build the history Gemma adapts against.
    history = _history(items, answered_item_id=str(item["id"]), answer=req.answer_index)
    profile = await user_repo.get(user.id)

    try:
        question = await ai.next_question(
            subject=assessment["subject"],
            position=asked + 1,
            target=total,
            history=history,
            grade_level=(profile or {}).get("grade_level"),
        )
    except AIUnavailable as exc:
        raise _ai_error(exc) from exc

    next_item = await assessment_repo.add_item(
        {"assessment_id": assessment_id, "position": asked + 1, **question}
    )

    result.next_question = AssessmentQuestion(
        assessment_id=assessment_id,
        item_id=str(next_item["id"]),
        position=asked + 1,
        total=total,
        question=question["question"],
        options=question["options"],
        difficulty=question["difficulty"],
        concept=question["concept"],
    )
    return result


@router.post("/assessment/{assessment_id}/finish", response_model=AssessmentResultOut)
async def finish_assessment(
    assessment_id: str, user: AuthUser = Depends(require_student)
) -> AssessmentResultOut:
    """Gemma reads the whole run and writes the learning profile."""
    assessment = await assessment_repo.get(assessment_id)
    if not assessment or str(assessment["student_id"]) != user.id:
        raise HTTPException(status_code=404, detail="Assessment not found")

    items = await assessment_repo.items_for(assessment_id)
    answered = [i for i in items if i.get("answered_at")]

    if not answered:
        raise HTTPException(
            status_code=422, detail="Answer at least one question before finishing"
        )

    # Already done: return the stored profile rather than paying for it twice.
    if assessment["status"] == "completed" and assessment.get("profile"):
        return AssessmentResultOut(
            id=assessment_id,
            subject=assessment["subject"],
            asked=int(assessment["asked"]),
            correct=int(assessment["correct"]),
            profile=assessment["profile"],
            completed_at=str(assessment.get("completed_at") or ""),
            items=_review(items),
        )

    try:
        profile = await ai.assessment_profile(
            subject=assessment["subject"],
            history=_history(items),
            asked=len(answered),
            correct=sum(1 for i in answered if i.get("is_correct")),
        )
    except AIUnavailable as exc:
        raise _ai_error(exc) from exc

    saved = await assessment_repo.complete(
        assessment_id,
        profile=profile,
        summary=profile.get("summary", ""),
        model=str(profile.get("generated_by") or ""),
    )

    return AssessmentResultOut(
        id=assessment_id,
        subject=assessment["subject"],
        asked=len(answered),
        correct=sum(1 for i in answered if i.get("is_correct")),
        profile=profile,
        completed_at=str((saved or {}).get("completed_at") or ""),
        items=_review(items),
    )


@router.get("/assessment/history", response_model=list[AssessmentSummary])
async def assessment_history(
    user: AuthUser = Depends(require_student),
) -> list[AssessmentSummary]:
    rows = await assessment_repo.history(user.id)
    return [
        AssessmentSummary(
            id=str(r["id"]),
            subject=r["subject"],
            asked=int(r.get("asked") or 0),
            correct=int(r.get("correct") or 0),
            status=r["status"],
            profile=r.get("profile"),
            summary=r.get("summary") or "",
            started_at=str(r.get("started_at") or ""),
            completed_at=str(r["completed_at"]) if r.get("completed_at") else None,
        )
        for r in rows
    ]


@router.delete("/assessment/{assessment_id}", status_code=status.HTTP_204_NO_CONTENT)
async def abandon_assessment(
    assessment_id: str, user: AuthUser = Depends(require_student)
) -> None:
    await assessment_repo.abandon(assessment_id, user.id)


# ===========================================================================
# Study planner
# ===========================================================================


@router.post("/study-plan", response_model=StudyPlanOut, status_code=201)
async def create_study_plan(
    req: StudyPlanRequest, user: AuthUser = Depends(require_student)
) -> StudyPlanOut:
    """A plan built from the student's real constraints, and their last profile."""
    profile = await assessment_repo.latest_profile(user.id)

    try:
        plan = await ai.study_plan(
            subjects=req.subjects,
            weak_subjects=req.weak_subjects,
            daily_hours=req.daily_hours,
            exam_date=req.exam_date,
            goals=req.goals,
            profile=profile,
        )
    except AIUnavailable as exc:
        raise _ai_error(exc) from exc

    saved = await plan_repo.create(
        {
            "student_id": user.id,
            "exam_date": req.exam_date.isoformat() if req.exam_date else None,
            "subjects": req.subjects,
            "weak_subjects": req.weak_subjects,
            "daily_hours": req.daily_hours,
            "goals": req.goals,
            "plan": plan,
            "generated_by": plan.get("generated_by"),
        }
    )

    return StudyPlanOut(
        id=str(saved.get("id") or ""),
        **plan,
        exam_date=req.exam_date.isoformat() if req.exam_date else None,
        daily_hours=req.daily_hours,
        created_at=str(saved.get("created_at") or ""),
    )


@router.get("/study-plan", response_model=StudyPlanOut)
async def latest_plan(user: AuthUser = Depends(require_student)) -> StudyPlanOut:
    row = await plan_repo.latest(user.id)
    if not row:
        raise HTTPException(status_code=404, detail="No study plan yet")

    return StudyPlanOut(
        id=str(row["id"]),
        **(row.get("plan") or {}),
        exam_date=str(row["exam_date"]) if row.get("exam_date") else None,
        daily_hours=float(row.get("daily_hours") or 0),
        created_at=str(row.get("created_at") or ""),
    )


@router.get("/study-plan/history", response_model=list[StudyPlanOut])
async def plan_history(user: AuthUser = Depends(require_student)) -> list[StudyPlanOut]:
    rows = await plan_repo.history(user.id)
    return [
        StudyPlanOut(
            id=str(r["id"]),
            **(r.get("plan") or {}),
            exam_date=str(r["exam_date"]) if r.get("exam_date") else None,
            daily_hours=float(r.get("daily_hours") or 0),
            created_at=str(r.get("created_at") or ""),
        )
        for r in rows
    ]


# ===========================================================================
# AI tutor
# ===========================================================================


@router.get("/chat", response_model=list[ChatMessage])
async def chat_history(user: AuthUser = Depends(require_student)) -> list[ChatMessage]:
    rows = await chat_repo.history(user.id)
    return [
        ChatMessage(
            id=str(r["id"]),
            role=r["role"],
            content=r["content"],
            created_at=str(r.get("created_at") or ""),
        )
        for r in rows
    ]


@router.post("/chat", response_model=ChatResponse)
async def chat(
    req: ChatRequest, user: AuthUser = Depends(require_student)
) -> ChatResponse:
    """Ask the tutor anything. It knows who you are and how you have been doing."""
    history = await chat_repo.history(user.id, limit=30)

    # Ground the tutor in what the platform actually knows about this student, so
    # it does not explain loops from scratch to someone who has been graded well
    # on loops three times.
    overview = await student_overview(user.id)
    context = {
        "classes": overview.get("classes"),
        "average_score": overview.get("average_score"),
        "recent_feedback": [
            {
                "assignment": s.get("assignment_title"),
                "score": s.get("ai_score"),
                "weak_concepts": (s.get("ai_feedback") or {}).get("weak_concepts"),
            }
            for s in (overview.get("recent_submissions") or [])[:5]
        ],
        "last_assessment_profile": overview.get("latest_profile"),
    }

    try:
        reply = await ai.tutor(
            message=req.message,
            history=[{"role": m["role"], "content": m["content"]} for m in history],
            student_context=context,
        )
    except AIUnavailable as exc:
        raise _ai_error(exc) from exc

    # Only persist once the model has actually answered, so a failed call does
    # not leave an orphaned question in the thread.
    await chat_repo.add(user.id, "user", req.message)
    saved = await chat_repo.add(user.id, "assistant", reply)

    return ChatResponse(
        reply=ChatMessage(
            id=str(saved.get("id") or ""),
            role="assistant",
            content=reply,
            created_at=str(saved.get("created_at") or ""),
        ),
        generated_by=ai.model,
    )


@router.delete("/chat", status_code=status.HTTP_204_NO_CONTENT)
async def clear_chat(user: AuthUser = Depends(require_student)) -> None:
    await chat_repo.clear(user.id)


# ===========================================================================
# Serialisation
# ===========================================================================


def _history(
    items: list[dict[str, Any]],
    *,
    answered_item_id: str | None = None,
    answer: int | None = None,
) -> list[dict[str, Any]]:
    """What Gemma sees when deciding the next question, or building the profile."""
    out: list[dict[str, Any]] = []
    for item in items:
        options = item.get("options") or []
        chosen = item.get("answer_index")
        correct = item.get("is_correct")

        # The item just answered has not been re-read from the database yet.
        if answered_item_id and str(item["id"]) == answered_item_id and answer is not None:
            chosen = answer
            correct = answer == int(item["correct_index"])

        if chosen is None:
            continue

        out.append(
            {
                "position": item["position"],
                "concept": item.get("concept"),
                "difficulty": item.get("difficulty"),
                "question": item["question"],
                "correct_answer": (
                    options[int(item["correct_index"])]
                    if 0 <= int(item["correct_index"]) < len(options)
                    else None
                ),
                "student_answered": (
                    options[int(chosen)] if 0 <= int(chosen) < len(options) else None
                ),
                "was_correct": bool(correct),
            }
        )
    return out


def _review(items: list[dict[str, Any]]) -> list[dict[str, Any]]:
    """The per-question review the student sees afterwards."""
    return [
        {
            "position": i["position"],
            "question": i["question"],
            "options": i.get("options") or [],
            "correct_index": int(i["correct_index"]),
            "answer_index": i.get("answer_index"),
            "is_correct": i.get("is_correct"),
            "difficulty": i.get("difficulty"),
            "concept": i.get("concept"),
            "explanation": i.get("explanation") or "",
        }
        for i in items
        if i.get("answered_at")
    ]


def _student_class_fields(row: dict[str, Any]) -> dict[str, Any]:
    return {
        "id": str(row["id"]),
        "name": row["name"],
        "subject": row["subject"],
        "description": row.get("description"),
        "teacher_name": row.get("teacher_name") or "",
        "joined_at": str(row.get("joined_at") or ""),
    }


def _assignment_fields(row: dict[str, Any]) -> dict[str, Any]:
    klass = row.get("class") or {}
    return {
        "id": str(row["id"]),
        "class_id": str(row["class_id"]),
        "class_name": klass.get("name", ""),
        "subject": klass.get("subject", ""),
        "topic_id": row.get("topic_id"),
        "title": row["title"],
        "instructions": row.get("instructions") or "",
        "due_at": str(row["due_at"]) if row.get("due_at") else None,
        "max_points": int(row.get("max_points") or 100),
        "published": bool(row.get("published", True)),
        "created_at": str(row.get("created_at") or ""),
    }


def _submission_fields(
    row: dict[str, Any], *, assignment_title: str = ""
) -> dict[str, Any]:
    assignment = row.get("assignment") or {}
    feedback = row.get("ai_feedback")
    return {
        "id": str(row["id"]),
        "assignment_id": str(row["assignment_id"]),
        "assignment_title": assignment_title or assignment.get("title", ""),
        "student_id": str(row["student_id"]),
        "content": row.get("content") or "",
        "status": row.get("status") or "submitted",
        "ai_score": float(row["ai_score"]) if row.get("ai_score") is not None else None,
        "ai_feedback": feedback if isinstance(feedback, dict) and feedback else None,
        "submitted_at": str(row.get("submitted_at") or ""),
        "graded_at": str(row["graded_at"]) if row.get("graded_at") else None,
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
