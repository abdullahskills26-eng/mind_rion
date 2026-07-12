"""
Gemma 4 running locally through the Ollama runtime.

This is the target for the GPU machine: `ollama serve` exposes an HTTP API on
port 11434, identical on Windows, macOS and Linux, so the same code and the same
.env work everywhere. Gemma 4 is multimodal, which is what lets the handwritten
notes feature send an image straight to the model instead of bolting on OCR.
"""

from __future__ import annotations

import asyncio
import logging
import time
from typing import Any, Optional

import httpx

from core.config import settings
from llm.base import LLMMessage, LLMProvider, LLMResult, LLMUnavailable

logger = logging.getLogger(__name__)


class OllamaProvider(LLMProvider):
    name = "ollama"

    def __init__(
        self,
        host: str | None = None,
        model: str | None = None,
        thinking: bool | None = None,
    ) -> None:
        self.host = (host or settings.ollama_host).rstrip("/")
        self.model = model or settings.gemma_model
        self.thinking = settings.gemma_thinking if thinking is None else thinking
        self._client: Optional[httpx.AsyncClient] = None

    @property
    def model_id(self) -> str:
        return self.model

    async def _get_client(self) -> httpx.AsyncClient:
        if self._client is None or self._client.is_closed:
            self._client = httpx.AsyncClient(
                base_url=self.host,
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
        payload: dict[str, Any] = {
            "model": self.model,
            "messages": [_encode(m) for m in messages],
            "stream": False,
            # Gemma 4 ships a configurable thinking mode. Ollama exposes it as
            # a top-level flag; we keep it off for latency unless asked.
            "think": self.thinking,
            "keep_alive": settings.gemma_keep_alive,
            "options": {
                "temperature": (
                    settings.llm_temperature if temperature is None else temperature
                ),
                "num_predict": (
                    settings.llm_max_tokens if max_tokens is None else max_tokens
                ),
                "num_ctx": settings.gemma_num_ctx,
            },
        }
        if json_mode:
            payload["format"] = "json"

        last_error: Exception | None = None
        for attempt in range(settings.llm_max_retries + 1):
            started = time.perf_counter()
            try:
                client = await self._get_client()
                response = await client.post("/api/chat", json=payload)
            except httpx.HTTPError as exc:
                last_error = exc
                logger.warning(
                    "Ollama unreachable at %s (attempt %s): %s",
                    self.host,
                    attempt + 1,
                    exc,
                )
                await asyncio.sleep(0.4 * (attempt + 1))
                continue

            if response.status_code == 404:
                raise LLMUnavailable(
                    f"Model '{self.model}' is not installed. "
                    f"Run:  ollama pull {self.model}"
                )
            if response.status_code >= 400:
                last_error = LLMUnavailable(
                    f"Ollama returned {response.status_code}: {response.text[:200]}"
                )
                await asyncio.sleep(0.4 * (attempt + 1))
                continue

            try:
                data = response.json()
            except ValueError as exc:
                last_error = LLMUnavailable("Ollama returned invalid JSON")
                logger.warning("Ollama returned invalid JSON (attempt %s): %s", attempt + 1, exc)
                await asyncio.sleep(0.4 * (attempt + 1))
                continue
            message = data.get("message") or {}
            return LLMResult(
                text=str(message.get("content") or ""),
                thinking=str(message.get("thinking") or ""),
                model=self.model,
                provider=self.name,
                prompt_tokens=int(data.get("prompt_eval_count") or 0),
                completion_tokens=int(data.get("eval_count") or 0),
                latency_ms=int((time.perf_counter() - started) * 1000),
            )

        raise LLMUnavailable(
            f"Could not reach Gemma at {self.host}. Is `ollama serve` running? ({last_error})"
        )

    async def health(self) -> dict[str, Any]:
        try:
            client = await self._get_client()
            response = await client.get("/api/tags", timeout=5.0)
            response.raise_for_status()
        except httpx.HTTPError as exc:
            return {
                "provider": self.name,
                "reachable": False,
                "model": self.model,
                "detail": f"{exc}",
                "hint": "Start the runtime with `ollama serve`.",
            }

        installed = [m.get("name", "") for m in response.json().get("models", [])]
        # `gemma4:12b` and `gemma4:12b-it-q4_K_M` should both count as present.
        ready = any(tag == self.model or tag.startswith(self.model) for tag in installed)
        return {
            "provider": self.name,
            "reachable": True,
            "model": self.model,
            "model_installed": ready,
            "installed_models": installed,
            "hint": None if ready else f"Run:  ollama pull {self.model}",
        }


def _encode(message: LLMMessage) -> dict[str, Any]:
    payload: dict[str, Any] = {"role": message.role, "content": message.content}
    if message.images:
        payload["images"] = message.images
    return payload
