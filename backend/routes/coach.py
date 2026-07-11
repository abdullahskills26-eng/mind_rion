from fastapi import APIRouter, Depends
from jose import jwt, JWTError
from fastapi.security import HTTPBearer, HTTPAuthorizationCredentials
from fastapi import HTTPException

from models.schemas import CoachPlanRequest, CoachPlanResponse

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


@router.post("/plan", response_model=CoachPlanResponse)
async def generate_coach_plan(
    req: CoachPlanRequest,
    credentials: HTTPAuthorizationCredentials = Depends(security),
):
    user_id = get_user_id(credentials.credentials)
    minutes = req.available_minutes

    # In production, this would use Gemma 4 to generate a personalized plan
    # based on the user's Learning DNA profile
    plan = generate_study_plan(minutes)

    return CoachPlanResponse(plan=plan)


def generate_study_plan(minutes: int) -> str:
    if minutes <= 15:
        return f"""🎯 Quick Focus Plan ({minutes} min)

📐 Quick Math (5 min)
- Solve 2 Algebra equations
- Review 1 key formula

⚡ Lightning Physics (5 min)
- 1 numerical problem
- Quick concept review

📝 Recap (5 min)
- 3 mental flashcards
- Write 1 summary sentence"""

    elif minutes <= 30:
        return f"""🎯 Focused Study Plan ({minutes} min)

📐 Mathematics (10 min)
- Solve 3 Algebra equations
- Review Quadratic formula
- Practice 1 word problem

⚡ Physics (10 min)
- Electrostatics quick review
- Solve 2 numerical problems

🧪 Chemistry (10 min)
- Balance 2 equations
- Review periodic trends"""

    else:
        return f"""🎯 Personalized Study Plan ({minutes} min)

📐 Mathematics ({max(15, minutes // 3)} min)
- Solve 5 Algebra linear equations
- Review Quadratic formula derivation
- Practice 2 word problems

⚡ Physics ({max(12, minutes // 4)} min)
- Electrostatics: Coulomb's law review
- Watch 3-min visual on electric fields
- Solve 2 numerical problems

🧪 Chemistry ({max(10, minutes // 5)} min)
- Periodic trends quick review
- Balance 3 chemical equations

📝 Quick Recap ({max(8, minutes // 6)} min)
- Mental flashcards on key formulas
- One-sentence summaries per topic"""