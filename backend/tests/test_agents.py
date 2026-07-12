"""
The claim under test: nothing is hardcoded.

With NO language model and NO database, the agents must still produce output
that is genuinely derived from one specific student's measured state -- a Dream
Exam that targets their weak concepts and refuses to test what they have
mastered, a study plan that tells them what to skip, and a diagnosis that names
the wrong rule behind their wrong answers.

If these pass with the model switched off, the intelligence is in the data model
rather than in the prose, which is the whole architectural bet.

    cd backend && ./.venv/bin/python -m pytest tests/test_agents.py -v
"""

from __future__ import annotations

import sys
from datetime import datetime, timedelta, timezone
from pathlib import Path

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

from agents.analyst import analyst  # noqa: E402
from agents.examiner import examiner  # noqa: E402
from agents.planner import planner  # noqa: E402
from agents.support import motivation, parent_agent, teacher_agent  # noqa: E402
from db.repositories.learning_repo import question_repo  # noqa: E402
from llm.registry import NoModelProvider, set_llm  # noqa: E402
from services import dna_service, mastery, memory  # noqa: E402

NOW = datetime(2026, 7, 12, 12, 0, tzinfo=timezone.utc)


@pytest.fixture(autouse=True)
def no_model():
    """Force every agent onto its deterministic path."""
    set_llm(NoModelProvider())


# ---------------------------------------------------------------------------
# A fake question bank, so the tests do not need Supabase.
# ---------------------------------------------------------------------------

BANK = [
    {
        "id": f"q-{topic}-{i}",
        "subject": "Physics",
        "topic": topic,
        "text": f"{topic} question {i}",
        "options": ["A", "B", "C", "D"],
        "correct_index": 1,
        "difficulty": "medium",
        "explanation": f"Because of {topic}.",
        "distractor_rationale": {
            "0": f"Confused {topic} with something else.",
            "1": "Correct.",
            "2": f"Applied the {topic} formula backwards.",
            "3": "Guessed.",
        },
        "targets": topic,
    }
    for topic in ("Vectors", "Kinematics", "Electrostatics", "Optics")
    # Deep enough that the weighting has room to express itself. With only 4 per
    # topic, an 8-question paper is forced into a 4/4 split by the bank rather
    # than by the student's profile, and the test would be measuring the fixture.
    for i in range(8)
]


@pytest.fixture(autouse=True)
def stub_bank(monkeypatch):
    async def by_topics(*, subject=None, topics, limit=20, difficulty=None):
        selected = [q for q in BANK if q["topic"] in topics]
        return selected[:limit]

    async def sample(*, subject=None, limit=10):
        return BANK[:limit]

    async def add_generated(questions):
        return []

    monkeypatch.setattr(question_repo, "by_topics", by_topics)
    monkeypatch.setattr(question_repo, "sample", sample)
    monkeypatch.setattr(question_repo, "add_generated", add_generated)


def mastery_row(concept, value, *, days_since=1, attempts=4, stability=6.0):
    return {
        "student_id": "s1",
        "subject": "Physics",
        "concept": concept,
        "mastery": value,
        "attempts": attempts,
        "correct": int(attempts * value),
        "stability_days": stability,
        "last_correct_at": (NOW - timedelta(days=days_since)).isoformat(),
        "last_seen_at": (NOW - timedelta(days=days_since)).isoformat(),
    }


# ===========================================================================
# The Dream Exam
# ===========================================================================


