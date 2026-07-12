"""
Tests for the parts that must not be wrong.

Everything Mindrion claims about a student traces back to these four modules. If
the forgetting curve is wrong, the app lies to students about when they will
forget. If mastery is wrong, the Dream Exam targets the wrong concepts. These
are pure functions over real inputs, so they are cheap to test and there is no
excuse for not testing them.

    cd backend && ./.venv/bin/python -m pytest tests/ -v
"""

from __future__ import annotations

import sys
from datetime import datetime, timedelta, timezone
from pathlib import Path

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

from services import dna_service, mastery, memory, prediction, wellbeing  # noqa: E402

NOW = datetime(2026, 7, 12, 12, 0, tzinfo=timezone.utc)


# ===========================================================================
# The forgetting curve
# ===========================================================================


class TestForgettingCurve:
    def test_retention_is_total_immediately_after_learning(self):
        assert memory.retention(days_elapsed=0, stability_days=2) == 1.0

    def test_retention_decays_monotonically(self):
        values = [memory.retention(d, stability_days=3) for d in range(0, 15)]
        assert values == sorted(values, reverse=True)
        assert values[-1] < values[0]

    def test_a_more_stable_memory_decays_more_slowly(self):
        fragile = memory.retention(days_elapsed=5, stability_days=1)
        durable = memory.retention(days_elapsed=5, stability_days=30)
        assert durable > fragile

    def test_days_until_inverts_the_curve(self):
        """If we say retention hits 0.65 in N days, then at N days it must be 0.65."""
        stability = 4.0
        days = memory.days_until(0.65, stability_days=stability)
        assert memory.retention(days, stability) == pytest.approx(0.65, abs=1e-6)

    def test_successful_recall_strengthens_the_memory(self):
        """The spacing effect. This is why review intervals grow."""
        stability = memory.update_stability(2.0, was_correct=True)
        assert stability > 2.0

    def test_failure_sets_the_memory_back(self):
        stability = memory.update_stability(10.0, was_correct=False)
        assert stability < 10.0
        # But not to zero -- they have still seen it before.
        assert stability > 0

    def test_a_hard_question_answered_right_is_stronger_evidence(self):
        easy = memory.update_stability(2.0, was_correct=True, difficulty="easy")
        hard = memory.update_stability(2.0, was_correct=True, difficulty="hard")
        assert hard > easy

    def test_repeated_review_produces_a_durable_memory(self):
        """Four successful recalls should carry a concept well past a week."""
        stability = 1.8
        for _ in range(4):
            stability = memory.update_stability(stability, was_correct=True)
        assert memory.retention(7, stability) > 0.65

    def test_forecast_flags_a_decayed_concept_as_critical(self):
        forecast = memory.forecast(
            subject="Physics",
            concept="Vectors",
            stability_days=1.5,
            last_correct_at=NOW - timedelta(days=10),
            last_seen_at=NOW - timedelta(days=10),
            now=NOW,
        )
        assert forecast.urgency == "critical"
        assert forecast.retention_now < 0.65
        assert "Vectors" in memory.human_alert(forecast)

    def test_forecast_leaves_a_fresh_strong_concept_alone(self):
        forecast = memory.forecast(
            subject="Maths",
            concept="Algebra",
            stability_days=60,
            last_correct_at=NOW - timedelta(days=1),
            last_seen_at=NOW - timedelta(days=1),
            now=NOW,
        )
        assert forecast.urgency == "stable"
        assert forecast.retention_now > 0.9

    def test_forecast_orders_the_most_endangered_concept_first(self):
        rows = [
            {
                "subject": "Maths",
                "concept": "Safe",
                "stability_days": 90,
                "last_correct_at": (NOW - timedelta(days=1)).isoformat(),
                "last_seen_at": (NOW - timedelta(days=1)).isoformat(),
            },
            {
                "subject": "Physics",
                "concept": "Fading",
                "stability_days": 1.2,
                "last_correct_at": (NOW - timedelta(days=8)).isoformat(),
                "last_seen_at": (NOW - timedelta(days=8)).isoformat(),
            },
        ]
        forecasts = memory.forecast_all(rows, now=NOW)
        assert forecasts[0].concept == "Fading"


# ===========================================================================
# Grading and mastery
# ===========================================================================


def question(
    topic="Vectors",
    correct=1,
    difficulty="medium",
    rationale=None,
    subject="Physics",
):
    return {
        "text": f"A question about {topic}",
        "options": ["A", "B", "C", "D"],
        "correct_index": correct,
        "topic": topic,
        "subject": subject,
        "difficulty": difficulty,
        "distractor_rationale": rationale
        or {
            "0": "Treated the vector as a scalar and ignored direction.",
            "1": "Correct — resolved into components first.",
            "2": "Added magnitudes instead of components.",
            "3": "Used the wrong trig function.",
        },
        "explanation": "Resolve into components before adding.",
    }


