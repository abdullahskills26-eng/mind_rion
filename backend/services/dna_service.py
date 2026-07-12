"""
The digital twin itself.

Ten measures, each computed from rows the student actually produced. No metric
is invented, and none is a constant. Where there is not enough evidence to
support a number, we say so through `confidence_in_model` rather than quietly
presenting a guess as a measurement -- a twin built on one quiz should not look
as certain as one built on fifty.
"""

from __future__ import annotations

import statistics
from collections import defaultdict
from datetime import datetime, timezone
from typing import Any, Optional

from core.config import settings
from services import memory

NEUTRAL = 0.5

METRIC_KEYS = (
    "learning_speed",
    "confidence",
    "memory_retention",
    "attention_span",
    "revision_quality",
    "motivation",
    "critical_thinking",
    "consistency",
    "exam_readiness",
    "resilience",
)

# Roughly how much evidence we need before the model is worth trusting.
FULL_CONFIDENCE_ATTEMPTS = 12


def compute(
    *,
    attempts: list[dict[str, Any]],
    mastery: list[dict[str, Any]],
    sessions: list[dict[str, Any]],
    misconceptions: list[dict[str, Any]],
    now: Optional[datetime] = None,
) -> dict[str, Any]:
    """Derive the whole profile. Every branch degrades to NEUTRAL on no data."""
    now = now or datetime.now(timezone.utc)

    metrics = {
        "learning_speed": _learning_speed(mastery, attempts),
        "confidence": _confidence(attempts),
        "memory_retention": _memory_retention(mastery, now),
        "attention_span": _attention_span(sessions, attempts),
        "revision_quality": _revision_quality(mastery),
        "motivation": _motivation(sessions, now),
        "critical_thinking": _critical_thinking(attempts),
        "consistency": _consistency(sessions, now),
        "exam_readiness": _exam_readiness(mastery, misconceptions, now),
        "resilience": _resilience(attempts),
    }

    data_points = len(attempts) + len(sessions)
    evidence = min(1.0, len(attempts) / FULL_CONFIDENCE_ATTEMPTS)

    return {
        **{k: round(v, 4) for k, v in metrics.items()},
        "peak_hour": _peak_hour(attempts),
        "learning_style": _learning_style(attempts, sessions),
        "data_points": data_points,
        "confidence_in_model": round(evidence, 4),
    }


# ---------------------------------------------------------------------------
# Individual measures
# ---------------------------------------------------------------------------


def _learning_speed(mastery: list[dict[str, Any]], attempts: list[dict[str, Any]]) -> float:
    """How much mastery this student buys per attempt.

    A fast learner reaches high mastery on few attempts. We measure mastery
    achieved divided by attempts spent, benchmarked against a reference rate.
    """
    rows = [r for r in mastery if int(r.get("attempts") or 0) > 0]
    if not rows:
        return NEUTRAL

    rates = [
        float(r["mastery"]) / max(1, int(r["attempts"]))
        for r in rows
    ]
    average_rate = statistics.fmean(rates)
    # A student gaining ~0.25 mastery per attempt is a strong learner; that maps
    # to 1.0. The scaling is a calibration constant, not a hidden result.
    return _clamp(average_rate / 0.25)


def _confidence(attempts: list[dict[str, Any]]) -> float:
    """Confidence shows up as committing to answers and not second-guessing.

    Two observable signals: how often they leave questions blank, and how stable
    their scores are. An erratic scoreline is a hallmark of low confidence.
    """
    if not attempts:
        return NEUTRAL

    blanks = 0
    answered = 0
    for attempt in attempts:
        for response in attempt.get("responses") or []:
            answered += 1
            if int(response) < 0:
                blanks += 1

    commitment = 1.0 - (blanks / answered) if answered else NEUTRAL

    accuracies = [float(a.get("accuracy") or 0) for a in attempts]
    if len(accuracies) >= 3:
        volatility = statistics.pstdev(accuracies)
        stability = 1.0 - _clamp(volatility / 0.35)
    else:
        stability = NEUTRAL

    return _clamp(0.6 * commitment + 0.4 * stability)


