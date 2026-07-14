"""
Tests for AIService — the layer between Gemma and the student.

A language model will occasionally return three options instead of four, a score
of "85%" instead of 85, a correct_index of 7, or prose wrapped around its JSON.
Every one of those, passed through unchecked, corrupts something a student sees:
a question that marks a right answer wrong, a score of 850, a crash mid-exam.

So AIService validates everything before it reaches a user, and these tests hold
it to that. They run against a fake provider — no network, no API key, no cost.

    cd backend && ./.venv/bin/python -m pytest tests/ -v
"""

from __future__ import annotations

import json
import sys
from pathlib import Path
from typing import Any

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

from ai.service import AIService, AIUnavailable  # noqa: E402
from core.config import settings  # noqa: E402
from llm.base import LLMMessage, LLMProvider, LLMResult, LLMUnavailable  # noqa: E402


@pytest.fixture(autouse=True)
def with_api_key(monkeypatch):
    """Pretend a key is configured.

    These tests are about what AIService does with a *response*, not about the
    no-key path — which has its own test that clears this.
    """
    monkeypatch.setattr(settings, "openrouter_api_key", "test-key", raising=False)


class FakeGemma(LLMProvider):
    """Returns whatever we tell it to, so we can test how AIService copes."""

    name = "fake"

    def __init__(self, reply: Any = None, *, raises: Exception | None = None):
        self.reply = reply
        self.raises = raises
        self.calls: list[list[LLMMessage]] = []

    @property
    def model_id(self) -> str:
        return "fake/gemma-4"

    async def chat(self, messages: list[LLMMessage], **_: Any) -> LLMResult:
        self.calls.append(messages)
        if self.raises:
            raise self.raises
        text = (
            self.reply
            if isinstance(self.reply, str)
            else json.dumps(self.reply)
        )
        return LLMResult(text=text, model=self.model_id, provider=self.name)

    async def health(self) -> dict[str, Any]:
        return {"reachable": True}


def service(reply: Any = None, *, raises: Exception | None = None) -> AIService:
    return AIService(provider=FakeGemma(reply, raises=raises))


VALID_QUESTION = {
    "question": "What does a nested loop do?",
    "options": ["A", "B", "C", "D"],
    "correct_index": 2,
    "difficulty": "hard",
    "concept": "Loops",
    "explanation": "Because the inner loop runs fully per outer iteration.",
}


# ===========================================================================
# Assessment questions — the highest-stakes validation in the product
# ===========================================================================


