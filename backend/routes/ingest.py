import uuid
from datetime import datetime
from fastapi import APIRouter, Depends, UploadFile, File, HTTPException
from jose import jwt, JWTError
from fastapi.security import HTTPBearer, HTTPAuthorizationCredentials

router = APIRouter()
security = HTTPBearer()

SECRET_KEY = "mindrion-secret-key-change-in-production"
ALGORITHM = "HS256"


def get_user_id(token: str) -> str:
    try:
        payload = jwt.decode(token, SECRET_KEY, algorithms=[ALGORITHM])
        return payload.get("sub", "unknown")
    except JWTError:
        raise HTTPException(status_code=401, detail="Invalid token")


@router.post("/notes")
async def upload_notes(
    file: UploadFile = File(...),
    credentials: HTTPAuthorizationCredentials = Depends(security),
):
    user_id = get_user_id(credentials.credentials)

    if not file.filename:
        raise HTTPException(status_code=400, detail="No file provided")

    # In production, this would:
    # 1. Save the file temporarily
    # 2. Use OCR/vision AI to extract text
    # 3. Feed the text into Gemma 4 for analysis
    # 4. Update the user's Learning DNA profile
    # 5. Store the analysis in the vector database

    return {
        "message": "Notes uploaded successfully",
        "filename": file.filename,
        "user_id": user_id,
        "status": "processing",
        "note_id": str(uuid.uuid4()),
        "preview": "In production, AI would analyze this handwritten content and update cognitive profile.",
    }