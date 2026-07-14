# Mindrion

**An AI education platform. Gemma 4 is the intelligence behind every feature.**

Three roles, three genuinely different products, one API.

```
teacher  creates a class ──▶ join code ──▶ posts topics + assignments
                                             │
student  joins with the code, reads the topic, types an answer
                                             │
                                             ▼
                                    ✦ Gemma marks it ✦
                                             │
                      ┌──────────────────────┼──────────────────────┐
                      ▼                      ▼                      ▼
              student sees            teacher sees            parent sees
           what they got wrong     who is weak, and WHY    plain language, and
             and why, and the      ("confuses nested        one thing to do at
              next step to take      loops") + what to        home this week
                                        do about it
```

---

## What Gemma 4 does

| Feature | What the model actually does |
|---|---|
| **Assignment feedback** | Reads the student's typed answer against the assignment and the teacher's topic notes. Returns accuracy, understanding, the *concepts they are weak in and the wrong idea behind each*, specific mistakes with corrections, and the next step. |
| **Teacher class report** | Reads **every** submission in a class. Names each struggling student, the concept, **why** (the wrong rule they're applying), and one concrete action. Where many students share a mistake, it says so — that's a teaching gap, not a weak class. |
| **Adaptive assessment** | Writes one question at a time, *after* seeing the answer to the last one. Right → harder. Wrong → drops a level and probes the foundation underneath. Then writes the learning profile from the whole run. |
| **Study planner** | Takes the exam date, subjects, weak areas and the hours the student actually has, and returns a day-by-day schedule with revision, practice, breaks and weekly goals — inside that hour budget. |
| **AI tutor** | Free chat, grounded in what the platform knows: their classes, their graded feedback, their last assessment. Explains in any language. Won't do their homework for them. |
| **Parent summary** | Translates performance into plain language. No marks as a verdict, no ranking against other children. One concrete thing to do at home. |

**If Gemma is unreachable, the app says so.** Nothing is faked, ever — a student shown invented feedback on their own work would be the worst thing this product could do.

---

## Quick start

### 1. Database

Create a [Supabase](https://supabase.com) project → **SQL Editor** → paste
[`supabase/schema.sql`](supabase/schema.sql) → **Run**.

One file. Idempotent — safe to re-run, and safe on top of an older Mindrion
database (it migrates the old schema in place and keeps every account).

### 2. Keys

```bash
cp backend/.env.example backend/.env
```

Fill in three things:

```env
SUPABASE_URL=https://YOUR-PROJECT.supabase.co
SUPABASE_ANON_KEY=...
SUPABASE_SERVICE_KEY=...

# https://openrouter.ai/keys
OPENROUTER_API_KEY=sk-or-v1-...
OPENROUTER_MODEL=google/gemma-4-31b-it
```

> `google/gemma-4-31b-it:free` also works and costs nothing — useful for a demo.

Nothing is hardcoded and no key is committed. `backend/.env` is gitignored.

### 3. Backend

```bash
cd backend
python3 -m venv .venv && ./.venv/bin/pip install -r requirements.txt
./.venv/bin/uvicorn main:app --reload --port 8000
```

Check it: <http://localhost:8000/health> — it tells you whether the database and
the model are both live, and what to do if not. Docs: `/docs`.

### 4. App

```bash
flutter pub get
flutter run
```

Sign up, **pick a role**, and you land in that role's product. Run it three
times with three emails to see all three.

> On a real device the app must reach your machine, not `localhost`:
> `flutter run --dart-define=API_BASE_URL=http://192.168.1.x:8000`

---

## Architecture

```
Flutter  (Riverpod · go_router · Material 3 · light + dark)
   │
   ├── core/ai_service.dart ──── the ONLY path to Gemma from the UI.
   │                             Screens never call an AI endpoint directly.
   ▼
FastAPI  ── role guards: require_student / require_teacher / require_parent
   │
   ├── ai/service.py  ────────── AIService: the ONLY path to Gemma from the server.
   │   ai/prompts.py  ────────── every prompt, in one file
   ├── llm/           ────────── OpenRouter transport (model is one env var)
   ├── db/            ────────── Supabase, async PostgREST over httpx
   └── routes/        ────────── auth · teacher · student · parent
```

**One gateway, both ends.** `AIService` exists on the server *and* in the app. No
route and no screen talks to the model directly, so the model, the key, the retry
policy and the "AI is down" behaviour each live in exactly one place.

**Swapping the model is one line** in `.env` — `OPENROUTER_MODEL`. Nothing above
the transport layer names a model.

---

## Database

12 tables. Every row is real; nothing is seeded with fake data.

`user_profiles` · `classes` · `enrollments` · `parent_links` · `topics` ·
`assignments` · `submissions` · `assessments` · `assessment_items` ·
`study_plans` · `chat_messages` · `ai_reports`

Row Level Security is on for all of them. A student cannot read another student's
submission; a teacher only sees the students they actually teach; a parent only
sees a child they are linked to. The API enforces the same rules independently —
RLS is defence in depth, not the only defence.

The tutor chat is deliberately **not** visible to parents or teachers. A student
has to be able to ask a stupid question without their parent reading it.

---

## Security

- No key is ever hardcoded or committed. Everything comes from the environment.
- Supabase JWTs are verified properly (locally via `SUPABASE_JWT_SECRET` when
  set, otherwise against `/auth/v1/user`).
- Every request is validated by Pydantic before it reaches a handler.
- Every class-scoped route re-checks ownership. Being a teacher does not entitle
  you to another teacher's class.
