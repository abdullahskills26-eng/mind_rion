"""The wire contract the Flutter client codes against."""

from __future__ import annotations

from datetime import date, datetime
from typing import Any, Literal, Optional

from pydantic import BaseModel, EmailStr, Field, field_validator

Role = Literal["student", "teacher", "parent"]
Period = Literal["week", "month", "term", "all"]


# ===========================================================================
# Auth
# ===========================================================================


class SignUpRequest(BaseModel):
    name: str = Field(min_length=1, max_length=120)
    email: EmailStr
    password: str = Field(min_length=6, max_length=128)
    # The role decides which of the three products this account gets.
    role: Role = "student"
    grade_level: Optional[str] = Field(default=None, max_length=60)
    school: Optional[str] = Field(default=None, max_length=160)

    @field_validator("name")
    @classmethod
    def _clean(cls, v: str) -> str:
        cleaned = v.strip()
        if not cleaned:
            raise ValueError("Name cannot be blank")
        return cleaned


class SignInRequest(BaseModel):
    email: EmailStr
    password: str = Field(min_length=1)


class UserOut(BaseModel):
    id: str
    email: str
    name: str
    role: Role
    avatar_url: Optional[str] = None
    grade_level: Optional[str] = None
    school: Optional[str] = None
    created_at: str = ""


class AuthResponse(BaseModel):
    access_token: str
    refresh_token: str = ""
    token_type: str = "bearer"
    user: UserOut


# ===========================================================================
# Classes
# ===========================================================================


class ClassCreate(BaseModel):
    name: str = Field(min_length=1, max_length=120)
    subject: str = Field(min_length=1, max_length=80)
    description: Optional[str] = Field(default=None, max_length=500)
    grade_level: Optional[str] = Field(default=None, max_length=60)


class ClassUpdate(BaseModel):
    name: Optional[str] = Field(default=None, min_length=1, max_length=120)
    subject: Optional[str] = Field(default=None, min_length=1, max_length=80)
    description: Optional[str] = Field(default=None, max_length=500)
    grade_level: Optional[str] = Field(default=None, max_length=60)


class ClassOut(BaseModel):
    id: str
    name: str
    subject: str
    description: Optional[str] = None
    grade_level: Optional[str] = None
    # What a student types to enrol.
    join_code: str
    student_count: int = 0
    topic_count: int = 0
    assignment_count: int = 0
    submission_count: int = 0
    graded_count: int = 0
    created_at: str = ""


class StudentClassOut(BaseModel):
    id: str
    name: str
    subject: str
    description: Optional[str] = None
    teacher_name: str = ""
    joined_at: str = ""


class JoinClassRequest(BaseModel):
    join_code: str = Field(min_length=3, max_length=20)

    @field_validator("join_code")
    @classmethod
    def _upper(cls, v: str) -> str:
        return v.strip().upper()


# ===========================================================================
# Topics
# ===========================================================================


class TopicCreate(BaseModel):
    title: str = Field(min_length=1, max_length=200)
    content: str = Field(default="", max_length=20000)
    resource_url: Optional[str] = Field(default=None, max_length=500)
    position: int = 0


class TopicUpdate(BaseModel):
    title: Optional[str] = Field(default=None, min_length=1, max_length=200)
    content: Optional[str] = Field(default=None, max_length=20000)
    resource_url: Optional[str] = Field(default=None, max_length=500)
    position: Optional[int] = None
    published: Optional[bool] = None


class TopicOut(BaseModel):
    id: str
    class_id: str
    title: str
    content: str = ""
    resource_url: Optional[str] = None
    position: int = 0
    published: bool = True
    created_at: str = ""


# ===========================================================================
# Assignments
# ===========================================================================


class AssignmentCreate(BaseModel):
    title: str = Field(min_length=1, max_length=200)
    instructions: str = Field(default="", max_length=10000)
    topic_id: Optional[str] = None
    due_at: Optional[datetime] = None
    max_points: int = Field(default=100, ge=1, le=1000)


class AssignmentUpdate(BaseModel):
    title: Optional[str] = Field(default=None, min_length=1, max_length=200)
    instructions: Optional[str] = Field(default=None, max_length=10000)
    topic_id: Optional[str] = None
    due_at: Optional[datetime] = None
    max_points: Optional[int] = Field(default=None, ge=1, le=1000)
    published: Optional[bool] = None


