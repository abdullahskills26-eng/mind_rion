"""
Centralised configuration for the Mindrion backend.

Every tunable lives here and is driven by environment variables so that the
same codebase runs unchanged on a laptop (heuristic engine), on a GPU box
(local Gemma 4 via Ollama) and in the cloud (Google AI Studio).
"""

from __future__ import annotations

import os
from functools import lru_cache
from pathlib import Path
from typing import Literal

from dotenv import load_dotenv

BACKEND_DIR = Path(__file__).resolve().parent.parent
PROJECT_ROOT = BACKEND_DIR.parent

load_dotenv(BACKEND_DIR / ".env")

LLMProviderName = Literal["ollama", "google", "heuristic"]


class Settings:
    """Runtime settings. Read once at import, exposed via `get_settings()`."""

    def __init__(self) -> None:
        # ---------- App ----------
        self.app_name: str = "Mindrion API"
        self.version: str = "2.0.0"
        self.debug: bool = _bool("DEBUG", True)
        self.host: str = os.getenv("HOST", "0.0.0.0")
        self.port: int = _int("PORT", 8000)
        self.cors_origins: list[str] = _csv("CORS_ORIGINS", "*")

        # ---------- Supabase ----------
        self.supabase_url: str = os.getenv("SUPABASE_URL", "").rstrip("/")
        self.supabase_anon_key: str = os.getenv("SUPABASE_ANON_KEY", "")
        self.supabase_service_key: str = os.getenv("SUPABASE_SERVICE_KEY", "")
        # Optional: lets us verify JWTs locally (fast path) instead of calling
        # Supabase on every request. Project Settings -> API -> JWT Secret.
        self.supabase_jwt_secret: str = os.getenv("SUPABASE_JWT_SECRET", "")
        self.supabase_storage_bucket: str = os.getenv(
            "SUPABASE_STORAGE_BUCKET", "mindrion-uploads"
        )

        # ---------- LLM ----------
        # "ollama"    -> local Gemma 4 through the Ollama runtime (GPU machine)
        # "google"    -> Gemma 4 through Google AI Studio
        # "heuristic" -> no model required; deterministic data-driven engine
        self.llm_provider: LLMProviderName = os.getenv(
            "LLM_PROVIDER", "heuristic"
        ).lower()  # type: ignore[assignment]

        # Ollama / local Gemma
        self.ollama_host: str = os.getenv(
            "OLLAMA_HOST", "http://127.0.0.1:11434"
        ).rstrip("/")
        # `mindrion` is the locally registered model built from a Gemma base
        # model by scripts/setup_gemma.py. A base tag can still be supplied for
        # development, but production should use the tuned model.
        self.gemma_model: str = os.getenv("GEMMA_MODEL", "mindrion")
        # Gemma 4 supports a configurable thinking mode. Off by default because
        # tutoring responses need to be fast; turn on for hard reasoning tasks.
        self.gemma_thinking: bool = _bool("GEMMA_THINKING", False)
        self.gemma_num_ctx: int = _int("GEMMA_NUM_CTX", 4096)
        self.gemma_keep_alive: str = os.getenv("GEMMA_KEEP_ALIVE", "30m")

        # Google AI Studio
        self.google_api_key: str = os.getenv("GOOGLE_API_KEY", "")
        self.google_model: str = os.getenv("GOOGLE_MODEL", "gemma-4-12b-it")

        # Shared generation knobs
        self.llm_temperature: float = _float("LLM_TEMPERATURE", 0.7)
        self.llm_max_tokens: int = _int("LLM_MAX_TOKENS", 2048)
        # One bounded local inference attempt. The Flutter client waits 150
        # seconds, giving a warm 12B local model time to produce compact JSON.
        self.llm_timeout_seconds: float = _float("LLM_TIMEOUT_SECONDS", 120.0)
        self.llm_max_retries: int = _int("LLM_MAX_RETRIES", 0)
        # If the model is unreachable or returns garbage, silently fall back to
        # the deterministic engine so a demo never dies on a cold model.
        self.llm_fallback_to_heuristic: bool = _bool("LLM_FALLBACK_TO_HEURISTIC", True)

        # ---------- Learning science ----------
        # Ebbinghaus retention: R = exp(-t / S). Tunable, not magic numbers.
        self.memory_base_stability_days: float = _float("MEMORY_BASE_STABILITY_DAYS", 1.8)
        self.memory_review_multiplier: float = _float("MEMORY_REVIEW_MULTIPLIER", 1.9)
        self.memory_review_threshold: float = _float("MEMORY_REVIEW_THRESHOLD", 0.65)
        self.mastery_threshold: float = _float("MASTERY_THRESHOLD", 0.8)
        self.weakness_threshold: float = _float("WEAKNESS_THRESHOLD", 0.55)

        # ---------- Wellbeing ----------
        self.burnout_daily_minutes_limit: int = _int("BURNOUT_DAILY_MINUTES_LIMIT", 240)
        self.burnout_late_night_hour: int = _int("BURNOUT_LATE_NIGHT_HOUR", 22)

    @property
    def supabase_ready(self) -> bool:
        return bool(self.supabase_url and self.supabase_service_key)

    @property
    def auth_url(self) -> str:
        return f"{self.supabase_url}/auth/v1"

    @property
    def rest_url(self) -> str:
        return f"{self.supabase_url}/rest/v1"

    def describe(self) -> dict:
        """Non-secret snapshot, surfaced on /health for debugging deployments."""
        return {
            "version": self.version,
            "llm_provider": self.llm_provider,
            "llm_model": (
                self.gemma_model
                if self.llm_provider == "ollama"
                else self.google_model
                if self.llm_provider == "google"
                else "deterministic-engine"
            ),
            "supabase_configured": self.supabase_ready,
            "jwt_fast_path": bool(self.supabase_jwt_secret),
        }


def _bool(key: str, default: bool) -> bool:
    raw = os.getenv(key)
    if raw is None:
        return default
    return raw.strip().lower() in {"1", "true", "yes", "on"}


def _int(key: str, default: int) -> int:
    try:
        return int(os.getenv(key, "").strip() or default)
    except ValueError:
        return default


def _float(key: str, default: float) -> float:
    try:
        return float(os.getenv(key, "").strip() or default)
    except ValueError:
        return default


def _csv(key: str, default: str) -> list[str]:
    return [p.strip() for p in os.getenv(key, default).split(",") if p.strip()]


@lru_cache(maxsize=1)
def get_settings() -> Settings:
    return Settings()


settings = get_settings()
