"""
Burnout detection.

The pattern that matters is not "studying a lot" -- it is studying a lot while
getting worse. Effort climbing and results falling is the signature of a student
grinding without absorbing, and it is the moment to intervene.

Four signals, each read from real rows:
  * volume    -- minutes per day against a healthy ceiling
  * timing    -- how much work is happening late at night
  * trajectory-- are scores rising or falling
  * decoupling-- effort up AND results down at the same time

We report, we never diagnose.
"""

from __future__ import annotations

import statistics
from collections import defaultdict
from dataclasses import dataclass, field
from datetime import datetime, timezone
from typing import Any, Optional

from core.config import settings


@dataclass
class WellbeingAssessment:
    status: str  # healthy | watch | at_risk
    signals: list[str] = field(default_factory=list)
    message: str = ""
    recommended_action: str = ""
    metrics: dict[str, Any] = field(default_factory=dict)

    def to_row(self, student_id: str) -> dict[str, Any]:
        return {
            "student_id": student_id,
            "status": self.status,
            "signals": self.signals,
            "message": self.message,
            "recommended_action": self.recommended_action,
        }

    def to_json(self) -> dict[str, Any]:
        return {
            "status": self.status,
            "signals": self.signals,
            "message": self.message,
            "recommended_action": self.recommended_action,
            "metrics": self.metrics,
        }


def assess(
    *,
    sessions: list[dict[str, Any]],
    attempts: list[dict[str, Any]],
    student_name: str = "You",
    now: Optional[datetime] = None,
) -> WellbeingAssessment:
    now = now or datetime.now(timezone.utc)

    recent_sessions = [s for s in sessions if _within(s.get("started_at"), now, 14)]
    if not recent_sessions and not attempts:
        return WellbeingAssessment(
            status="healthy",
            signals=[],
            message="Not enough activity yet to say anything about your workload.",
            recommended_action="Log a study session and we will start watching for you.",
            metrics={"sessions_14d": 0},
        )

    signals: list[str] = []
    risk = 0.0

    # --- Volume -------------------------------------------------------------
    per_day: dict[str, int] = defaultdict(int)
    for session in recent_sessions:
        per_day[_day(session.get("started_at"))] += int(session.get("actual_minutes") or 0)

    daily_minutes = list(per_day.values())
    peak_day = max(daily_minutes) if daily_minutes else 0
    average_day = statistics.fmean(daily_minutes) if daily_minutes else 0.0
    limit = settings.burnout_daily_minutes_limit

    over_limit_days = sum(1 for m in daily_minutes if m > limit)
    if over_limit_days >= 3:
        risk += 0.35
        signals.append(
            f"{over_limit_days} days in the last two weeks went past "
            f"{limit // 60} hours of study."
        )
    elif peak_day > limit * 1.5:
        risk += 0.15
        signals.append(
            f"One day hit {peak_day // 60}h {peak_day % 60}m — a long way past a sustainable session."
        )

    # --- Timing -------------------------------------------------------------
    late_sessions = [
        s for s in recent_sessions
        if (_parse(s.get("started_at")) or now).hour >= settings.burnout_late_night_hour
    ]
    if recent_sessions and len(late_sessions) / len(recent_sessions) > 0.4:
        risk += 0.2
        signals.append(
            f"{len(late_sessions)} of your last {len(recent_sessions)} sessions started after "
            f"{settings.burnout_late_night_hour}:00. Late study is the least efficient study."
        )

    # --- Trajectory ---------------------------------------------------------
    trend = _score_trend(attempts, now)
    if trend is not None and trend < -0.10:
        risk += 0.25
        signals.append(
            f"Your scores have dropped about {abs(int(trend * 100))} points across recent attempts."
        )

    # --- Decoupling: the one that actually matters --------------------------
    effort_rising = _effort_rising(recent_sessions, now)
    if effort_rising and trend is not None and trend < -0.05:
        risk += 0.3
        signals.append(
            "You are putting in more hours than last week and scoring lower. "
            "That combination means the studying is not landing, not that you need more of it."
        )

    # --- No rest ------------------------------------------------------------
    if len(per_day) >= 12 and len(recent_sessions) >= 12:
        risk += 0.1
        signals.append("You have studied nearly every day for two weeks with no rest day.")

    status = "at_risk" if risk >= 0.55 else "watch" if risk >= 0.28 else "healthy"

    message, action = _advice(status, signals, student_name, average_day, trend)

    return WellbeingAssessment(
        status=status,
        signals=signals,
        message=message,
        recommended_action=action,
        metrics={
            "risk_score": round(min(1.0, risk), 3),
            "sessions_14d": len(recent_sessions),
            "average_daily_minutes": round(average_day, 1),
            "peak_daily_minutes": peak_day,
            "days_over_limit": over_limit_days,
            "late_night_sessions": len(late_sessions),
            "score_trend": round(trend, 4) if trend is not None else None,
            "rest_days_14d": 14 - len(per_day),
        },
    )


def _score_trend(attempts: list[dict[str, Any]], now: datetime) -> Optional[float]:
    """Slope of accuracy over the last 30 days, as change across the window."""
    recent = [
        a for a in attempts if _within(a.get("completed_at"), now, 30)
    ]
    if len(recent) < 3:
        return None

    ordered = sorted(recent, key=lambda a: str(a.get("completed_at")))
    values = [float(a.get("accuracy") or 0) for a in ordered]

    n = len(values)
    xs = list(range(n))
    mean_x = statistics.fmean(xs)
    mean_y = statistics.fmean(values)

    denominator = sum((x - mean_x) ** 2 for x in xs)
    if denominator == 0:
        return 0.0

    slope = sum((x - mean_x) * (y - mean_y) for x, y in zip(xs, values)) / denominator
    return slope * (n - 1)  # total movement across the window, not per-attempt


def _effort_rising(sessions: list[dict[str, Any]], now: datetime) -> bool:
    this_week = sum(
        int(s.get("actual_minutes") or 0)
        for s in sessions
        if _within(s.get("started_at"), now, 7)
    )
    last_week = sum(
        int(s.get("actual_minutes") or 0)
        for s in sessions
        if not _within(s.get("started_at"), now, 7)
        and _within(s.get("started_at"), now, 14)
    )
    return this_week > last_week * 1.25 and this_week > 60


def _advice(
    status: str,
    signals: list[str],
    name: str,
    average_day: float,
    trend: Optional[float],
) -> tuple[str, str]:
    if status == "healthy":
        if average_day > 0:
            return (
                f"Your workload looks sustainable — around {int(average_day)} minutes a day, "
                "and your results are holding up.",
                "Nothing to change. Keep the rhythm you have.",
            )
        return (
            "Nothing concerning in your study pattern.",
            "Keep going as you are.",
        )

    if status == "watch":
        return (
            "You are pushing harder than usual. It has not hurt your results yet, "
            "but it is the point where it usually starts to.",
            "Take one full rest day this week, and cap sessions at 45 minutes with real breaks between them.",
        )

    dropping = trend is not None and trend < 0
    return (
        (
            "You are working hard and it is going backwards. That is not a discipline "
            "problem — it is what happens when a tired brain tries to encode new material."
            if dropping
            else "The volume you are carrying is not sustainable, and it will start showing in your results."
        ),
        "Stop for today. Tomorrow, do one focused 30-minute block on a single weak concept and nothing else.",
    )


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


def _within(value: Any, now: datetime, days: int) -> bool:
    stamp = _parse(value)
    if not stamp:
        return False
    return 0 <= (now - stamp).days <= days
