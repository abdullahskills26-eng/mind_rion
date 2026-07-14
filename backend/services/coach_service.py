"""
Coach Module — the orchestration layer that drives MindRion's flagship AI Coach experience.

This service sits between the Coach API routes and the LLM agents. It:
1. Loads the full student context (twin, mastery, misconceptions, forecasts, history)
2. Builds a rich prompt with all that context
3. Calls the LLM (with deterministic fallback)
4. Returns structured JSON that the frontend renders into beautiful UI components
5. Updates the Digital Twin based on the interaction
"""

from __future__ import annotations

import logging
from datetime import datetime, timezone
from typing import Any, Optional

from core.config import settings
from db.repositories.learning_repo import artifact_repo
from db.supabase_client import SupabaseError
from llm import prompts
from llm.base import LLMUnavailable
from llm.registry import get_llm
from services import twin as twin_service
from services.twin import load_context

logger = logging.getLogger(__name__)


async def _model_available() -> bool:
    """Check if the LLM provider reports a real model that is installed."""
    try:
        health = await get_llm().health()
        return bool(health.get("reachable") and health.get("model_installed"))
    except Exception:
        return False


def _time_of_day() -> str:
    hour = datetime.now(timezone.utc).hour
    if hour < 12:
        return "morning"
    if hour < 18:
        return "afternoon"
    return "evening"


def _greeting_for_time(name: str) -> str:
    hour = datetime.now(timezone.utc).hour
    if hour < 12:
        return f"Good morning, {name}"
    if hour < 18:
        return f"Good afternoon, {name}"
    return f"Good evening, {name}"


# ===========================================================================
# Dashboard
# ===========================================================================


async def get_dashboard(
    student_id: str,
    name: str,
) -> dict[str, Any]:
    """Build the complete Coach dashboard response.

    The student never sees an empty chat — they immediately see a personalized
    dashboard with recommendations, twin summary, weak/strong concepts, and AI insight.
    """
    context = await load_context(student_id)

    # Default response (deterministic engine fallback)
    default = _dashboard_default(context, name)

    model_ok = await _model_available()
    if not model_ok:
        return default

    dna = context.dna
    mastery_rows = context.mastery
    weak_concepts = [r for r in mastery_rows if float(r.get("mastery", 0.5)) < settings.weakness_threshold]
    strong_concepts = [r for r in mastery_rows if float(r.get("mastery", 0.5)) >= settings.mastery_threshold]

    try:
        prompt = prompts.coach_dashboard(
            name=name.split()[0],
            dna={k: v for k, v in dna.items() if isinstance(v, (int, float))},
            weak_concepts=[{"concept": r["concept"], "mastery": r["mastery"]} for r in weak_concepts[:5]],
            strong_concepts=[{"concept": r["concept"], "mastery": r["mastery"]} for r in strong_concepts[:5]],
            forecasts=[{"concept": f.concept, "urgency": f.urgency} for f in context.forecasts[:8]],
            misconceptions=[{"concept": m.get("concept"), "wrong_rule": m.get("wrong_rule")} for m in context.misconceptions[:5]],
            recent_sessions=context.sessions[:5],
            recent_attempts=context.attempts[:3],
            time_of_day=_time_of_day(),
        )

        generated = await get_llm().complete_json(
            prompt,
            system=prompts.COACH_SYSTEM,
            temperature=0.7,
            max_tokens=1500,
        )

        if generated and isinstance(generated, dict):
            return _merge_dashboard(generated, context, name)

    except (LLMUnavailable, Exception) as e:
        logger.warning("Coach dashboard LLM call failed: %s", e)

    return default


