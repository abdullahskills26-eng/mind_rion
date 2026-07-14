"""
MindRion Coach Module — the flagship AI experience.

Every endpoint loads the student's full context (Digital Twin, mastery,
misconceptions, forecasts, history), sends it to the model (with deterministic
fallback), and returns structured JSON for the Flutter frontend to render.

The Coach is NOT a chatbot. It is a proactive, context-aware AI mentor.
"""

from __future__ import annotations

import logging
from typing import Any

from fastapi import APIRouter, Depends, HTTPException

from core.deps import require_student
from core.security import AuthUser
from db.repositories.learning_repo import artifact_repo
from db.repositories.user_repo import user_repo
from models.schemas import (
    CoachChatRequest,
    CoachChatResponse,
    CoachDashboardResponse,
    CoachDreamExamRequest,
    CoachFlashcardRequest,
    CoachFlashcardResponse,
    CoachHistoryEntry,
    CoachLessonResponse,
    CoachPracticeRequest,
    CoachPracticeResponse,
    CoachStartLessonRequest,
    CoachStudyPlanRequest,
    CoachStudyPlanResponse,
    CoachWhiteboardRequest,
    CoachWhiteboardResponse,
)
from services import coach_service

logger = logging.getLogger(__name__)
router = APIRouter()


async def _get_name(user: AuthUser) -> str:
    """Get the student's display name."""
    profile = await user_repo.get(user.id)
    return (profile or {}).get("name") or user.name or user.email


# ===========================================================================
# Dashboard — the first thing the student sees
# ===========================================================================


@router.get("/dashboard", response_model=CoachDashboardResponse)
async def coach_dashboard(
    user: AuthUser = Depends(require_student),
) -> dict[str, Any]:
    """The Coach dashboard — never an empty chat.

    Loads the Digital Twin, learning history, and returns a personalized
    greeting with today's recommendation, weak/strong concepts, AI insight,
    memory predictions, and action buttons.
    """
    name = await _get_name(user)
    result = await coach_service.get_dashboard(user.id, name)

    # Log the interaction
    await artifact_repo.log_agent_message(
        {
            "student_id": user.id,
            "agent": "coach",
            "role": "assistant",
            "content": result.get("coach_message", "")[:500],
            "payload": {
                "session_type": "dashboard",
                "recommended_topic": result.get("recommended_topic", ""),
                "confidence_change": result.get("confidence_change", 0),
                **result.get("digital_twin_updates", {}),
            },
            "generated_by": result.get("generated_by", "engine"),
        }
    )

    return result


# ===========================================================================
# Chat — context-aware conversation
# ===========================================================================


@router.post("/chat", response_model=CoachChatResponse)
async def coach_chat(
    req: CoachChatRequest,
    user: AuthUser = Depends(require_student),
) -> dict[str, Any]:
    """Handle a student message. Always context-aware, never generic.

    The Coach already knows:
    - What they studied yesterday
    - What they forgot
    - Which concepts confuse them
    - Their confidence level, attention span, learning style
    - Previous conversations

    Every response is shaped by this context.
    """
    if not req.message.strip():
        raise HTTPException(status_code=422, detail="Message cannot be empty")

    name = await _get_name(user)
    result = await coach_service.chat(
        user.id,
        name,
        req.message.strip(),
        concept=req.concept,
    )

    # Log the interaction
    await artifact_repo.log_agent_message(
        {
            "student_id": user.id,
            "agent": "coach",
            "role": "assistant",
            "content": result.get("coach_message", "")[:500],
            "payload": {
                "session_type": "chat",
                "concept": result.get("concept", req.concept or ""),
                "difficulty_adjustment": result.get("difficulty_adjustment", "same"),
                **result.get("digital_twin_updates", {}),
            },
            "generated_by": result.get("generated_by", "engine"),
        }
    )

    return result


# ===========================================================================
# AI Classroom — complete structured lesson
# ===========================================================================


@router.post("/start-lesson", response_model=CoachLessonResponse)
async def coach_start_lesson(
    req: CoachStartLessonRequest,
    user: AuthUser = Depends(require_student),
) -> dict[str, Any]:
    """Launch a complete AI Classroom lesson — not a chat, a structured lesson.

    Flow:
    1. Teacher introduction (connects to prior knowledge)
    2. Concept explanation (references weak concepts)
    3. Real-world example
    4. Visual explanation (whiteboard-style)
    5. Interactive questions
    6. Mini quiz
    7. Summary
    8. Flashcards
    9. Dream Exam recommendation
    10. Digital Twin update
    """
    name = await _get_name(user)
    result = await coach_service.start_lesson(
        user.id,
        name,
        req.topic.strip(),
        minutes=req.minutes,
    )

    # Log the lesson
    await artifact_repo.log_agent_message(
        {
            "student_id": user.id,
            "agent": "coach",
            "role": "assistant",
            "content": f"AI Classroom lesson on {req.topic}",
            "payload": {
                "session_type": "lesson",
                "concept": req.topic,
                "question_count": len(result.get("questions", [])),
                "flashcard_count": len(result.get("flashcards", [])),
                "turns_count": len(result.get("turns", [])),
                **result.get("digital_twin_updates", {}),
            },
            "generated_by": result.get("generated_by", "engine"),
        }
    )

    return result


# ===========================================================================
# Practice — adaptive questions
# ===========================================================================


