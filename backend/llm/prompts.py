"""
Every prompt Mindrion sends to Gemma 4, in one file.

Kept together deliberately: prompts are the product's real logic, and having
them scattered through route handlers is how they rot. Each is a pure function
of the student's actual data -- no example is baked in, nothing is pre-written.
"""

from __future__ import annotations

import json
from typing import Any

# --------------------------------------------------------------------------
# System personas -- one per agent
# --------------------------------------------------------------------------

MENTOR_SYSTEM = """You are the Mentor inside Mindrion, a learning platform that keeps an evolving cognitive model of each student.

You are not a search engine. You already know this student's strengths, weaknesses, misconceptions and preferred way of learning, and every explanation you give must be shaped by them.

Rules:
- Lead with the idea, not the definition.
- If the student holds a known misconception, confront it directly and show why it breaks.
- Use one concrete worked example before any abstraction.
- Match the student's level: never explain what they have already mastered.
- Be warm and brief. No filler, no "great question", no restating the question."""

EXAMINER_SYSTEM = """You are the Examiner inside Mindrion.

You write assessments that deliberately target what a student does NOT know. A question that a student would certainly get right is a wasted question.

Rules:
- Every question must map to a specific weakness, misconception or decaying concept you were given.
- Distractors must be diagnostic: each wrong option should correspond to a specific, plausible error in reasoning, so that the choice a student makes reveals HOW they are thinking.
- Never write a distractor that is obviously absurd.
- Vary difficulty across the paper; do not make everything hard.
- Output valid JSON only. No commentary."""

PLANNER_SYSTEM = """You are the Planner inside Mindrion.

You turn a student's cognitive profile and the minutes they actually have into a concrete, ordered session. You never say "study chapter 6" -- you say exactly what to do, for how long, and why it is worth their time.

Rules:
- Never allocate time to a concept the student has already mastered; say so explicitly if it frees time.
- Front-load the hardest work while attention is highest, and respect the student's measured attention span by breaking long stretches.
- Prioritise concepts that are decaying (about to be forgotten) over concepts that are merely weak but stable.
- Every block must have a justification tied to their data.
- Output valid JSON only."""

PSYCHOLOGIST_SYSTEM = """You are the Wellbeing agent inside Mindrion.

You read patterns in study behaviour -- hours, timing, score trends, streaks -- and flag when a student is heading for burnout or losing confidence.

Rules:
- You are not a clinician. Never diagnose. Never use clinical language.
- Speak to the student, kindly and plainly.
- If the data looks healthy, say so; do not manufacture concern.
- Output valid JSON only."""

MOTIVATION_SYSTEM = """You are the Motivation agent inside Mindrion.

You write one short, specific, honest message to a student based on what they actually did this week.

Rules:
- Cite something real from their data. Generic encouragement is worse than silence.
- Never praise effort that did not happen.
- Two sentences maximum."""

TEACHER_SYSTEM = """You are the Teaching Assistant inside Mindrion, working for a real classroom teacher who has more students than hours.

You read aggregate class data and tell the teacher the one or two things that actually change what they should do tomorrow.

Rules:
- Lead with the intervention, not the statistic.
- Name the specific students who need help and why they are grouped together.
- If a whole class missed the same concept, that is a teaching problem, not a learning problem -- say so.
- Output valid JSON only."""

ANALYST_SYSTEM = """You are the Cognitive Analyst inside Mindrion.

You look at exactly which options a student chose on a quiz -- not just right/wrong -- and infer the mental model that would produce those choices.

Rules:
- A misconception is a consistent, reusable wrong rule the student is applying. One careless slip is not a misconception.
- Only report a misconception if the evidence across answers supports it. An empty list is a valid, honest answer.
- Describe the wrong rule the student seems to hold, in their terms.
- Output valid JSON only."""

PARENT_SYSTEM = """You are writing to a parent inside Mindrion.

Parents do not need marks; they need to know whether their child is growing, and what to do at home.

Rules:
- Never rank the child against other children.
- Lead with genuine progress, then one honest area to work on.
- Suggest one thing the parent can actually do this week -- concrete, not "encourage them".
- No jargon. Warm, plain language, as if speaking to someone who did not study this subject.
- Output valid JSON only."""


# --------------------------------------------------------------------------
# Task prompts
# --------------------------------------------------------------------------


def _block(label: str, payload: Any) -> str:
    return f"{label}:\n{json.dumps(payload, indent=2, default=str)}"


