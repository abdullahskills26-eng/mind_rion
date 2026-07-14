"""
The Mentor (explains, and runs the AI Classroom) and the Vision agent (reads
handwritten notes).

These two are the agents that most need a real model. Without one:
  * the Mentor still returns something genuinely useful -- the concept's place in
    the knowledge graph, the student's own misconception on it, and real practice
    questions from the bank -- but it cannot write a fresh explanation, and it
    says so plainly rather than faking one.
  * the Vision agent cannot read handwriting at all, and returns an honest
    "no model configured" rather than a fabricated transcription. Inventing what
    a student wrote would be the single worst thing this product could do.
"""

from __future__ import annotations

import base64
import logging
from typing import Any, Optional

from core.config import settings
from db.repositories.learning_repo import question_repo
from llm import prompts
from llm.base import LLMUnavailable
from llm.registry import get_llm

from agents.base import GenerativeAgent

logger = logging.getLogger(__name__)


async def _model_available() -> bool:
    """Check if the LLM provider reports a real model that is installed."""
    try:
        health = await get_llm().health()
        return bool(health.get("reachable") and health.get("model_installed"))
    except Exception:
        return False


class MentorAgent(GenerativeAgent):
    name = "mentor"
    system_prompt = prompts.MENTOR_SYSTEM

    async def run(
        self,
        *,
        concept: str,
        subject: str = "",
        dna: dict[str, Any] | None = None,
        misconceptions: list[dict[str, Any]] | None = None,
        mastery: float | None = None,
    ) -> dict[str, Any]:
        dna = dna or {}
        misconceptions = misconceptions or []

        relevant = [
            m
            for m in misconceptions
            if str(m.get("concept", "")).lower() == concept.lower()
            and m.get("status") == "active"
        ]

        generated = await self._ask_json(
            prompts.explain_concept(
                concept=concept,
                dna={k: v for k, v in dna.items() if isinstance(v, (int, float))},
                misconceptions=[
                    {
                        "concept": m.get("concept"),
                        "wrong_rule": m.get("wrong_rule"),
                        "correction": m.get("correction"),
                    }
                    for m in relevant
                ],
                level=_level(mastery),
            ),
            temperature=0.7,
        )

        if generated and str(generated.get("core_idea") or "").strip():
            return {
                "concept": concept,
                "hook": str(generated.get("hook") or ""),
                "core_idea": str(generated.get("core_idea") or ""),
                "worked_example": str(generated.get("worked_example") or ""),
                "common_trap": str(generated.get("common_trap") or ""),
                "check_questions": _clean_questions(generated.get("check_questions")),
                "generated_by": self.model_tag,
            }

        return await self._without_model(concept, subject, relevant, mastery)

    async def _without_model(
        self,
        concept: str,
        subject: str,
        misconceptions: list[dict[str, Any]],
        mastery: float | None,
    ) -> dict[str, Any]:
        """No model response: give them what we genuinely have, and admit what we do not."""
        practice = await question_repo.by_topics(
            subject=subject or None, topics=[concept], limit=3
        )

        trap = ""
        if misconceptions:
            top = misconceptions[0]
            trap = (
                f"You are currently applying this rule: \"{top.get('wrong_rule')}\". "
                f"{top.get('correction') or 'It does not hold — find the case where it breaks.'}"
            )

        core = (
            f"You are at {int(mastery * 100)}% mastery on {concept}."
            if mastery is not None
            else f"{concept} has not been assessed yet."
        )

        # Check if the model is actually installed — if so, the fallback was a timeout, not missing model.
        model_ok = await _model_available()

        note = (
            "Gemma 4 is warming up — the first inference can take a minute as the model loads. "
            "Here is what I know about you on this concept while you wait."
            if model_ok
            else (
                "No language model is configured. Set LLM_PROVIDER=ollama in backend/.env "
                "and ensure Ollama is running with gemma4:12b installed."
            )
        )

        return {
            "concept": concept,
            "hook": "",
            "core_idea": core,
            "worked_example": "",
            "common_trap": trap,
            "check_questions": [
                {
                    "text": q.get("text"),
                    "options": q.get("options") or [],
                    "correct_index": int(q.get("correct_index") or 0),
                    "explanation": q.get("explanation") or "",
                }
                for q in practice
            ],
            "generated_by": "engine",
            "note": note,
        }