class TestDreamExam:
    @pytest.mark.asyncio
    async def test_it_refuses_to_test_what_the_student_has_mastered(self):
        """'Don't revise Chapter 6, you're at 92%' — the product's core promise."""
        rows = [
            mastery_row("Vectors", 0.20),        # weak
            mastery_row("Kinematics", 0.30),     # weak
            mastery_row("Optics", 0.95),         # mastered — must be excluded
            mastery_row("Electrostatics", 0.92), # mastered — must be excluded
        ]

        paper = await examiner.run(
            subject="Physics",
            mastery=rows,
            misconceptions=[],
            forecasts=memory.forecast_all(rows, now=NOW),
            question_count=6,
        )

        topics = {q["topic"] for q in paper["questions"]}

        assert topics, "produced no questions at all"
        assert "Optics" not in topics, "tested a concept the student has mastered"
        assert "Electrostatics" not in topics, "tested a concept the student has mastered"
        assert topics <= {"Vectors", "Kinematics"}

    @pytest.mark.asyncio
    async def test_the_weakest_concept_gets_the_most_questions(self):
        rows = [
            mastery_row("Vectors", 0.10),      # much weaker
            mastery_row("Kinematics", 0.50),   # only just weak
        ]

        paper = await examiner.run(
            subject="Physics",
            mastery=rows,
            misconceptions=[],
            forecasts=memory.forecast_all(rows, now=NOW),
            question_count=8,
        )

        topics = [q["topic"] for q in paper["questions"]]
        assert topics.count("Vectors") > topics.count("Kinematics")

    @pytest.mark.asyncio
    async def test_it_tells_the_student_why_these_questions(self):
        """Opaque personalisation is not personalisation."""
        rows = [mastery_row("Vectors", 0.2), mastery_row("Optics", 0.95)]

        paper = await examiner.run(
            subject="Physics",
            mastery=rows,
            misconceptions=[],
            forecasts=memory.forecast_all(rows, now=NOW),
            question_count=5,
        )

        rationale = paper["rationale"]
        assert "Vectors" in rationale, "did not say what it is targeting"
        # It must explicitly say what it left out, and that it did so on purpose.
        assert "Optics" in rationale and "exclud" in rationale.lower()

    @pytest.mark.asyncio
    async def test_a_decaying_concept_is_pulled_in_even_at_high_mastery(self):
        """You knew it last month. You will still get it wrong tomorrow."""
        rows = [
            # High mastery, but not recalled in ages and fragile -> decayed.
            mastery_row("Kinematics", 0.85, days_since=30, stability=1.2),
            mastery_row("Vectors", 0.90, days_since=0, stability=90),
        ]
        forecasts = memory.forecast_all(rows, now=NOW)
        assert any(f.urgency == "critical" for f in forecasts)

        paper = await examiner.run(
            subject="Physics",
            mastery=rows,
            misconceptions=[],
            forecasts=forecasts,
            question_count=4,
        )

        topics = {q["topic"] for q in paper["questions"]}
        assert "Kinematics" in topics

    @pytest.mark.asyncio
    async def test_a_brand_new_student_gets_an_honest_baseline(self):
        """No profile yet -> map the territory, do not fake personalisation."""
        paper = await examiner.run(
            subject="Physics", mastery=[], misconceptions=[], forecasts=[], question_count=6
        )

        assert paper["paper_type"] == "baseline"
        assert len(paper["questions"]) > 0
        assert "first" in paper["rationale"].lower()
        # A baseline must SPREAD, not concentrate.
        assert len({q["topic"] for q in paper["questions"]}) > 1

    @pytest.mark.asyncio
    async def test_never_leaks_the_answer_key_shape(self):
        """The route strips correct_index, but the paper must carry it for grading."""
        rows = [mastery_row("Vectors", 0.2)]
        paper = await examiner.run(
            subject="Physics",
            mastery=rows,
            misconceptions=[],
            forecasts=[],
            question_count=3,
        )
        for question in paper["questions"]:
            assert 0 <= question["correct_index"] < len(question["options"])


# ===========================================================================
# The coach
# ===========================================================================


