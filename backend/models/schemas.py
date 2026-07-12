"""Request and response shapes. The wire contract the Flutter client codes against."""

from __future__ import annotations

from typing import Any, Literal, Optional

from pydantic import BaseModel, EmailStr, Field, field_validator

Role = Literal["student", "teacher", "parent"]


# ---------------------------------------------------------------------------
# Auth
# ---------------------------------------------------------------------------


class SignUpRequest(BaseModel):
    name: str = Field(min_length=1, max_length=120)
    email: EmailStr
    password: str = Field(min_length=6, max_length=128)
    # The whole point of the three dashboards: the user declares who they are.
    role: Role = "student"
    grade_level: Optional[str] = None
    school: Optional[str] = None

    @field_validator("name")
    @classmethod
    def _strip(cls, value: str) -> str:
        cleaned = value.strip()
        if not cleaned:
            raise ValueError("Name cannot be blank")
        return cleaned


class SignInRequest(BaseModel):
    email: EmailStr
    password: str


class UserOut(BaseModel):
    id: str
    email: str
    name: str
    role: Role
    avatar_url: Optional[str] = None
    grade_level: Optional[str] = None
    school: Optional[str] = None
    onboarded: bool = False
    created_at: str = ""


class AuthResponse(BaseModel):
    access_token: str
    refresh_token: str = ""
    token_type: str = "bearer"
    user: UserOut


# ---------------------------------------------------------------------------
# Assessment
# ---------------------------------------------------------------------------


class QuestionOut(BaseModel):
    id: Optional[str] = None
    text: str
    options: list[str]
    subject: Optional[str] = None
    topic: str = "General"
    difficulty: str = "medium"
    # correct_index is deliberately NOT sent to the client before submission.


class PaperOut(BaseModel):
    id: Optional[str] = None
    title: str
    subject: str
    paper_type: str
    questions: list[QuestionOut]
    time_limit_minutes: int
    generated_by: str
    badge: Literal["gemma", "engine"] = "engine"
    # Why these questions and not others. Personalisation the student can audit.
    rationale: str = ""


class GeneratePaperRequest(BaseModel):
    subject: str = "Mixed"
    question_count: int = Field(default=8, ge=3, le=25)
    paper_type: Literal["baseline", "dream_exam", "practice"] = "dream_exam"


class SubmitAttemptRequest(BaseModel):
    paper_id: Optional[str] = None
    answers: list[int]
    duration_seconds: int = 0

    @field_validator("answers")
    @classmethod
    def _not_empty(cls, value: list[int]) -> list[int]:
        if not value:
            raise ValueError("No answers submitted")
        return value


class GradedQuestionOut(BaseModel):
    index: int
    topic: str
    text: str
    options: list[str]
    correct_index: int
    chosen_index: int
    is_correct: bool
    chosen_option: str = ""
    correct_option: str = ""
    # What picking THAT option says about how they were thinking.
    diagnosis: str = ""
    explanation: str = ""


class AttemptResultOut(BaseModel):
    attempt_id: Optional[str] = None
    score: int
    total: int
    accuracy: float
    per_question: list[GradedQuestionOut]
    diagnosis: dict[str, Any]
    concepts_updated: list[dict[str, Any]]
    events: list[dict[str, Any]]
    dna: dict[str, Any]


# ---------------------------------------------------------------------------
# The twin
# ---------------------------------------------------------------------------


class LearningDNAOut(BaseModel):
    learning_speed: float = 0.5
    confidence: float = 0.5
    memory_retention: float = 0.5
    attention_span: float = 0.5
    revision_quality: float = 0.5
    motivation: float = 0.5
    critical_thinking: float = 0.5
    consistency: float = 0.5
    exam_readiness: float = 0.5
    resilience: float = 0.5

    learning_style: str = "unknown"
    peak_hour: Optional[int] = None
    # How much evidence stands behind the numbers above. Shown in the UI so a
    # one-quiz profile is never mistaken for a measured one.
    data_points: int = 0
    confidence_in_model: float = 0.0
    narrative: Optional[str] = None
    updated_at: Optional[str] = None


class ForecastOut(BaseModel):
    subject: str
    concept: str
    retention_now: float
    days_until_forgotten: float
    predicted_forget_at: str
    urgency: str
    alert: str


class StudentDashboardOut(BaseModel):
    user: UserOut
    dna: LearningDNAOut
    snapshot: dict[str, Any]
    forecasts: list[ForecastOut]
    misconceptions: list[dict[str, Any]]
    wellbeing: dict[str, Any]
    motivation: str = ""
    active_paper_id: Optional[str] = None