@router.post("/practice", response_model=CoachPracticeResponse)
async def coach_practice(
    req: CoachPracticeRequest,
    user: AuthUser = Depends(require_student),
) -> dict[str, Any]:
    """Generate adaptive practice questions for a specific concept."""
    name = await _get_name(user)
    result = await coach_service.generate_practice(
        user.id,
        name,
        req.concept.strip(),
        difficulty=req.difficulty,
        count=req.count,
    )

    await artifact_repo.log_agent_message(
        {
            "student_id": user.id,
            "agent": "coach",
            "role": "assistant",
            "content": f"Practice questions on {req.concept}",
            "payload": {
                "session_type": "practice",
                "concept": req.concept,
                "difficulty": result.get("difficulty", req.difficulty),
                "count": len(result.get("questions", [])),
            },
            "generated_by": result.get("generated_by", "engine"),
        }
    )

    return result


# ===========================================================================
# Dream Exam — personalized exam
# ===========================================================================


@router.post("/dream-exam")
async def coach_dream_exam(
    req: CoachDreamExamRequest,
    user: AuthUser = Depends(require_student),
) -> dict[str, Any]:
    """Create a personalized Dream Exam focusing on specific concepts.

    This redirects to the existing exam generation pipeline with the
    Coach's recommended focus concepts.
    """
    # Use the existing examiner agent via the student route
    from agents.examiner import examiner
    from services import twin

    context = await twin.load_context(user.id)

    # Filter mastery for the requested concepts
    relevant_mastery = [
        r for r in context.mastery
        if r.get("concept", "").lower() in [c.lower() for c in req.concepts]
    ]

    paper = await examiner.run(
        subject=context.mastery[0].get("subject", "Mixed") if context.mastery else "Mixed",
        mastery=relevant_mastery or context.mastery,
        misconceptions=context.misconceptions,
        forecasts=context.forecasts,
        question_count=req.question_count,
        paper_type="dream_exam",
    )

    if not paper.get("questions"):
        raise HTTPException(
            status_code=503,
            detail="No questions available. Connect the model or seed the question bank.",
        )

    return {
        "title": paper.get("title", "Dream Exam"),
        "questions": [
            {
                "text": q.get("text"),
                "options": q.get("options", []),
                "correct_index": q.get("correct_index"),
                "feedback": q.get("explanation", ""),
                "concept": q.get("topic", ""),
                "targets_misconception": q.get("targets", ""),
            }
            for q in (paper.get("questions") or [])
        ],
        "time_limit_minutes": paper.get("time_limit_minutes", req.minutes),
        "generated_by": paper.get("generated_by", "engine"),
    }


# ===========================================================================
# Flashcards
# ===========================================================================


@router.post("/flashcards", response_model=CoachFlashcardResponse)
async def coach_flashcards(
    req: CoachFlashcardRequest,
    user: AuthUser = Depends(require_student),
) -> dict[str, Any]:
    """Generate flashcards for a concept."""
    name = await _get_name(user)
    result = await coach_service.generate_flashcards(
        user.id,
        name,
        req.concept.strip(),
        count=req.count,
    )

    await artifact_repo.log_agent_message(
        {
            "student_id": user.id,
            "agent": "coach",
            "role": "assistant",
            "content": f"Flashcards on {req.concept}",
            "payload": {
                "session_type": "flashcard",
                "concept": req.concept,
                "count": len(result.get("flashcards", [])),
            },
            "generated_by": result.get("generated_by", "engine"),
        }
    )

    return result


# ===========================================================================
# Study Plan
# ===========================================================================


@router.post("/study-plan", response_model=CoachStudyPlanResponse)
async def coach_study_plan(
    req: CoachStudyPlanRequest,
    user: AuthUser = Depends(require_student),
) -> dict[str, Any]:
    """Create a personalized multi-day study plan."""
    name = await _get_name(user)
    result = await coach_service.create_study_plan(
        user.id,
        name,
        days=req.days,
        minutes_per_day=req.minutes_per_day,
    )

    await artifact_repo.log_agent_message(
        {
            "student_id": user.id,
            "agent": "coach",
            "role": "assistant",
            "content": f"Study plan for {req.days} days",
            "payload": {
                "session_type": "study_plan",
                "days": req.days,
                "total_minutes": result.get("total_minutes", 0),
            },
            "generated_by": result.get("generated_by", "engine"),
        }
    )

    return result


# ===========================================================================
# Whiteboard — step-by-step explanation
# ===========================================================================


@router.post("/whiteboard", response_model=CoachWhiteboardResponse)
async def coach_whiteboard(
    req: CoachWhiteboardRequest,
    user: AuthUser = Depends(require_student),
) -> dict[str, Any]:
    """Generate a step-by-step whiteboard explanation.

    Like a teacher writing on a board — not paragraphs, but clear steps
    with formulas and visual hints.
    """
    name = await _get_name(user)
    result = await coach_service.generate_whiteboard(
        user.id,
        name,
        req.concept.strip(),
        steps=req.steps,
    )

    await artifact_repo.log_agent_message(
        {
            "student_id": user.id,
            "agent": "coach",
            "role": "assistant",
            "content": f"Whiteboard explanation of {req.concept}",
            "payload": {
                "session_type": "whiteboard",
                "concept": req.concept,
                "steps": len(result.get("steps", [])),
            },
            "generated_by": result.get("generated_by", "engine"),
        }
    )

    return result


# ===========================================================================
# History
# ===========================================================================


@router.get("/history", response_model=list[CoachHistoryEntry])
async def coach_history(
    limit: int = 20,
    user: AuthUser = Depends(require_student),
) -> list[dict[str, Any]]:
    """Get the student's Coach interaction history."""
    return await coach_service.get_history(user.id, limit=max(1, min(100, limit)))
