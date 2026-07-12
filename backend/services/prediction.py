"""
Exam outcome projection, and what would change it.

The projection is a linear fit over the student's own score history, corrected
for two things a raw trendline cannot see:

  * decay   -- mastery they hold today but will have partly lost by exam day
  * gaps    -- active misconceptions, which reliably cost marks

The "study 20 more minutes a day and you get an A" claim is only worth making if
it is derived, so the scenarios re-run the same projection with a modified
learning rate rather than adding a flattering constant.
"""

from __future__ import annotations

import statistics
from dataclasses import dataclass, field
from datetime import datetime, timedelta, timezone
from typing import Any, Optional

from core.config import settings
from services import memory

GRADE_BANDS: list[tuple[float, str]] = [
    (90, "A+"),
    (85, "A"),
    (80, "A-"),
    (75, "B+"),
    (70, "B"),
    (65, "B-"),
    (60, "C+"),
    (55, "C"),
    (50, "C-"),
    (40, "D"),
    (0, "F"),
]

# Marks typically lost to one unresolved wrong rule, by severity.
MISCONCEPTION_COST = {"high": 6.0, "medium": 3.5, "low": 1.5}

# Extra mastery a focused minute of study buys per day, empirically modest.
MASTERY_PER_MINUTE_PER_DAY = 0.0016


@dataclass
class Scenario:
    change: str
    predicted_score: float
    predicted_grade: str
    delta: float
    feasible: bool


@dataclass
class Prediction:
    predicted_score: float
    predicted_grade: str
    confidence: float
    current_trajectory: float
    reasoning: str
    biggest_lever: str
    scenarios: list[Scenario] = field(default_factory=list)
    breakdown: dict[str, Any] = field(default_factory=dict)

    def to_json(self) -> dict[str, Any]:
        return {
            "predicted_score": round(self.predicted_score, 1),
            "predicted_grade": self.predicted_grade,
            "confidence": round(self.confidence, 3),
            "current_trajectory": round(self.current_trajectory, 4),
            "reasoning": self.reasoning,
            "biggest_lever": self.biggest_lever,
            "scenarios": [
                {
                    "change": s.change,
                    "predicted_score": round(s.predicted_score, 1),
                    "predicted_grade": s.predicted_grade,
                    "delta": round(s.delta, 1),
                    "feasible": s.feasible,
                }
                for s in self.scenarios
            ],
            "breakdown": self.breakdown,
        }


def grade_for(score: float) -> str:
    for cutoff, letter in GRADE_BANDS:
        if score >= cutoff:
            return letter
    return "F"