# ---------------------------------------------------------------------------
# Coach
# ---------------------------------------------------------------------------


class PlanRequest(BaseModel):
    available_minutes: int = Field(default=45, ge=5, le=480)


class PlanBlockOut(BaseModel):
    minutes: int
    activity: str
    concept: Optional[str] = None
    subject: Optional[str] = None
    kind: str = "practice"
    why: str = ""


class PlanOut(BaseModel):
    id: Optional[str] = None
    headline: str
    # The list that makes this different from every other study planner.
    skip: list[dict[str, str]] = []
    blocks: list[PlanBlockOut]
    total_minutes: int
    generated_by: str
    badge: Literal["gemma", "engine"] = "engine"


class SessionLogRequest(BaseModel):
    plan_id: Optional[str] = None
    subject: Optional[str] = None
    concept: Optional[str] = None
    activity: str = "study"
    planned_minutes: int = 0
    actual_minutes: int = Field(ge=0, le=600)
    completed: bool = True
    self_rating: Optional[int] = Field(default=None, ge=1, le=5)


class ExplainRequest(BaseModel):
    concept: str = Field(min_length=1)
    subject: str = ""


class ClassroomRequest(BaseModel):
    topic: str = Field(min_length=1)
    minutes: int = Field(default=10, ge=3, le=45)


class PredictionRequest(BaseModel):
    days_until_exam: int = Field(default=30, ge=1, le=365)
    daily_minutes: int = Field(default=30, ge=0, le=480)


# ---------------------------------------------------------------------------
# Teacher
# ---------------------------------------------------------------------------


class CreateClassRequest(BaseModel):
    name: str = Field(min_length=1, max_length=120)
    subject: str = Field(min_length=1, max_length=80)
    grade_level: Optional[str] = None


class JoinClassRequest(BaseModel):
    join_code: str = Field(min_length=3, max_length=20)


class ClassOut(BaseModel):
    id: str
    name: str
    subject: str
    grade_level: Optional[str] = None
    join_code: str
    student_count: int = 0
    average_mastery: float = 0.0
    struggling_count: int = 0
    active_misconceptions: int = 0


class TeacherDashboardOut(BaseModel):
    user: UserOut
    classes: list[ClassOut]
    total_students: int
    insights: dict[str, Any]


class ClassDetailOut(BaseModel):
    class_info: ClassOut
    heatmap: list[dict[str, Any]]
    roster: list[dict[str, Any]]
    insights: dict[str, Any]


class LessonPlanRequest(BaseModel):
    topic: str = Field(min_length=1)
    class_id: Optional[str] = None
    minutes: int = Field(default=40, ge=10, le=180)
    class_level: str = "secondary"


class AssignPaperRequest(BaseModel):
    class_id: str
    title: Optional[str] = None
    subject: str = "Mixed"
    question_count: int = Field(default=10, ge=3, le=40)
    # When true, the paper targets the CLASS's measured weak concepts rather
    # than sampling the syllabus.
    target_class_weaknesses: bool = True


# ---------------------------------------------------------------------------
# Parent
# ---------------------------------------------------------------------------


class LinkChildRequest(BaseModel):
    student_email: EmailStr
    relationship: str = "parent"


class ChildOut(BaseModel):
    id: str
    name: str
    email: str
    avatar_url: Optional[str] = None
    grade_level: Optional[str] = None
    school: Optional[str] = None
    relationship: str = "parent"


class ParentDashboardOut(BaseModel):
    user: UserOut
    children: list[ChildOut]


class ChildReportOut(BaseModel):
    child: ChildOut
    # Growth, never marks; never a rank against other children.
    report: dict[str, Any]
    growth: dict[str, float]
    summary: dict[str, Any]
    wellbeing: dict[str, Any]


class ReportRequest(BaseModel):
    period: Literal["week", "month", "term"] = "week"


# ---------------------------------------------------------------------------
# Notes
# ---------------------------------------------------------------------------


class NoteOut(BaseModel):
    id: Optional[str] = None
    filename: str
    subject: str
    status: str
    transcription: str = ""
    analysis: dict[str, Any] = {}
    generated_by: str = ""
    badge: Literal["gemma", "engine"] = "engine"
    created_at: str = ""


# ---------------------------------------------------------------------------
# System
# ---------------------------------------------------------------------------


class HealthOut(BaseModel):
    status: str
    version: str
    database: dict[str, Any]
    model: dict[str, Any]
