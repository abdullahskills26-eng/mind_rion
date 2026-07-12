-- =============================================================================
-- 0004  The twin itself: DNA, its history, behaviour, and everything Gemma makes
-- =============================================================================

-- ---------------------------------------------------------------------------
-- Learning DNA -- ten measures, all on 0..1, all derived from real activity.
-- ---------------------------------------------------------------------------
create table if not exists public.learning_dna (
    student_id        uuid primary key references public.user_profiles(id) on delete cascade,

    learning_speed    numeric(5,4) not null default 0.5,
    confidence        numeric(5,4) not null default 0.5,
    memory_retention  numeric(5,4) not null default 0.5,
    attention_span    numeric(5,4) not null default 0.5,
    revision_quality  numeric(5,4) not null default 0.5,
    motivation        numeric(5,4) not null default 0.5,
    critical_thinking numeric(5,4) not null default 0.5,
    consistency       numeric(5,4) not null default 0.5,
    exam_readiness    numeric(5,4) not null default 0.5,
    resilience        numeric(5,4) not null default 0.5,

    -- How this student actually takes information in, inferred from which
    -- formats precede their best scores.
    learning_style    text not null default 'unknown'
                      check (learning_style in ('unknown','visual','verbal','worked_example','practice_first')),
    peak_hour         smallint,  -- 0-23, when they score best
    -- How much evidence sits behind the numbers above. A twin built on one quiz
    -- should not be presented with the same certainty as one built on fifty.
    data_points       integer not null default 0,
    confidence_in_model numeric(5,4) not null default 0.0,

    narrative         text,      -- Gemma's plain-language read of the profile
    updated_at        timestamptz not null default now(),
    created_at        timestamptz not null default now()
);

-- Snapshots power the Memory Timeline and every "+18% confidence" claim.
create table if not exists public.dna_snapshots (
    id           uuid primary key default gen_random_uuid(),
    student_id   uuid not null references public.user_profiles(id) on delete cascade,
    metrics      jsonb not null,
    captured_at  timestamptz not null default now()
);

create index if not exists idx_dna_snapshots on public.dna_snapshots(student_id, captured_at desc);

-- Concept-level history: learned -> forgot -> revised -> mastered.
create table if not exists public.concept_events (
    id           uuid primary key default gen_random_uuid(),
    student_id   uuid not null references public.user_profiles(id) on delete cascade,
    subject      text not null,
    concept      text not null,
    event        text not null check (event in ('learned','practised','forgot','revised','mastered','misconception','resolved')),
    mastery_after numeric(5,4),
    detail       text,
    occurred_at  timestamptz not null default now()
);

create index if not exists idx_concept_events on public.concept_events(student_id, occurred_at desc);

-- ---------------------------------------------------------------------------
-- Behaviour: what burnout detection and attention span are computed FROM.
-- ---------------------------------------------------------------------------
create table if not exists public.study_sessions (
    id             uuid primary key default gen_random_uuid(),
    student_id     uuid not null references public.user_profiles(id) on delete cascade,
    plan_id        uuid,
    subject        text,
    concept        text,
    activity       text not null default 'study',
    planned_minutes  integer not null default 0,
    actual_minutes   integer not null default 0,
    completed      boolean not null default false,
    self_rating    smallint check (self_rating between 1 and 5),
    started_at     timestamptz not null default now(),
    ended_at       timestamptz
);

create index if not exists idx_sessions_student on public.study_sessions(student_id, started_at desc);

create table if not exists public.study_plans (
    id                uuid primary key default gen_random_uuid(),
    student_id        uuid not null references public.user_profiles(id) on delete cascade,
    available_minutes integer not null,
    headline          text not null default '',
    blocks            jsonb not null default '[]',
    skip              jsonb not null default '[]',
    generated_by      text not null default 'engine',
    completed_blocks  integer not null default 0,
    created_at        timestamptz not null default now()
);

create index if not exists idx_plans_student on public.study_plans(student_id, created_at desc);

create table if not exists public.wellbeing_logs (
    id           uuid primary key default gen_random_uuid(),
    student_id   uuid not null references public.user_profiles(id) on delete cascade,
    status       text not null check (status in ('healthy','watch','at_risk')),
    signals      jsonb not null default '[]',
    message      text not null default '',
    recommended_action text not null default '',
    acknowledged boolean not null default false,
    created_at   timestamptz not null default now()
);

create index if not exists idx_wellbeing_student on public.wellbeing_logs(student_id, created_at desc);

-- ---------------------------------------------------------------------------
-- Artefacts produced by the agents.
-- ---------------------------------------------------------------------------
create table if not exists public.notes (
    id             uuid primary key default gen_random_uuid(),
    student_id     uuid not null references public.user_profiles(id) on delete cascade,
    subject        text not null default 'General',
    filename       text not null,
    storage_path   text,
    transcription  text,
    analysis       jsonb not null default '{}',   -- errors, corrections, flashcards
    status         text not null default 'processing'
                   check (status in ('processing','analysed','failed')),
    analysed_by    text,
    created_at     timestamptz not null default now()
);

create index if not exists idx_notes_student on public.notes(student_id, created_at desc);

create table if not exists public.lesson_plans (
    id           uuid primary key default gen_random_uuid(),
    teacher_id   uuid not null references public.user_profiles(id) on delete cascade,
    class_id     uuid references public.classes(id) on delete set null,
    topic        text not null,
    minutes      integer not null default 40,
    plan         jsonb not null default '{}',
    generated_by text not null default 'engine',
    created_at   timestamptz not null default now()
);

create index if not exists idx_lessons_teacher on public.lesson_plans(teacher_id, created_at desc);

create table if not exists public.parent_reports (
    id           uuid primary key default gen_random_uuid(),
    parent_id    uuid not null references public.user_profiles(id) on delete cascade,
    student_id   uuid not null references public.user_profiles(id) on delete cascade,
    period       text not null default 'week',
    report       jsonb not null default '{}',
    generated_by text not null default 'engine',
    created_at   timestamptz not null default now()
);

create index if not exists idx_reports_parent on public.parent_reports(parent_id, created_at desc);

-- Conversations with each agent (mentor, examiner, planner, ...).
create table if not exists public.agent_messages (
    id           uuid primary key default gen_random_uuid(),
    student_id   uuid not null references public.user_profiles(id) on delete cascade,
    agent        text not null check (agent in ('mentor','examiner','psychologist','planner','motivation','teacher')),
    role         text not null check (role in ('user','assistant')),
    content      text not null,
    payload      jsonb,
    created_at   timestamptz not null default now()
);

create index if not exists idx_agent_messages on public.agent_messages(student_id, agent, created_at);

create table if not exists public.classroom_sessions (
    id           uuid primary key default gen_random_uuid(),
    student_id   uuid not null references public.user_profiles(id) on delete cascade,
    topic        text not null,
    script       jsonb not null default '{}',
    generated_by text not null default 'engine',
    created_at   timestamptz not null default now()
);

create index if not exists idx_classroom_student on public.classroom_sessions(student_id, created_at desc);
