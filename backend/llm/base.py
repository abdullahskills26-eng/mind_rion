"""
The provider contract every model backend implements.

Nothing above this layer knows whether the tokens came from a local Gemma 4 on
an RTX card, from Google AI Studio, or from nowhere at all. Swapping runtimes is
a change to LLM_PROVIDER in .env and nothing else.
"""

from __future__ import annotations

import json
import re
from abc import ABC, abstractmethod
from dataclasses import dataclass, field
from typing import Any, Optional


class LLMUnavailable(RuntimeError):
    """The model could not be reached, timed out, or returned nothing usable.

    Callers are expected to catch this and degrade to their deterministic path;
    a cold or missing model must never take the product down.
    """


class LLMInvalidOutput(LLMUnavailable):
    """The model responded, but not with the structure we asked for."""


@dataclass
class LLMMessage:
    role: str  # system | user | assistant
    content: str
    images: list[str] = field(default_factory=list)  # base64, no data: prefix


@dataclass
class LLMResult:
    text: str
    model: str
    provider: str
    thinking: str = ""
    prompt_tokens: int = 0
    completion_tokens: int = 0
    latency_ms: int = 0

    @property
    def is_empty(self) -> bool:
        return not self.text.strip()


class LLMProvider(ABC):
    """A text/vision model that Mindrion can reason with."""

    name: str = "base"

    @property
    @abstractmethod
    def model_id(self) -> str: ...

    @abstractmethod
    async def chat(
        self,
        messages: list[LLMMessage],
        *,
        temperature: Optional[float] = None,
        max_tokens: Optional[int] = None,
        json_mode: bool = False,
    ) -> LLMResult: ...

    @abstractmethod
    async def health(self) -> dict[str, Any]: ...

    async def close(self) -> None:  # pragma: no cover - most providers are stateless
        return None

    # ---------- Conveniences shared by every provider ----------

    async def complete(
        self,
        prompt: str,
        *,
        system: str | None = None,
        images: list[str] | None = None,
        temperature: Optional[float] = None,
        max_tokens: Optional[int] = None,
    ) -> str:
        messages: list[LLMMessage] = []
        if system:
            messages.append(LLMMessage(role="system", content=system))
        messages.append(
            LLMMessage(role="user", content=prompt, images=images or [])
        )
        result = await self.chat(
            messages, temperature=temperature, max_tokens=max_tokens
        )
        if result.is_empty:
            raise LLMUnavailable(f"{self.name} returned an empty response")
        return result.text.strip()

    async def complete_json(
        self,
        prompt: str,
        *,
        system: str | None = None,
        images: list[str] | None = None,
        temperature: Optional[float] = None,
        max_tokens: Optional[int] = None,
    ) -> Any:
        """Ask for JSON and return it parsed, tolerating the usual model noise."""
        messages: list[LLMMessage] = []
        if system:
            messages.append(LLMMessage(role="system", content=system))
        messages.append(LLMMessage(role="user", content=prompt, images=images or []))

        result = await self.chat(
            messages,
            temperature=temperature,
            max_tokens=max_tokens,
            json_mode=True,
        )
        if result.is_empty:
            raise LLMInvalidOutput(f"{self.name} returned an empty response")
        return extract_json(result.text)


_FENCE = re.compile(r"```(?:json)?\s*(.*?)```", re.DOTALL | re.IGNORECASE)
_THINK = re.compile(r"<\|?think\|?>.*?<\|?/?think\|?>", re.DOTALL | re.IGNORECASE)


def extract_json(raw: str) -> Any:
    """Pull a JSON value out of a model response.

    Models wrap JSON in prose, in ```json fences, or (for Gemma 4 with thinking
    enabled) after a reasoning block. Try increasingly forgiving strategies
    rather than failing on a stray backtick.
    """
    text = _THINK.sub("", raw or "").strip()
    if not text:
        raise LLMInvalidOutput("Nothing to parse")

    candidates: list[str] = []

    fenced = _FENCE.search(text)
    if fenced:
        candidates.append(fenced.group(1).strip())
    candidates.append(text)

    for start, end in (("{", "}"), ("[", "]")):
        first, last = text.find(start), text.rfind(end)
        if first != -1 and last > first:
            candidates.append(text[first : last + 1])

    for candidate in candidates:
        if not candidate:
            continue
        try:
            return json.loads(candidate)
        except json.JSONDecodeError:
            continue

    raise LLMInvalidOutput(f"Could not parse JSON from model output: {text[:220]}")