def _memory_retention(mastery: list[dict[str, Any]], now: datetime) -> float:
    """Average retention across everything they have learned, right now.

    This is the forgetting curve evaluated over their real stability values --
    a student whose concepts are all still above threshold has strong retention
    by definition.
    """
    if not mastery:
        return NEUTRAL
    forecasts = memory.forecast_all(mastery, now=now)
    if not forecasts:
        return NEUTRAL
    return _clamp(statistics.fmean(f.retention_now for f in forecasts))


def _attention_span(
    sessions: list[dict[str, Any]], attempts: list[dict[str, Any]]
) -> float:
    """Two independent signals, averaged when both exist.

    1. Do they finish the study blocks they start?
    2. Within a paper, does accuracy hold up on the later questions, or collapse?
       A student who aces Q1-3 and fails Q8-10 is running out of attention, not
       out of knowledge.
    """
    signals: list[float] = []

    completed = [s for s in sessions if int(s.get("planned_minutes") or 0) > 0]
    if completed:
        follow_through = [
            min(1.0, int(s.get("actual_minutes") or 0) / int(s["planned_minutes"]))
            for s in completed
        ]
        signals.append(_clamp(statistics.fmean(follow_through)))

    fatigue_samples: list[float] = []
    for attempt in attempts:
        per_question = attempt.get("per_question") or []
        if len(per_question) < 6:
            continue
        midpoint = len(per_question) // 2
        first = [q for q in per_question[:midpoint] if q.get("is_correct")]
        second = [q for q in per_question[midpoint:] if q.get("is_correct")]
        first_rate = len(first) / midpoint
        second_rate = len(second) / (len(per_question) - midpoint)
        # 1.0 = held up or improved; below 1.0 = faded.
        fatigue_samples.append(_clamp(0.5 + (second_rate - first_rate)))

    if fatigue_samples:
        signals.append(statistics.fmean(fatigue_samples))

    return statistics.fmean(signals) if signals else NEUTRAL


def _revision_quality(mastery: list[dict[str, Any]]) -> float:
    """Does repetition actually stick for them?

    High stability relative to the number of attempts spent means their reviews
    are producing durable memory. Lots of attempts and low stability means they
    are re-reading without learning -- the classic "studied for hours, remembered
    nothing" pattern.
    """
    rows = [r for r in mastery if int(r.get("attempts") or 0) >= 2]
    if not rows:
        return NEUTRAL

    scores: list[float] = []
    for row in rows:
        attempts = int(row["attempts"])
        stability = float(row.get("stability_days") or settings.memory_base_stability_days)
        # Stability the spacing effect would predict if every review had landed.
        ideal = settings.memory_base_stability_days * (
            settings.memory_review_multiplier ** (attempts - 1)
        )
        scores.append(_clamp(stability / ideal) if ideal > 0 else NEUTRAL)

    return _clamp(statistics.fmean(scores))


def _motivation(sessions: list[dict[str, Any]], now: datetime) -> float:
    """Are they showing up, and are they showing up lately?

    Recency-weighted: studying hard last month but nothing this week is not
    motivation, it is history.
    """
    if not sessions:
        return NEUTRAL

    recent = [s for s in sessions if _within_days(s.get("started_at"), now, 14)]
    if not recent:
        return 0.2

    active_days = len({_day(s.get("started_at")) for s in recent})
    minutes = sum(int(s.get("actual_minutes") or 0) for s in recent)

    # Showing up on 7 of the last 14 days, ~40 minutes a session, reads as fully
    # engaged. Beyond that we do not reward more -- see burnout detection.
    attendance = _clamp(active_days / 7.0)
    effort = _clamp(minutes / (7 * 40))

    return _clamp(0.6 * attendance + 0.4 * effort)


