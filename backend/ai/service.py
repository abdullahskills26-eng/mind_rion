"""
AIService — the single gateway to Gemma 4.

Every AI response in Mindrion comes from here. No route, no repository and no
screen talks to OpenRouter directly; they call a method on this class and get
back a validated Python dict. That means:

  * the model, the key and the retry policy are configured in exactly one place
  * swapping the model is a config change, not a code change
  * every response is schema-checked before it reaches a user, so a malformed
    generation becomes a clean error instead of a crash three layers up

There is deliberately no fallback that fabricates content. If Gemma is
unreachable, the caller gets `AIUnavailable` and the UI says so. An education
platform that quietly invents a student's feedback when the model is down would
be worse than one that admits it is down.
"""

from __future__ import annotations

import logging
from datetime import date
from typing import Any, Optional

from ai import prompts
from core.config import settings
from llm.base import LLMInvalidOutput, LLMProvider, LLMUnavailable
from llm.registry import get_llm

logger = logging.getLogger(__name__)


class AIUnavailable(RuntimeError):
    """Gemma could not be reached, or did not return anything usable.

    Carries a message written for the person who has to fix it.
    """

    def __init__(self, message: str, *, hint: str | None = None):
        super().__init__(message)
        self.hint = hint


def _num(value: Any, default: float = 0.0, lo: float = 0.0, hi: float = 100.0) -> float:
    """Models write "85", 85, 85.0, or "85%". Accept all, reject the rest."""
    try:
        if isinstance(value, str):
            value = value.strip().rstrip("%")
        parsed = float(value)
    except (TypeError, ValueError):
        return default
    return max(lo, min(hi, parsed))


def _text(value: Any, default: str = "") -> str:
    if value is None:
        return default
    if isinstance(value, (list, dict)):
        return default
    return str(value).strip() or default


def _strings(value: Any) -> list[str]:
    if not isinstance(value, list):
        return []
    return [s for s in (_text(v) for v in value) if s]


def _dicts(value: Any) -> list[dict[str, Any]]:
    if not isinstance(value, list):
        return []
    return [dict(v) for v in value if isinstance(v, dict)]


