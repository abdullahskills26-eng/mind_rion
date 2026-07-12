"""
Health and model status.

`/health/model` is the endpoint you hit on the GPU machine to find out why Gemma
is not answering. It tells you whether the runtime is up, whether the model is
actually pulled, and gives you the exact command to fix it -- rather than making
you read a stack trace.
"""

from __future__ import annotations

from fastapi import APIRouter

from core.config import settings
from db.supabase_client import supabase
from llm.registry import get_llm
from models.schemas import HealthOut

router = APIRouter()


@router.get("", response_model=HealthOut)
async def health() -> HealthOut:
    database_ok = await supabase.health()
    model = await get_llm().health()

    # The API is "healthy" without a model -- the deterministic engine covers
    # every feature. It is NOT healthy without a database.
    return HealthOut(
        status="healthy" if database_ok else "degraded",
        version=settings.version,
        database={
            "configured": settings.supabase_ready,
            "reachable": database_ok,
            "hint": None if database_ok else "Check SUPABASE_URL / SUPABASE_SERVICE_KEY in backend/.env",
        },
        model=model,
    )


@router.get("/model")
async def model_health() -> dict:
    """Is Gemma up, and if not, exactly what do I run?"""
    provider = get_llm()
    status = await provider.health()

    return {
        **status,
        "configured_provider": settings.llm_provider,
        "switch_to_gemma": {
            "step_1": "Install Ollama: https://ollama.com/download (Windows and macOS)",
            "step_2": f"ollama pull {settings.gemma_model}",
            "step_3": "ollama serve",
            "step_4": "Set LLM_PROVIDER=ollama in backend/.env and restart the API",
            "or_run": "python backend/scripts/setup_gemma.py  (does all of the above)",
        },
    }


@router.get("/config")
async def config() -> dict:
    """Non-secret runtime config, so you can see what the server actually loaded."""
    return settings.describe()
