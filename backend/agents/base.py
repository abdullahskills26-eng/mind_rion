"""
The agent contract.

Every agent runs the same two-track pattern:

    1. Ask the model. If it answers with usable JSON, use it.
    2. If the model is missing, cold, slow or incoherent, fall back to a
       deterministic path.

The fallback is not a canned response. It computes from the same student rows
the model would have been given -- the question bank filtered by measured weak
concepts, the time-allocation algorithm, the forgetting curve. That is why the
product works end to end with no model installed, and why turning the model on
upgrades the *reasoning* rather than switching the features on.

Every result carries `generated_by` so the UI can always be honest about which
track produced it.
"""

from __future__ import annotations

import logging
import inspect
import asyncio
from abc import ABC, abstractmethod
from typing import Any, Optional

from core.config import settings
from llm.base import LLMProvider, LLMUnavailable
from llm.registry import get_llm

logger = logging.getLogger(__name__)


class Agent(ABC):
    """One specialist. Named, so the UI can show which agent spoke."""

    name: str = "agent"
    system_prompt: str = ""

    def __init__(self, provider: Optional[LLMProvider] = None) -> None:
        self._provider = provider

    def __getattribute__(self, name: str):
        """Attach origin metadata to every public specialist result.

        The agents have different public entry points (`run`, `insights`, and
        `lesson_plan`). Centralising this prevents a new fallback branch from
        accidentally omitting the UI's origin badge.
        """
        value = super().__getattribute__(name)
        if name not in {"run", "insights", "lesson_plan"} or not inspect.ismethod(value):
            return value

        async def with_origin(*args: Any, **kwargs: Any) -> Any:
            result = await value(*args, **kwargs)
            if not isinstance(result, dict):
                return result
            payload = dict(result)
            origin = str(payload.get("generated_by") or "engine")
            payload.setdefault("badge", "engine" if origin == "engine" else "model")
            return payload

        return with_origin

    @property
    def llm(self) -> LLMProvider:
        return self._provider or get_llm()

    @property
    def model_tag(self) -> str:
        provider = self.llm
        if provider.name == "heuristic":
            return "engine"
        return f"{provider.name}:{provider.model_id}"

    async def _ask_json(
        self,
        prompt: str,
        *,
        images: list[str] | None = None,
        temperature: float | None = None,
        max_tokens: int | None = None,
        timeout: float | None = None,
    ) -> Optional[dict[str, Any]]:
        """Ask the model for JSON. Returns None when the deterministic path should run."""
        timeout_val = timeout if timeout is not None else settings.llm_timeout_seconds
        try:
            result = await asyncio.wait_for(
                self.llm.complete_json(
                    prompt,
                    system=self.system_prompt,
                    images=images,
                    temperature=temperature,
                    max_tokens=max_tokens,
                ),
                timeout=timeout_val,
            )
        except (LLMUnavailable, asyncio.TimeoutError) as exc:
            if not settings.llm_fallback_to_heuristic:
                raise
            reason = "timeout" if isinstance(exc, asyncio.TimeoutError) else str(exc)
            logger.info(
                "[%s] model unavailable or timed out (%s); using the deterministic engine",
                self.name,
                reason,
            )
            return None

        if not isinstance(result, dict):
            logger.warning("[%s] model returned %s, not an object", self.name, type(result).__name__)
            return None
        return result


class GenerativeAgent(Agent, ABC):
    """An agent that produces an artefact, with a computed fallback."""

    @abstractmethod
    async def run(self, **kwargs: Any) -> dict[str, Any]: ...