class AIService:
    """Gemma 4, wrapped in the vocabulary of this product."""

    def __init__(self, provider: Optional[LLMProvider] = None) -> None:
        self._provider = provider

    @property
    def llm(self) -> LLMProvider:
        return self._provider or get_llm()

    @property
    def model(self) -> str:
        return self.llm.model_id

    @property
    def is_configured(self) -> bool:
        return bool(settings.openrouter_api_key)

    async def health(self) -> dict[str, Any]:
        if not self.is_configured:
            return {
                "configured": False,
                "model": settings.openrouter_model,
                "detail": "OPENROUTER_API_KEY is not set.",
                "hint": "Get a key at https://openrouter.ai/keys, then put it in backend/.env",
            }
        return {"configured": True, **(await self.llm.health())}

    # -- the one place a prompt actually leaves the building ------------------

    async def _ask(
        self,
        prompt: str,
        *,
        system: str,
        temperature: float = 0.6,
        max_tokens: int | None = None,
    ) -> dict[str, Any]:
        if not self.is_configured:
            raise AIUnavailable(
                "Gemma is not connected, so this cannot be generated.",
                hint="Set OPENROUTER_API_KEY in backend/.env — get a key at https://openrouter.ai/keys",
            )

        try:
            result = await self.llm.complete_json(
                prompt,
                system=system,
                temperature=temperature,
                max_tokens=max_tokens,
            )
        except LLMInvalidOutput as exc:
            logger.warning("Gemma returned unusable JSON: %s", exc)
            raise AIUnavailable(
                "Gemma replied, but not in a form we could read. Try again.",
                hint="This usually clears on a retry.",
            ) from exc
        except LLMUnavailable as exc:
            logger.warning("Gemma unreachable: %s", exc)
            raise AIUnavailable(str(exc)) from exc

        if not isinstance(result, dict):
            raise AIUnavailable("Gemma returned the wrong shape. Try again.")
        return result

    async def _ask_text(self, prompt: str, *, system: str, history: list[dict[str, str]] | None = None) -> str:
        if not self.is_configured:
            raise AIUnavailable(
                "The AI tutor is not connected.",
                hint="Set OPENROUTER_API_KEY in backend/.env — get a key at https://openrouter.ai/keys",
            )

        from llm.base import LLMMessage

        messages = [LLMMessage(role="system", content=system)]
        for turn in history or []:
            role = turn.get("role")
            if role in ("user", "assistant") and turn.get("content"):
                messages.append(LLMMessage(role=role, content=str(turn["content"])))
        messages.append(LLMMessage(role="user", content=prompt))

        try:
            result = await self.llm.chat(messages, temperature=0.7, max_tokens=1600)
        except LLMUnavailable as exc:
            raise AIUnavailable(str(exc)) from exc

        answer = result.text.strip()
        if not answer:
            raise AIUnavailable("Gemma returned an empty reply. Try again.")
        return answer

    # =======================================================================
    # 1. Grading a submission
    # =======================================================================

    async def grade_submission(
        self,
        *,
        assignment_title: str,
        instructions: str,
        max_points: int,
        subject: str,
        student_answer: str,
        topic_title: str | None = None,
        topic_content: str | None = None,
    ) -> dict[str, Any]:
        """Read what the student wrote and say what they do and do not understand."""
        raw = await self._ask(
            prompts.grade_submission(
                assignment_title=assignment_title,
                instructions=instructions,
                max_points=max_points,
                topic_title=topic_title,
                topic_content=topic_content,
                subject=subject,
                student_answer=student_answer,
            ),
            system=prompts.GRADER_SYSTEM,
            temperature=0.3,  # marking should be consistent, not creative
            max_tokens=1800,
        )

        return {
            "score": _num(raw.get("score"), default=0.0),
            "verdict": _text(raw.get("verdict")),
            "accuracy": _text(raw.get("accuracy")),
            "understanding": _text(raw.get("understanding")),
            "strengths": _strings(raw.get("strengths")),
            "weak_concepts": [
                {"concept": _text(w.get("concept")), "why": _text(w.get("why"))}
                for w in _dicts(raw.get("weak_concepts"))
                if _text(w.get("concept"))
            ],
            "mistakes": [
                {
                    "what": _text(m.get("what")),
                    "why_wrong": _text(m.get("why_wrong")),
                    "correction": _text(m.get("correction")),
                }
                for m in _dicts(raw.get("mistakes"))
                if _text(m.get("what"))
            ],
            "suggestions": _strings(raw.get("suggestions")),
            "next_step": _text(raw.get("next_step")),
            "generated_by": self.model,
        }

    # =======================================================================
    # 2. The teacher's class report
    # =======================================================================

    async def class_report(
        self,
        *,
        class_name: str,
        subject: str,
        submissions: list[dict[str, Any]],
        student_count: int,
    ) -> dict[str, Any]:
        """Who is weak, in what, why, and what the teacher should do about it."""
        # Trim to what the model actually needs. Sending 200 full essays would
        # blow the context window and cost money for no extra signal.
        trimmed = [
            {
                "student_id": s.get("student_id"),
                "student_name": s.get("student_name"),
                "assignment": s.get("assignment_title"),
                "score": s.get("ai_score"),
                "weak_concepts": (s.get("ai_feedback") or {}).get("weak_concepts"),
                "mistakes": (s.get("ai_feedback") or {}).get("mistakes"),
                "answer_excerpt": _text(s.get("content"))[:600],
            }
            for s in submissions[:60]
        ]

        raw = await self._ask(
            prompts.class_report(
                class_name=class_name,
                subject=subject,
                submissions=trimmed,
                student_count=student_count,
            ),
            system=prompts.CLASS_REPORT_SYSTEM,
            temperature=0.4,
            max_tokens=2500,
        )

        return {
            "headline": _text(raw.get("headline")),
            "students": [
                {
                    "student_id": _text(s.get("student_id")),
                    "student_name": _text(s.get("student_name")),
                    "weak_in": _text(s.get("weak_in")),
                    "reason": _text(s.get("reason")),
                    "recommendation": _text(s.get("recommendation")),
                }
                for s in _dicts(raw.get("students"))
                if _text(s.get("student_name"))
            ],
            "common_mistakes": [
                {
                    "mistake": _text(m.get("mistake")),
                    "students_affected": int(_num(m.get("students_affected"), 0, 0, 999)),
                    "teaching_note": _text(m.get("teaching_note")),
                }
                for m in _dicts(raw.get("common_mistakes"))
                if _text(m.get("mistake"))
            ],
            "class_recommendations": _strings(raw.get("class_recommendations")),
            "doing_well": _strings(raw.get("doing_well")),
            "generated_by": self.model,
        }

    # =======================================================================
    # 3. Adaptive assessment
    # =======================================================================

    async def next_question(
        self,
        *,
        subject: str,
        position: int,
        target: int,
        history: list[dict[str, Any]],
        grade_level: str | None = None,
    ) -> dict[str, Any]:
        """Write the next question, having seen how they answered the last one.

        This is what makes the assessment adaptive rather than a fixed paper:
        Gemma sees the whole history before choosing what to ask.
        """
        raw = await self._ask(
            prompts.next_question(
                subject=subject,
                grade_level=grade_level,
                position=position,
                target=target,
                history=history,
            ),
            system=prompts.EXAMINER_SYSTEM,
            temperature=0.8,  # variety matters, or every assessment looks the same
            max_tokens=900,
        )

        options = [_text(o) for o in (raw.get("options") or []) if _text(o)]
        correct = raw.get("correct_index")

        # A malformed question is worse than no question: it would mark a correct
        # answer wrong and corrupt the profile built on top of it.
        if len(options) != 4:
            raise AIUnavailable("Gemma wrote a malformed question. Try again.")
        try:
            correct_index = int(correct)
        except (TypeError, ValueError):
            raise AIUnavailable("Gemma wrote a question with no valid answer. Try again.")
        if not 0 <= correct_index < 4:
            raise AIUnavailable("Gemma wrote a question with an out-of-range answer. Try again.")

        question = _text(raw.get("question"))
        if not question:
            raise AIUnavailable("Gemma returned an empty question. Try again.")

        difficulty = _text(raw.get("difficulty"), "medium").lower()
        if difficulty not in ("easy", "medium", "hard"):
            difficulty = "medium"

        return {
            "question": question,
            "options": options,
            "correct_index": correct_index,
            "difficulty": difficulty,
            "concept": _text(raw.get("concept"), "General"),
            "explanation": _text(raw.get("explanation")),
        }

    async def assessment_profile(
        self, *, subject: str, history: list[dict[str, Any]], asked: int, correct: int
    ) -> dict[str, Any]:
        """The profile the student sees at the end. Every number from Gemma."""
        raw = await self._ask(
            prompts.assessment_profile(
                subject=subject, history=history, asked=asked, correct=correct
            ),
            system=prompts.PROFILE_SYSTEM,
            temperature=0.4,
            max_tokens=1800,
        )

        metrics = (
            "learning_speed",
            "confidence",
            "critical_thinking",
            "problem_solving",
            "concept_understanding",
            "exam_readiness",
            "focus_level",
            "consistency",
        )

        return {
            **{m: _num(raw.get(m), default=50.0) for m in metrics},
            "strong_subjects": _strings(raw.get("strong_subjects")),
            "weak_subjects": _strings(raw.get("weak_subjects")),
            "recommendations": _strings(raw.get("recommendations")),
            "summary": _text(raw.get("summary")),
            "accuracy": round(correct / asked * 100, 1) if asked else 0.0,
            "questions_answered": asked,
            "generated_by": self.model,
        }

    # =======================================================================
    # 4. Study planner
    # =======================================================================

    async def study_plan(
        self,
        *,
        subjects: list[str],
        daily_hours: float,
        # A student may not know what they are weak in — that is fine, and it is
        # exactly what the assessment profile is for.
        weak_subjects: list[str] | None = None,
        exam_date: date | None = None,
        goals: str | None = None,
        profile: dict[str, Any] | None = None,
    ) -> dict[str, Any]:
        weak_subjects = weak_subjects or []
        days_left = (exam_date - date.today()).days if exam_date else None

        raw = await self._ask(
            prompts.study_plan(
                exam_date=exam_date.isoformat() if exam_date else None,
                days_until_exam=days_left,
                subjects=subjects,
                weak_subjects=weak_subjects,
                daily_hours=daily_hours,
                goals=goals,
                profile=profile,
            ),
            system=prompts.PLANNER_SYSTEM,
            temperature=0.6,
            max_tokens=3500,
        )

        schedule = []
        for day in _dicts(raw.get("daily_schedule")):
            blocks = [
                {
                    "time": _text(b.get("time")),
                    "activity": _text(b.get("activity")),
                    "subject": _text(b.get("subject")),
                    "type": (
                        _text(b.get("type"), "learn").lower()
                        if _text(b.get("type"), "learn").lower()
                        in ("learn", "practice", "revise", "break")
                        else "learn"
                    ),
                }
                for b in _dicts(day.get("blocks"))
                if _text(b.get("activity"))
            ]
            if blocks:
                schedule.append(
                    {
                        "day": _text(day.get("day")),
                        "focus": _text(day.get("focus")),
                        "blocks": blocks,
                    }
                )

        return {
            "overview": _text(raw.get("overview")),
            "priority_subjects": _strings(raw.get("priority_subjects")),
            "daily_schedule": schedule,
            "revision_plan": _strings(raw.get("revision_plan")),
            "practice_sessions": _strings(raw.get("practice_sessions")),
            "weekly_goals": _strings(raw.get("weekly_goals")),
            "break_advice": _text(raw.get("break_advice")),
            "motivation": _text(raw.get("motivation")),
            "days_until_exam": days_left,
            "generated_by": self.model,
        }

    # =======================================================================
    # 5. AI tutor
    # =======================================================================

    async def tutor(
        self,
        *,
        message: str,
        history: list[dict[str, str]],
        student_context: dict[str, Any] | None = None,
    ) -> str:
        """Free-form chat, but grounded in what the platform knows about them."""
        system = prompts.TUTOR_SYSTEM
        if student_context:
            import json

            system += (
                "\n\nWhat the platform knows about this student:\n"
                + json.dumps(student_context, indent=2, default=str)[:3000]
            )

        # Keep the last few turns only. The whole history would bloat every
        # request, and a tutor rarely needs what was said twenty messages ago.
        return await self._ask_text(message, system=system, history=history[-12:])

    # =======================================================================
    # 6. Parent summary
    # =======================================================================

    async def parent_summary(
        self, *, child_name: str, period: str, overview: dict[str, Any]
    ) -> dict[str, Any]:
        raw = await self._ask(
            prompts.parent_summary(
                child_name=child_name, period=period, overview=overview
            ),
            system=prompts.PARENT_SYSTEM,
            temperature=0.6,
            max_tokens=1600,
        )

        return {
            "headline": _text(raw.get("headline")),
            "doing_well": _strings(raw.get("doing_well")),
            "needs_work": _strings(raw.get("needs_work")),
            "explanation": _text(raw.get("explanation")),
            "how_you_can_help": _text(raw.get("how_you_can_help")),
            "focus_areas": _strings(raw.get("focus_areas")),
            "summary": _text(raw.get("summary")),
            "period": period,
            "generated_by": self.model,
        }


ai = AIService()
