from fastapi import APIRouter, Depends
from jose import jwt, JWTError
from fastapi.security import HTTPBearer, HTTPAuthorizationCredentials
from fastapi import HTTPException

from models.schemas import ClassAnalyticsResponse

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


@router.get("/class-analytics", response_model=ClassAnalyticsResponse)
async def get_class_analytics(credentials: HTTPAuthorizationCredentials = Depends(security)):
    user_id = get_user_id(credentials.credentials)

    # In production, this would query Supabase for real class data
    # For now, return comprehensive mock data
    return ClassAnalyticsResponse(
        total_students=24,
        average_score=0.68,
        struggling_students=7,
        top_performers=5,
        subject_breakdown={
            "Mathematics": 0.72,
            "Physics": 0.65,
            "Chemistry": 0.58,
            "Biology": 0.81,
        },
        class_heatmap=[
            {"student": "Alice", "chapter": "Algebra", "score": 0.45},
            {"student": "Bob", "chapter": "Algebra", "score": 0.82},
            {"student": "Charlie", "chapter": "Algebra", "score": 0.33},
            {"student": "Diana", "chapter": "Algebra", "score": 0.71},
            {"student": "Eve", "chapter": "Algebra", "score": 0.55},
            {"student": "Alice", "chapter": "Calculus", "score": 0.78},
            {"student": "Bob", "chapter": "Calculus", "score": 0.55},
            {"student": "Charlie", "chapter": "Calculus", "score": 0.90},
            {"student": "Diana", "chapter": "Calculus", "score": 0.44},
            {"student": "Eve", "chapter": "Calculus", "score": 0.62},
            {"student": "Alice", "chapter": "Vectors", "score": 0.62},
            {"student": "Bob", "chapter": "Vectors", "score": 0.41},
            {"student": "Charlie", "chapter": "Vectors", "score": 0.70},
            {"student": "Diana", "chapter": "Vectors", "score": 0.85},
            {"student": "Eve", "chapter": "Vectors", "score": 0.38},
            {"student": "Alice", "chapter": "Kinematics", "score": 0.35},
            {"student": "Bob", "chapter": "Kinematics", "score": 0.75},
            {"student": "Charlie", "chapter": "Kinematics", "score": 0.60},
            {"student": "Diana", "chapter": "Kinematics", "score": 0.52},
            {"student": "Eve", "chapter": "Kinematics", "score": 0.88},
        ],
    )