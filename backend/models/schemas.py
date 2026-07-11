from pydantic import BaseModel, EmailStr
from typing import Optional, List, Dict, Any
from datetime import datetime


# Auth Schemas
class SignUpRequest(BaseModel):
    name: str
    email: str
    password: str


class SignInRequest(BaseModel):
    email: str
    password: str


class AuthResponse(BaseModel):
    token: str
    user: Dict[str, Any]


# Quiz Schemas
class QuestionSchema(BaseModel):
    id: str
    text: str
    options: List[str]
    correct_index: int
    subject: str = ""
    topic: str = ""
    difficulty: str = "medium"


class QuizSchema(BaseModel):
    id: str
    title: str
    subject: str
    questions: List[QuestionSchema]
    time_limit_minutes: int = 10
    created_at: str = ""
    type: str = "baseline"


class QuizResultSchema(BaseModel):
    quiz_id: str
    user_id: str
    selected_answers: List[int]
    score: int
    total_questions: int
    question_analysis: Dict[str, Any] = {}
    completed_at: str = ""


# Learning DNA Schemas
class MisconceptionSchema(BaseModel):
    id: str
    concept: str
    description: str
    severity: str = "medium"
    detected_at: str = ""
    resolved: bool = False


class ForgettingCurvePointSchema(BaseModel):
    concept: str
    retention_probability: float
    predicted_date: str
    alert_message: str


class LearningDNASchema(BaseModel):
    learning_speed: float = 0.5
    confidence_level: float = 0.5
    memory_retention: float = 0.5
    attention_span: float = 0.5
    revision_quality: float = 0.5
    critical_thinking: float = 0.5
    misconceptions: List[MisconceptionSchema] = []
    forgetting_curve: List[ForgettingCurvePointSchema] = []
    last_updated: str = ""


# Coach Schemas
class CoachPlanRequest(BaseModel):
    available_minutes: int = 45


class CoachPlanResponse(BaseModel):
    plan: str


# Dashboard Schemas
class ClassAnalyticsResponse(BaseModel):
    total_students: int
    average_score: float
    struggling_students: int
    top_performers: int
    subject_breakdown: Dict[str, float]
    class_heatmap: List[Dict[str, Any]]