import uuid
from datetime import datetime
from fastapi import APIRouter, Depends
from jose import jwt, JWTError
from fastapi.security import HTTPBearer, HTTPAuthorizationCredentials
from fastapi import HTTPException

from models.schemas import LearningDNASchema, MisconceptionSchema, ForgettingCurvePointSchema

router = APIRouter()
security = HTTPBearer()

SECRET_KEY = "mindrion-secret-key-change-in-production"
ALGORITHM = "HS256"

# In-memory DNA profiles
dna_profiles_db = {}


def get_user_id(token: str) -> str:
    try:
        payload = jwt.decode(token, SECRET_KEY, algorithms=[ALGORITHM])
        return payload.get("sub", "unknown")
    except JWTError:
        raise HTTPException(status_code=401, detail="Invalid token")


def create_default_dna(user_id: str) -> LearningDNASchema:
    return LearningDNASchema(
        learning_speed=0.6,
        confidence_level=0.5,
        memory_retention=0.55,
        attention_span=0.5,
        revision_quality=0.4,
        critical_thinking=0.45,
        misconceptions=[
            MisconceptionSchema(
                id=str(uuid.uuid4()),
                concept="Velocity vs Speed",
                description="Student consistently treats velocity vectors as absolute scalar speeds",
                severity="high",
                detected_at=datetime.utcnow().isoformat(),
                resolved=False,
            ),
            MisconceptionSchema(
                id=str(uuid.uuid4()),
                concept="Chemical Bond Polarity",
                description="Confuses electronegativity differences with bond strength",
                severity="medium",
                detected_at=datetime.utcnow().isoformat(),
                resolved=False,
            ),
        ],
        forgetting_curve=[
            ForgettingCurvePointSchema(
                concept="Integration",
                retention_probability=0.35,
                predicted_date=datetime.utcnow().isoformat(),
                alert_message="You will likely lose conceptual clarity on Integration in 4 days. Let's schedule a 15-minute mock evaluation today.",
            ),
            ForgettingCurvePointSchema(
                concept="Electrostatics",
                retention_probability=0.50,
                predicted_date=datetime.utcnow().isoformat(),
                alert_message="Electrostatics concepts are fading. Review Coulomb's law this week.",
            ),
            ForgettingCurvePointSchema(
                concept="Organic Chemistry",
                retention_probability=0.70,
                predicted_date=datetime.utcnow().isoformat(),
                alert_message="Retention is stable for Organic Chemistry. Continue periodic review.",
            ),
        ],
        last_updated=datetime.utcnow().isoformat(),
    )


@router.get("/profile", response_model=LearningDNASchema)
async def get_dna_profile(credentials: HTTPAuthorizationCredentials = Depends(security)):
    user_id = get_user_id(credentials.credentials)

    if user_id not in dna_profiles_db:
        dna_profiles_db[user_id] = create_default_dna(user_id)

    return dna_profiles_db[user_id]


@router.post("/update", response_model=LearningDNASchema)
async def update_dna_profile(
    dna: LearningDNASchema,
    credentials: HTTPAuthorizationCredentials = Depends(security),
):
    user_id = get_user_id(credentials.credentials)
    dna.last_updated = datetime.utcnow().isoformat()
    dna_profiles_db[user_id] = dna
    return dna