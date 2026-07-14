"""
The live model.

There is exactly one: Gemma 4 through OpenRouter. Nothing above this line names
a provider, so pointing the app at a different model is a change to
OPENROUTER_MODEL in .env and nothing else.

There is deliberately no "no model" stand-in that fabricates content. If the key
is missing, AIService raises and the UI says the AI is not connected. A platform
that invents a student's feedback when the model is down is worse than one that
admits it is down.
"""

from __future__ import annotations

import logging
from typing import Optional

from core.config import settings
from llm.base import LLMProvider
from llm.openrouter_provider import OpenRouterProvider

logger = logging.getLogger(__name__)

_provider: Optional[LLMProvider] = None


def get_llm() -> LLMProvider:
    global _provider
    if _provider is None:
        logger.info("Model: %s (OpenRouter)", settings.openrouter_model)
        _provider = OpenRouterProvider()
    return _provider


def set_llm(provider: LLMProvider) -> None:
    """Test seam: swap the live provider for a fake."""
    global _provider
    _provider = provider


async def shutdown_llm() -> None:
    global _provider
    if _provider is not None:
        await _provider.close()
        _provider = None
