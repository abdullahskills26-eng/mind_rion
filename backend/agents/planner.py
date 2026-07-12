"""
The Planner: turns minutes into a decision.

The difference between this and every study-planner ever shipped is the `skip`
list. Telling a student what NOT to revise is the highest-value thing the twin
can do, because the default failure mode of a conscientious student is spending
three hours on the chapter they already know because it feels productive.

Allocation rules, in priority order:
  1. Concepts about to be forgotten. A concept at 40% retention that you knew
     last month is cheaper to save now than to relearn later.
  2. Active misconceptions. A wrong rule generates wrong answers forever until
     it is broken, so it outranks a merely weak concept.
  3. Weak concepts, weighted by how weak.
  4. Breaks, inserted according to their MEASURED attention span, not a guess.
"""

from __future__ import annotations

from datetime import datetime, timezone
from typing import Any, Optional

from core.config import settings
from llm import prompts

from agents.base import GenerativeAgent

# Below this, a block is too short to be worth context-switching into.
MIN_BLOCK_MINUTES = 8


class PlannerAgent(GenerativeAgent):
    name = "planner"
    system_prompt = prompts.PLANNER_SYSTEM

    async def run(
        self,
        *,
        available_minutes: int,
        dna: dict[str, Any],
        mastery: list[dict[str, Any]] | None = None,
        misconceptions: list[dict[str, Any]] | None = None,
        forecasts: list[Any] | None = None,
        recent_attempts: list[dict[str, Any]] | None = None,
        now: Optional[datetime] = None,
    ) -> dict[str, Any]:
        now = now or datetime.now(timezone.utc)
        mastery = mastery or []
        misconceptions = misconceptions or []
        forecasts = forecasts or []
        recent_attempts = recent_attempts or []

        weak = [
            {
                "concept": m["concept"],
                "subject": m.get("subject"),
                "mastery": round(float(m.get("mastery") or 0), 3),
            }
            for m in mastery
            if float(m.get("mastery") or 0) < settings.weakness_threshold
        ]
        weak.sort(key=lambda m: m["mastery"])

        mastered = [
            str(m["concept"])
            for m in mastery
            if float(m.get("mastery") or 0) >= settings.mastery_threshold
        ]

        decaying = [
            {
                "concept": f.concept,
                "subject": f.subject,
                "retention": round(f.retention_now, 3),
                "days_left": round(f.days_until_forgotten, 1),
                "urgency": f.urgency,
            }
            for f in forecasts
            if f.urgency in ("critical", "soon")
        ]

        generated = await self._ask_json(
            prompts.study_plan(
                available_minutes=available_minutes,
                dna={k: v for k, v in dna.items() if isinstance(v, (int, float))},
                weak_concepts=weak[:8],
                decaying_concepts=decaying[:6],
                mastered_concepts=mastered[:10],
                recent_scores=[
                    {
                        "subject": a.get("subject"),
                        "accuracy": float(a.get("accuracy") or 0),
                        "at": str(a.get("completed_at")),
                    }
                    for a in recent_attempts[:5]
                ],
                time_of_day=_time_of_day(now),
            ),
            temperature=0.6,
        )

        plan = self._parse(generated, available_minutes) if generated else None
        if plan:
            plan["generated_by"] = self.model_tag
            return plan

        return self._allocate(
            available_minutes=available_minutes,
            dna=dna,
            weak=weak,
            mastered=mastered,
            decaying=decaying,
            misconceptions=[m for m in misconceptions if m.get("status") == "active"],
        )

    # ------------------------------------------------------------------
    # Deterministic allocation
    # ------------------------------------------------------------------

    def _allocate(
        self,
        *,
        available_minutes: int,
        dna: dict[str, Any],
        weak: list[dict[str, Any]],
        mastered: list[str],
        decaying: list[dict[str, Any]],
        misconceptions: list[dict[str, Any]],
    ) -> dict[str, Any]:
        # Attention span (0..1) sets how long a single block can run before the
        # returns fall off. 0.2 -> ~14 min blocks; 0.9 -> ~38 min blocks.
        attention = float(dna.get("attention_span") or 0.5)
        max_block = int(10 + attention * 32)

        # Score every candidate by need, then buy blocks with the budget.
        candidates: list[dict[str, Any]] = []

        for item in decaying:
            urgency_weight = 3.0 if item["urgency"] == "critical" else 2.0
            candidates.append(
                {
                    "concept": item["concept"],
                    "subject": item.get("subject"),
                    "kind": "review",
                    "score": (1.0 - item["retention"]) * urgency_weight,
                    "why": (
                        f"Retention is down to {int(item['retention'] * 100)}% and you will lose "
                        f"{item['concept']} in about {int(item['days_left'])} days. "
                        "Reviewing now is far cheaper than relearning it."
                    ),
                    "activity": (
                        f"Recall {item['concept']} from memory first — no notes — then check. "
                        "Retrieval, not re-reading."
                    ),
                }
            )

        for item in misconceptions:
            severity = {"high": 3.5, "medium": 2.5, "low": 1.5}.get(
                str(item.get("severity")), 2.5
            )
            candidates.append(
                {
                    "concept": item.get("concept"),
                    "subject": item.get("subject"),
                    "kind": "learn",
                    "score": severity,
                    "why": (
                        f"You are applying a rule that does not hold: \"{item.get('wrong_rule')}\". "
                        "Until this breaks, it will keep producing wrong answers no matter how much you practise."
                    ),
                    "activity": (
                        f"Work through {item.get('concept')} from the correction: "
                        f"{item.get('correction') or 'find where your rule breaks and why'}. "
                        "Then do 3 problems designed to catch that exact error."
                    ),
                }
            )

        for item in weak:
            gap = settings.weakness_threshold - item["mastery"]
            candidates.append(
                {
                    "concept": item["concept"],
                    "subject": item.get("subject"),
                    "kind": "practice",
                    "score": gap * 2.0,
                    "why": (
                        f"You are at {int(item['mastery'] * 100)}% on {item['concept']} — "
                        "your weakest measured area, and the fastest place to gain marks."
                    ),
                    "activity": f"Solve problems on {item['concept']}, hardest first.",
                }
            )

        candidates.sort(key=lambda c: c["score"], reverse=True)

        if not candidates:
            return self._nothing_to_fix(available_minutes, mastered)

        # Distribute the budget proportionally to need, capped by attention span.
        budget = available_minutes
        blocks: list[dict[str, Any]] = []
        total_score = sum(c["score"] for c in candidates) or 1.0
        elapsed_since_break = 0

        for candidate in candidates:
            if budget < MIN_BLOCK_MINUTES:
                break

            share = candidate["score"] / total_score
            minutes = int(round(available_minutes * share))
            minutes = max(MIN_BLOCK_MINUTES, min(minutes, max_block, budget))

            # Respect the attention span: insert a real break before the student
            # falls off a cliff, rather than after.
            if elapsed_since_break + minutes > max_block and budget > minutes + 5:
                break_minutes = 5
                blocks.append(
                    {
                        "minutes": break_minutes,
                        "activity": "Stand up, walk away from the screen. Do not check your phone.",
                        "concept": None,
                        "kind": "break",
                        "why": (
                            f"Your measured attention span runs out around {max_block} minutes. "
                            "A break here is what makes the next block work."
                        ),
                    }
                )
                budget -= break_minutes
                elapsed_since_break = 0
                if budget < MIN_BLOCK_MINUTES:
                    break
                minutes = min(minutes, budget)

            blocks.append(
                {
                    "minutes": minutes,
                    "activity": candidate["activity"],
                    "concept": candidate["concept"],
                    "subject": candidate.get("subject"),
                    "kind": candidate["kind"],
                    "why": candidate["why"],
                }
            )
            budget -= minutes
            elapsed_since_break += minutes

        # Spend any remainder on the top priority rather than losing it.
        if budget >= MIN_BLOCK_MINUTES and blocks:
            for block in blocks:
                if block["kind"] != "break":
                    block["minutes"] += budget
                    budget = 0
                    break

        return {
            "headline": self._headline(candidates[0], available_minutes),
            "skip": self._skip(mastered),
            "blocks": blocks,
            "total_minutes": sum(b["minutes"] for b in blocks),
            "generated_by": "engine",
        }

    def _headline(self, top: dict[str, Any], minutes: int) -> str:
        if top["kind"] == "review":
            return (
                f"You have {minutes} minutes. Spend them on {top['concept']} — "
                "not because it is weak, but because you are about to lose it."
            )
        if top["kind"] == "learn":
            return (
                f"You have {minutes} minutes. Do not practise more problems — "
                f"fix the wrong rule you are using on {top['concept']} first, or the practice just drills the error in."
            )
        return (
            f"You have {minutes} minutes. {top['concept']} is your weakest area "
            "and where the next marks actually are."
        )

    def _skip(self, mastered: list[str]) -> list[dict[str, str]]:
        """The most valuable list in the product."""
        return [
            {
                "concept": concept,
                "reason": (
                    f"You are above {int(settings.mastery_threshold * 100)}% on {concept}. "
                    "Revising it feels productive and changes nothing."
                ),
            }
            for concept in mastered[:5]
        ]

    def _nothing_to_fix(self, minutes: int, mastered: list[str]) -> dict[str, Any]:
        """Genuinely no gaps -- say so instead of inventing work."""
        return {
            "headline": (
                "Nothing in your profile is weak or decaying right now. "
                "Take an assessment so we have something real to work from."
                if not mastered
                else "Nothing is currently weak or fading. The most useful thing you can do is stretch, not revise."
            ),
            "skip": self._skip(mastered),
            "blocks": [
                {
                    "minutes": minutes,
                    "activity": (
                        "Take a Dream Exam. Either it finds a gap we do not know about, "
                        "or it confirms you are ready — both are worth knowing."
                    ),
                    "concept": None,
                    "kind": "practice",
                    "why": "We have no measured weakness to point you at, and guessing would waste your time.",
                }
            ],
            "total_minutes": minutes,
            "generated_by": "engine",
        }

    # ------------------------------------------------------------------

    def _parse(self, payload: dict[str, Any], budget: int) -> Optional[dict[str, Any]]:
        raw = payload.get("blocks")
        if not isinstance(raw, list) or not raw:
            return None

        blocks: list[dict[str, Any]] = []
        for item in raw:
            if not isinstance(item, dict):
                continue
            try:
                minutes = int(item.get("minutes") or 0)
            except (TypeError, ValueError):
                continue
            if minutes <= 0:
                continue
            activity = str(item.get("activity") or "").strip()
            if not activity:
                continue
            blocks.append(
                {
                    "minutes": minutes,
                    "activity": activity,
                    "concept": item.get("concept"),
                    "subject": item.get("subject"),
                    "kind": (
                        str(item.get("kind"))
                        if str(item.get("kind")) in ("practice", "review", "learn", "break")
                        else "practice"
                    ),
                    "why": str(item.get("why") or ""),
                }
            )

        if not blocks:
            return None

        # The model is not allowed to overspend the student's time.
        total = sum(b["minutes"] for b in blocks)
        if total > budget:
            scale = budget / total
            for block in blocks:
                block["minutes"] = max(1, int(block["minutes"] * scale))

        skip = payload.get("skip")
        normalised_skip: list[dict[str, str]] = []
        if isinstance(skip, list):
            for entry in skip:
                if isinstance(entry, dict):
                    normalised_skip.append(
                        {
                            "concept": str(entry.get("concept") or entry.get("topic") or ""),
                            "reason": str(entry.get("reason") or entry.get("why") or ""),
                        }
                    )
                elif isinstance(entry, str):
                    normalised_skip.append({"concept": entry, "reason": ""})

        return {
            "headline": str(payload.get("headline") or "Your session for today."),
            "skip": normalised_skip,
            "blocks": blocks,
            "total_minutes": sum(b["minutes"] for b in blocks),
        }


def _time_of_day(now: datetime) -> str:
    hour = now.hour
    if hour < 12:
        return "in the morning"
    if hour < 17:
        return "in the afternoon"
    if hour < 21:
        return "in the evening"
    return "late at night (their focus will be lower than usual)"


planner = PlannerAgent()