class TestNextQuestion:
    @pytest.mark.asyncio
    async def test_a_valid_question_passes_through(self):
        q = await service(VALID_QUESTION).next_question(
            subject="CS", position=1, target=8, history=[]
        )
        assert q["question"] == VALID_QUESTION["question"]
        assert q["correct_index"] == 2
        assert q["difficulty"] == "hard"
        assert len(q["options"]) == 4

    @pytest.mark.asyncio
    async def test_three_options_is_rejected(self):
        """A 3-option question would break the 4-button UI and mis-index answers."""
        bad = {**VALID_QUESTION, "options": ["A", "B", "C"]}
        with pytest.raises(AIUnavailable):
            await service(bad).next_question(
                subject="CS", position=1, target=8, history=[]
            )

    @pytest.mark.asyncio
    async def test_an_out_of_range_answer_is_rejected(self):
        """correct_index=7 with 4 options would mark every answer wrong."""
        bad = {**VALID_QUESTION, "correct_index": 7}
        with pytest.raises(AIUnavailable):
            await service(bad).next_question(
                subject="CS", position=1, target=8, history=[]
            )

    @pytest.mark.asyncio
    async def test_a_missing_answer_is_rejected(self):
        bad = {**VALID_QUESTION, "correct_index": None}
        with pytest.raises(AIUnavailable):
            await service(bad).next_question(
                subject="CS", position=1, target=8, history=[]
            )

    @pytest.mark.asyncio
    async def test_an_empty_question_is_rejected(self):
        bad = {**VALID_QUESTION, "question": "   "}
        with pytest.raises(AIUnavailable):
            await service(bad).next_question(
                subject="CS", position=1, target=8, history=[]
            )

    @pytest.mark.asyncio
    async def test_a_nonsense_difficulty_falls_back_rather_than_failing(self):
        """Difficulty is cosmetic — do not fail an otherwise good question over it."""
        q = await service({**VALID_QUESTION, "difficulty": "impossible"}).next_question(
            subject="CS", position=1, target=8, history=[]
        )
        assert q["difficulty"] == "medium"

    @pytest.mark.asyncio
    async def test_json_wrapped_in_prose_and_fences_is_still_parsed(self):
        """Models pad their JSON. That is not a reason to fail an exam."""
        noisy = (
            "Sure! Here is the question:\n\n```json\n"
            + json.dumps(VALID_QUESTION)
            + "\n```\nHope that helps."
        )
        q = await service(noisy).next_question(
            subject="CS", position=1, target=8, history=[]
        )
        assert q["correct_index"] == 2

    @pytest.mark.asyncio
    async def test_the_model_is_shown_the_history_it_must_adapt_to(self):
        """If the history never reaches the prompt, the assessment is not adaptive."""
        fake = FakeGemma(VALID_QUESTION)
        svc = AIService(provider=fake)

        await svc.next_question(
            subject="CS",
            position=2,
            target=8,
            history=[
                {
                    "position": 1,
                    "concept": "Recursion",
                    "was_correct": False,
                    "question": "What is a base case?",
                }
            ],
        )

        prompt = fake.calls[0][-1].content
        assert "Recursion" in prompt
        assert "was_correct" in prompt


# ===========================================================================
# Grading
# ===========================================================================


class TestGrading:
    @pytest.mark.asyncio
    async def test_a_full_evaluation_is_preserved(self):
        reply = {
            "score": 72,
            "verdict": "You have the syntax but not the idea.",
            "accuracy": "The loop is right; the condition is not.",
            "understanding": "Reproduced, not understood.",
            "strengths": ["Correct loop syntax"],
            "weak_concepts": [
                {"concept": "Nested loops", "why": "Thinks the inner loop runs once."}
            ],
            "mistakes": [
                {"what": "i < n", "why_wrong": "Off by one.", "correction": "i <= n"}
            ],
            "suggestions": ["Trace a 3x3 nested loop by hand"],
            "next_step": "Trace it on paper.",
        }
        result = await service(reply).grade_submission(
            assignment_title="Loops",
            instructions="Explain nested loops",
            max_points=100,
            subject="CS",
            student_answer="a loop inside a loop",
        )

        assert result["score"] == 72
        # The diagnosis is the point, not the number.
        assert result["weak_concepts"][0]["concept"] == "Nested loops"
        assert "inner loop runs once" in result["weak_concepts"][0]["why"]
        assert result["mistakes"][0]["correction"] == "i <= n"
        assert result["generated_by"] == "fake/gemma-4"

    @pytest.mark.asyncio
    async def test_a_percentage_string_is_coerced(self):
        result = await service({**_min_grade(), "score": "85%"}).grade_submission(
            **_grade_args()
        )
        assert result["score"] == 85.0

    @pytest.mark.asyncio
    async def test_an_impossible_score_is_clamped(self):
        """A score of 850 would render as a 850% bar and break every average."""
        high = await service({**_min_grade(), "score": 850}).grade_submission(
            **_grade_args()
        )
        low = await service({**_min_grade(), "score": -20}).grade_submission(
            **_grade_args()
        )
        assert high["score"] == 100.0
        assert low["score"] == 0.0

    @pytest.mark.asyncio
    async def test_a_missing_score_does_not_crash(self):
        result = await service({"verdict": "ok"}).grade_submission(**_grade_args())
        assert result["score"] == 0.0

    @pytest.mark.asyncio
    async def test_malformed_lists_are_dropped_not_crashed_on(self):
        """A model that returns a string where a list belongs must not 500."""
        reply = {
            "score": 60,
            "weak_concepts": "just a string",
            "mistakes": [None, 42, {"what": "real one"}],
            "strengths": None,
        }
        result = await service(reply).grade_submission(**_grade_args())
        assert result["weak_concepts"] == []
        assert result["strengths"] == []
        assert len(result["mistakes"]) == 1
        assert result["mistakes"][0]["what"] == "real one"

    @pytest.mark.asyncio
    async def test_the_students_answer_actually_reaches_the_model(self):
        fake = FakeGemma(_min_grade())
        svc = AIService(provider=fake)

        await svc.grade_submission(
            assignment_title="Loops",
            instructions="Explain nested loops",
            max_points=100,
            subject="CS",
            student_answer="MY UNIQUE ANSWER TEXT",
            topic_title="Iteration",
            topic_content="A loop repeats a block.",
        )

        prompt = fake.calls[0][-1].content
        assert "MY UNIQUE ANSWER TEXT" in prompt
        # The teacher's own material must be given as context, or the marking is
        # against a syllabus the model invented.
        assert "Iteration" in prompt