class TestPlanner:
    @pytest.mark.asyncio
    async def test_it_tells_you_what_not_to_revise(self):
        """The skip list. No other study planner will tell you to do less."""
        rows = [
            mastery_row("Vectors", 0.25),
            mastery_row("Optics", 0.94),
        ]

        plan = await planner.run(
            available_minutes=45,
            dna=dna_service.default_profile(),
            mastery=rows,
            misconceptions=[],
            forecasts=memory.forecast_all(rows, now=NOW),
            now=NOW,
        )

        skipped = {s["concept"] for s in plan["skip"]}
        assert "Optics" in skipped, "did not tell the student to skip a mastered concept"
        assert plan["skip"][0]["reason"], "gave no reason for skipping"

        # And it must not then allocate time to the thing it said to skip.
        worked_on = {b.get("concept") for b in plan["blocks"]}
        assert "Optics" not in worked_on

    @pytest.mark.asyncio
    async def test_it_never_overspends_the_time_the_student_has(self):
        rows = [mastery_row(c, 0.2) for c in ("Vectors", "Kinematics", "Optics")]

        for budget in (15, 30, 48, 90):
            plan = await planner.run(
                available_minutes=budget,
                dna=dna_service.default_profile(),
                mastery=rows,
                misconceptions=[],
                forecasts=memory.forecast_all(rows, now=NOW),
                now=NOW,
            )
            assert plan["total_minutes"] <= budget, f"overspent a {budget}min budget"

    @pytest.mark.asyncio
    async def test_a_misconception_outranks_a_merely_weak_concept(self):
        """Practice on top of a wrong rule just drills the error in deeper."""
        rows = [
            mastery_row("Vectors", 0.40),
            mastery_row("Kinematics", 0.15),  # weaker, but no wrong rule
        ]

        plan = await planner.run(
            available_minutes=60,
            dna=dna_service.default_profile(),
            mastery=rows,
            misconceptions=[
                {
                    "concept": "Vectors",
                    "subject": "Physics",
                    "wrong_rule": "Treats velocity as a scalar.",
                    "correction": "Velocity has direction.",
                    "severity": "high",
                    "status": "active",
                }
            ],
            forecasts=memory.forecast_all(rows, now=NOW),
            now=NOW,
        )

        first = next(b for b in plan["blocks"] if not b["kind"] == "break")
        assert first["concept"] == "Vectors"
        assert first["kind"] == "learn"
        assert "wrong" in plan["headline"].lower() or "rule" in plan["headline"].lower()

    @pytest.mark.asyncio
    async def test_a_short_attention_span_earns_a_break(self):
        rows = [mastery_row(c, 0.2) for c in ("Vectors", "Kinematics")]
        profile = {**dna_service.default_profile(), "attention_span": 0.05}

        plan = await planner.run(
            available_minutes=90,
            dna=profile,
            mastery=rows,
            misconceptions=[],
            forecasts=memory.forecast_all(rows, now=NOW),
            now=NOW,
        )

        assert any(b["kind"] == "break" for b in plan["blocks"])

    @pytest.mark.asyncio
    async def test_nothing_weak_means_it_says_so_rather_than_inventing_work(self):
        rows = [mastery_row("Vectors", 0.95, stability=90), mastery_row("Optics", 0.92, stability=90)]

        plan = await planner.run(
            available_minutes=45,
            dna=dna_service.default_profile(),
            mastery=rows,
            misconceptions=[],
            forecasts=memory.forecast_all(rows, now=NOW),
            now=NOW,
        )

        assert plan["skip"], "did not tell them what to skip"
        assert "weak" in plan["headline"].lower() or "stretch" in plan["headline"].lower()


# ===========================================================================
# Diagnosis
# ===========================================================================


def question(topic, chosen_reveals):
    return {
        "text": f"{topic} question",
        "options": ["A", "B", "C", "D"],
        "correct_index": 1,
        "topic": topic,
        "subject": "Physics",
        "difficulty": "medium",
        "distractor_rationale": {"0": chosen_reveals, "2": "Something else.", "3": "Guess."},
        "explanation": "The correction.",
    }


class TestAnalyst:
    @pytest.mark.asyncio
    async def test_a_repeated_error_becomes_a_named_wrong_rule(self):
        """Two wrong answers driven by the SAME error is a misconception."""
        rule = "Treats velocity as a scalar and ignores direction."
        paper = mastery.grade(
            [question("Vectors", rule), question("Vectors", rule)],
            [0, 0],  # both wrong, both revealing the same rule
            subject="Physics",
        )

        result = await analyst.run(paper=paper, student_id="s1")

        assert len(result["misconceptions"]) == 1
        found = result["misconceptions"][0]
        assert found["wrong_rule"] == rule
        assert found["concept"] == "Vectors"
        assert found["times_seen"] == 2
        # The summary must lead with the rule, not the score.
        assert rule in result["summary"]

    @pytest.mark.asyncio
    async def test_one_careless_slip_is_not_a_misconception(self):
        """Guards against calling every wrong answer a broken mental model."""
        paper = mastery.grade(
            [
                question("Vectors", "A slip."),
                question("Kinematics", "Different error."),
                question("Optics", "Another."),
            ],
            [1, 1, 0],  # only one wrong, and only once
            subject="Physics",
        )

        result = await analyst.run(paper=paper, student_id="s1")
        assert result["misconceptions"] == []
        assert "slip" in result["summary"].lower() or "pattern" in result["summary"].lower()

    @pytest.mark.asyncio
    async def test_a_perfect_paper_produces_no_diagnosis(self):
        paper = mastery.grade(
            [question("Vectors", "x"), question("Optics", "y")], [1, 1], subject="Physics"
        )
        result = await analyst.run(paper=paper, student_id="s1")

        assert result["misconceptions"] == []
        assert "nothing to diagnose" in result["summary"].lower()


# ===========================================================================
# Teacher and parent
# ===========================================================================


