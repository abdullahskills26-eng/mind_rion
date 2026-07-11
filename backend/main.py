"""
Mindrion Backend - FastAPI Server
AI Digital Twin for Personalized Education
"""

import os
from pathlib import Path
from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware
from dotenv import load_dotenv

from routes import auth, quiz, dna, dream_exam, coach, dashboard, ingest

# Load .env from backend directory
env_path = Path(__file__).parent / ".env"
load_dotenv(env_path)
print(f"Loaded .env from: {env_path}")
print(f"SUPABASE_URL: {os.getenv('SUPABASE_URL', 'NOT SET')[:30]}...")

app = FastAPI(
    title="Mindrion API",
    description="Backend for the Mindrion AI Digital Twin educational platform",
    version="1.0.0",
)

app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)

# Register routers
app.include_router(auth.router, prefix="/auth", tags=["Authentication"])
app.include_router(quiz.router, prefix="/quiz", tags=["Quiz"])
app.include_router(dna.router, prefix="/dna", tags=["Learning DNA"])
app.include_router(dream_exam.router, prefix="/dream-exam", tags=["Dream Exam"])
app.include_router(coach.router, prefix="/coach", tags=["AI Coach"])
app.include_router(dashboard.router, prefix="/dashboard", tags=["Dashboard"])
app.include_router(ingest.router, prefix="/ingest", tags=["Data Ingestion"])


@app.get("/")
async def root():
    return {"message": "Mindrion API is running", "status": "healthy"}


@app.get("/health")
async def health_check():
    return {"status": "healthy", "version": "1.0.0"}


if __name__ == "__main__":
    import uvicorn
    uvicorn.run("main:app", host="0.0.0.0", port=8000, reload=True)