def _min_grade() -> dict[str, Any]:
    return {"score": 50, "verdict": "ok"}


def _grade_args() -> dict[str, Any]:
    return {
        "assignment_title": "T",
        "instructions": "I",
        "max_points": 100,
        "subject": "CS",
        "student_answer": "A",
    }


# ===========================================================================
# The learning profile
# ===========================================================================


class TestProfile:
    @pytest.mark.asyncio
    async def test_every_metric_is_clamped_to_0_100(self):
        reply = {
            "learning_speed": 150,
            "confidence": -30,
            "critical_thinking": "70",
            "problem_solving": None,
            "concept_understanding": 65,
            "exam_readiness": 80,
            "focus_level": 55,
            "consistency": 60,
            "summary": "Solid.",
        }
        p = await service(reply).assessment_profile(
            subject="CS", history=[], asked=8, correct=6
        )

        assert p["learning_speed"] == 100
        assert p["confidence"] == 0
        assert p["critical_thinking"] == 70
        assert p["problem_solving"] == 50  # missing → neutral, not a crash
        for key in (
            "learning_speed",
            "confidence",
            "critical_thinking",
            "problem_solving",
            "concept_understanding",
            "exam_readiness",
            "focus_level",
            "consistency",
        ):
            assert 0 <= p[key] <= 100

    @pytest.mark.asyncio
    async def test_accuracy_is_computed_not_taken_from_the_model(self):
        """The model may not do arithmetic. We already know the real answer."""
        p = await service({"summary": "x"}).assessment_profile(
            subject="CS", history=[], asked=8, correct=6
        )
        assert p["accuracy"] == 75.0
        assert p["questions_answered"] == 8

    @pytest.mark.asyncio
    async def test_a_zero_question_run_does_not_divide_by_zero(self):
        p = await service({"summary": "x"}).assessment_profile(
            subject="CS", history=[], asked=0, correct=0
        )
        assert p["accuracy"] == 0.0


# ===========================================================================
# Study plan
# ===========================================================================