class TestGrading:
    def test_scores_correctly(self):
        paper = mastery.grade([question(), question(), question()], [1, 1, 0])
        assert paper.score == 2
        assert paper.total == 3
        assert paper.accuracy == pytest.approx(2 / 3)

    def test_a_wrong_answer_carries_the_diagnosis_for_that_option(self):
        """This is the whole product: WHICH wrong answer, not just wrong."""
        paper = mastery.grade([question()], [0])
        graded = paper.graded[0]
        assert not graded.is_correct
        assert graded.diagnosis == "Treated the vector as a scalar and ignored direction."

    def test_a_correct_answer_carries_no_diagnosis(self):
        paper = mastery.grade([question()], [1])
        assert paper.graded[0].is_correct
        assert paper.graded[0].diagnosis == ""

    def test_an_unanswered_question_is_marked_as_such(self):
        paper = mastery.grade([question()], [-1])
        assert not paper.graded[0].is_correct
        assert "unanswered" in paper.graded[0].diagnosis.lower()

    def test_short_answer_lists_do_not_crash(self):
        """A client that sends too few answers must not take the server down."""
        paper = mastery.grade([question(), question()], [1])
        assert paper.total == 2
        assert paper.graded[1].chosen_index == -1


class TestMastery:
    def test_a_new_concept_seeds_from_what_the_paper_showed(self):
        paper = mastery.grade([question(), question()], [1, 1])
        rows, _ = mastery.apply_to_mastery(paper, [], "student-1", now=NOW)

        assert len(rows) == 1
        assert rows[0]["concept"] == "Vectors"
        assert rows[0]["mastery"] > 0.5
        assert rows[0]["attempts"] == 2

    def test_getting_it_wrong_lowers_mastery(self):
        existing = [
            {
                "student_id": "s1",
                "subject": "Physics",
                "concept": "Vectors",
                "mastery": 0.7,
                "attempts": 5,
                "correct": 4,
                "stability_days": 4.0,
                "last_correct_at": NOW.isoformat(),
            }
        ]
        paper = mastery.grade([question()], [0])
        rows, _ = mastery.apply_to_mastery(paper, existing, "s1", now=NOW)
        assert rows[0]["mastery"] < 0.7

    def test_one_lucky_answer_cannot_flip_a_weak_concept_to_mastered(self):
        """Guards against a single guess rewriting the twin."""
        existing = [
            {
                "student_id": "s1",
                "subject": "Physics",
                "concept": "Vectors",
                "mastery": 0.2,
                "attempts": 8,
                "correct": 2,
                "stability_days": 2.0,
                "last_correct_at": None,
            }
        ]
        paper = mastery.grade([question()], [1])
        rows, _ = mastery.apply_to_mastery(paper, existing, "s1", now=NOW)
        assert rows[0]["mastery"] < 0.8

    def test_crossing_the_mastery_line_emits_a_mastered_event(self):
        """The Memory Timeline is built from these — they must fire on transitions."""
        existing = [
            {
                "student_id": "s1",
                "subject": "Physics",
                "concept": "Vectors",
                "mastery": 0.78,
                "attempts": 2,
                "correct": 2,
                "stability_days": 5.0,
                "last_correct_at": NOW.isoformat(),
            }
        ]
        paper = mastery.grade([question(), question(), question()], [1, 1, 1])
        _, events = mastery.apply_to_mastery(paper, existing, "s1", now=NOW)
        assert any(e["event"] == "mastered" for e in events)

    def test_slipping_back_emits_a_forgot_event(self):
        existing = [
            {
                "student_id": "s1",
                "subject": "Physics",
                "concept": "Vectors",
                "mastery": 0.60,
                "attempts": 3,
                "correct": 2,
                "stability_days": 4.0,
                "last_correct_at": NOW.isoformat(),
            }
        ]
        paper = mastery.grade([question(), question(), question()], [0, 0, 0])
        _, events = mastery.apply_to_mastery(paper, existing, "s1", now=NOW)
        assert any(e["event"] == "forgot" for e in events)

    def test_review_rows_are_built_for_every_concept(self):
        rows = [
            {
                "student_id": "s1",
                "subject": "Physics",
                "concept": "Vectors",
                "mastery": 0.5,
                "attempts": 3,
                "stability_days": 2.0,
                "last_correct_at": (NOW - timedelta(days=3)).isoformat(),
                "last_seen_at": (NOW - timedelta(days=3)).isoformat(),
            }
        ]
        reviews = mastery.build_review_rows("s1", rows)
        assert len(reviews) == 1
        assert reviews[0]["concept"] == "Vectors"
        assert "predicted_forget_at" in reviews[0]


# ===========================================================================
# The twin
# ===========================================================================


