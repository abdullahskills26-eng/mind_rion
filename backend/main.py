"""
Mindrion — an AI education platform, with Gemma 4 as the intelligence behind it.

    teacher   creates classes, publishes topics, sets assignments,
              and gets a Gemma report on who is weak and why
    student   joins with a code, submits work and gets real feedback,
              takes an adaptive assessment, plans their study, asks the tutor
    parent    links a child and gets Gemma's plain-language read on how
              they are doing, and one thing to do at home

Run:
    uvicorn main:app --reload --port 8000
"""

from __future__ import annotations

import logging
from contextlib import asynccontextmanager

from fastapi import FastAPI, Request
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import JSONResponse

from ai.service import AIUnavailable
from core.config import settings
from db.supabase_client import SupabaseError, supabase
from llm.registry import shutdown_llm
from routes import auth, parent, student, system, teacher

logging.basicConfig(
    level=logging.DEBUG if settings.debug else logging.INFO,
    format="%(asctime)s  %(levelname)-7s %(name)s: %(message)s",
)
logger = logging.getLogger("mindrion")


@asynccontextmanager
async def lifespan(app: FastAPI):
    logger.info("Mindrion %s starting", settings.version)

    if not settings.supabase_ready:
        logger.error(
            "Supabase is not configured. Set SUPABASE_URL and SUPABASE_SERVICE_KEY "
            "in backend/.env — the API cannot serve anything without it."
        )
    elif await supabase.health():
        logger.info("Database: connected")
    else:
        logger.error(
            "Database: unreachable. Check the keys, and that supabase/schema.sql "
            "has been applied."
        )

    if settings.ai_ready:
        logger.info("Gemma: %s (OpenRouter)", settings.openrouter_model)
    else:
        logger.error(
            "OPENROUTER_API_KEY is not set. Every AI feature will return 503 until "
            "it is. Get a key at https://openrouter.ai/keys"
        )

    yield

    await shutdown_llm()
    await supabase.close()
    logger.info("Mindrion stopped")


app = FastAPI(
    title="Mindrion API",
    description="An AI education platform powered by Gemma 4.",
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
async def on_database_error(_: Request, exc: SupabaseError) -> JSONResponse:
    """A database failure should read as a problem, not a 500 with a stack trace."""
    logger.error("Database error: %s", exc)
    return JSONResponse(
        status_code=503 if exc.status_code >= 500 else exc.status_code,
        content={"detail": str(exc)},
    )


@app.exception_handler(AIUnavailable)
async def on_ai_error(_: Request, exc: AIUnavailable) -> JSONResponse:
    """Gemma is down or misconfigured. Say so — never fabricate the answer."""
    logger.warning("AI unavailable: %s", exc)
    detail = str(exc)
    if exc.hint:
        detail = f"{detail} — {exc.hint}"
    return JSONResponse(status_code=503, content={"detail": detail})


app.include_router(system.router, prefix="/health", tags=["System"])
app.include_router(auth.router, prefix="/auth", tags=["Auth"])
app.include_router(teacher.router, prefix="/teacher", tags=["Teacher"])
app.include_router(student.router, prefix="/student", tags=["Student"])
app.include_router(parent.router, prefix="/parent", tags=["Parent"])


@app.get("/", tags=["System"])
async def root() -> dict:
    return {
        "name": "Mindrion",
        "docs": "/docs",
        "health": "/health",
        **settings.describe(),
    }


if __name__ == "__main__":
    import uvicorn

    uvicorn.run("main:app", host=settings.host, port=settings.port, reload=settings.debug)