class TestStudyPlan:
    @pytest.mark.asyncio
    async def test_a_plan_is_normalised(self):
        reply = {
            "overview": "Front-load databases.",
            "priority_subjects": ["Databases", "OOP"],
            "daily_schedule": [
                {
                    "day": "Day 1",
                    "focus": "Databases",
                    "blocks": [
                        {"time": "45 min", "activity": "Normalise 3 schemas",
                         "subject": "Databases", "type": "practice"},
                        {"time": "10 min", "activity": "Walk", "type": "break"},
                    ],
                }
            ],
            "motivation": "One real schema beats an hour of reading.",
        }
        plan = await service(reply).study_plan(
            subjects=["Databases"], weak_subjects=["Databases"], daily_hours=2
        )

        assert plan["overview"] == "Front-load databases."
        assert len(plan["daily_schedule"]) == 1
        assert len(plan["daily_schedule"][0]["blocks"]) == 2
        assert plan["daily_schedule"][0]["blocks"][1]["type"] == "break"

    @pytest.mark.asyncio
    async def test_a_block_with_no_activity_is_dropped(self):
        """An empty block would render as a blank row in the schedule."""
        reply = {
            "daily_schedule": [
                {"day": "Day 1", "blocks": [{"time": "1h", "activity": ""}]}
            ]
        }
        plan = await service(reply).study_plan(subjects=["X"], daily_hours=2)
        # The day had no usable blocks, so the day itself is dropped.
        assert plan["daily_schedule"] == []

    @pytest.mark.asyncio
    async def test_an_unknown_block_type_falls_back(self):
        reply = {
            "daily_schedule": [
                {"day": "D1", "blocks": [{"activity": "x", "type": "meditate"}]}
            ]
        }
        plan = await service(reply).study_plan(subjects=["X"], daily_hours=2)
        assert plan["daily_schedule"][0]["blocks"][0]["type"] == "learn"


# ===========================================================================
# Failure — the app must degrade honestly, never invent
# ===========================================================================


class TestFailure:
    @pytest.mark.asyncio
    async def test_no_api_key_produces_an_actionable_error(self, monkeypatch):
        # The real no-key path: clear the key the fixture set.
        monkeypatch.setattr(settings, "openrouter_api_key", "", raising=False)
        svc = AIService(provider=FakeGemma({}))

        with pytest.raises(AIUnavailable) as caught:
            await svc.grade_submission(**_grade_args())

        assert "OPENROUTER_API_KEY" in (caught.value.hint or "")

    @pytest.mark.asyncio
    async def test_an_unreachable_model_raises_rather_than_faking_a_grade(self):
        svc = service(raises=LLMUnavailable("Connection refused"))
        with pytest.raises(AIUnavailable):
            await svc.grade_submission(**_grade_args())

    @pytest.mark.asyncio
    async def test_unparseable_output_raises_rather_than_returning_junk(self):
        svc = service("I'm sorry, I can't help with that.")
        with pytest.raises(AIUnavailable):
            await svc.grade_submission(**_grade_args())

    @pytest.mark.asyncio
    async def test_a_json_array_where_an_object_belongs_is_rejected(self):
        svc = service([1, 2, 3])
        with pytest.raises(AIUnavailable):
            await svc.grade_submission(**_grade_args())

    @pytest.mark.asyncio
    async def test_the_tutor_refuses_to_return_an_empty_reply(self):
        svc = service("   ")
        with pytest.raises(AIUnavailable):
            await svc.tutor(message="hi", history=[])


# ===========================================================================
# The tutor
# ===========================================================================


class TestTutor:
    @pytest.mark.asyncio
    async def test_the_student_context_is_given_to_the_model(self):
        """A tutor that does not know the student is just a chatbot."""
        fake = FakeGemma("Here is how recursion works.")
        svc = AIService(provider=fake)

        reply = await svc.tutor(
            message="explain recursion",
            history=[],
            student_context={"last_assessment_profile": {"weak_subjects": ["Recursion"]}},
        )

        assert reply == "Here is how recursion works."
        system = fake.calls[0][0].content
        assert fake.calls[0][0].role == "system"
        assert "Recursion" in system

    @pytest.mark.asyncio
    async def test_prior_turns_are_replayed_so_it_remembers(self):
        fake = FakeGemma("ok")
        svc = AIService(provider=fake)

        await svc.tutor(
            message="and in Urdu?",
            history=[
                {"role": "user", "content": "explain loops"},
                {"role": "assistant", "content": "A loop repeats."},
            ],
        )

        roles = [m.role for m in fake.calls[0]]
        assert roles == ["system", "user", "assistant", "user"]