def _dashboard_default(context: twin_service.TwinContext, name: str) -> dict[str, Any]:
    """Deterministic dashboard when the model is unavailable."""
    dna = context.dna
    forecasts = context.forecasts
    mastery_rows = context.mastery
    misconceptions = context.misconceptions

    weak_concepts = [r for r in mastery_rows if float(r.get("mastery", 0.5)) < settings.weakness_threshold]
    strong_concepts = [r for r in mastery_rows if float(r.get("mastery", 0.5)) >= settings.mastery_threshold]
    critical = [f for f in forecasts if f.urgency == "critical"]

    recommended_topic = ""
    reasoning = ""
    if critical:
        recommended_topic = critical[0].concept
        reasoning = (
            f"{critical[0].concept} is predicted to be forgotten soon "
            f"(retention: {int(critical[0].retention_now * 100)}%). "
            f"Reviewing it now prevents memory decay."
        )
    elif weak_concepts:
        recommended_topic = weak_concepts[0]["concept"]
        reasoning = (
            f"Your mastery of {weak_concepts[0]['concept']} is at "
            f"{int(float(weak_concepts[0]['mastery']) * 100)}%. "
            f"This is your weakest area."
        )
    elif strong_concepts:
        recommended_topic = strong_concepts[0]["concept"]
        reasoning = f"You're doing well in {strong_concepts[0]['concept']}. Let's reinforce it."
    else:
        recommended_topic = "Getting Started"
        reasoning = "Take a baseline assessment so I can personalize your learning."

    confidence = float(dna.get("confidence", 0.5))
    memory = float(dna.get("memory_retention", 0.5))
    knowledge = float(dna.get("learning_speed", 0.5))
    consistency = float(dna.get("consistency", 0.5))

    first_name = name.split()[0]
    greeting = _greeting_for_time(first_name)

    msg = f"{greeting}. Welcome back.\n\n"
    if critical:
        msg += (
            f"I've analyzed your learning activity. {len(critical)} concept{' is' if len(critical) == 1 else 's are'} "
            f"at risk of being forgotten. Today's highest priority is {recommended_topic}."
        )
    elif weak_concepts:
        msg += (
            f"I reviewed your recent results. Your weakest area is {recommended_topic} "
            f"at {int(float(weak_concepts[0]['mastery']) * 100)}% mastery. Let's strengthen it."
        )
    else:
        msg += "Ready for today's session? Your learning profile is looking solid — let's keep building on it."

    return {
        "coach_message": msg,
        "reasoning": reasoning,
        "recommended_topic": recommended_topic,
        "estimated_time": 25 if weak_concepts else 15,
        "difficulty": "Medium",
        "confidence_change": int((1.0 - confidence) * 30),
        "memory_prediction": {
            "current": int(memory * 100),
            "after_session": min(100, int(memory * 100) + 12),
        },
        "actions": [
            {"label": "Start Lesson", "icon": "school", "description": f"Begin a lesson on {recommended_topic}"},
            {"label": "Practice", "icon": "quiz", "description": "Adaptive practice questions"},
            {"label": "Dream Exam", "icon": "auto_awesome", "description": "Create a personalized exam"},
            {"label": "Flashcards", "icon": "style", "description": "Generate flashcards"},
            {"label": "Whiteboard", "icon": "draw", "description": "Step-by-step whiteboard explanation"},
            {"label": "Study Plan", "icon": "calendar_month", "description": "Create a study plan"},
            {"label": "Ask Coach", "icon": "chat", "description": "Ask me anything about your studies"},
        ],
        "digital_twin_updates": {
            "confidence": int(confidence * 100),
            "knowledge_growth": min(100, int(knowledge * 100) + 5),
        },
        "generated_by": "engine",
        "note": "Model is warming up. Here is what your data suggests in the meantime."
    }


def _merge_dashboard(
    generated: dict[str, Any],
    context: twin_service.TwinContext,
    name: str,
) -> dict[str, Any]:
    """Merge LLM output with real data for robustness."""
    default = _dashboard_default(context, name)
    dna = context.dna

    confidence = float(dna.get("confidence", 0.5))
    memory = float(dna.get("memory_retention", 0.5))
    knowledge = float(dna.get("learning_speed", 0.5))

    return {
        "coach_message": generated.get("coach_message", default["coach_message"]),
        "reasoning": generated.get("reasoning", default["reasoning"]),
        "recommended_topic": generated.get("recommended_topic", default["recommended_topic"]),
        "estimated_time": int(generated.get("estimated_time", default["estimated_time"])),
        "difficulty": generated.get("difficulty", default["difficulty"]),
        "confidence_change": int(generated.get("confidence_change", default["confidence_change"])),
        "memory_prediction": generated.get("memory_prediction", default["memory_prediction"]),
        "actions": generated.get("actions", default["actions"]),
        "digital_twin_updates": generated.get("digital_twin_updates", {
            "confidence": int(confidence * 100),
            "knowledge_growth": min(100, int(knowledge * 100) + 5),
        }),
        "generated_by": "openrouter",
        "note": "",
    }


