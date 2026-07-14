"""
Health.

`/health` is the endpoint you hit to find out why the AI is not answering. It
tells you whether the database is reachable, whether the key is set, and what to
do about it — rather than making you read a stack trace.
"""

from __future__ import annotations

from fastapi import APIRouter

from ai.service import ai
from core.config import settings
from db.supabase_client import supabase
from models.schemas import HealthOut

router = APIRouter()


@router.get("", response_model=HealthOut)
async def health() -> HealthOut:
    database_ok = await supabase.health()
    ai_status = await ai.health()

    # The API is only healthy when it can actually do its job. Without the
    # database there is no product; without Gemma, no AI feature works.
    healthy = database_ok and ai_status.get("configured", False)

    return HealthOut(
        status="healthy" if healthy else "degraded",
        version=settings.version,
        database={
            "configured": settings.supabase_ready,
            "reachable": database_ok,
            "hint": (
                None
                if database_ok
                else "Check SUPABASE_URL and SUPABASE_SERVICE_KEY in backend/.env, "
                "and that supabase/schema.sql has been applied."
            ),
        },
        ai=ai_status,
    )


@router.get("/config")
async def config() -> dict:
    """Non-secret runtime config. Never contains a key."""
    return settings.describe()