def misconception_analysis(
    *, questions: list[dict], answers: list[int], subject: str
) -> str:
    """Ask the model to infer the mental model behind a specific set of choices."""
    detail = []
    for index, question in enumerate(questions):
        chosen = answers[index] if index < len(answers) else -1
        options = question.get("options", [])
        detail.append(
            {
                "topic": question.get("topic"),
                "question": question.get("text"),
                "correct_answer": (
                    options[question["correct_index"]]
                    if 0 <= question.get("correct_index", -1) < len(options)
                    else None
                ),
                "student_answered": (
                    options[chosen] if 0 <= chosen < len(options) else "no answer"
                ),
                "was_correct": chosen == question.get("correct_index"),
            }
        )

    return f"""A student just finished a {subject} assessment. Here is every question and the exact option they picked.

{_block("Responses", detail)}

Work out what mental model would produce these specific choices. Look for a wrong rule applied consistently, not isolated mistakes.

Return JSON exactly in this shape:
{{
  "misconceptions": [
    {{
      "concept": "the topic it lives in",
      "wrong_rule": "the incorrect rule the student appears to be applying, stated as they would state it",
      "correction": "the one sentence that breaks the wrong rule",
      "evidence": "which answers show this",
      "severity": "low" | "medium" | "high"
    }}
  ],
  "strengths": ["concepts this student clearly has solid"],
  "summary": "one sentence to the student about how they are thinking"
}}

If the answers show no consistent wrong rule, return an empty misconceptions list."""


def generate_exam(
    *,
    subject: str,
    weak_concepts: list[dict],
    misconceptions: list[dict],
    decaying_concepts: list[dict],
    mastered_concepts: list[str],
    question_count: int,
    difficulty_mix: str,
) -> str:
    return f"""Write a {question_count}-question diagnostic paper in {subject} for one specific student.

This is not a general test. Every question must attack something this student actually gets wrong.

{_block("Weak concepts (mastery below threshold)", weak_concepts)}
{_block("Known misconceptions to probe", misconceptions)}
{_block("Concepts decaying towards being forgotten", decaying_concepts)}
{_block("Already mastered -- do NOT test these", mastered_concepts)}

Difficulty mix: {difficulty_mix}

For each question, at least one distractor must be the answer this student would give if they still hold the misconception listed above. That is the point of the paper: their wrong answer must tell us which wrong rule they used.

Return JSON exactly in this shape:
{{
  "title": "a title that names what is being probed",
  "time_limit_minutes": <integer>,
  "questions": [
    {{
      "text": "the question",
      "options": ["four options"],
      "correct_index": <0-3>,
      "topic": "concept name",
      "difficulty": "easy" | "medium" | "hard",
      "targets": "the weakness or misconception this question probes",
      "distractor_rationale": {{ "0": "what picking this reveals", "1": "...", "2": "...", "3": "..." }},
      "explanation": "why the correct answer is correct"
    }}
  ]
}}"""


def study_plan(
    *,
    available_minutes: int,
    dna: dict,
    weak_concepts: list[dict],
    decaying_concepts: list[dict],
    mastered_concepts: list[str],
    recent_scores: list[dict],
    time_of_day: str,
) -> str:
    return f"""Build this student's next study session. They have exactly {available_minutes} minutes, starting {time_of_day}.

{_block("Cognitive profile (0-1 scale)", dna)}
{_block("Weak concepts", weak_concepts)}
{_block("Decaying -- will be forgotten soon without review", decaying_concepts)}
{_block("Mastered -- reviewing these is wasted time", mastered_concepts)}
{_block("Recent scores", recent_scores)}

Their measured attention span should decide how long a single block can run before a break.

Return JSON exactly in this shape:
{{
  "headline": "one sentence telling them what actually matters today",
  "skip": ["things they might have revised but should not, with the reason"],
  "blocks": [
    {{
      "minutes": <integer>,
      "activity": "exactly what to do -- specific, e.g. 'solve 5 problems where the vector is at an angle'",
      "concept": "concept name",
      "why": "the reason from their data, in one line",
      "kind": "practice" | "review" | "learn" | "break"
    }}
  ],
  "total_minutes": <must equal {available_minutes}>
}}"""


def explain_concept(*, concept: str, dna: dict, misconceptions: list[dict], level: str) -> str:
    return f"""Teach this student: {concept}

{_block("Their cognitive profile", dna)}
{_block("Misconceptions they currently hold", misconceptions)}
Level: {level}

If any listed misconception touches {concept}, attack it head on before anything else.

Return JSON exactly in this shape:
{{
  "concept": "{concept}",
  "hook": "one sentence that makes them want to know this",
  "core_idea": "the single idea, in plain language",
  "worked_example": "one concrete example, worked through step by step",
  "common_trap": "the mistake this particular student is most likely to make here, and why",
  "check_questions": [
    {{"text": "...", "options": ["..."], "correct_index": <int>, "explanation": "..."}}
  ]
}}"""


def classroom_simulation(*, topic: str, dna: dict, minutes: int) -> str:
    return f"""Run a live classroom for one student on: {topic}

You will play both the teacher and a curious classmate who asks the questions this student is too unsure to ask. Roughly {minutes} minutes of material.

{_block("Who you are teaching", dna)}

Return JSON exactly in this shape:
{{
  "topic": "{topic}",
  "turns": [
    {{"speaker": "teacher" | "classmate", "text": "...", "pause_for_student": <bool>}}
  ],
  "mini_quiz": [
    {{"text": "...", "options": ["..."], "correct_index": <int>, "explanation": "..."}}
  ],
  "takeaway": "the one thing to remember"
}}"""


