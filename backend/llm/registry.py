"""
Provider selection.

One place decides which model backend is live, based on LLM_PROVIDER. Agents ask
the registry for a provider and never import a concrete one.
"""

from __future__ import annotations

import logging
from typing import Any, Optional

from core.config import settings
from llm.base import LLMMessage, LLMProvider, LLMResult, LLMUnavailable

logger = logging.getLogger(__name__)

_provider: Optional[LLMProvider] = None


class NoModelProvider(LLMProvider):
    """Stands in when no model is configured.

    It always raises, which pushes every agent onto its deterministic path. That
    path is not a pile of canned strings -- it computes from the student's real
    quiz history, mastery scores and the question bank. The app is fully usable
    with zero models installed; Gemma 4 upgrades the reasoning, it doesn't
    switch the features on.
    """

    name = "heuristic"

    @property
    def model_id(self) -> str:
        return "deterministic-engine"

    async def chat(self, messages: list[LLMMessage], **_: Any) -> LLMResult:
        raise LLMUnavailable("No language model is configured (LLM_PROVIDER=heuristic)")

    async def health(self) -> dict[str, Any]:
        return {
            "provider": self.name,
            "reachable": True,
            "model": self.model_id,
            "model_installed": True,
            "note": (
                "Running on the deterministic engine. "
                "Set LLM_PROVIDER=ollama to bring Gemma 4 online."
            ),
        }


def build_provider(name: str | None = None) -> LLMProvider:
    choice = (name or settings.llm_provider or "heuristic").lower()

    if choice == "ollama":
        from llm.ollama_provider import OllamaProvider

        logger.info("LLM provider: Ollama (%s)", settings.gemma_model)
        return OllamaProvider()

    if choice == "google":
        from llm.google_provider import GoogleAIProvider

        logger.info("LLM provider: Google AI Studio (%s)", settings.google_model)
        return GoogleAIProvider()

    if choice != "heuristic":
        logger.warning("Unknown LLM_PROVIDER '%s'; falling back to heuristic", choice)
    logger.info("LLM provider: deterministic engine (no model)")
    return NoModelProvider()


def get_llm() -> LLMProvider:
    global _provider
    if _provider is None:
        _provider = build_provider()
    return _provider


def set_llm(provider: LLMProvider) -> None:
    """Test seam: swap the live provider."""
    global _provider
    _provider = provider


async def shutdown_llm() -> None:
    global _provider
    if _provider is not None:
        await _provider.close()
        _provider = None