# ===========================================================================
# Chat
# ===========================================================================


async def chat(
    student_id: str,
    name: str,
    message: str,
    concept: Optional[str] = None,
) -> dict[str, Any]:
    """Handle a student message to the Coach — always context-aware, never generic."""
    context = await load_context(student_id)

    default = _chat_default(context, name, message, concept)

    model_ok = await _model_available()
    if not model_ok:
        return default

    dna = context.dna
    mastery_rows = context.mastery

    # Load recent conversation history
    history = await artifact_repo.agent_history(student_id, "coach", limit=10)
    conversation_history = [
        {
            "role": entry.get("role", "user"),
            "content": entry.get("content", ""),
        }
        for entry in history[-10:]
    ]

    weak_concepts = [r for r in mastery_rows if float(r.get("mastery", 0.5)) < settings.weakness_threshold]
    strong_concepts = [r for r in mastery_rows if float(r.get("mastery", 0.5)) >= settings.mastery_threshold]

    try:
        prompt = prompts.coach_chat(
            name=name.split()[0],
            message=message,
            dna={k: v for k, v in dna.items() if isinstance(v, (int, float))},
            weak_concepts=[{"concept": r["concept"], "mastery": r["mastery"]} for r in weak_concepts[:5]],
            strong_concepts=[{"concept": r["concept"]} for r in strong_concepts[:5]],
            forecasts=[{"concept": f.concept, "urgency": f.urgency} for f in context.forecasts[:8]],
            misconceptions=[{"concept": m.get("concept"), "wrong_rule": m.get("wrong_rule")} for m in context.misconceptions[:5]],
            conversation_history=conversation_history,
            concept_context=concept,
        )

        generated = await get_llm().complete_json(
            prompt,
            system=prompts.COACH_SYSTEM,
            temperature=0.75,
            max_tokens=1200,
        )

        if generated and isinstance(generated, dict):
            return _merge_chat(generated, context, name)

    except (LLMUnavailable, Exception) as e:
        logger.warning("Coach chat LLM call failed: %s", e)

    return default


def _chat_default(
    context: twin_service.TwinContext,
    name: str,
    message: str,
    concept: Optional[str],
) -> dict[str, Any]:
    """Deterministic chat response."""
    dna = context.dna
    confidence = float(dna.get("confidence", 0.5))
    knowledge = float(dna.get("learning_speed", 0.5))
    first_name = name.split()[0]

    msg = (
        f"I understand you're asking about {'this' if concept else 'your studies'}, {first_name}. "
        f"Based on your learning profile, I can see you're making progress. "
        f"Would you like me to explain a concept, practice some questions, or create a study plan?"
    )

    return {
        "coach_message": msg,
        "reasoning": "Deterministic response while the model prepares.",
        "insight": f"Your confidence is at {int(confidence * 100)}% and your knowledge growth is at {int(knowledge * 100)}%.",
        "actions": [
            {"label": "Explain Concept", "icon": "lightbulb", "description": "Get a detailed explanation"},
            {"label": "Practice", "icon": "quiz", "description": "Practice questions"},
            {"label": "Ask Again", "icon": "chat", "description": "Ask something else"},
        ],
        "concept": concept,
        "difficulty_adjustment": "same",
        "digital_twin_updates": {
            "confidence": int(confidence * 100),
            "knowledge_growth": int(knowledge * 100),
        },
        "generated_by": "engine",
        "note": "Model is warming up.",
    }


def _merge_chat(
    generated: dict[str, Any],
    context: twin_service.TwinContext,
    name: str,
) -> dict[str, Any]:
    """Merge LLM chat output with defaults."""
    default = _chat_default(context, name, generated.get("message", ""), generated.get("concept"))
    dna = context.dna

    return {
        "coach_message": generated.get("coach_message", default["coach_message"]),
        "reasoning": generated.get("reasoning", default["reasoning"]),
        "insight": generated.get("insight", default["insight"]),
        "actions": generated.get("actions", default["actions"]),
        "concept": generated.get("concept", default["concept"]),
        "difficulty_adjustment": generated.get("difficulty_adjustment", default["difficulty_adjustment"]),
        "digital_twin_updates": generated.get("digital_twin_updates", {
            "confidence": int(float(dna.get("confidence", 0.5)) * 100),
            "knowledge_growth": int(float(dna.get("learning_speed", 0.5)) * 100),
        }),
        "generated_by": "openrouter",
        "note": "",
    }