class ClassroomAgent(GenerativeAgent):
    """The AI Classroom: a teacher, a classmate who asks what you're afraid to."""

    name = "mentor"
    system_prompt = prompts.MENTOR_SYSTEM

    async def run(
        self, *, topic: str, dna: dict[str, Any] | None = None, minutes: int = 10
    ) -> dict[str, Any]:
        dna = dna or {}

        generated = await self._ask_json(
            prompts.classroom_simulation(
                topic=topic,
                dna={k: v for k, v in dna.items() if isinstance(v, (int, float))},
                minutes=minutes,
            ),
            temperature=0.85,
            max_tokens=3000,
        )

        turns = generated.get("turns") if generated else None
        if isinstance(turns, list) and turns:
            return {
                "topic": topic,
                "turns": [
                    {
                        "speaker": (
                            str(t.get("speaker"))
                            if str(t.get("speaker")) in ("teacher", "classmate")
                            else "teacher"
                        ),
                        "text": str(t.get("text") or ""),
                        "pause_for_student": bool(t.get("pause_for_student")),
                    }
                    for t in turns
                    if isinstance(t, dict) and str(t.get("text") or "").strip()
                ],
                "mini_quiz": _clean_questions(generated.get("mini_quiz")),
                "takeaway": str(generated.get("takeaway") or ""),
                "generated_by": self.model_tag,
            }

        # Check if the model is actually installed
        model_ok = await _model_available()
        note = (
            "Gemma 4 is warming up — the first request can take a minute. "
            "Please try your classroom request again in a few moments."
            if model_ok
            else (
                "The AI Classroom needs a language model to run. "
                "Set LLM_PROVIDER=ollama and ensure Ollama is running with gemma4:12b installed."
            )
        )

        return {
            "topic": topic,
            "turns": [],
            "mini_quiz": [],
            "takeaway": "",
            "generated_by": "engine",
            "note": note,
        }


class VisionAgent(GenerativeAgent):
    """Reads a photo of handwritten notes.

    Gemma 4 is natively multimodal, so the image goes straight to the model --
    there is no separate OCR step to lose information before the reasoning starts.
    """

    name = "mentor"
    system_prompt = prompts.MENTOR_SYSTEM

    async def run(
        self,
        *,
        image_bytes: bytes,
        subject: str = "General",
        misconceptions: list[dict[str, Any]] | None = None,
    ) -> dict[str, Any]:
        encoded = base64.b64encode(image_bytes).decode()

        try:
            generated = await self._ask_json(
                prompts.analyse_notes(
                    subject=subject,
                    misconceptions=[
                        {
                            "concept": m.get("concept"),
                            "wrong_rule": m.get("wrong_rule"),
                        }
                        for m in (misconceptions or [])
                    ],
                ),
                images=[encoded],
                temperature=0.4,
                max_tokens=3000,
            )
        except LLMUnavailable:
            generated = None

        if not generated or not str(generated.get("transcription") or "").strip():
            return {
                "status": "failed",
                "transcription": "",
                "concepts_covered": [],
                "errors_found": [],
                "misconception_signals": [],
                "improved_notes": "",
                "flashcards": [],
                "generated_by": "engine",
                "note": (
                    "Reading handwriting requires a vision model, and guessing at what a student "
                    "wrote would be worse than useless. Connect Gemma 4 — it is multimodal, so it "
                    "reads the page directly. Set LLM_PROVIDER=ollama and GEMMA_MODEL=gemma4:12b."
                ),
            }

        return {
            "status": "analysed",
            "transcription": str(generated.get("transcription") or ""),
            "concepts_covered": _string_list(generated.get("concepts_covered")),
            "errors_found": [
                {
                    "what_they_wrote": str(e.get("what_they_wrote") or ""),
                    "why_it_is_wrong": str(e.get("why_it_is_wrong") or ""),
                    "correction": str(e.get("correction") or ""),
                    "confidence": _as_float(e.get("confidence")),
                }
                for e in (generated.get("errors_found") or [])
                if isinstance(e, dict)
            ],
            "misconception_signals": _string_list(generated.get("misconception_signals")),
            "improved_notes": str(generated.get("improved_notes") or ""),
            "flashcards": [
                {"front": str(c.get("front") or ""), "back": str(c.get("back") or "")}
                for c in (generated.get("flashcards") or [])
                if isinstance(c, dict) and str(c.get("front") or "").strip()
            ],
            "generated_by": self.model_tag,
        }


# ---------------------------------------------------------------------------


def _level(mastery: Optional[float]) -> str:
    if mastery is None:
        return "unknown — assume no prior exposure and build from the ground up"
    if mastery < 0.3:
        return "beginner — they are lost here, start from the intuition"
    if mastery < 0.6:
        return "shaky — they have seen it but it has not stuck"
    if mastery < 0.8:
        return "competent — go straight to the subtle cases, do not re-teach the basics"
    return "strong — only the edge cases are worth their time"


def _clean_questions(raw: Any) -> list[dict[str, Any]]:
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
        out.append(
            {
                "text": text,
                "options": [str(o) for o in options],
                "correct_index": correct,
                "explanation": str(item.get("explanation") or ""),
            }
        )
    return out


def _string_list(raw: Any) -> list[str]:
    if not isinstance(raw, list):
        return []
    return [str(item) for item in raw if str(item).strip()]


def _as_float(value: Any, default: float = 0.5) -> float:
    try:
        return float(value)
    except (TypeError, ValueError):
        return default


mentor = MentorAgent()
classroom = ClassroomAgent()
vision = VisionAgent()