class TestTeacher:
    @pytest.mark.asyncio
    async def test_a_class_wide_failure_is_named_as_a_teaching_gap(self):
        """When most of a class misses one concept, that is not a weak class."""
        heatmap = [
            {
                "concept": "Vectors",
                "class_mastery": 0.22,
                "students_assessed": 20,
                "students_struggling": 17,
                "shared_misconception": "Velocity is just speed.",
            },
            {
                "concept": "Optics",
                "class_mastery": 0.88,
                "students_assessed": 20,
                "students_struggling": 1,
                "shared_misconception": None,
            },
        ]
        roster = [
            {"name": f"Student {i}", "average_mastery": 0.3, "active_misconceptions": 4,
             "wellbeing": "healthy"}
            for i in range(5)
        ]

        insights = await teacher_agent.insights(
            class_name="Physics 10A", heatmap=heatmap, roster=roster
        )

        assert "Vectors" in insights["headline"]
        assert "teaching gap" in insights["headline"].lower()

        reteach = insights["reteach"]
        assert reteach and reteach[0]["concept"] == "Vectors"
        assert reteach[0]["why_they_are_failing"] == "Velocity is just speed."

        # Students carrying many wrong rules must be grouped for a different fix.
        assert any("misconception" in g["label"].lower() for g in insights["intervention_groups"])

    @pytest.mark.asyncio
    async def test_burnout_outranks_content_when_students_are_at_risk(self):
        heatmap = [
            {"concept": "Optics", "class_mastery": 0.85, "students_assessed": 10,
             "students_struggling": 1, "shared_misconception": None}
        ]
        roster = [
            {"name": "Ali", "average_mastery": 0.7, "active_misconceptions": 0,
             "wellbeing": "at_risk"}
        ]

        insights = await teacher_agent.insights(
            class_name="Physics", heatmap=heatmap, roster=roster
        )
        assert "burnout" in insights["headline"].lower()


class TestParent:
    @pytest.mark.asyncio
    async def test_the_report_never_contains_a_mark(self):
        """A parent gets growth, not a scoreboard. This is a product guarantee."""
        summary = {
            "minutes_last_7_days": 180,
            "weak_subjects": [{"subject": "Mathematics", "mastery": 0.4}],
            "strong_subjects": [{"subject": "Biology", "mastery": 0.9}],
            "concepts_mastered_30d": 3,
            "wellbeing": {"status": "healthy"},
        }

        report = await parent_agent.run(
            child_name="Ali",
            period="month",
            summary=summary,
            growth={"confidence": 18.0, "memory_retention": 9.0},
        )

        blob = " ".join(
            [report["headline"], report["focus_area"], report["how_you_can_help"],
             report["wellbeing_note"], *report["progress"]]
        ).lower()

        # No ranking language, ever.
        for banned in ("rank", "compared to other", "percentile", "class average", "top of"):
            assert banned not in blob, f"parent report used ranking language: {banned}"

        # It must lead with real, cited growth.
        assert any("confidence" in p.lower() for p in report["progress"])
        assert report["how_you_can_help"], "gave the parent nothing to actually do"

    @pytest.mark.asyncio
    async def test_an_at_risk_child_changes_the_advice_to_rest(self):
        report = await parent_agent.run(
            child_name="Ali",
            period="week",
            summary={
                "minutes_last_7_days": 900,
                "weak_subjects": [{"subject": "Physics", "mastery": 0.3}],
                "strong_subjects": [],
                "concepts_mastered_30d": 0,
                "wellbeing": {"status": "at_risk"},
            },
            growth={},
        )

        advice = report["how_you_can_help"].lower()
        assert "off" in advice or "break" in advice or "rest" in advice
        assert "worse" in report["wellbeing_note"].lower() or "slipping" in report["wellbeing_note"].lower()

    @pytest.mark.asyncio
    async def test_no_baseline_means_no_invented_growth(self):
        report = await parent_agent.run(
            child_name="Ali",
            period="week",
            summary={"wellbeing": {"status": "healthy"}, "weak_subjects": [],
                     "strong_subjects": [], "concepts_mastered_30d": 0,
                     "minutes_last_7_days": 0},
            growth={},
        )
        assert "not enough" in " ".join(report["progress"]).lower()


class TestMotivation:
    @pytest.mark.asyncio
    async def test_it_cites_something_real_or_says_nothing_worth_saying(self):
        nudge = await motivation.run(
            name="Ali",
            sessions=[{"actual_minutes": 40, "started_at": NOW.isoformat()}],
            attempts=[],
            events=[{"event": "mastered", "concept": "Vectors"}],
        )
        assert "Vectors" in nudge["message"]

    @pytest.mark.asyncio
    async def test_it_does_not_praise_effort_that_did_not_happen(self):
        nudge = await motivation.run(name="Ali", sessions=[], attempts=[], events=[])
        assert "nothing logged" in nudge["message"].lower()
