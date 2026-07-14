"""
OpenRouter provider — the single LLM backend for Mindrion.

Reads the API key from OPENROUTER_API_KEY, sends requests to
https://openrouter.ai/api/v1, and provides proper timeout handling,
retry logic, and error classification.

Default model: google/gemma-4-31b-it
"""

from __future__ import annotations

import asyncio
import logging
import os
import time
from typing import Any, Optional

import httpx

from core.config import settings
from llm.base import LLMMessage, LLMProvider, LLMResult, LLMUnavailable

logger = logging.getLogger(__name__)

API_BASE = "https://openrouter.ai/api/v1"

# Error categories for structured error handling
class OpenRouterAuthError(LLMUnavailable):
    """Invalid API key or authentication failure."""

class OpenRouterRateLimitError(LLMUnavailable):
    """Rate limited by OpenRouter."""

class OpenRouterNetworkError(LLMUnavailable):
    """Network-level failure (DNS, connection refused, etc.)."""

class OpenRouterTimeoutError(LLMUnavailable):
    """Request timed out."""

class OpenRouterAPIError(LLMUnavailable):
    """OpenRouter returned a non-2xx response."""


def _classify_error(exc: Exception, status_code: int | None = None) -> LLMUnavailable:
    """Classify an exception into a specific error type."""
    if isinstance(exc, httpx.TimeoutException):
        return OpenRouterTimeoutError(f"Request timed out after {settings.llm_timeout_seconds}s")
    if isinstance(exc, (httpx.ConnectError, httpx.RemoteProtocolError)):
        return OpenRouterNetworkError(f"Network error: {exc}")
    if isinstance(exc, httpx.HTTPStatusError):
        status_code = exc.response.status_code
    if status_code is not None:
        if status_code == 401:
            return OpenRouterAuthError(
                "Invalid OpenRouter API key. Set OPENROUTER_API_KEY in your .env file."
            )
        if status_code == 402:
            return OpenRouterAuthError("OpenRouter account has insufficient credits.")
        if status_code == 429:
            return OpenRouterRateLimitError("OpenRouter rate limit reached. Please wait and retry.")
        if status_code >= 500:
            return OpenRouterAPIError(f"OpenRouter server error ({status_code})")
        return OpenRouterAPIError(f"OpenRouter returned {status_code}")
    return LLMUnavailable(str(exc))


