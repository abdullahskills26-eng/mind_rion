# Mindrion

**An evolving cognitive model of how each student thinks.**

Most AI tutors answer questions. They do not remember that you always forget
units, that you understand numericals but fail conceptual questions, or that your
confidence collapses after 8pm. Mindrion builds a **digital twin** of the student
— strengths, weaknesses, misconceptions, attention span, memory decay — and every
feature reads from it.

Three roles, three genuinely different products, one API.

---

## What makes it different

| | |
|---|---|
| **A wrong answer is a diagnosis, not a mark.** | Every question in the bank maps each wrong option to the *specific error* that would lead a student to pick it. So we don't learn that you were wrong — we learn that you treated velocity as a scalar. |
| **Forgetting is a date, not a vibe.** | `R(t) = e^(-t/S)`. Stability `S` grows with every successful recall and collapses on failure, so *"you'll forget Integration in 5 days"* is computed from your own recall history. |
| **The `skip` list.** | The study plan tells you what **not** to revise. *"Don't touch Chapter 6 — you're at 92%. Spend the 40 minutes on vectors."* No other study planner will tell you to do less. |
| **The Dream Exam.** | A paper built to find what you *don't* know. Mastered concepts are excluded outright; each active misconception gets a question whose distractors include the answer that misconception produces. Your wrong answer confirms *how* you're wrong. |
| **Shared misconceptions are a teaching gap.** | When many students in a class hold the same wrong rule, the teacher heatmap says so. That's a problem with the lesson, not the class. |
| **Parents get growth, never a scoreboard.** | No marks, no percentages, no ranking. Movement, wellbeing, and one concrete thing to do this week. Handing a parent a scoreboard is how a learning tool becomes pressure at home. |

---

## Quick start

### 1. Database

