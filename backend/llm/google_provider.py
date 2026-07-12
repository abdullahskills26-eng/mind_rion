"""
Gemma 4 through Google AI Studio.

Same model family as the local runtime, no GPU required -- useful for demoing
from a laptop, and the path the hackathon rules point at. The provider is
interchangeable with OllamaProvider; callers cannot tell them apart.
"""

from __future__ import annotations

import asyncio
import base64
import logging
import time
from typing import Any, Optional

import httpx

from core.config import settings
from llm.base import LLMMessage, LLMProvider, LLMResult, LLMUnavailable

logger = logging.getLogger(__name__)

API_ROOT = "https://generativelanguage.googleapis.com/v1beta"


class GoogleAIProvider(LLMProvider):
    name = "google"

    def __init__(self, api_key: str | None = None, model: str | None = None) -> None:
        self.api_key = api_key or settings.google_api_key
        self.model = model or settings.google_model
        self._client: Optional[httpx.AsyncClient] = None

    @property
    def model_id(self) -> str:
        return self.model

    async def _get_client(self) -> httpx.AsyncClient:
        if self._client is None or self._client.is_closed:
            self._client = httpx.AsyncClient(
                base_url=API_ROOT,
                timeout=httpx.Timeout(settings.llm_timeout_seconds),
            )
        return self._client

    async def close(self) -> None:
        if self._client and not self._client.is_closed:
            await self._client.aclose()
        self._client = None

    async def chat(
        self,
        messages: list[LLMMessage],
        *,
        temperature: Optional[float] = None,
        max_tokens: Optional[int] = None,
        json_mode: bool = False,
    ) -> LLMResult:
        if not self.api_key:
            raise LLMUnavailable(
                "GOOGLE_API_KEY is not set. Get one at https://aistudio.google.com/apikey"
            )

        # Gemma models on AI Studio take no separate system role, so the system
        # prompt is folded into the first user turn.
        system_parts = [m.content for m in messages if m.role == "system"]
        contents: list[dict[str, Any]] = []
        for message in [m for m in messages if m.role != "system"]:
            parts: list[dict[str, Any]] = []
            text = message.content
            if system_parts and not contents:
                text = "\n\n".join([*system_parts, text])
            parts.append({"text": text})
            for image in message.images:
                parts.append(
                    {
                        "inline_data": {
                            "mime_type": "image/jpeg",
                            "data": _as_base64(image),
                        }
                    }
                )
            contents.append(
                {
                    "role": "model" if message.role == "assistant" else "user",
                    "parts": parts,
                }
            )

        generation_config: dict[str, Any] = {
            "temperature": (
                settings.llm_temperature if temperature is None else temperature
            ),
            "maxOutputTokens": (
                settings.llm_max_tokens if max_tokens is None else max_tokens
            ),
        }
        if json_mode:
            generation_config["responseMimeType"] = "application/json"

        payload = {"contents": contents, "generationConfig": generation_config}

        last_error: Exception | None = None
        for attempt in range(settings.llm_max_retries + 1):
            started = time.perf_counter()
            try:
                client = await self._get_client()
                response = await client.post(
                    f"/models/{self.model}:generateContent",
                    params={"key": self.api_key},
                    json=payload,
                )
            except httpx.HTTPError as exc:
                last_error = exc
                await asyncio.sleep(0.5 * (attempt + 1))
                continue

            if response.status_code == 429:
                await asyncio.sleep(1.5 * (attempt + 1))
                last_error = LLMUnavailable("Google AI rate limit reached")
                continue
            if response.status_code >= 400:
                raise LLMUnavailable(
                    f"Google AI returned {response.status_code}: {response.text[:200]}"
                )

            data = response.json()
            candidates = data.get("candidates") or []
            text = ""
            if candidates:
                parts = (candidates[0].get("content") or {}).get("parts") or []
                text = "".join(p.get("text", "") for p in parts)

            usage = data.get("usageMetadata") or {}
            return LLMResult(
                text=text,
                model=self.model,
                provider=self.name,
                prompt_tokens=int(usage.get("promptTokenCount") or 0),
                completion_tokens=int(usage.get("candidatesTokenCount") or 0),
                latency_ms=int((time.perf_counter() - started) * 1000),
            )

        raise LLMUnavailable(f"Google AI unreachable: {last_error}")

    async def health(self) -> dict[str, Any]:
        if not self.api_key:
            return {
                "provider": self.name,
                "reachable": False,
                "model": self.model,
                "hint": "Set GOOGLE_API_KEY in backend/.env",
            }
        try:
            client = await self._get_client()
            response = await client.get(
                f"/models/{self.model}", params={"key": self.api_key}, timeout=8.0
            )
            return {
                "provider": self.name,
                "reachable": response.status_code == 200,
                "model": self.model,
                "model_installed": response.status_code == 200,
            }
        except httpx.HTTPError as exc:
            return {
                "provider": self.name,
                "reachable": False,
                "model": self.model,
                "detail": str(exc),
            }


def _as_base64(image: str) -> str:
    if image.startswith("data:"):
        return image.split(",", 1)[-1]
    try:
        base64.b64decode(image, validate=True)
        return image
    except Exception:  # noqa: BLE001 - raw bytes given as a latin-1 string
        return base64.b64encode(image.encode("latin-1")).decode()
