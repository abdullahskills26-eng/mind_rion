import uuid
from datetime import datetime
from fastapi import APIRouter, HTTPException, Depends
from jose import jwt, JWTError
from fastapi.security import HTTPBearer, HTTPAuthorizationCredentials

from models.schemas import QuizSchema, QuestionSchema, QuizResultSchema

router = APIRouter()
security = HTTPBearer()

SECRET_KEY = "mindrion-secret-key-change-in-production"
ALGORITHM = "HS256"

# In-memory stores
quiz_results_db = {}

# Baseline quiz questions
BASELINE_QUESTIONS = [
    {
        "id": "b1",
        "text": "What is the value of x in the equation 3x + 7 = 22?",
        "options": ["3", "5", "7", "15"],
        "correct_index": 1,
        "subject": "Mathematics",
        "topic": "Algebra",
        "difficulty": "easy",
    },
    {
        "id": "b2",
        "text": "Which of the following is a scalar quantity?",
        "options": ["Velocity", "Force", "Temperature", "Acceleration"],
        "correct_index": 2,
        "subject": "Physics",
        "topic": "Measurements",
        "difficulty": "easy",
    },
    {
        "id": "b3",
        "text": "What is the chemical symbol for Gold?",
        "options": ["Go", "Gd", "Au", "Ag"],
        "correct_index": 2,
        "subject": "Chemistry",
        "topic": "Elements",
        "difficulty": "easy",
    },
    {
        "id": "b4",
        "text": "If f(x) = 2x² + 3x - 5, what is f(2)?",
        "options": ["7", "9", "11", "13"],
        "correct_index": 1,
        "subject": "Mathematics",
        "topic": "Functions",
        "difficulty": "medium",
    },
    {
        "id": "b5",
        "text": "What is the SI unit of electric current?",
        "options": ["Volt", "Ampere", "Ohm", "Watt"],
        "correct_index": 1,
        "subject": "Physics",
        "topic": "Electricity",
        "difficulty": "easy",
    },
]


def get_user_id(token: str) -> str:
    try:
        payload = jwt.decode(token, SECRET_KEY, algorithms=[ALGORITHM])
        return payload.get("sub", "unknown")
    except JWTError:
        raise HTTPException(status_code=401, detail="Invalid token")


@router.get("/baseline", response_model=QuizSchema)
async def get_baseline_quiz(credentials: HTTPAuthorizationCredentials = Depends(security)):
    user_id = get_user_id(credentials.credentials)
    return QuizSchema(
        id=str(uuid.uuid4()),
        title="Baseline Assessment",
        subject="Mixed",
        questions=[QuestionSchema(**q) for q in BASELINE_QUESTIONS],
        time_limit_minutes=10,
        created_at=datetime.utcnow().isoformat(),
        type="baseline",
    )


@router.post("/submit")
async def submit_quiz(
    result: QuizResultSchema,
    credentials: HTTPAuthorizationCredentials = Depends(security),
):
    user_id = get_user_id(credentials.credentials)
    result_id = str(uuid.uuid4())
    quiz_results_db[result_id] = {
        **result.dict(),
        "user_id": user_id,
        "id": result_id,
    }
    return {
        "message": "Quiz submitted successfully",
        "result_id": result_id,
        "score": result.score,
        "total": result.total_questions,
        "percentage": result.score / result.total_questions if result.total_questions > 0 else 0,
    }