Create a [Supabase](https://supabase.com) project, then:

```bash
cp backend/.env.example backend/.env
# fill in SUPABASE_URL, SUPABASE_ANON_KEY, SUPABASE_SERVICE_KEY
```

Apply the migrations — **paste route** (no extra installs):

```bash
python supabase/apply_migrations.py --print
# paste the output into the Supabase SQL Editor and run it
```

or **direct route**:

```bash
export DATABASE_URL='postgresql://...'   # Settings → Database → Connection string
pip install 'psycopg[binary]'
python supabase/apply_migrations.py
```

This creates the three roles, the classroom graph, the question bank (60 seeded
diagnostic questions across 5 subjects), and the mastery / misconception /
forgetting tables. Every migration is idempotent — safe to re-run.

### 2. Backend

```bash
cd backend
python3 -m venv .venv && ./.venv/bin/pip install -r requirements.txt
./.venv/bin/uvicorn main:app --reload
```

Check it: <http://localhost:8000/health> · Docs: <http://localhost:8000/docs>

### 3. App

```bash
flutter pub get
flutter run
```

Sign up, **pick a role**, and you land in that role's product. Run it three times
with three emails to see all three.

> **On a real device?** The app needs to reach your machine, not `localhost`:
> `flutter run --dart-define=API_BASE_URL=http://192.168.1.x:8000`

---

## Gemma 4

The app is fully functional **with no model installed**. To bring Gemma 4 online:

```bash
python backend/scripts/setup_gemma.py
```

One command, identical on Windows / macOS / Linux. It installs Ollama, detects
your VRAM, picks the Gemma 4 size that fits, pulls it, registers the tuned
`mindrion` model, sends a real prompt through it, and writes `LLM_PROVIDER=ollama`
into `.env`. **Nothing downloads until you run it** — clone onto the GPU box and
run it there. See [gemma/README.md](gemma/README.md).

```bash
python backend/scripts/setup_gemma.py --check   # report only, downloads nothing
curl localhost:8000/health/model                # is it up? if not, what do I run?
```

### The two-track design

Every agent tries Gemma first and falls back to a deterministic path:

```
Gemma 4 reachable?  ──yes──▶  the model writes it
        │
        no
        ▼
  the engine computes it from the student's real rows
```

The fallback is **not canned text**. It selects questions from the bank using the
same weakness-targeting logic, allocates study time by the same algorithm, and
runs the same Ebbinghaus maths. Turning Gemma on upgrades the *reasoning* — it
does not switch the features on.

The UI never blurs the line: anything the model wrote carries a **Gemma 4** badge,
anything computed carries an **Engine** badge.

**Swapping runtimes is one line in `.env`:**

```env
LLM_PROVIDER=ollama       # local Gemma 4  (the GPU machine)
LLM_PROVIDER=google       # Gemma 4 via Google AI Studio (no GPU needed)
LLM_PROVIDER=heuristic    # no model at all
```

Gemma 4 is multimodal, so the AI Whiteboard sends a **photo of handwritten notes
straight to the model** — no OCR step in front of it flattening the page and
throwing away the working.

---

## Architecture

```
Flutter (Riverpod + go_router, role-guarded routing)
   │
   ▼
FastAPI  ──  role guards: require_student / require_teacher / require_parent
   │
   ├── agents/     Examiner · Planner · Mentor · Analyst · Psychologist
   │               Motivation · Teacher · Parent
   │                 each: try Gemma  →  else compute
   ├── llm/        OllamaProvider │ GoogleAIProvider │ NoModelProvider
   │                 (one interface — nothing above this layer knows which)
   ├── services/   the learning science:
   │                 memory · mastery · dna · wellbeing · prediction
   └── db/         Supabase (async PostgREST over httpx)
```

### The update loop

Every submitted paper runs the same pipeline. It is the only thing in the codebase
allowed to write a number about a student:

```
grade → mastery → misconceptions → forgetting curve → DNA → timeline
```

Everything downstream — Dream Exam, coach, heatmap, parent report, grade
prediction — *reads* what this loop writes.

---

## The ten measures

All derived from real activity. None is a constant.

`learning_speed` · `confidence` · `memory_retention` · `attention_span` ·
`revision_quality` · `motivation` · `critical_thinking` · `consistency` ·
`exam_readiness` · `resilience`

Plus `confidence_in_model` — **how much evidence stands behind those ten
numbers**. A twin built on one quiz is shown as a sketch, not a verdict, and the
app says so on the screen rather than presenting a guess as a measurement.

Three worth calling out:

- **`critical_thinking`** — accuracy on *hard* questions relative to *easy* ones.
  90% on easy and 30% on hard is memorisation; 70% and 65% is reasoning.
- **`attention_span`** — partly measured from whether accuracy *collapses on the
  later questions of a paper*. Acing Q1–3 and failing Q8–10 is running out of
  attention, not out of knowledge.
- **`exam_readiness`** — mastery discounted by decay, then penalised per active
  misconception. A wrong rule actively *produces* wrong answers; it doesn't merely
  fail to produce right ones.

---

## Tests

```bash
cd backend && ./.venv/bin/python -m pytest tests/ -v
```

41 tests over the parts that must not be wrong: the forgetting curve inverts
correctly, one lucky guess cannot flip a weak concept to mastered,
effort-up-with-results-down is caught as burnout, misconceptions are costed
against the projection, and every DNA metric stays inside 0–1.

---

## Layout

```
backend/
  core/       config · Supabase JWT verification · role guards
  llm/        provider interface, Ollama, Google AI, and every prompt
  agents/     the eight agents, each with a computed fallback
  services/   memory · mastery · dna · wellbeing · prediction · twin
  db/         async PostgREST client + repositories
  routes/     auth · student · teacher · parent · notes · system
  scripts/    setup_gemma.py
  tests/
supabase/migrations/    0001 identity → 0007 seeded curriculum
gemma/                  Modelfile + setup docs
lib/                    app · core · models · providers · widgets
                        features/{auth, student, teacher, parent}
```