# ===========================================================================
# AI Classroom (structured lesson)
# ===========================================================================


async def start_lesson(
    student_id: str,
    name: str,
    topic: str,
    minutes: int = 15,
) -> dict[str, Any]:
    """Launch a complete AI Classroom structured lesson."""
    context = await load_context(student_id)
    dna = context.dna
    mastery_rows = context.mastery
    misconceptions = context.misconceptions

    weak_concepts = [r["concept"] for r in mastery_rows if float(r.get("mastery", 0.5)) < settings.weakness_threshold]
    first_name = name.split()[0]

    # Default lesson
    default = {
        "topic": topic,
        "introduction": f"Welcome to today's lesson on {topic}, {first_name}. Let's explore this together.",
        "real_world_example": "",
        "visual_explanation": "",
        "turns": [
            {"speaker": "teacher", "text": f"Today we're going to learn about {topic}. Let's start with what you already know.", "visual": ""},
            {"speaker": "teacher", "text": f"Here's the key idea behind {topic}...", "visual": ""},
        ],
        "questions": [],
        "summary": f"Today we covered {topic}. The key takeaway is to practice this concept regularly.",
        "flashcards": [{"front": f"What is {topic}?", "back": f"Review your notes on {topic} for the full explanation."}],
        "dream_exam_recommendation": f"Test yourself on {topic} to solidify your understanding.",
        "digital_twin_updates": {
            "confidence": int(float(dna.get("confidence", 0.5)) * 100),
            "memory_retention": int(float(dna.get("memory_retention", 0.5)) * 100),
            "knowledge_growth": min(100, int(float(dna.get("learning_speed", 0.5)) * 100) + 8),
        },
        "generated_by": "engine",
        "note": "",
    }

    model_ok = await _model_available()
    if not model_ok:
        return default

    try:
        prompt = prompts.coach_lesson(
            topic=topic,
            name=first_name,
            dna={k: v for k, v in dna.items() if isinstance(v, (int, float))},
            weaknesses=weak_concepts[:5],
            misconceptions=[{"concept": m.get("concept"), "wrong_rule": m.get("wrong_rule")} for m in misconceptions[:5]],
            minutes=minutes,
        )

        generated = await get_llm().complete_json(
            prompt,
            system=prompts.COACH_SYSTEM,
            temperature=0.8,
            max_tokens=3000,
        )

        if generated and isinstance(generated, dict):
            return {
                "topic": generated.get("topic", topic),
                "introduction": generated.get("introduction", default["introduction"]),
                "real_world_example": generated.get("real_world_example", default["real_world_example"]),
                "visual_explanation": generated.get("visual_explanation", default["visual_explanation"]),
                "turns": generated.get("turns", default["turns"]),
                "questions": _clean_lesson_questions(generated.get("questions", [])),
                "summary": generated.get("summary", default["summary"]),
                "flashcards": generated.get("flashcards", default["flashcards"]),
                "dream_exam_recommendation": generated.get("dream_exam_recommendation", default["dream_exam_recommendation"]),
                "digital_twin_updates": generated.get("digital_twin_updates", default["digital_twin_updates"]),
                "generated_by": "openrouter",
                "note": "",
            }
    except (LLMUnavailable, Exception) as e:
        logger.warning("Coach lesson LLM call failed: %s", e)

    return default


# ===========================================================================
# Practice Questions
# ===========================================================================