def _critical_thinking(attempts: list[dict[str, Any]]) -> float:
    """How they cope when the question is not routine.

    Accuracy on hard questions, relative to their accuracy on easy ones. A
    student who scores 90% on easy and 30% on hard is memorising; one who scores
    70% and 65% is reasoning.
    """
    buckets: dict[str, list[bool]] = defaultdict(list)
    for attempt in attempts:
        for question in attempt.get("per_question") or []:
            difficulty = str(question.get("difficulty") or "medium")
            buckets[difficulty].append(bool(question.get("is_correct")))

    hard = buckets.get("hard") or []
    easy = buckets.get("easy") or []

    if not hard:
        # No hard questions seen yet: medium accuracy is the best proxy we have.
        medium = buckets.get("medium") or []
        if not medium:
            return NEUTRAL
        return _clamp(sum(medium) / len(medium))

    hard_rate = sum(hard) / len(hard)
    if not easy:
        return _clamp(hard_rate)

    easy_rate = sum(easy) / len(easy)
    if easy_rate <= 0:
        return _clamp(hard_rate)

    # Ratio of 1.0 (holds up on hard questions) maps to excellent.
    return _clamp(0.35 * hard_rate + 0.65 * (hard_rate / easy_rate))


def _consistency(sessions: list[dict[str, Any]], now: datetime) -> float:
    """Steady daily work beats cramming, and shows up as low variance."""
    recent = [s for s in sessions if _within_days(s.get("started_at"), now, 21)]
    if len(recent) < 2:
        return NEUTRAL

    per_day: dict[str, int] = defaultdict(int)
    for session in recent:
        per_day[_day(session.get("started_at"))] += int(session.get("actual_minutes") or 0)

    daily = list(per_day.values())
    coverage = _clamp(len(daily) / 21.0 * 3.0)  # studying ~1 day in 3 = full marks

    if len(daily) < 2:
        return _clamp(0.5 * coverage + 0.5 * NEUTRAL)

    mean = statistics.fmean(daily)
    if mean <= 0:
        return coverage * 0.5
    # Coefficient of variation: 0 is perfectly even, >1 is bingeing.
    evenness = 1.0 - _clamp(statistics.pstdev(daily) / mean)

    return _clamp(0.5 * coverage + 0.5 * evenness)


def _exam_readiness(
    mastery: list[dict[str, Any]], misconceptions: list[dict[str, Any]], now: datetime
) -> float:
    """What they would score if the exam were today.

    Not average mastery -- mastery discounted by how much of it has decayed, and
    penalised for every active misconception, because a wrong rule actively
    produces wrong answers rather than merely failing to produce right ones.
    """
    if not mastery:
        return NEUTRAL

    forecasts = {
        (f.subject, f.concept): f for f in memory.forecast_all(mastery, now=now)
    }

    effective: list[float] = []
    for row in mastery:
        forecast = forecasts.get((row.get("subject", ""), row.get("concept", "")))
        retention = forecast.retention_now if forecast else 1.0
        # You can only use what you can still recall.
        effective.append(float(row.get("mastery") or 0) * retention)

    base = statistics.fmean(effective)

    active = [m for m in misconceptions if m.get("status") == "active"]
    penalty = sum(
        {"high": 0.06, "medium": 0.035, "low": 0.015}.get(str(m.get("severity")), 0.03)
        for m in active
    )

    return _clamp(base - min(penalty, 0.30))