class TestLearningDNA:
    def test_a_new_student_is_neutral_and_says_it_knows_nothing(self):
        profile = dna_service.compute(
            attempts=[], mastery=[], sessions=[], misconceptions=[], now=NOW
        )
        assert profile["confidence_in_model"] == 0.0
        assert profile["data_points"] == 0
        assert profile["learning_style"] == "unknown"
        assert profile["peak_hour"] is None

    def test_all_metrics_stay_inside_zero_to_one(self):
        attempts = [
            {
                "accuracy": 0.9,
                "completed_at": (NOW - timedelta(days=i)).isoformat(),
                "responses": [1, 1, 1],
                "per_question": [
                    {"is_correct": True, "difficulty": "hard"},
                    {"is_correct": True, "difficulty": "easy"},
                ],
            }
            for i in range(12)
        ]
        profile = dna_service.compute(
            attempts=attempts, mastery=[], sessions=[], misconceptions=[], now=NOW
        )
        for key in dna_service.METRIC_KEYS:
            assert 0.0 <= profile[key] <= 1.0, f"{key} escaped 0..1: {profile[key]}"

    def test_confidence_in_the_model_grows_with_evidence(self):
        def profile_with(n):
            attempts = [
                {
                    "accuracy": 0.7,
                    "completed_at": NOW.isoformat(),
                    "responses": [1],
                    "per_question": [{"is_correct": True, "difficulty": "medium"}],
                }
                for _ in range(n)
            ]
            return dna_service.compute(
                attempts=attempts, mastery=[], sessions=[], misconceptions=[], now=NOW
            )["confidence_in_model"]

        assert profile_with(1) < profile_with(6) < profile_with(20)

    def test_memorising_scores_lower_on_critical_thinking_than_reasoning(self):
        """Aces the easy questions, fails the hard ones -> that is memorisation."""
        memoriser = dna_service.compute(
            attempts=[
                {
                    "accuracy": 0.5,
                    "completed_at": NOW.isoformat(),
                    "responses": [1, 1, 1, 1],
                    "per_question": [
                        {"is_correct": True, "difficulty": "easy"},
                        {"is_correct": True, "difficulty": "easy"},
                        {"is_correct": False, "difficulty": "hard"},
                        {"is_correct": False, "difficulty": "hard"},
                    ],
                }
            ],
            mastery=[],
            sessions=[],
            misconceptions=[],
            now=NOW,
        )
        reasoner = dna_service.compute(
            attempts=[
                {
                    "accuracy": 0.75,
                    "completed_at": NOW.isoformat(),
                    "responses": [1, 1, 1, 1],
                    "per_question": [
                        {"is_correct": True, "difficulty": "easy"},
                        {"is_correct": False, "difficulty": "easy"},
                        {"is_correct": True, "difficulty": "hard"},
                        {"is_correct": True, "difficulty": "hard"},
                    ],
                }
            ],
            mastery=[],
            sessions=[],
            misconceptions=[],
            now=NOW,
        )
        assert reasoner["critical_thinking"] > memoriser["critical_thinking"]

    def test_active_misconceptions_reduce_exam_readiness(self):
        rows = [
            {
                "subject": "Physics",
                "concept": "Vectors",
                "mastery": 0.8,
                "attempts": 5,
                "stability_days": 30,
                "last_correct_at": NOW.isoformat(),
                "last_seen_at": NOW.isoformat(),
            }
        ]
        clean = dna_service.compute(
            attempts=[], mastery=rows, sessions=[], misconceptions=[], now=NOW
        )
        burdened = dna_service.compute(
            attempts=[],
            mastery=rows,
            sessions=[],
            misconceptions=[
                {"status": "active", "severity": "high"},
                {"status": "active", "severity": "high"},
            ],
            now=NOW,
        )
        assert burdened["exam_readiness"] < clean["exam_readiness"]

    def test_growth_makes_no_claim_without_a_baseline(self):
        assert dna_service.growth_between({"confidence": 0.8}, {}) == {}

    def test_growth_is_reported_in_percentage_points(self):
        growth = dna_service.growth_between(
            {"confidence": 0.68}, {"confidence": 0.50}
        )
        assert growth["confidence"] == pytest.approx(18.0, abs=0.1)


# ===========================================================================
# Burnout
# ===========================================================================


def session(days_ago, minutes=60, hour=14):
    start = (NOW - timedelta(days=days_ago)).replace(hour=hour)
    return {
        "started_at": start.isoformat(),
        "actual_minutes": minutes,
        "planned_minutes": minutes,
        "completed": True,
    }


def attempt(days_ago, accuracy):
    return {
        "accuracy": accuracy,
        "completed_at": (NOW - timedelta(days=days_ago)).isoformat(),
        "responses": [1],
        "per_question": [{"is_correct": accuracy > 0.5, "difficulty": "medium"}],
    }