async def generate_practice(
    student_id: str,
    name: str,
    concept: str,
    difficulty: str = "auto",
    count: int = 5,
) -> dict[str, Any]:
    """Generate adaptive practice questions for a concept."""
    context = await load_context(student_id)
    dna = context.dna
    misconceptions = context.misconceptions
    first_name = name.split()[0]

    # Resolve 'auto' difficulty based on student profile
    if difficulty == "auto":
        mastery_avg = sum(float(r.get("mastery", 0.5)) for r in context.mastery) / max(1, len(context.mastery))
        difficulty = "medium" if mastery_avg < 0.6 else "hard"

    default = {
        "concept": concept,
        "questions": [],
        "difficulty": difficulty,
        "generated_by": "engine",
        "note": "Practice questions are being prepared. Please try again in a moment.",
    }

    model_ok = await _model_available()
    if not model_ok:
        return default

    try:
        prompt = prompts.coach_practice(
            concept=concept,
            name=first_name,
            dna={k: v for k, v in dna.items() if isinstance(v, (int, float))},
            misconceptions=[{"concept": m.get("concept"), "wrong_rule": m.get("wrong_rule")} for m in misconceptions[:5]],
            difficulty=difficulty,
            count=count,
        )

        generated = await get_llm().complete_json(
            prompt,
            system=prompts.COACH_SYSTEM,
            temperature=0.7,
            max_tokens=2000,
        )

        if generated and isinstance(generated, dict):
            return {
                "concept": concept,
                "questions": _clean_lesson_questions(generated.get("questions", [])),
                "difficulty": generated.get("difficulty", difficulty),
                "generated_by": "openrouter",
                "note": "",
            }
    except (LLMUnavailable, Exception) as e:
        logger.warning("Coach practice LLM call failed: %s", e)

    return default


# ===========================================================================
# Flashcards
# ===========================================================================


async def generate_flashcards(
    student_id: str,
    name: str,
    concept: str,
    count: int = 5,
) -> dict[str, Any]:
    """Generate flashcards for a concept."""
    context = await load_context(student_id)
    dna = context.dna
    first_name = name.split()[0]

    default = {
        "concept": concept,
        "flashcards": [
            {"front": f"What is {concept}?", "back": f"A key concept in your curriculum."},
            {"front": f"How is {concept} applied?", "back": f"Practice questions on {concept} will help you understand its applications."},
            {"front": f"What are common mistakes in {concept}?", "back": f"Review the practice problems to identify common pitfalls."},
        ],
        "generated_by": "engine",
        "note": "",
    }

    model_ok = await _model_available()
    if not model_ok:
        return default

    try:
        prompt = prompts.coach_flashcards(
            concept=concept,
            name=first_name,
            dna={k: v for k, v in dna.items() if isinstance(v, (int, float))},
            count=count,
        )

        generated = await get_llm().complete_json(
            prompt,
            system=prompts.COACH_SYSTEM,
            temperature=0.6,
            max_tokens=1500,
        )

        if generated and isinstance(generated, dict):
            return {
                "concept": concept,
                "flashcards": generated.get("flashcards", default["flashcards"]),
                "generated_by": "openrouter",
                "note": "",
            }
    except (LLMUnavailable, Exception) as e:
        logger.warning("Coach flashcards LLM call failed: %s", e)

    return default


# ===========================================================================
# Study Plan
# ===========================================================================


async def create_study_plan(
    student_id: str,
    name: str,
    days: int = 7,
    minutes_per_day: int = 30,
) -> dict[str, Any]:
    """Generate a multi-day personalized study plan."""
    context = await load_context(student_id)
    dna = context.dna
    mastery_rows = context.mastery
    forecasts = context.forecasts
    misconceptions = context.misconceptions
    first_name = name.split()[0]

    weak_concepts = [r for r in mastery_rows if float(r.get("mastery", 0.5)) < settings.weakness_threshold]
    strong_concepts = [r for r in mastery_rows if float(r.get("mastery", 0.5)) >= settings.mastery_threshold]

    default = {
        "headline": f"A {days}-day plan to strengthen your understanding.",
        "days": [
            {
                "day": d + 1,
                "focus": "Review and practice" if d == 0 else f"Continue building on day {d}",
                "activities": [
                    "Review weak concepts from previous sessions",
                    "Practice 5-10 questions on current focus area",
                    "Review flashcards",
                ],
                "estimated_minutes": minutes_per_day,
            }
            for d in range(days)
        ],
        "total_minutes": days * minutes_per_day,
        "generated_by": "engine",
        "note": "",
    }

    model_ok = await _model_available()
    if not model_ok:
        return default

    try:
        prompt = prompts.coach_study_plan(
            name=first_name,
            dna={k: v for k, v in dna.items() if isinstance(v, (int, float))},
            weak_concepts=[{"concept": r["concept"], "mastery": r["mastery"]} for r in weak_concepts[:8]],
            strong_concepts=[{"concept": r["concept"]} for r in strong_concepts[:5]],
            forecasts=[{"concept": f.concept, "urgency": f.urgency} for f in forecasts[:8]],
            misconceptions=[{"concept": m.get("concept"), "wrong_rule": m.get("wrong_rule")} for m in misconceptions[:5]],
            days=days,
            minutes_per_day=minutes_per_day,
        )

        generated = await get_llm().complete_json(
            prompt,
            system=prompts.COACH_SYSTEM,
            temperature=0.7,
            max_tokens=2500,
        )

        if generated and isinstance(generated, dict):
            return {
                "headline": generated.get("headline", default["headline"]),
                "days": generated.get("days", default["days"]),
                "total_minutes": sum(d.get("estimated_minutes", minutes_per_day) for d in generated.get("days", default["days"])),
                "generated_by": "openrouter",
                "note": "",
            }
    except (LLMUnavailable, Exception) as e:
        logger.warning("Coach study plan LLM call failed: %s", e)

    return default