class AssignmentOut(BaseModel):
    id: str
    class_id: str
    class_name: str = ""
    subject: str = ""
    topic_id: Optional[str] = None
    title: str
    instructions: str = ""
    due_at: Optional[str] = None
    max_points: int = 100
    published: bool = True
    created_at: str = ""

    # Student-facing: have they submitted, and what did Gemma say?
    submission_id: Optional[str] = None
    submission_status: Optional[str] = None
    ai_score: Optional[float] = None

    # Teacher-facing.
    submission_count: int = 0


# ===========================================================================
# Submissions
# ===========================================================================


class SubmissionCreate(BaseModel):
    # The typed answer. This is what Gemma actually reads and grades.
    content: str = Field(min_length=1, max_length=20000)

    @field_validator("content")
    @classmethod
    def _not_blank(cls, v: str) -> str:
        cleaned = v.strip()
        if not cleaned:
            raise ValueError("Write an answer before submitting")
        return cleaned


class WeakConcept(BaseModel):
    concept: str
    why: str = ""


class Mistake(BaseModel):
    what: str
    why_wrong: str = ""
    correction: str = ""


class AIFeedback(BaseModel):
    """Gemma's evaluation of one submission. Never written by a human."""

    score: float = 0
    verdict: str = ""
    accuracy: str = ""
    understanding: str = ""
    strengths: list[str] = []
    weak_concepts: list[WeakConcept] = []
    mistakes: list[Mistake] = []
    suggestions: list[str] = []
    next_step: str = ""
    generated_by: str = ""


class SubmissionOut(BaseModel):
    id: str
    assignment_id: str
    assignment_title: str = ""
    student_id: str
    student_name: str = ""
    content: str
    status: str = "submitted"
    ai_score: Optional[float] = None
    ai_feedback: Optional[AIFeedback] = None
    submitted_at: str = ""
    graded_at: Optional[str] = None


# ===========================================================================
# Teacher AI report
# ===========================================================================


class StudentInsight(BaseModel):
    student_id: str = ""
    student_name: str
    weak_in: str
    # Not "they are weak" — the wrong idea they are actually holding.
    reason: str
    recommendation: str


class CommonMistake(BaseModel):
    mistake: str
    students_affected: int = 0
    teaching_note: str = ""


class ClassReportOut(BaseModel):
    headline: str = ""
    students: list[StudentInsight] = []
    common_mistakes: list[CommonMistake] = []
    class_recommendations: list[str] = []
    doing_well: list[str] = []
    generated_by: str = ""
    created_at: str = ""


# ===========================================================================
# Assessment (adaptive)
# ===========================================================================


class AssessmentStart(BaseModel):
    subject: str = Field(default="General", max_length=80)
    question_count: int = Field(default=8, ge=3, le=20)


class AssessmentQuestion(BaseModel):
    assessment_id: str
    item_id: str
    position: int
    total: int
    question: str
    options: list[str]
    difficulty: str = "medium"
    concept: str = ""
    # correct_index is deliberately NOT sent before the student answers.


class AssessmentAnswer(BaseModel):
    item_id: str
    answer_index: int = Field(ge=0, le=3)


class AssessmentAnswerOut(BaseModel):
    is_correct: bool
    correct_index: int
    explanation: str = ""
    asked: int
    correct: int
    total: int
    finished: bool = False
    # Present only when finished.
    next_question: Optional[AssessmentQuestion] = None


class LearningProfile(BaseModel):
    """Gemma's read of how this student learns. Every number from the model."""

    learning_speed: float = 0
    confidence: float = 0
    critical_thinking: float = 0
    problem_solving: float = 0
    concept_understanding: float = 0
    exam_readiness: float = 0
    focus_level: float = 0
    consistency: float = 0
    strong_subjects: list[str] = []
    weak_subjects: list[str] = []
    recommendations: list[str] = []
    summary: str = ""
    accuracy: float = 0
    questions_answered: int = 0
    generated_by: str = ""


class AssessmentResultOut(BaseModel):
    id: str
    subject: str
    asked: int
    correct: int
    profile: LearningProfile
    completed_at: str = ""
    items: list[dict[str, Any]] = []