class TestBurnout:
    def test_no_data_does_not_invent_a_problem(self):
        result = wellbeing.assess(sessions=[], attempts=[], now=NOW)
        assert result.status == "healthy"
        assert result.signals == []

    def test_a_sane_workload_reads_as_healthy(self):
        sessions = [session(d, minutes=45) for d in range(1, 8, 2)]
        attempts = [attempt(d, 0.75) for d in range(1, 6)]
        result = wellbeing.assess(sessions=sessions, attempts=attempts, now=NOW)
        assert result.status == "healthy"

    def test_grinding_while_getting_worse_is_the_signal_that_matters(self):
        """Effort up, results down — the pattern the feature exists to catch."""
        sessions = [session(d, minutes=300) for d in range(0, 6)] + [
            session(d, minutes=30) for d in range(8, 13)
        ]
        # Scores sliding: oldest 85% -> newest 40%.
        attempts = [
            attempt(0, 0.40),
            attempt(2, 0.50),
            attempt(4, 0.62),
            attempt(6, 0.75),
            attempt(8, 0.85),
        ]
        result = wellbeing.assess(sessions=sessions, attempts=attempts, now=NOW)

        assert result.status == "at_risk"
        assert any("lower" in s or "drop" in s.lower() for s in result.signals)
        assert result.recommended_action

    def test_marathon_days_are_flagged(self):
        sessions = [session(d, minutes=400) for d in range(0, 5)]
        result = wellbeing.assess(sessions=sessions, attempts=[], now=NOW)
        assert result.status in ("watch", "at_risk")
        assert result.metrics["days_over_limit"] >= 3

    def test_late_night_study_is_noticed(self):
        sessions = [session(d, minutes=90, hour=23) for d in range(0, 6)]
        result = wellbeing.assess(sessions=sessions, attempts=[], now=NOW)
        assert result.metrics["late_night_sessions"] >= 5


# ===========================================================================
# Prediction
# ===========================================================================


class TestPrediction:
    def test_no_data_produces_no_prediction_rather_than_a_guess(self):
        result = prediction.predict(
            attempts=[], mastery=[], misconceptions=[], now=NOW
        )
        assert result.confidence == 0.0
        assert result.predicted_grade == "—"

    def test_grade_bands_map_correctly(self):
        assert prediction.grade_for(95) == "A+"
        assert prediction.grade_for(72) == "B"
        assert prediction.grade_for(30) == "F"

    def test_a_rising_student_is_projected_above_their_average(self):
        rising = [attempt(d, a) for d, a in [(1, 0.85), (5, 0.75), (9, 0.65), (13, 0.55)]]
        result = prediction.predict(
            attempts=rising, mastery=[], misconceptions=[], days_until_exam=30, now=NOW
        )
        assert result.current_trajectory > 0
        assert result.confidence > 0

    def test_misconceptions_are_costed_against_the_projection(self):
        attempts = [attempt(d, 0.75) for d in range(1, 6)]
        rows = [
            {
                "subject": "Physics",
                "concept": "Vectors",
                "mastery": 0.75,
                "attempts": 5,
                "stability_days": 20,
                "last_correct_at": NOW.isoformat(),
                "last_seen_at": NOW.isoformat(),
            }
        ]
        clean = prediction.predict(
            attempts=attempts, mastery=rows, misconceptions=[], now=NOW
        )
        burdened = prediction.predict(
            attempts=attempts,
            mastery=rows,
            misconceptions=[
                {"status": "active", "severity": "high", "concept": "Vectors"}
            ],
            now=NOW,
        )
        assert burdened.predicted_score < clean.predicted_score
        assert burdened.breakdown["misconception_penalty"] > 0

    def test_fixing_a_misconception_appears_as_a_scenario(self):
        attempts = [attempt(d, 0.6) for d in range(1, 5)]
        result = prediction.predict(
            attempts=attempts,
            mastery=[],
            misconceptions=[
                {"status": "active", "severity": "high", "concept": "Vectors"}
            ],
            now=NOW,
        )
        assert any("misconception" in s.change.lower() for s in result.scenarios)

    def test_every_scenario_improves_on_doing_nothing(self):
        attempts = [attempt(d, 0.6) for d in range(1, 5)]
        result = prediction.predict(
            attempts=attempts, mastery=[], misconceptions=[], days_until_exam=30, now=NOW
        )
        for scenario in result.scenarios:
            assert scenario.delta >= 0, f"{scenario.change} made things worse"

    def test_scores_are_bounded(self):
        attempts = [attempt(d, 1.0) for d in range(1, 10)]
        result = prediction.predict(
            attempts=attempts, mastery=[], misconceptions=[], days_until_exam=300, now=NOW
        )
        assert 0 <= result.predicted_score <= 100
        for scenario in result.scenarios:
            assert 0 <= scenario.predicted_score <= 100