# ===========================================================================
# Whiteboard
# ===========================================================================


async def generate_whiteboard(
    student_id: str,
    name: str,
    concept: str,
    steps: int = 5,
) -> dict[str, Any]:
    """Generate a step-by-step whiteboard explanation."""
    context = await load_context(student_id)
    dna = context.dna
    misconceptions = context.misconceptions
    first_name = name.split()[0]

    default = {
        "concept": concept,
        "title": f"Understanding {concept}",
        "steps": [
            {
                "step": i + 1,
                "title": f"Step {i + 1}" if i == 0 else f"Next: Building on Step {i}",
                "content": f"Let's break down {concept} step by step.",
                "formula": "",
                "visual_hint": f"Imagine you are drawing this on a whiteboard for {first_name}.",
            }
            for i in range(min(steps, 3))
        ],
        "summary": f"We've covered the key aspects of {concept}. Practice makes perfect!",
        "generated_by": "engine",
        "note": "",
    }

    model_ok = await _model_available()
    if not model_ok:
        return default

    try:
        prompt = prompts.coach_whiteboard(
            concept=concept,
            name=first_name,
            dna={k: v for k, v in dna.items() if isinstance(v, (int, float))},
            misconceptions=[{"concept": m.get("concept"), "wrong_rule": m.get("wrong_rule")} for m in misconceptions[:5]],
            steps=steps,
        )

        generated = await get_llm().complete_json(
            prompt,
            system=prompts.COACH_SYSTEM,
            temperature=0.7,
            max_tokens=2500,
        )

        if generated and isinstance(generated, dict):
            return {
                "concept": concept,
                "title": generated.get("title", default["title"]),
                "steps": generated.get("steps", default["steps"]),
                "summary": generated.get("summary", default["summary"]),
                "generated_by": "openrouter",
                "note": "",
            }
    except (LLMUnavailable, Exception) as e:
        logger.warning("Coach whiteboard LLM call failed: %s", e)

    return default


# ===========================================================================
# History
# ===========================================================================


async def get_history(
    student_id: str,
    limit: int = 20,
) -> list[dict[str, Any]]:
    """Get the student's Coach interaction history."""
    try:
        messages = await artifact_repo.agent_history(student_id, "coach", limit=limit)
        entries = []
        for m in messages:
            payload = m.get("payload") or {}
            entries.append({
                "id": m.get("id", ""),
                "session_type": payload.get("session_type", "chat"),
                "concept": payload.get("concept", ""),
                "timestamp": m.get("created_at", ""),
                "summary": (m.get("content", "") or "")[:120],
                "generated_by": m.get("generated_by", "engine"),
            })
        return entries
    except SupabaseError:
        return []


# ===========================================================================
# Helpers
# ===========================================================================


def _clean_lesson_questions(raw: Any) -> list[dict[str, Any]]:
    """Validate and clean lesson questions."""
    if not isinstance(raw, list):
        return []
    out: list[dict[str, Any]] = []
    for item in raw:
        if not isinstance(item, dict):
            continue
        options = item.get("options")
        correct = item.get("correct_index")
        if not isinstance(options, list) or len(options) < 2:
            continue
        if not isinstance(correct, int) or not 0 <= correct < len(options):
            continue
        text = str(item.get("text") or "").strip()
        if not text:
            continue
        out.append({
            "text": text,
            "options": [str(o) for o in options],
            "correct_index": correct,
            "feedback": str(item.get("feedback", item.get("explanation", ""))),
        })
    return out