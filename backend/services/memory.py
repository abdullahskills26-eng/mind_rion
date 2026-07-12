"""
Forgetting prediction.

"You will forget Integration in 5 days" has to be a computed date or it is a
lie. We use the Ebbinghaus retention function

    R(t) = exp(-t / S)

where R is the probability the student can still recall the concept, t is days
since they last successfully recalled it, and S is *stability* -- how durable
that memory currently is, measured in days.

S is not a constant. Every successful recall multiplies it (the spacing effect);
every failure cuts it back. So a concept the student has nailed four times drifts
out of memory slowly, and one they scraped through once decays fast. That is the
whole mechanism, and it runs off `concept_mastery.stability_days`, which is a
real column updated on every attempt.
"""

from __future__ import annotations

import math
from dataclasses import dataclass
from datetime import datetime, timedelta, timezone
from typing import Any, Optional

from core.config import settings

MIN_STABILITY = 0.5
MAX_STABILITY = 365.0


@dataclass
class RetentionForecast:
    subject: str
    concept: str
    retention_now: float          # 0..1, probability of recall today
    days_until_forgotten: float   # when retention crosses the review threshold
    predicted_forget_at: datetime
    due_at: datetime
    stability_days: float
    urgency: str                  # critical | soon | stable

    def to_row(self, student_id: str, reviews: int, last_reviewed: Optional[str]) -> dict[str, Any]:
        return {
            "student_id": student_id,
            "subject": self.subject,
            "concept": self.concept,
            "retention_now": round(self.retention_now, 4),
            "predicted_forget_at": self.predicted_forget_at.isoformat(),
            "due_at": self.due_at.isoformat(),
            "interval_days": round(self.stability_days, 3),
            "reviews": reviews,
            "last_reviewed_at": last_reviewed,
        }


def retention(days_elapsed: float, stability_days: float) -> float:
    """R = exp(-t/S), clamped to a sane range."""
    stability = max(stability_days, MIN_STABILITY)
    if days_elapsed <= 0:
        return 1.0
    return float(min(1.0, max(0.0, math.exp(-days_elapsed / stability))))


def days_until(target_retention: float, stability_days: float) -> float:
    """Invert the curve: how many days until retention falls to `target`."""
    stability = max(stability_days, MIN_STABILITY)
    target = min(max(target_retention, 1e-4), 0.9999)
    return float(-stability * math.log(target))


def update_stability(
    current: float, *, was_correct: bool, difficulty: str = "medium"
) -> float:
    """Spacing effect on success; a real setback on failure.

    A hard question answered correctly is stronger evidence of durable memory
    than an easy one, so it earns a bigger multiplier.
    """
    difficulty_weight = {"easy": 0.8, "medium": 1.0, "hard": 1.25}.get(difficulty, 1.0)

    if was_correct:
        multiplier = 1.0 + (settings.memory_review_multiplier - 1.0) * difficulty_weight
        updated = current * multiplier
    else:
        # Forgetting resets you a long way back, but not to zero -- you have
        # still seen it before.
        updated = current * 0.55

    return float(min(MAX_STABILITY, max(MIN_STABILITY, updated)))


def forecast(
    *,
    subject: str,
    concept: str,
    stability_days: float,
    last_correct_at: Optional[datetime],
    last_seen_at: Optional[datetime],
    now: Optional[datetime] = None,
) -> RetentionForecast:
    """Where this concept sits on its decay curve, right now."""
    now = now or datetime.now(timezone.utc)
    anchor = last_correct_at or last_seen_at or now
    anchor = _aware(anchor)

    elapsed_days = max(0.0, (now - anchor).total_seconds() / 86400.0)
    current = retention(elapsed_days, stability_days)

    threshold = settings.memory_review_threshold
    days_to_threshold = max(
        0.0, days_until(threshold, stability_days) - elapsed_days
    )

    predicted_forget_at = now + timedelta(days=days_to_threshold)
    # Review slightly before the cliff, not after it.
    due_at = now + timedelta(days=max(0.0, days_to_threshold * 0.85))

    if current < threshold:
        urgency = "critical"
    elif days_to_threshold <= 3:
        urgency = "soon"
    else:
        urgency = "stable"

    return RetentionForecast(
        subject=subject,
        concept=concept,
        retention_now=current,
        days_until_forgotten=days_to_threshold,
        predicted_forget_at=predicted_forget_at,
        due_at=due_at,
        stability_days=stability_days,
        urgency=urgency,
    )


def forecast_all(
    mastery_rows: list[dict[str, Any]], now: Optional[datetime] = None
) -> list[RetentionForecast]:
    """Run the curve over every concept the student has ever touched."""
    now = now or datetime.now(timezone.utc)
    out: list[RetentionForecast] = []
    for row in mastery_rows:
        out.append(
            forecast(
                subject=row.get("subject", ""),
                concept=row.get("concept", ""),
                stability_days=float(row.get("stability_days") or settings.memory_base_stability_days),
                last_correct_at=_parse(row.get("last_correct_at")),
                last_seen_at=_parse(row.get("last_seen_at")),
                now=now,
            )
        )
    out.sort(key=lambda f: f.retention_now)
    return out


def human_alert(f: RetentionForecast) -> str:
    """The sentence a student actually reads. Derived from the numbers above."""
    if f.urgency == "critical":
        return (
            f"{f.concept} has already slipped below recall — "
            f"you are at roughly {int(f.retention_now * 100)}% retention. Review it today."
        )
    days = int(round(f.days_until_forgotten))
    if days <= 1:
        return f"You are on track to forget {f.concept} within a day. A 15-minute review now saves relearning it."
    return (
        f"You will likely forget {f.concept} in about {days} days "
        f"(retention {int(f.retention_now * 100)}% and falling). Schedule a short review before then."
    )


def _parse(value: Any) -> Optional[datetime]:
    if not value:
        return None
    if isinstance(value, datetime):
        return _aware(value)
    try:
        return _aware(datetime.fromisoformat(str(value).replace("Z", "+00:00")))
    except ValueError:
        return None


def _aware(value: datetime) -> datetime:
    return value if value.tzinfo else value.replace(tzinfo=timezone.utc)