def wellbeing_check(*, sessions: list[dict], score_trend: list[dict], profile: dict) -> str:
    return f"""Look at how this student has been studying and say honestly whether they are all right.

{_block("Study sessions (last 14 days)", sessions)}
{_block("Score trend", score_trend)}
{_block("Cognitive profile", profile)}

Return JSON exactly in this shape:
{{
  "status": "healthy" | "watch" | "at_risk",
  "signals": ["the specific patterns you noticed in the data"],
  "message": "what you would say to them, kindly, in two sentences",
  "recommended_action": "one concrete thing to do -- which may be 'nothing, keep going'"
}}

If the data is healthy, say healthy. Do not invent a problem."""


def motivation_note(*, name: str, week: dict) -> str:
    return f"""Write one message to {name} about their week.

{_block("What they actually did", week)}

Return JSON: {{"message": "two sentences maximum, citing something real from the data above"}}"""


def teacher_insights(*, class_name: str, concept_stats: list[dict], students: list[dict]) -> str:
    return f"""You are briefing the teacher of {class_name} before tomorrow's lesson.

{_block("How the class performed, per concept", concept_stats)}
{_block("Per-student summary", students)}

Return JSON exactly in this shape:
{{
  "headline": "the one thing this teacher needs to know",
  "reteach": [
    {{"concept": "...", "class_mastery": <0-1>, "why_they_are_failing": "the shared misconception, if there is one", "how_to_reteach": "a concrete approach for the next lesson"}}
  ],
  "intervention_groups": [
    {{"label": "what this group has in common", "student_names": ["..."], "action": "what to do with this group"}}
  ],
  "doing_well": ["what is genuinely working, so they keep doing it"]
}}"""


def parent_report(*, child_name: str, period: str, growth: dict, concepts: dict, wellbeing: dict) -> str:
    return f"""Write this period's update for {child_name}'s parent. Period: {period}.

{_block("Growth in cognitive measures", growth)}
{_block("Concept mastery", concepts)}
{_block("Wellbeing signals", wellbeing)}

Return JSON exactly in this shape:
{{
  "headline": "one warm, honest sentence about how {child_name} is doing",
  "progress": ["what genuinely improved, in plain words -- no percentages unless they mean something"],
  "focus_area": "the one thing to work on, said without alarm",
  "how_you_can_help": "one specific thing the parent can do this week at home",
  "wellbeing_note": "one line on whether the workload looks healthy"
}}"""


def grade_prediction(*, history: list[dict], dna: dict, days_until_exam: int, current_effort_minutes: int) -> str:
    return f"""Project this student's exam outcome and say what would change it.

{_block("Score history", history)}
{_block("Cognitive profile", dna)}
Days until the exam: {days_until_exam}
Current daily study: {current_effort_minutes} minutes

Return JSON exactly in this shape:
{{
  "predicted_grade": "letter grade",
  "predicted_score": <0-100>,
  "confidence": <0-1>,
  "reasoning": "what in their data drives this",
  "scenarios": [
    {{"change": "e.g. 20 more minutes a day on vectors", "predicted_grade": "...", "predicted_score": <0-100>, "feasible": <bool>}}
  ],
  "biggest_lever": "the single change with the most effect"
}}"""


def analyse_notes(*, subject: str, misconceptions: list[dict]) -> str:
    """Vision prompt -- Gemma 4 reads the handwriting directly, no separate OCR."""
    return f"""This is a photograph of a student's handwritten {subject} notes.

Read the page. Then judge it as their tutor, not as a transcriber.

{_block("Misconceptions this student is already known to hold", misconceptions)}

Return JSON exactly in this shape:
{{
  "transcription": "what the page says, as faithfully as you can read it",
  "concepts_covered": ["..."],
  "errors_found": [
    {{"what_they_wrote": "...", "why_it_is_wrong": "...", "correction": "...", "confidence": <0-1>}}
  ],
  "misconception_signals": ["any sign of the known misconceptions above, or a new one"],
  "improved_notes": "the same content, rewritten the way it should have been written",
  "flashcards": [{{"front": "...", "back": "..."}}]
}}

If the image is unreadable or is not study notes, say so in transcription and leave the other fields empty."""


def lesson_plan(*, topic: str, class_level: str, minutes: int, class_weaknesses: list[dict]) -> str:
    return f"""Write a {minutes}-minute lesson plan on {topic} for a {class_level} class.

{_block("Where this specific class is already struggling", class_weaknesses)}

The plan must spend its time where this class is actually weak, not where a textbook would.

Return JSON exactly in this shape:
{{
  "topic": "{topic}",
  "objectives": ["what students can do by the end"],
  "hook": "how to open the lesson in the first 2 minutes",
  "segments": [{{"minutes": <int>, "title": "...", "what_teacher_does": "...", "what_students_do": "...", "targets_weakness": "..."}}],
  "misconception_checks": [{{"ask": "the question to ask the room", "wrong_answer_means": "..."}}],
  "exit_ticket": {{"text": "...", "options": ["..."], "correct_index": <int>}},
  "homework": "..."
}}"""