class OpenRouterProvider(LLMProvider):
    name = "openrouter"

    def __init__(
        self,
        api_key: str | None = None,
        model: str | None = None,
    ) -> None:
        self.api_key = api_key or os.getenv("OPENROUTER_API_KEY", "")
        self.model = model or settings.openrouter_model
        self._client: Optional[httpx.AsyncClient] = None

    @property
    def model_id(self) -> str:
        return self.model

    async def _get_client(self) -> httpx.AsyncClient:
        if self._client is None or self._client.is_closed:
            headers = {
                "Authorization": f"Bearer {self.api_key}",
                "Content-Type": "application/json",
                "HTTP-Referer": "https://mindrion.app",
                "X-Title": "Mindrion",
            }
            self._client = httpx.AsyncClient(
                base_url=API_BASE,
                timeout=httpx.Timeout(settings.llm_timeout_seconds),
                headers=headers,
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
            raise OpenRouterAuthError(
                "OPENROUTER_API_KEY is not set. "
                "Set it in your .env file or as an environment variable."
            )

        payload: dict[str, Any] = {
            "model": self.model,
            "messages": [_encode(m) for m in messages],
            "temperature": (
                settings.llm_temperature if temperature is None else temperature
            ),
            "max_tokens": (
                settings.llm_max_tokens if max_tokens is None else max_tokens
            ),
        }
        if json_mode:
            payload["response_format"] = {"type": "json_object"}

        last_error: Exception | None = None
        max_retries = settings.llm_max_retries

        for attempt in range(max_retries + 1):
            started = time.perf_counter()
            try:
                client = await self._get_client()
                response = await client.post("/chat/completions", json=payload)
                response.raise_for_status()
            except httpx.TimeoutException as exc:
                last_error = _classify_error(exc)
                logger.warning(
                    "OpenRouter timeout (attempt %s/%s): %s",
                    attempt + 1, max_retries + 1, exc,
                )
                if attempt < max_retries:
                    await asyncio.sleep(1.0 * (attempt + 1))
                continue
            except httpx.HTTPStatusError as exc:
                status = exc.response.status_code
                last_error = _classify_error(exc, status)
                logger.warning(
                    "OpenRouter HTTP %s (attempt %s/%s): %s",
                    status, attempt + 1, max_retries + 1,
                    exc.response.text[:200],
                )
                # Don't retry auth errors
                if status in (401, 402, 403):
                    raise last_error
                if status == 429:
                    # Rate limit — exponential backoff
                    retry_after = int(exc.response.headers.get("retry-after", 2))
                    await asyncio.sleep(retry_after * (attempt + 1))
                    continue
                if status >= 500 and attempt < max_retries:
                    await asyncio.sleep(1.0 * (attempt + 1))
                    continue
                raise last_error
            except httpx.HTTPError as exc:
                last_error = _classify_error(exc)
                logger.warning(
                    "OpenRouter network error (attempt %s/%s): %s",
                    attempt + 1, max_retries + 1, exc,
                )
                if attempt < max_retries:
                    await asyncio.sleep(1.0 * (attempt + 1))
                continue

            try:
                data = response.json()
            except ValueError as exc:
                last_error = LLMUnavailable("OpenRouter returned invalid JSON")
                logger.warning(
                    "OpenRouter invalid JSON (attempt %s/%s): %s",
                    attempt + 1, max_retries + 1, exc,
                )
                if attempt < max_retries:
                    await asyncio.sleep(0.5 * (attempt + 1))
                continue

            choice = (data.get("choices") or [{}])[0]
            message = choice.get("message") or {}
            content = message.get("content") or ""

            usage = data.get("usage") or {}
            return LLMResult(
                text=content,
                model=data.get("model", self.model),
                provider=self.name,
                prompt_tokens=int(usage.get("prompt_tokens") or 0),
                completion_tokens=int(usage.get("completion_tokens") or 0),
                latency_ms=int((time.perf_counter() - started) * 1000),
            )

        raise _classify_error(last_error or Exception("All retries exhausted"))

    async def health(self) -> dict[str, Any]:
        if not self.api_key:
            return {
                "provider": self.name,
                "reachable": False,
                "model": self.model,
                "hint": "Set OPENROUTER_API_KEY in backend/.env",
            }
        try:
            client = await self._get_client()
            response = await client.get("/models", timeout=8.0)
            if response.status_code == 200:
                models = response.json().get("data", [])
                model_available = any(
                    m.get("id") == self.model for m in models
                )
                return {
                    "provider": self.name,
                    "reachable": True,
                    "model": self.model,
                    "model_installed": model_available,
                    "available_models": [m.get("id") for m in models[:10]],
                    "hint": None if model_available else (
                        f"Model '{self.model}' not found. Available models include: "
                        + ", ".join(m.get("id", "") for m in models[:5])
                    ),
                }
            return {
                "provider": self.name,
                "reachable": False,
                "model": self.model,
                "detail": f"OpenRouter returned {response.status_code}",
                "hint": "Check your API key and network connection.",
            }
        except httpx.HTTPError as exc:
            return {
                "provider": self.name,
                "reachable": False,
                "model": self.model,
                "detail": str(exc),
                "hint": "Check your network connection and API key.",
            }


def _encode(message: LLMMessage) -> dict[str, Any]:
    payload: dict[str, Any] = {"role": message.role, "content": message.content}
    if message.images:
        content_parts: list[dict[str, Any]] = []
        content_parts.append({"type": "text", "text": message.content})
        for image in message.images:
            content_parts.append({
                "type": "image_url",
                "image_url": {
                    "url": f"data:image/jpeg;base64,{image}"
                    if not image.startswith("data:")
                    else image
                },
            })
        payload["content"] = content_parts
    return payload