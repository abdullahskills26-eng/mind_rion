"""
Configuration.

Every tunable lives here and comes from an environment variable. Nothing is
hardcoded, and no secret is ever committed — see .env.example.
"""

from __future__ import annotations

import os
from functools import lru_cache
from pathlib import Path

from dotenv import load_dotenv

BACKEND_DIR = Path(__file__).resolve().parent.parent
PROJECT_ROOT = BACKEND_DIR.parent

load_dotenv(BACKEND_DIR / ".env")


class Settings:
    def __init__(self) -> None:
        # ---------- App ----------
        self.app_name: str = "Mindrion API"
        self.version: str = "3.0.0"
        self.debug: bool = _bool("DEBUG", True)
        self.host: str = os.getenv("HOST", "0.0.0.0")
        self.port: int = _int("PORT", 8000)
        self.cors_origins: list[str] = _csv("CORS_ORIGINS", "*")

        # ---------- Supabase ----------
        self.supabase_url: str = os.getenv("SUPABASE_URL", "").rstrip("/")
        self.supabase_anon_key: str = os.getenv("SUPABASE_ANON_KEY", "")
        self.supabase_service_key: str = os.getenv("SUPABASE_SERVICE_KEY", "")
        # Optional. With it, tokens are verified locally in microseconds instead
        # of a network round-trip to Supabase on every single request.
        self.supabase_jwt_secret: str = os.getenv("SUPABASE_JWT_SECRET", "")

        # ---------- Gemma 4, via OpenRouter ----------
        # The key is read from the environment and never written to disk by us.
        self.openrouter_api_key: str = os.getenv("OPENROUTER_API_KEY", "").strip()
        self.openrouter_model: str = os.getenv(
            "OPENROUTER_MODEL", "google/gemma-4-31b-it"
        )
        # OpenRouter uses these for attribution on its dashboard. Harmless, optional.
        self.openrouter_referer: str = os.getenv("OPENROUTER_REFERER", "https://mindrion.app")
        self.openrouter_title: str = os.getenv("OPENROUTER_TITLE", "Mindrion")

        self.llm_temperature: float = _float("LLM_TEMPERATURE", 0.6)
        self.llm_max_tokens: int = _int("LLM_MAX_TOKENS", 2048)
        self.llm_timeout_seconds: float = _float("LLM_TIMEOUT_SECONDS", 120.0)
        self.llm_max_retries: int = _int("LLM_MAX_RETRIES", 2)

        # ---------- Assessment ----------
        self.assessment_default_questions: int = _int("ASSESSMENT_QUESTIONS", 8)

    @property
    def supabase_ready(self) -> bool:
        return bool(self.supabase_url and self.supabase_service_key)

    @property
    def ai_ready(self) -> bool:
        return bool(self.openrouter_api_key)

    @property
    def auth_url(self) -> str:
        return f"{self.supabase_url}/auth/v1"

    @property
    def rest_url(self) -> str:
        return f"{self.supabase_url}/rest/v1"

    def describe(self) -> dict:
        """Non-secret snapshot, surfaced on /health. Never contains a key."""
        return {
            "version": self.version,
            "model": self.openrouter_model,
            "ai_configured": self.ai_ready,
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