def predict(
    *,
    attempts: list[dict[str, Any]],
    mastery: list[dict[str, Any]],
    misconceptions: list[dict[str, Any]],
    days_until_exam: int = 30,
    daily_minutes: int = 30,
    now: Optional[datetime] = None,
) -> Prediction:
    now = now or datetime.now(timezone.utc)
    exam_date = now + timedelta(days=max(1, days_until_exam))

    if not attempts and not mastery:
        return Prediction(
            predicted_score=0.0,
            predicted_grade="—",
            confidence=0.0,
            current_trajectory=0.0,
            reasoning="No assessments yet. Take a baseline and we can project honestly.",
            biggest_lever="Take your first assessment.",
            breakdown={"data_points": 0},
        )

    # --- 1. Where their scores are heading ----------------------------------
    accuracies = [
        float(a.get("accuracy") or 0)
        for a in sorted(attempts, key=lambda a: str(a.get("completed_at")))
    ]
    trend_per_attempt, baseline = _fit(accuracies)

    # --- 2. What they will still remember on exam day ------------------------
    projected_mastery = _mastery_at(mastery, exam_date)

    # --- 3. Blend: recent performance and durable knowledge -----------------
    if accuracies:
        recent = statistics.fmean(accuracies[-3:])
        observed = 0.6 * recent + 0.4 * (projected_mastery if mastery else recent)
    else:
        observed = projected_mastery

    # Drift the trend forward over the remaining attempts they are likely to make.
    expected_attempts = max(1, days_until_exam // 7)
    drift = trend_per_attempt * expected_attempts
    raw_score = (observed + drift) * 100

    # --- 4. Subtract what the wrong rules will cost --------------------------
    active = [m for m in misconceptions if m.get("status") == "active"]
    misconception_cost = sum(
        MISCONCEPTION_COST.get(str(m.get("severity")), 3.0) for m in active
    )
    misconception_cost = min(misconception_cost, 25.0)

    final_score = _clamp_score(raw_score - misconception_cost)

    # --- 5. Confidence: how much evidence is under this number? -------------
    confidence = min(
        0.92,
        0.15
        + 0.06 * len(attempts)
        + 0.02 * len([m for m in mastery if int(m.get("attempts") or 0) > 0]),
    )
    if len(accuracies) >= 3:
        volatility = statistics.pstdev(accuracies)
        confidence *= 1.0 - min(0.4, volatility)

    # --- 6. Scenarios, re-derived rather than asserted -----------------------
    scenarios = _scenarios(
        base_score=final_score,
        raw_score=raw_score,
        days_until_exam=days_until_exam,
        daily_minutes=daily_minutes,
        active_misconceptions=active,
        misconception_cost=misconception_cost,
        mastery=mastery,
        now=now,
        exam_date=exam_date,
    )

    biggest = max(scenarios, key=lambda s: s.delta) if scenarios else None

    return Prediction(
        predicted_score=final_score,
        predicted_grade=grade_for(final_score),
        confidence=max(0.05, confidence),
        current_trajectory=trend_per_attempt,
        reasoning=_reasoning(
            attempts=attempts,
            trend=trend_per_attempt,
            projected_mastery=projected_mastery,
            misconception_cost=misconception_cost,
            active_count=len(active),
            days_until_exam=days_until_exam,
        ),
        biggest_lever=biggest.change if biggest else "Keep taking assessments so the projection sharpens.",
        scenarios=scenarios,
        breakdown={
            "raw_projection": round(raw_score, 1),
            "misconception_penalty": round(misconception_cost, 1),
            "projected_recall_on_exam_day": round(projected_mastery, 4),
            "trend_per_attempt": round(trend_per_attempt, 4),
            "attempts_used": len(attempts),
            "active_misconceptions": len(active),
            "days_until_exam": days_until_exam,
        },
    )


def _scenarios(
    *,
    base_score: float,
    raw_score: float,
    days_until_exam: int,
    daily_minutes: int,
    active_misconceptions: list[dict[str, Any]],
    misconception_cost: float,
    mastery: list[dict[str, Any]],
    now: datetime,
    exam_date: datetime,
) -> list[Scenario]:
    scenarios: list[Scenario] = []

    # Scenario A: more time on task. The gain is bounded by how many days remain --
    # 20 extra minutes with two days left is worth far less than with thirty.
    for extra in (20, 45):
        gain = extra * days_until_exam * MASTERY_PER_MINUTE_PER_DAY * 100
        gain = min(gain, 18.0)  # time alone cannot rewrite a wrong mental model
        score = _clamp_score(base_score + gain)
        scenarios.append(
            Scenario(
                change=f"Study {extra} more minutes a day on your weakest concepts",
                predicted_score=score,
                predicted_grade=grade_for(score),
                delta=score - base_score,
                feasible=daily_minutes + extra <= settings.burnout_daily_minutes_limit,
            )
        )

    # Scenario B: fix the wrong rules. This is usually the biggest single lever,
    # and it is the one nobody tells students about.
    if active_misconceptions:
        score = _clamp_score(raw_score)  # the penalty disappears entirely
        top = max(
            active_misconceptions,
            key=lambda m: MISCONCEPTION_COST.get(str(m.get("severity")), 3.0),
        )
        scenarios.append(
            Scenario(
                change=(
                    f"Fix your {len(active_misconceptions)} active misconception"
                    f"{'s' if len(active_misconceptions) > 1 else ''} "
                    f"— starting with {top.get('concept')}"
                ),
                predicted_score=score,
                predicted_grade=grade_for(score),
                delta=score - base_score,
                feasible=True,
            )
        )

    # Scenario C: review what is decaying, so exam-day recall does not leak.
    decaying = [
        f for f in memory.forecast_all(mastery, now=now)
        if f.predicted_forget_at < exam_date and f.retention_now > 0.3
    ]
    if decaying:
        recovered = _mastery_at(mastery, exam_date, assume_reviewed=True)
        current = _mastery_at(mastery, exam_date)
        gain = max(0.0, (recovered - current)) * 100 * 0.6
        score = _clamp_score(base_score + gain)
        scenarios.append(
            Scenario(
                change=(
                    f"Review the {len(decaying)} concept"
                    f"{'s' if len(decaying) > 1 else ''} that will decay before the exam"
                ),
                predicted_score=score,
                predicted_grade=grade_for(score),
                delta=score - base_score,
                feasible=True,
            )
        )

    return sorted(scenarios, key=lambda s: s.delta, reverse=True)


def _mastery_at(
    mastery: list[dict[str, Any]], when: datetime, *, assume_reviewed: bool = False
) -> float:
    """Average mastery, discounted by how much will have decayed by `when`."""
    if not mastery:
        return 0.0

    if assume_reviewed:
        # A review resets the clock: they walk in still holding what they know.
        return statistics.fmean(float(m.get("mastery") or 0) for m in mastery)

    effective: list[float] = []
    for forecast in memory.forecast_all(mastery, now=when):
        row = next(
            (
                m
                for m in mastery
                if m.get("concept") == forecast.concept
                and m.get("subject") == forecast.subject
            ),
            None,
        )
        if row:
            effective.append(float(row.get("mastery") or 0) * forecast.retention_now)

    return statistics.fmean(effective) if effective else 0.0


def _fit(values: list[float]) -> tuple[float, float]:
    """Least-squares slope and intercept. Returns (slope per attempt, intercept)."""
    if len(values) < 2:
        return 0.0, (values[0] if values else 0.0)

    n = len(values)
    xs = list(range(n))
    mean_x = statistics.fmean(xs)
    mean_y = statistics.fmean(values)

    denominator = sum((x - mean_x) ** 2 for x in xs)
    if denominator == 0:
        return 0.0, mean_y

    slope = sum((x - mean_x) * (y - mean_y) for x, y in zip(xs, values)) / denominator
    return slope, mean_y - slope * mean_x


def _reasoning(
    *,
    attempts: list[dict[str, Any]],
    trend: float,
    projected_mastery: float,
    misconception_cost: float,
    active_count: int,
    days_until_exam: int,
) -> str:
    parts: list[str] = []

    if not attempts:
        parts.append("This is based on concept mastery alone — no assessments yet.")
    else:
        direction = (
            "climbing" if trend > 0.01 else "sliding" if trend < -0.01 else "flat"
        )
        parts.append(
            f"Across {len(attempts)} assessment{'s' if len(attempts) != 1 else ''} "
            f"your scores are {direction}."
        )

    parts.append(
        f"By exam day we project you will still recall about "
        f"{int(projected_mastery * 100)}% of what you currently know, after {days_until_exam} days of decay."
    )

    if active_count:
        parts.append(
            f"{active_count} active misconception{'s' if active_count != 1 else ''} "
            f"are costing you roughly {int(misconception_cost)} marks — "
            "these produce wrong answers, they do not merely leave blanks."
        )

    return " ".join(parts)


def _clamp_score(value: float) -> float:
    return float(min(100.0, max(0.0, value)))
