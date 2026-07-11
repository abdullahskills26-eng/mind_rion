import uuid
from datetime import datetime
from fastapi import APIRouter, Depends
from jose import jwt, JWTError
from fastapi.security import HTTPBearer, HTTPAuthorizationCredentials
from fastapi import HTTPException

from models.schemas import QuizSchema, QuestionSchema

router = APIRouter()
security = HTTPBearer()

SECRET_KEY = "mindrion-secret-key-change-in-production"
ALGORITHM = "HS256"

DREAM_EXAM_QUESTIONS = [
    {
        "id": "de1",
        "text": "A car accelerates from rest at 2 m/s² for 5 seconds. What is its final velocity?",
        "options": ["5 m/s", "10 m/s", "15 m/s", "20 m/s"],
        "correct_index": 1,
        "subject": "Physics",
        "topic": "Kinematics",
        "difficulty": "medium",
    },
    {
        "id": "de2",
        "text": "What is the derivative of f(x) = 3x² + 2x + 1?",
        "options": ["6x + 2", "3x + 2", "6x² + 2", "3x² + 2x"],
        "correct_index": 0,
        "subject": "Mathematics",
        "topic": "Calculus",
        "difficulty": "hard",
    },
    {
        "id": "de3",
        "text": "In a chemical reaction, what are the substances that enter the reaction called?",
        "options": ["Products", "Catalysts", "Reactants", "Enzymes"],
        "correct_index": 2,
        "subject": "Chemistry",
        "topic": "Reactions",
        "difficulty": "easy",
    },
    {
        "id": "de4",
        "text": "Which of the following is NOT a vector quantity?",
        "options": ["Velocity", "Force", "Speed", "Acceleration"],
        "correct_index": 2,
        "subject": "Physics",
        "topic": "Vectors",
        "difficulty": "medium",
    },
    {
        "id": "de5",
        "text": "Solve for x: 2x + 5 = 13",
        "options": ["3", "4", "5", "6"],
        "correct_index": 1,
        "subject": "Mathematics",
        "topic": "Algebra",
        "difficulty": "easy",
    },
    {
        "id": "de6",
        "text": "What is the pH of a neutral solution at 25°C?",
        "options": ["0", "7", "14", "1"],
        "correct_index": 1,
        "subject": "Chemistry",
        "topic": "Acids and Bases",
        "difficulty": "easy",
    },
    {
        "id": "de7",
        "text": "What is the area of a circle with radius 7 cm? (Use π = 22/7)",
        "options": ["144 cm²", "154 cm²", "164 cm²", "174 cm²"],
        "correct_index": 1,
        "subject": "Mathematics",
        "topic": "Geometry",
        "difficulty": "medium",
    },
]


def get_user_id(token: str) -> str:
    try:
        payload = jwt.decode(token, SECRET_KEY, algorithms=[ALGORITHM])
        return payload.get("sub", "unknown")
    except JWTError:
        raise HTTPException(status_code=401, detail="Invalid token")


@router.get("/generate", response_model=QuizSchema)
async def generate_dream_exam(credentials: HTTPAuthorizationCredentials = Depends(security)):
    user_id = get_user_id(credentials.credentials)

    # In production, use AI to select questions based on user's weak areas
    # For now, return all questions as the dream exam
    return QuizSchema(
        id=str(uuid.uuid4()),
        title="Dream Exam - Targeting Your Weak Areas",
        subject="Mixed (AI-Selected)",
        questions=[QuestionSchema(**q) for q in DREAM_EXAM_QUESTIONS],
        time_limit_minutes=15,
        created_at=datetime.utcnow().isoformat(),
        type="dream_exam",
    )