class AssessmentSummary(BaseModel):
    id: str
    subject: str
    asked: int
    correct: int
    status: str
    profile: Optional[LearningProfile] = None
    summary: str = ""
    started_at: str = ""
    completed_at: Optional[str] = None


# ===========================================================================
# Study planner
# ===========================================================================


class StudyPlanRequest(BaseModel):
    subjects: list[str] = Field(min_length=1, max_length=15)
    weak_subjects: list[str] = Field(default=[], max_length=15)
    daily_hours: float = Field(default=2, gt=0, le=16)
    exam_date: Optional[date] = None
    goals: Optional[str] = Field(default=None, max_length=1000)

    @field_validator("subjects", "weak_subjects")
    @classmethod
    def _clean(cls, v: list[str]) -> list[str]:
        return [s.strip() for s in v if s.strip()]


class PlanBlock(BaseModel):
    time: str = ""
    activity: str
    subject: str = ""
    type: str = "learn"  # learn | practice | revise | break


class PlanDay(BaseModel):
    day: str = ""
    focus: str = ""
    blocks: list[PlanBlock] = []


class StudyPlanOut(BaseModel):
    id: str = ""
    overview: str = ""
    priority_subjects: list[str] = []
    daily_schedule: list[PlanDay] = []
    revision_plan: list[str] = []
    practice_sessions: list[str] = []
    weekly_goals: list[str] = []
    break_advice: str = ""
    motivation: str = ""
    days_until_exam: Optional[int] = None
    exam_date: Optional[str] = None
    daily_hours: float = 0
    generated_by: str = ""
    created_at: str = ""


# ===========================================================================
# AI tutor
# ===========================================================================


class ChatRequest(BaseModel):
    message: str = Field(min_length=1, max_length=4000)

    @field_validator("message")
    @classmethod
    def _clean(cls, v: str) -> str:
        cleaned = v.strip()
        if not cleaned:
            raise ValueError("Say something")
        return cleaned


class ChatMessage(BaseModel):
    id: str = ""
    role: Literal["user", "assistant"]
    content: str
    created_at: str = ""


class ChatResponse(BaseModel):
    reply: ChatMessage
    generated_by: str = ""


# ===========================================================================
# Dashboards
# ===========================================================================


class StudentDashboardOut(BaseModel):
    user: UserOut
    classes: list[StudentClassOut] = []
    upcoming: list[AssignmentOut] = []
    recent_submissions: list[SubmissionOut] = []
    latest_profile: Optional[LearningProfile] = None
    assignments_total: int = 0
    submitted_count: int = 0
    average_score: float = 0
    has_active_assessment: bool = False


class TeacherDashboardOut(BaseModel):
    user: UserOut
    classes: list[ClassOut] = []
    total_students: int = 0
    ungraded_count: int = 0


# ===========================================================================
# Parent
# ===========================================================================


class LinkChildRequest(BaseModel):
    student_email: EmailStr
    relationship: str = Field(default="parent", max_length=40)


class ChildOut(BaseModel):
    id: str
    name: str
    email: str
    avatar_url: Optional[str] = None
    grade_level: Optional[str] = None
    school: Optional[str] = None
    relationship: str = "parent"


class ParentSummaryOut(BaseModel):
    """Plain language, no marks presented as a verdict, never a ranking."""

    headline: str = ""
    doing_well: list[str] = []
    needs_work: list[str] = []
    explanation: str = ""
    how_you_can_help: str = ""
    focus_areas: list[str] = []
    summary: str = ""
    period: str = "week"
    generated_by: str = ""
    created_at: str = ""


class ChildProgressOut(BaseModel):
    child: ChildOut
    classes: list[dict[str, Any]] = []
    assignments_total: int = 0
    submitted_count: int = 0
    average_score: float = 0
    recent_submissions: list[dict[str, Any]] = []
    assessments: list[AssessmentSummary] = []
    latest_profile: Optional[LearningProfile] = None


class ReportRequest(BaseModel):
    period: Period = "week"


# ===========================================================================
# System
# ===========================================================================


class HealthOut(BaseModel):
    status: str
    version: str
    database: dict[str, Any]
    ai: dict[str, Any]
