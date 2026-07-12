"""
The AI Whiteboard: photograph a page of handwritten notes, get it read.

Gemma 4 is natively multimodal, so the image goes straight to the model. There is
no OCR step in front of it -- OCR would flatten the page to text and throw away
exactly the information that makes the analysis worth doing (a crossed-out line,
a formula written in the margin, the step where the working goes wrong).

If no vision model is connected we return `status: failed` with an explanation.
We do not guess at what the student wrote. Inventing a transcription and then
"correcting" it would be the single most damaging thing this feature could do.
"""

from __future__ import annotations

import logging

from fastapi import APIRouter, Depends, File, Form, HTTPException, UploadFile

from agents.mentor import vision
from core.deps import require_student
from core.security import AuthUser
from db.repositories.learning_repo import artifact_repo, misconception_repo
from models.schemas import NoteOut

logger = logging.getLogger(__name__)
router = APIRouter()

MAX_BYTES = 8 * 1024 * 1024
ALLOWED = {"image/jpeg", "image/jpg", "image/png", "image/webp", "image/heic"}


@router.post("/upload", response_model=NoteOut)
async def upload_note(
    file: UploadFile = File(...),
    subject: str = Form("General"),
    user: AuthUser = Depends(require_student),
) -> NoteOut:
    if not file.filename:
        raise HTTPException(status_code=422, detail="No file provided")

    if file.content_type and file.content_type.lower() not in ALLOWED:
        raise HTTPException(
            status_code=415,
            detail=f"Unsupported type '{file.content_type}'. Upload a JPEG, PNG or WebP photo.",
        )

    payload = await file.read()
    if not payload:
        raise HTTPException(status_code=422, detail="The file is empty")
    if len(payload) > MAX_BYTES:
        raise HTTPException(
            status_code=413,
            detail=f"Image is {len(payload) // 1_000_000}MB. Keep it under 8MB.",
        )

    # Give the model the student's known wrong rules, so it can look for them on
    # the page rather than just marking arithmetic.
    known = await misconception_repo.active(user.id)

    result = await vision.run(
        image_bytes=payload, subject=subject, misconceptions=known
    )

    saved = await artifact_repo.save_note(
        {
            "student_id": user.id,
            "subject": subject,
            "filename": file.filename,
            "transcription": result.get("transcription", ""),
            "analysis": {
                k: v
                for k, v in result.items()
                if k not in ("transcription", "status", "generated_by")
            },
            "status": result.get("status", "failed"),
            "analysed_by": result.get("generated_by"),
        }
    )

    # A page can expose a misconception that no quiz caught -- feed it back in.
    signals = result.get("misconception_signals") or []
    errors = result.get("errors_found") or []
    if signals and errors:
        await misconception_repo.record(
            [
                {
                    "student_id": user.id,
                    "subject": subject,
                    "concept": (result.get("concepts_covered") or [subject])[0],
                    "wrong_rule": str(signals[0]),
                    "correction": str(errors[0].get("correction") or ""),
                    "evidence": f"From handwritten notes: {file.filename}",
                    "severity": "medium",
                    "detected_by": result.get("generated_by", "engine"),
                    "status": "active",
                }
            ]
        )

    return NoteOut(
        id=saved.get("id"),
        filename=file.filename,
        subject=subject,
        status=result.get("status", "failed"),
        transcription=result.get("transcription", ""),
        analysis={
            k: v
            for k, v in result.items()
            if k not in ("transcription", "status", "generated_by")
        },
        generated_by=result.get("generated_by", "engine"),
        badge=result.get("badge", "engine"),
        created_at=str(saved.get("created_at") or ""),
    )


@router.get("", response_model=list[NoteOut])
async def list_notes(user: AuthUser = Depends(require_student)) -> list[NoteOut]:
    rows = await artifact_repo.notes_for(user.id)
    return [
        NoteOut(
            id=row["id"],
            filename=row["filename"],
            subject=row.get("subject") or "General",
            status=row.get("status") or "processing",
            transcription=row.get("transcription") or "",
            analysis=row.get("analysis") or {},
            generated_by=row.get("analysed_by") or "",
            badge="gemma" if (row.get("analysed_by") or "") != "engine" else "engine",
            created_at=str(row.get("created_at") or ""),
        )
        for row in rows
    ]
