"""
Mindrion — an AI digital twin of how a student thinks.

Three products behind one API, separated by role:
    /student  the twin, the Dream Exam, the coach, the classroom
    /teacher  the class heatmap and the interventions it implies
    /parent   growth and wellbeing for one child, never a scoreboard

Run:
    uvicorn main:app --reload --port 8000
"""

from __future__ import annotations

import logging
from contextlib import asynccontextmanager

from fastapi import FastAPI, Request
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import JSONResponse

from core.config import settings
from db.supabase_client import SupabaseError, supabase
from llm.registry import get_llm, shutdown_llm
from routes import auth, coach, notes, parent, student, system, teacher

logging.basicConfig(
    level=logging.DEBUG if settings.debug else logging.INFO,
    format="%(asctime)s  %(levelname)-7s %(name)s: %(message)s",
)
logger = logging.getLogger("mindrion")


@asynccontextmanager
async def lifespan(app: FastAPI):
    logger.info("Mindrion %s starting", settings.version)

    if not settings.supabase_ready:
        logger.warning(
            "Supabase is not configured. Set SUPABASE_URL and SUPABASE_SERVICE_KEY "
            "in backend/.env — the API cannot serve data without it."
        )
    elif await supabase.health():
        logger.info("Database: connected")
    else:
        logger.error(
            "Database: unreachable. Check your keys, and that the migrations in "
            "supabase/migrations/ have been applied."
        )

    model = await get_llm().health()
    if model.get("reachable") and model.get("model_installed"):
        logger.info("Model: %s (%s) ready", model.get("model"), model.get("provider"))
    elif settings.llm_provider == "heuristic":
        logger.info(
            "Model: none. Running on the deterministic engine — every feature works, "
            "but the reasoning is computed rather than written. "
            "Set LLM_PROVIDER=openrouter and OPENROUTER_API_KEY to bring "
            "Gemma 4 online."
        )
    else:
        logger.warning(
            "Model: %s. %s", model.get("detail") or "not ready", model.get("hint") or ""
        )

    yield

    await shutdown_llm()
    await supabase.close()
    logger.info("Mindrion stopped")


app = FastAPI(
    title="Mindrion API",
    description=(
        "An evolving cognitive model of every student. "
        "Powered by Gemma 4 via OpenRouter, with a deterministic engine "
        "underneath so no feature depends on a model being up."
    ),
    version=settings.version,
    lifespan=lifespan,
)

app.add_middleware(
    CORSMiddleware,
    allow_origins=settings.cors_origins,
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)


@app.exception_handler(SupabaseError)
async def supabase_error(_: Request, exc: SupabaseError) -> JSONResponse:
    """Database failures should read as a problem, not a 500 with a stack trace."""
    logger.error("Database error: %s", exc)
    return JSONResponse(
        status_code=503 if exc.status_code >= 500 else exc.status_code,
        content={"detail": str(exc)},
    )


app.include_router(system.router, prefix="/health", tags=["System"])
app.include_router(auth.router, prefix="/auth", tags=["Auth"])
app.include_router(student.router, prefix="/student", tags=["Student"])
app.include_router(teacher.router, prefix="/teacher", tags=["Teacher"])
app.include_router(parent.router, prefix="/parent", tags=["Parent"])
app.include_router(notes.router, prefix="/student/notes", tags=["Student"])
app.include_router(coach.router, prefix="/coach", tags=["Coach"])


@app.get("/", tags=["System"])
async def root() -> dict:
    return {
        "name": "Mindrion",
        "version": settings.version,
        "docs": "/docs",
        "health": "/health",
        **settings.describe(),
    }


if __name__ == "__main__":
    import uvicorn

    uvicorn.run(
        "main:app",
        host=settings.host,
        port=settings.port,
        reload=settings.debug,
    )