def _resilience(attempts: list[dict[str, Any]]) -> float:
    """What happens the attempt AFTER a bad one.

    Bouncing back from a poor score is a distinct trait from being good at the
    subject, and it is the trait that predicts who recovers from a bad exam.
    """
    if len(attempts) < 3:
        return NEUTRAL

    # attempts arrive newest-first; walk them oldest-first.
    ordered = list(reversed(attempts))
    accuracies = [float(a.get("accuracy") or 0) for a in ordered]

    recoveries: list[float] = []
    for i in range(len(accuracies) - 1):
        if accuracies[i] < 0.5:  # a setback
            delta = accuracies[i + 1] - accuracies[i]
            recoveries.append(_clamp(0.5 + delta))

    if not recoveries:
        # Never had a setback. That is not evidence of resilience, but it is not
        # evidence against it either.
        return 0.6 if statistics.fmean(accuracies) > 0.6 else NEUTRAL

    return _clamp(statistics.fmean(recoveries))


def _peak_hour(attempts: list[dict[str, Any]]) -> Optional[int]:
    """The hour of day this student actually performs best. Needs real spread."""
    by_hour: dict[int, list[float]] = defaultdict(list)
    for attempt in attempts:
        stamp = _parse(attempt.get("completed_at"))
        if stamp:
            by_hour[stamp.hour].append(float(attempt.get("accuracy") or 0))

    scored = {h: statistics.fmean(v) for h, v in by_hour.items() if len(v) >= 2}
    if not scored:
        return None
    return max(scored, key=lambda h: scored[h])


def _learning_style(
    attempts: list[dict[str, Any]], sessions: list[dict[str, Any]]
) -> str:
    """Inferred from which activity precedes their best work.

    Honest default: 'unknown'. We do not guess a learning style from nothing --
    that is exactly the kind of confident fiction this product exists to avoid.
    """
    by_activity: dict[str, list[float]] = defaultdict(list)
    for session in sessions:
        rating = session.get("self_rating")
        activity = str(session.get("activity") or "")
        if rating and activity:
            by_activity[activity].append(float(rating) / 5.0)

    scored = {a: statistics.fmean(v) for a, v in by_activity.items() if len(v) >= 3}
    if not scored:
        return "unknown"

    best = max(scored, key=lambda a: scored[a])
    mapping = {
        "video": "visual",
        "watch": "visual",
        "classroom": "verbal",
        "read": "verbal",
        "notes": "verbal",
        "example": "worked_example",
        "learn": "worked_example",
        "practice": "practice_first",
        "quiz": "practice_first",
    }
    for key, style in mapping.items():
        if key in best.lower():
            return style
    return "unknown"


# ---------------------------------------------------------------------------
# Growth, for parent reports and the timeline
# ---------------------------------------------------------------------------


def growth_between(current: dict[str, Any], baseline: dict[str, Any]) -> dict[str, float]:
    """Percentage-point movement per metric. Empty baseline => no claims made."""
    if not baseline:
        return {}
    out: dict[str, float] = {}
    for key in METRIC_KEYS:
        before = baseline.get(key)
        after = current.get(key)
        if before is None or after is None:
            continue
        out[key] = round((float(after) - float(before)) * 100, 1)
    return out


def default_profile() -> dict[str, Any]:
    """A brand-new student: everything neutral, and honest about knowing nothing."""
    return {
        **{k: NEUTRAL for k in METRIC_KEYS},
        "peak_hour": None,
        "learning_style": "unknown",
        "data_points": 0,
        "confidence_in_model": 0.0,
    }


# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------


def _clamp(value: float) -> float:
    return float(min(1.0, max(0.0, value)))


def _parse(value: Any) -> Optional[datetime]:
    if not value:
        return None
    if isinstance(value, datetime):
        return value if value.tzinfo else value.replace(tzinfo=timezone.utc)
    try:
        parsed = datetime.fromisoformat(str(value).replace("Z", "+00:00"))
        return parsed if parsed.tzinfo else parsed.replace(tzinfo=timezone.utc)
    except ValueError:
        return None


def _day(value: Any) -> str:
    stamp = _parse(value)
    return stamp.date().isoformat() if stamp else "unknown"


def _within_days(value: Any, now: datetime, days: int) -> bool:
    stamp = _parse(value)
    if not stamp:
        return False
    return (now - stamp).days <= days
