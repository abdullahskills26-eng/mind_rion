
-- ============ 0000_upgrade_legacy.sql ============

-- =============================================================================
-- 0000  Upgrade an existing Mindrion v1 database
-- =============================================================================
-- Run this FIRST, before 0001, if the project already has the old prototype's
-- schema (user_profiles, quiz_results, learning_dna, dream_exams, coach_plans,
-- handwritten_notes).
--
-- On a brand-new project this file does nothing at all -- every statement is
-- guarded -- so it is always safe to run it first regardless.
--
-- WHY THIS FILE HAS TO EXIST
--
-- 0001 creates user_profiles with CREATE TABLE IF NOT EXISTS. If the table is
-- already there from v1, that statement is a silent no-op: the new columns are
-- never added, and `role` stays a TEXT column whose CHECK constraint permits
-- only 'student' and 'teacher'. Every parent signup would then fail with a
-- constraint violation and the whole three-role feature would be dead on
-- arrival. So the old table is migrated in place, here, before 0001 runs.
--
-- NOTHING IS DELETED.
--
-- The v1 tables held data produced by a prototype whose authentication never
-- worked (it verified Supabase's JWTs against a locally-invented secret, so
-- every authenticated request returned 401). Their contents are therefore
-- mock data, and their shape is incompatible with the new schema. Rather than
-- drop them, they are renamed to legacy_*. Nothing is lost, and you can drop
-- them yourself once you are satisfied -- see the bottom of this file.
--
-- User accounts ARE preserved: all rows in user_profiles survive, and
-- auth.users is never touched.
-- =============================================================================

-- ---------------------------------------------------------------------------
-- 1. The role enum must exist before user_profiles.role can be converted to it.
--    0001 creates this too, guarded, so running both is fine.
-- ---------------------------------------------------------------------------
do $$
begin
  if not exists (select 1 from pg_type where typname = 'user_role') then
    create type public.user_role as enum ('student', 'teacher', 'parent');
  end if;
end$$;

-- ---------------------------------------------------------------------------
-- 2. Move the v1 tables out of the way.
--    Renamed, not dropped. Their FKs to user_profiles follow them and stay valid.
-- ---------------------------------------------------------------------------
do $$
declare
  legacy text;
begin
  foreach legacy in array array[
    'quiz_results', 'learning_dna', 'dream_exams', 'coach_plans', 'handwritten_notes'
  ] loop
    -- Only rename a table that is genuinely the v1 one: if a legacy_* copy
    -- already exists, this migration has run before and there is nothing to do.
    if exists (
      select 1 from information_schema.tables
      where table_schema = 'public' and table_name = legacy
    ) and not exists (
      select 1 from information_schema.tables
      where table_schema = 'public' and table_name = 'legacy_' || legacy
    ) then
      execute format('alter table public.%I rename to %I', legacy, 'legacy_' || legacy);
      raise notice 'Renamed public.% -> public.legacy_% (data preserved)', legacy, legacy;
    end if;
  end loop;
end$$;

-- ---------------------------------------------------------------------------
-- 3. Drop EVERY v1 policy -- on user_profiles and on the renamed legacy tables.
--
--    Two separate reasons, both of which will stop the migration dead if this
--    step is skipped:
--
--    (a) "Teachers can view all students" SELECTed from user_profiles inside a
--        policy ON user_profiles. Postgres evaluates that recursively and it
--        fails at runtime with
--            infinite recursion detected in policy for relation "user_profiles"
--        0005 replaces it with a SECURITY DEFINER helper that breaks the cycle.
--
--    (b) The legacy tables carry policies like "Teachers can view all quiz
--        results", whose USING clause reads user_profiles.role. Postgres refuses
--        to change the type of a column that a policy depends on:
--            cannot alter type of a column used in a policy definition
--        Renaming quiz_results to legacy_quiz_results carries its policies along
--        with it, so those policies still pin the column. They must go before
--        step 4 can convert `role` to the enum.
--
--    These policies are being dropped, not preserved, because the tables they
--    guard are now inert legacy copies that nothing reads. RLS is re-established
--    from scratch, correctly, in 0005.
-- ---------------------------------------------------------------------------
do $$
declare
  policy_row record;
begin
  for policy_row in
    select schemaname, tablename, policyname
    from pg_policies
    where schemaname = 'public'
      and (
        tablename = 'user_profiles'
        or tablename like 'legacy\_%'
        -- Belt and braces: if a rename did not happen (fresh project, or a
        -- half-applied run), catch the un-renamed originals too.
        or tablename in (
          'quiz_results', 'learning_dna', 'dream_exams',
          'coach_plans', 'handwritten_notes'
        )
      )
  loop
    execute format(
      'drop policy if exists %I on %I.%I',
      policy_row.policyname, policy_row.schemaname, policy_row.tablename
    );
    raise notice 'Dropped v1 policy "%" on %', policy_row.policyname, policy_row.tablename;
  end loop;
end$$;

-- ---------------------------------------------------------------------------
-- 4. Bring user_profiles up to the v2 shape. All existing rows survive.
-- ---------------------------------------------------------------------------
do $$
begin
  if not exists (
    select 1 from information_schema.tables
    where table_schema = 'public' and table_name = 'user_profiles'
  ) then
    raise notice 'No existing user_profiles — 0001 will create it fresh.';
    return;
  end if;

  -- New columns.
  alter table public.user_profiles add column if not exists grade_level text;
  alter table public.user_profiles add column if not exists school      text;
  alter table public.user_profiles add column if not exists subjects    text[] default '{}';
  alter table public.user_profiles add column if not exists timezone    text not null default 'UTC';
  alter table public.user_profiles add column if not exists onboarded   boolean not null default false;

  -- role: TEXT (CHECK: student|teacher) -> public.user_role (student|teacher|parent).
  -- Without this, every parent signup violates the old CHECK constraint.
  if exists (
    select 1 from information_schema.columns
    where table_schema = 'public'
      and table_name   = 'user_profiles'
      and column_name  = 'role'
      and data_type <> 'USER-DEFINED'
  ) then
    -- The old CHECK is attached to the column and blocks the type change.
    alter table public.user_profiles drop constraint if exists user_profiles_role_check;

    alter table public.user_profiles alter column role drop default;

    alter table public.user_profiles
      alter column role type public.user_role
      using (
        case
          when role in ('student', 'teacher', 'parent') then role
          else 'student'
        end
      )::public.user_role;

    alter table public.user_profiles
      alter column role set default 'student'::public.user_role;

    raise notice 'user_profiles.role converted to enum — the parent role is now available.';
  end if;
end$$;

-- ---------------------------------------------------------------------------
-- 5. Drop v1's analytics functions.
--
--    They are replaced in 0006 by functions that aggregate over concept_mastery
--    and misconceptions rather than raw scores. The old ones returned averages
--    of quiz percentages, which cannot express "this class shares one wrong
--    rule" -- the thing the teacher dashboard exists to say.
-- ---------------------------------------------------------------------------
drop function if exists public.get_class_analytics()   cascade;
drop function if exists public.get_subject_breakdown() cascade;
drop function if exists public.get_class_heatmap()     cascade;

-- ---------------------------------------------------------------------------
-- 6. Drop v1's signup trigger.
--
--    It hardcoded 'student' regardless of what the client sent, so a teacher or
--    parent signup silently produced a student profile. 0001 installs one that
--    honours the role the user actually chose.
-- ---------------------------------------------------------------------------
drop trigger  if exists on_auth_user_created on auth.users;
drop function if exists public.handle_new_user() cascade;


-- =============================================================================
-- Once you are happy that everything works, the v1 data can go:
--
--   drop table if exists public.legacy_quiz_results      cascade;
--   drop table if exists public.legacy_learning_dna      cascade;
--   drop table if exists public.legacy_dream_exams       cascade;
--   drop table if exists public.legacy_coach_plans       cascade;
--   drop table if exists public.legacy_handwritten_notes cascade;
--
-- Deliberately left commented out. Deleting data should be something you do on
-- purpose, not something a migration does to you.
-- =============================================================================


-- ============ 0001_identity.sql ============

-- =============================================================================
-- 0001  Identity: three roles, one profile table
-- =============================================================================
-- Mindrion has exactly three kinds of user and they see three different
-- products. The role is chosen at signup, written into auth.users metadata, and
-- mirrored into public.user_profiles which is the authority the API trusts.
-- =============================================================================

create extension if not exists "pgcrypto";

-- A real enum, not a CHECK constraint: adding 'parent' to a CHECK means an
-- ALTER on every dependent table, and the old schema had no parent at all.
do $$
begin
  if not exists (select 1 from pg_type where typname = 'user_role') then
    create type public.user_role as enum ('student', 'teacher', 'parent');
  end if;
end$$;

create table if not exists public.user_profiles (
    id           uuid primary key references auth.users(id) on delete cascade,
    email        text not null unique,
    name         text not null,
    role         public.user_role not null default 'student',
    avatar_url   text,

    -- Student fields
    grade_level  text,
    school       text,

    -- Teacher fields
    subjects     text[] default '{}',

    -- Wellbeing / preferences the twin learns over time
    timezone     text not null default 'UTC',
    onboarded    boolean not null default false,

    created_at   timestamptz not null default now(),
    updated_at   timestamptz not null default now()
);

create index if not exists idx_user_profiles_role on public.user_profiles(role);

-- ---------------------------------------------------------------------------
-- Role lookup WITHOUT recursion.
--
-- The previous schema's teacher policy selected from user_profiles inside a
-- policy ON user_profiles, which Postgres evaluates recursively -- it fails at
-- runtime with "infinite recursion detected in policy". SECURITY DEFINER breaks
-- the cycle because the function body bypasses RLS.
-- ---------------------------------------------------------------------------
create or replace function public.current_role_of(uid uuid)
returns public.user_role
language sql
stable
security definer
set search_path = public
as $$
    select role from public.user_profiles where id = uid;
$$;

create or replace function public.auth_role()
returns public.user_role
language sql
stable
security definer
set search_path = public
as $$
    select public.current_role_of(auth.uid());
$$;

create or replace function public.is_teacher()
returns boolean language sql stable security definer set search_path = public as $$
    select coalesce(public.auth_role() = 'teacher', false);
$$;

create or replace function public.is_parent()
returns boolean language sql stable security definer set search_path = public as $$
    select coalesce(public.auth_role() = 'parent', false);
$$;

-- ---------------------------------------------------------------------------
-- Profile is created automatically on signup, honouring the role the user
-- picked. The old trigger hardcoded 'student' regardless of what was sent.
-- ---------------------------------------------------------------------------
create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
    chosen_role public.user_role;
begin
    begin
        chosen_role := coalesce(
            nullif(new.raw_user_meta_data->>'role', ''),
            'student'
        )::public.user_role;
    exception when invalid_text_representation then
        chosen_role := 'student';
    end;

    insert into public.user_profiles (id, email, name, role, grade_level, school)
    values (
        new.id,
        new.email,
        coalesce(nullif(new.raw_user_meta_data->>'name', ''), split_part(new.email, '@', 1)),
        chosen_role,
        nullif(new.raw_user_meta_data->>'grade_level', ''),
        nullif(new.raw_user_meta_data->>'school', '')
    )
    on conflict (id) do nothing;

    return new;
end;
$$;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created
    after insert on auth.users
    for each row execute function public.handle_new_user();

-- Keep updated_at honest.
create or replace function public.touch_updated_at()
returns trigger language plpgsql as $$
begin
    new.updated_at := now();
    return new;
end;
$$;

drop trigger if exists trg_user_profiles_updated on public.user_profiles;
create trigger trg_user_profiles_updated
    before update on public.user_profiles
    for each row execute function public.touch_updated_at();


-- ============ 0002_classroom.sql ============

-- =============================================================================
-- 0002  Classroom graph: who teaches whom, and whose child is whom
-- =============================================================================
-- The three dashboards need three different scopes:
--   student -> themselves
--   teacher -> the students enrolled in their classes
--   parent  -> the children linked to them (and only those)
-- These tables are what make that scoping possible and enforceable.
-- =============================================================================

create table if not exists public.classes (
    id          uuid primary key default gen_random_uuid(),
    teacher_id  uuid not null references public.user_profiles(id) on delete cascade,
    name        text not null,
    subject     text not null,
    grade_level text,
    -- Short human code a student types to join, e.g. "PHY-7K2Q"
    join_code   text not null unique,
    archived    boolean not null default false,
    created_at  timestamptz not null default now()
);

create index if not exists idx_classes_teacher on public.classes(teacher_id);

create table if not exists public.enrollments (
    id          uuid primary key default gen_random_uuid(),
    class_id    uuid not null references public.classes(id) on delete cascade,
    student_id  uuid not null references public.user_profiles(id) on delete cascade,
    joined_at   timestamptz not null default now(),
    unique (class_id, student_id)
);

create index if not exists idx_enrollments_student on public.enrollments(student_id);
create index if not exists idx_enrollments_class on public.enrollments(class_id);

-- A parent sees a child only through an accepted link. Pending links let a
-- parent request access without silently gaining it.
create table if not exists public.parent_links (
    id            uuid primary key default gen_random_uuid(),
    parent_id     uuid not null references public.user_profiles(id) on delete cascade,
    student_id    uuid not null references public.user_profiles(id) on delete cascade,
    relationship  text not null default 'parent',
    status        text not null default 'accepted'
                  check (status in ('pending', 'accepted', 'revoked')),
    created_at    timestamptz not null default now(),
    unique (parent_id, student_id)
);

create index if not exists idx_parent_links_parent on public.parent_links(parent_id);
create index if not exists idx_parent_links_student on public.parent_links(student_id);

-- --------------------------------------------------------------------------
-- Visibility helpers, used by RLS in 0005 and mirrored by the API's guards.
-- --------------------------------------------------------------------------
create or replace function public.teaches_student(teacher uuid, student uuid)
returns boolean language sql stable security definer set search_path = public as $$
    select exists (
        select 1
        from public.enrollments e
        join public.classes c on c.id = e.class_id
        where c.teacher_id = teacher
          and e.student_id = student
          and not c.archived
    );
$$;

create or replace function public.parents_student(parent uuid, student uuid)
returns boolean language sql stable security definer set search_path = public as $$
    select exists (
        select 1 from public.parent_links pl
        where pl.parent_id = parent
          and pl.student_id = student
          and pl.status = 'accepted'
    );
$$;

-- Can the calling user see this student's learning data at all?
create or replace function public.can_view_student(student uuid)
returns boolean language sql stable security definer set search_path = public as $$
    select auth.uid() = student
        or public.teaches_student(auth.uid(), student)
        or public.parents_student(auth.uid(), student);
$$;

-- Readable join codes: PHY-7K2Q. Ambiguous characters (0/O, 1/I) excluded so a
-- student reading it off a whiteboard cannot mistype it.
create or replace function public.generate_join_code(subject text)
returns text language plpgsql as $$
declare
    alphabet text := 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    prefix   text := upper(left(regexp_replace(coalesce(subject, 'GEN'), '[^a-zA-Z]', '', 'g') || 'GEN', 3));
    suffix   text := '';
    i        int;
begin
    loop
        suffix := '';
        for i in 1..4 loop
            suffix := suffix || substr(alphabet, 1 + floor(random() * length(alphabet))::int, 1);
        end loop;
        exit when not exists (select 1 from public.classes where join_code = prefix || '-' || suffix);
    end loop;
    return prefix || '-' || suffix;
end;
$$;


-- ============ 0003_learning.sql ============

-- =============================================================================
-- 0003  The learning substrate: concepts, questions, papers, attempts, mastery
-- =============================================================================
-- Everything the digital twin knows is derived from rows in these tables. No
-- question, no score and no weakness is written in Python -- it is measured.
-- =============================================================================

-- ---------------------------------------------------------------------------
-- Knowledge graph. `prerequisite_of` is what lets us say "you are failing
-- vectors because you never had components", rather than just "you failed".
-- ---------------------------------------------------------------------------
create table if not exists public.concepts (
    id            uuid primary key default gen_random_uuid(),
    subject       text not null,
    name          text not null,
    description   text,
    grade_level   text,
    parent_id     uuid references public.concepts(id) on delete set null,
    created_at    timestamptz not null default now(),
    unique (subject, name)
);

create index if not exists idx_concepts_subject on public.concepts(subject);

create table if not exists public.concept_edges (
    id             uuid primary key default gen_random_uuid(),
    from_concept   uuid not null references public.concepts(id) on delete cascade,
    to_concept     uuid not null references public.concepts(id) on delete cascade,
    relation       text not null default 'prerequisite_of'
                   check (relation in ('prerequisite_of', 'related_to', 'applies_to')),
    unique (from_concept, to_concept, relation)
);

-- ---------------------------------------------------------------------------
-- Question bank. Two sources:
--   'seed'  -- curriculum questions loaded once (0007)
--   'gemma' -- generated by the model and kept, so good questions accumulate
-- Either way the API reads questions from HERE, never from a Python list.
-- ---------------------------------------------------------------------------
create table if not exists public.question_bank (
    id                   uuid primary key default gen_random_uuid(),
    subject              text not null,
    topic                text not null,
    text                 text not null,
    options              jsonb not null,
    correct_index        smallint not null check (correct_index >= 0),
    difficulty           text not null default 'medium'
                         check (difficulty in ('easy', 'medium', 'hard')),
    explanation          text,
    -- What picking each wrong option reveals about the student's thinking.
    -- This is what turns a score into a diagnosis.
    distractor_rationale jsonb not null default '{}',
    targets              text,
    source               text not null default 'seed'
                         check (source in ('seed', 'gemma', 'teacher')),
    created_by           uuid references public.user_profiles(id) on delete set null,
    times_used           integer not null default 0,
    created_at           timestamptz not null default now()
);

create index if not exists idx_qb_subject_topic on public.question_bank(subject, topic);
create index if not exists idx_qb_difficulty on public.question_bank(difficulty);

-- ---------------------------------------------------------------------------
-- A paper is a generated instance: baseline, dream exam, practice, or a real
-- assessment a teacher assigned to a class.
-- ---------------------------------------------------------------------------
create table if not exists public.exam_papers (
    id                 uuid primary key default gen_random_uuid(),
    owner_id           uuid references public.user_profiles(id) on delete cascade,
    class_id           uuid references public.classes(id) on delete cascade,
    title              text not null,
    subject            text not null default 'Mixed',
    paper_type         text not null default 'practice'
                       check (paper_type in ('baseline', 'dream_exam', 'practice', 'class_assessment')),
    -- Denormalised question snapshot so a paper stays reproducible even if the
    -- bank changes underneath it.
    questions          jsonb not null default '[]',
    time_limit_minutes integer not null default 15,
    generated_by       text not null default 'engine',  -- 'gemma:12b' | 'engine' | 'teacher'
    rationale          text,                            -- why THESE questions, for this student
    is_active          boolean not null default true,
    created_at         timestamptz not null default now()
);

create index if not exists idx_papers_owner on public.exam_papers(owner_id, is_active);
create index if not exists idx_papers_class on public.exam_papers(class_id);

-- ---------------------------------------------------------------------------
-- Attempts. `responses` stores the option INDEX chosen per question, not just
-- right/wrong -- misconception detection is impossible without knowing which
-- wrong answer they picked.
-- ---------------------------------------------------------------------------
create table if not exists public.quiz_attempts (
    id               uuid primary key default gen_random_uuid(),
    student_id       uuid not null references public.user_profiles(id) on delete cascade,
    paper_id         uuid references public.exam_papers(id) on delete set null,
    subject          text not null default 'Mixed',
    paper_type       text not null default 'practice',
    score            integer not null default 0,
    total_questions  integer not null default 0,
    accuracy         numeric(5,4) generated always as (
                        case when total_questions > 0
                             then round(score::numeric / total_questions, 4)
                             else 0 end
                     ) stored,
    duration_seconds integer not null default 0,
    responses        jsonb not null default '[]',
    per_question     jsonb not null default '[]',
    started_at       timestamptz,
    completed_at     timestamptz not null default now()
);

create index if not exists idx_attempts_student on public.quiz_attempts(student_id, completed_at desc);
create index if not exists idx_attempts_subject on public.quiz_attempts(subject);

-- ---------------------------------------------------------------------------
-- Mastery per concept -- the spine of the digital twin.
--
-- `stability` is the S in the Ebbinghaus retention curve R = exp(-t/S). It
-- grows every time the student successfully recalls the concept, which is what
-- makes the forgetting prediction a computed date rather than a guess.
-- ---------------------------------------------------------------------------
create table if not exists public.concept_mastery (
    id             uuid primary key default gen_random_uuid(),
    student_id     uuid not null references public.user_profiles(id) on delete cascade,
    subject        text not null,
    concept        text not null,
    mastery        numeric(5,4) not null default 0.0 check (mastery between 0 and 1),
    attempts       integer not null default 0,
    correct        integer not null default 0,
    stability_days numeric(8,3) not null default 1.8,
    last_seen_at   timestamptz not null default now(),
    last_correct_at timestamptz,
    updated_at     timestamptz not null default now(),
    unique (student_id, subject, concept)
);

create index if not exists idx_mastery_student on public.concept_mastery(student_id);
create index if not exists idx_mastery_weak on public.concept_mastery(student_id, mastery);

-- ---------------------------------------------------------------------------
-- Misconceptions: a WRONG RULE the student keeps applying, not a wrong answer.
-- ---------------------------------------------------------------------------
create table if not exists public.misconceptions (
    id            uuid primary key default gen_random_uuid(),
    student_id    uuid not null references public.user_profiles(id) on delete cascade,
    subject       text not null default '',
    concept       text not null,
    wrong_rule    text not null,
    correction    text not null default '',
    evidence      text not null default '',
    severity      text not null default 'medium' check (severity in ('low', 'medium', 'high')),
    status        text not null default 'active' check (status in ('active', 'improving', 'resolved')),
    times_seen    integer not null default 1,
    detected_by   text not null default 'engine',
    detected_at   timestamptz not null default now(),
    resolved_at   timestamptz,
    unique (student_id, concept, wrong_rule)
);

create index if not exists idx_misconceptions_student on public.misconceptions(student_id, status);

-- ---------------------------------------------------------------------------
-- Spaced repetition queue. Rows are (re)computed from the retention curve, so
-- "you will forget Integration in 5 days" is a date in a table, not a string.
-- ---------------------------------------------------------------------------
create table if not exists public.review_schedule (
    id                 uuid primary key default gen_random_uuid(),
    student_id         uuid not null references public.user_profiles(id) on delete cascade,
    subject            text not null,
    concept            text not null,
    retention_now      numeric(5,4) not null default 1.0,
    predicted_forget_at timestamptz not null,
    due_at             timestamptz not null,
    interval_days      numeric(8,3) not null default 1,
    reviews            integer not null default 0,
    last_reviewed_at   timestamptz,
    unique (student_id, subject, concept)
);

create index if not exists idx_review_due on public.review_schedule(student_id, due_at);


-- ============ 0004_twin.sql ============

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


-- ============ 0005_rls.sql ============

-- =============================================================================
-- 0005  Row Level Security
-- =============================================================================
-- The API authorises with the service key and its own role guards, so RLS is
-- defence in depth: even if a client ever talked to PostgREST directly with an
-- anon key, a parent could not read another family's child.
--
-- Every policy routes through the SECURITY DEFINER helpers from 0001/0002.
-- Nothing here selects from the table it is protecting -- that is what made the
-- old schema recurse infinitely.
-- =============================================================================

alter table public.user_profiles      enable row level security;
alter table public.classes            enable row level security;
alter table public.enrollments        enable row level security;
alter table public.parent_links       enable row level security;
alter table public.concepts           enable row level security;
alter table public.concept_edges      enable row level security;
alter table public.question_bank      enable row level security;
alter table public.exam_papers        enable row level security;
alter table public.quiz_attempts      enable row level security;
alter table public.concept_mastery    enable row level security;
alter table public.misconceptions     enable row level security;
alter table public.review_schedule    enable row level security;
alter table public.learning_dna       enable row level security;
alter table public.dna_snapshots      enable row level security;
alter table public.concept_events     enable row level security;
alter table public.study_sessions     enable row level security;
alter table public.study_plans        enable row level security;
alter table public.wellbeing_logs     enable row level security;
alter table public.notes              enable row level security;
alter table public.lesson_plans       enable row level security;
alter table public.parent_reports     enable row level security;
alter table public.agent_messages     enable row level security;
alter table public.classroom_sessions enable row level security;

-- ---------------------------------------------------------------------------
-- Profiles
-- ---------------------------------------------------------------------------
drop policy if exists "read own profile" on public.user_profiles;
create policy "read own profile" on public.user_profiles
    for select using (auth.uid() = id);

drop policy if exists "update own profile" on public.user_profiles;
create policy "update own profile" on public.user_profiles
    for update using (auth.uid() = id) with check (auth.uid() = id);

-- A teacher sees the students they actually teach. Not "all students".
drop policy if exists "teachers read their students" on public.user_profiles;
create policy "teachers read their students" on public.user_profiles
    for select using (public.teaches_student(auth.uid(), id));

drop policy if exists "parents read their children" on public.user_profiles;
create policy "parents read their children" on public.user_profiles
    for select using (public.parents_student(auth.uid(), id));

-- ---------------------------------------------------------------------------
-- Classroom
-- ---------------------------------------------------------------------------
drop policy if exists "teachers manage own classes" on public.classes;
create policy "teachers manage own classes" on public.classes
    for all using (auth.uid() = teacher_id) with check (auth.uid() = teacher_id);

drop policy if exists "students read enrolled classes" on public.classes;
create policy "students read enrolled classes" on public.classes
    for select using (
        exists (select 1 from public.enrollments e
                where e.class_id = classes.id and e.student_id = auth.uid())
    );

drop policy if exists "students manage own enrollment" on public.enrollments;
create policy "students manage own enrollment" on public.enrollments
    for all using (auth.uid() = student_id) with check (auth.uid() = student_id);

drop policy if exists "teachers read enrollments in own classes" on public.enrollments;
create policy "teachers read enrollments in own classes" on public.enrollments
    for select using (
        exists (select 1 from public.classes c
                where c.id = enrollments.class_id and c.teacher_id = auth.uid())
    );

drop policy if exists "parents read own links" on public.parent_links;
create policy "parents read own links" on public.parent_links
    for all using (auth.uid() = parent_id) with check (auth.uid() = parent_id);

drop policy if exists "students read links about them" on public.parent_links;
create policy "students read links about them" on public.parent_links
    for select using (auth.uid() = student_id);

-- ---------------------------------------------------------------------------
-- Reference data: readable by any signed-in user.
-- ---------------------------------------------------------------------------
drop policy if exists "authenticated read concepts" on public.concepts;
create policy "authenticated read concepts" on public.concepts
    for select using (auth.uid() is not null);

drop policy if exists "authenticated read edges" on public.concept_edges;
create policy "authenticated read edges" on public.concept_edges
    for select using (auth.uid() is not null);

drop policy if exists "authenticated read questions" on public.question_bank;
create policy "authenticated read questions" on public.question_bank
    for select using (auth.uid() is not null);

drop policy if exists "teachers contribute questions" on public.question_bank;
create policy "teachers contribute questions" on public.question_bank
    for insert with check (public.is_teacher());

-- ---------------------------------------------------------------------------
-- Student-owned learning data.
--
-- Same shape for every table: the student owns it, the teacher and parent may
-- read it if the classroom graph says they are entitled to.
-- ---------------------------------------------------------------------------
do $$
declare
    t text;
    student_tables text[] := array[
        'quiz_attempts', 'concept_mastery', 'misconceptions', 'review_schedule',
        'dna_snapshots', 'concept_events', 'study_sessions', 'study_plans',
        'wellbeing_logs', 'notes', 'agent_messages', 'classroom_sessions'
    ];
begin
    foreach t in array student_tables loop
        execute format('drop policy if exists "student owns %1$s" on public.%1$I', t);
        execute format(
            'create policy "student owns %1$s" on public.%1$I
                 for all using (auth.uid() = student_id)
                 with check (auth.uid() = student_id)', t);

        execute format('drop policy if exists "guardians read %1$s" on public.%1$I', t);
        execute format(
            'create policy "guardians read %1$s" on public.%1$I
                 for select using (public.can_view_student(student_id))', t);
    end loop;
end$$;

-- learning_dna keys on student_id as its PRIMARY key, so it needs the same
-- policies but is not in the loop above (the column exists, but let's be explicit).
drop policy if exists "student owns dna" on public.learning_dna;
create policy "student owns dna" on public.learning_dna
    for all using (auth.uid() = student_id) with check (auth.uid() = student_id);

drop policy if exists "guardians read dna" on public.learning_dna;
create policy "guardians read dna" on public.learning_dna
    for select using (public.can_view_student(student_id));

-- ---------------------------------------------------------------------------
-- Papers: owned by a student, or assigned to a class by its teacher.
-- ---------------------------------------------------------------------------
drop policy if exists "student owns papers" on public.exam_papers;
create policy "student owns papers" on public.exam_papers
    for all using (auth.uid() = owner_id) with check (auth.uid() = owner_id);

drop policy if exists "class members read assigned papers" on public.exam_papers;
create policy "class members read assigned papers" on public.exam_papers
    for select using (
        class_id is not null and (
            exists (select 1 from public.classes c
                    where c.id = exam_papers.class_id and c.teacher_id = auth.uid())
            or exists (select 1 from public.enrollments e
                       where e.class_id = exam_papers.class_id and e.student_id = auth.uid())
        )
    );

drop policy if exists "teachers assign papers" on public.exam_papers;
create policy "teachers assign papers" on public.exam_papers
    for insert with check (
        public.is_teacher() and (
            class_id is null
            or exists (select 1 from public.classes c
                       where c.id = class_id and c.teacher_id = auth.uid())
        )
    );

-- ---------------------------------------------------------------------------
-- Teacher- and parent-owned artefacts.
-- ---------------------------------------------------------------------------
drop policy if exists "teachers own lesson plans" on public.lesson_plans;
create policy "teachers own lesson plans" on public.lesson_plans
    for all using (auth.uid() = teacher_id) with check (auth.uid() = teacher_id);

drop policy if exists "parents own reports" on public.parent_reports;
create policy "parents own reports" on public.parent_reports
    for all using (auth.uid() = parent_id) with check (auth.uid() = parent_id);

drop policy if exists "students read reports about them" on public.parent_reports;
create policy "students read reports about them" on public.parent_reports
    for select using (auth.uid() = student_id);


-- ============ 0006_analytics.sql ============

-- =============================================================================
-- 0006  Analytics
-- =============================================================================
-- The teacher heatmap and the parent report are aggregations over real rows.
-- Doing them in SQL (not Python) means one round trip instead of N, and the
-- numbers are always consistent with the data that produced them.
-- =============================================================================

-- ---------------------------------------------------------------------------
-- Every class a teacher runs, with live headline numbers.
-- ---------------------------------------------------------------------------
create or replace function public.teacher_overview(p_teacher uuid)
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
    select coalesce(jsonb_agg(row_to_json(c)::jsonb order by c.name), '[]'::jsonb)
    from (
        select
            cl.id,
            cl.name,
            cl.subject,
            cl.grade_level,
            cl.join_code,
            (select count(*) from public.enrollments e where e.class_id = cl.id) as student_count,
            coalesce((
                select round(avg(cm.mastery), 4)
                from public.concept_mastery cm
                join public.enrollments e on e.student_id = cm.student_id
                where e.class_id = cl.id and cm.subject = cl.subject
            ), 0) as average_mastery,
            coalesce((
                select count(distinct cm.student_id)
                from public.concept_mastery cm
                join public.enrollments e on e.student_id = cm.student_id
                where e.class_id = cl.id
                group by cm.student_id
                having avg(cm.mastery) < 0.55
            ), 0) as struggling_count,
            coalesce((
                select count(*)
                from public.misconceptions m
                join public.enrollments e on e.student_id = m.student_id
                where e.class_id = cl.id and m.status = 'active'
            ), 0) as active_misconceptions
        from public.classes cl
        where cl.teacher_id = p_teacher and not cl.archived
    ) c;
$$;

-- ---------------------------------------------------------------------------
-- The heatmap: for each concept taught in a class, how the class as a whole is
-- doing. This is the view that tells a teacher "Chapter 3 is confusing" in one
-- glance, and it is computed, not authored.
-- ---------------------------------------------------------------------------
create or replace function public.class_heatmap(p_class uuid)
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
    select coalesce(jsonb_agg(row_to_json(h)::jsonb order by h.class_mastery asc), '[]'::jsonb)
    from (
        select
            cm.concept,
            cm.subject,
            round(avg(cm.mastery), 4)                                      as class_mastery,
            count(*)                                                       as students_assessed,
            count(*) filter (where cm.mastery < 0.55)                      as students_struggling,
            count(*) filter (where cm.mastery >= 0.80)                     as students_mastered,
            sum(cm.attempts)                                               as total_attempts,
            (
                -- The single most common wrong rule on this concept across the
                -- class. If many students share it, it is a teaching gap.
                select m.wrong_rule
                from public.misconceptions m
                join public.enrollments e2 on e2.student_id = m.student_id
                where e2.class_id = p_class
                  and m.concept = cm.concept
                  and m.status = 'active'
                group by m.wrong_rule
                order by count(*) desc
                limit 1
            ) as shared_misconception
        from public.concept_mastery cm
        join public.enrollments e on e.student_id = cm.student_id
        where e.class_id = p_class
        group by cm.concept, cm.subject
    ) h;
$$;

-- ---------------------------------------------------------------------------
-- Roster with per-student headline numbers, for the teacher's student list.
-- ---------------------------------------------------------------------------
create or replace function public.class_roster(p_class uuid)
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
    select coalesce(jsonb_agg(row_to_json(s)::jsonb order by s.average_mastery asc), '[]'::jsonb)
    from (
        select
            up.id,
            up.name,
            up.email,
            up.avatar_url,
            coalesce(round((select avg(cm.mastery) from public.concept_mastery cm
                            where cm.student_id = up.id), 4), 0)              as average_mastery,
            coalesce((select count(*) from public.misconceptions m
                      where m.student_id = up.id and m.status = 'active'), 0) as active_misconceptions,
            (select count(*) from public.quiz_attempts qa
             where qa.student_id = up.id)                                     as attempts,
            (select round(qa.accuracy, 4) from public.quiz_attempts qa
             where qa.student_id = up.id
             order by qa.completed_at desc limit 1)                           as last_score,
            (select qa.completed_at from public.quiz_attempts qa
             where qa.student_id = up.id
             order by qa.completed_at desc limit 1)                           as last_active,
            coalesce((select ld.exam_readiness from public.learning_dna ld
                      where ld.student_id = up.id), 0.5)                      as exam_readiness,
            coalesce((select wl.status from public.wellbeing_logs wl
                      where wl.student_id = up.id
                      order by wl.created_at desc limit 1), 'healthy')        as wellbeing
        from public.enrollments e
        join public.user_profiles up on up.id = e.student_id
        where e.class_id = p_class
    ) s;
$$;

-- ---------------------------------------------------------------------------
-- Everything one student's dashboard needs, in a single call.
-- ---------------------------------------------------------------------------
create or replace function public.student_snapshot(p_student uuid)
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
    select jsonb_build_object(
        'attempts_total', (select count(*) from public.quiz_attempts where student_id = p_student),
        'average_accuracy', coalesce((select round(avg(accuracy), 4) from public.quiz_attempts
                                      where student_id = p_student), 0),
        'recent_scores', coalesce((
            select jsonb_agg(row_to_json(r)::jsonb order by r.completed_at)
            from (select subject, accuracy, completed_at
                  from public.quiz_attempts
                  where student_id = p_student
                  order by completed_at desc limit 10) r
        ), '[]'::jsonb),
        'concepts_tracked', (select count(*) from public.concept_mastery where student_id = p_student),
        'concepts_mastered', (select count(*) from public.concept_mastery
                              where student_id = p_student and mastery >= 0.80),
        'weak_concepts', coalesce((
            select jsonb_agg(row_to_json(w)::jsonb)
            from (select concept, subject, mastery, attempts
                  from public.concept_mastery
                  where student_id = p_student and mastery < 0.55
                  order by mastery asc limit 8) w
        ), '[]'::jsonb),
        'strong_concepts', coalesce((
            select jsonb_agg(row_to_json(s)::jsonb)
            from (select concept, subject, mastery
                  from public.concept_mastery
                  where student_id = p_student and mastery >= 0.80
                  order by mastery desc limit 8) s
        ), '[]'::jsonb),
        'active_misconceptions', coalesce((
            select jsonb_agg(row_to_json(m)::jsonb)
            from (select id, concept, subject, wrong_rule, correction, severity, detected_at
                  from public.misconceptions
                  where student_id = p_student and status = 'active'
                  order by case severity when 'high' then 0 when 'medium' then 1 else 2 end
                  limit 10) m
        ), '[]'::jsonb),
        'due_reviews', coalesce((
            select jsonb_agg(row_to_json(d)::jsonb)
            from (select concept, subject, retention_now, predicted_forget_at, due_at
                  from public.review_schedule
                  where student_id = p_student
                  order by retention_now asc limit 10) d
        ), '[]'::jsonb),
        'minutes_last_7_days', coalesce((
            select sum(actual_minutes) from public.study_sessions
            where student_id = p_student and started_at > now() - interval '7 days'
        ), 0),
        'study_streak_days', coalesce((
            select count(distinct date(started_at)) from public.study_sessions
            where student_id = p_student and started_at > now() - interval '7 days'
        ), 0)
    );
$$;

-- ---------------------------------------------------------------------------
-- The Memory Timeline: learned -> forgot -> revised -> mastered, per concept.
-- ---------------------------------------------------------------------------
create or replace function public.memory_timeline(p_student uuid, p_days int default 180)
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
    select coalesce(jsonb_agg(row_to_json(e)::jsonb order by e.occurred_at), '[]'::jsonb)
    from (
        select concept, subject, event, mastery_after, detail, occurred_at
        from public.concept_events
        where student_id = p_student
          and occurred_at > now() - make_interval(days => p_days)
        order by occurred_at
    ) e;
$$;

-- ---------------------------------------------------------------------------
-- What a parent is allowed to see about their child: growth, not marks.
-- ---------------------------------------------------------------------------
create or replace function public.child_summary(p_student uuid)
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
    with latest as (
        select metrics from public.dna_snapshots
        where student_id = p_student order by captured_at desc limit 1
    ),
    baseline as (
        select metrics from public.dna_snapshots
        where student_id = p_student and captured_at < now() - interval '30 days'
        order by captured_at desc limit 1
    )
    select jsonb_build_object(
        'current', coalesce((select metrics from latest), '{}'::jsonb),
        'baseline', coalesce((select metrics from baseline), '{}'::jsonb),
        'minutes_last_7_days', coalesce((
            select sum(actual_minutes) from public.study_sessions
            where student_id = p_student and started_at > now() - interval '7 days'), 0),
        'sessions_last_7_days', coalesce((
            select count(*) from public.study_sessions
            where student_id = p_student and started_at > now() - interval '7 days'), 0),
        'wellbeing', coalesce((
            select jsonb_build_object('status', status, 'message', message, 'created_at', created_at)
            from public.wellbeing_logs where student_id = p_student
            order by created_at desc limit 1), '{}'::jsonb),
        'strong_subjects', coalesce((
            select jsonb_agg(row_to_json(s)::jsonb)
            from (select subject, round(avg(mastery), 4) as mastery
                  from public.concept_mastery where student_id = p_student
                  group by subject having avg(mastery) >= 0.7
                  order by avg(mastery) desc) s), '[]'::jsonb),
        'weak_subjects', coalesce((
            select jsonb_agg(row_to_json(w)::jsonb)
            from (select subject, round(avg(mastery), 4) as mastery
                  from public.concept_mastery where student_id = p_student
                  group by subject having avg(mastery) < 0.55
                  order by avg(mastery) asc) w), '[]'::jsonb),
        'concepts_mastered_30d', coalesce((
            select count(*) from public.concept_events
            where student_id = p_student and event = 'mastered'
              and occurred_at > now() - interval '30 days'), 0)
    );
$$;


-- ============ 0007_seed_curriculum.sql ============

-- =============================================================================
-- 0007  Seed curriculum: the knowledge graph and the diagnostic question bank
-- =============================================================================
-- Two reference tables, no user data.
--
--   concepts       -- 40 concepts across 5 subjects
--   concept_edges  -- prerequisite_of / applies_to relations between them
--   question_bank  -- 60 seed questions, 12 per subject
--
-- The point of `distractor_rationale` is that a wrong answer is a DIAGNOSIS,
-- not a zero. Every option index ("0".."3") carries the specific misconception
-- or procedural slip a student is applying if they land there, so the twin can
-- name the weakness instead of just counting it.
--
-- Idempotent: concepts and edges use `on conflict do nothing`; question_bank
-- has no unique key on text, so the whole block is guarded by
-- `where not exists (select 1 from public.question_bank where source = 'seed')`.
-- =============================================================================


-- ---------------------------------------------------------------------------
-- 1. Concepts (40 -- 8 per subject)
-- ---------------------------------------------------------------------------
insert into public.concepts (subject, name, description, grade_level)
values
    -- Mathematics ----------------------------------------------------------
    ('Mathematics', 'Number Systems',       'Naturals, integers, rationals and irrationals; place value and the real line.', 'Grade 8-9'),
    ('Mathematics', 'Fractions and Decimals','Equivalence, common denominators, and decimal place value in the four operations.', 'Grade 8-9'),
    ('Mathematics', 'Algebra',              'Variables, the distributive property, expanding and factorising expressions.', 'Grade 9-10'),
    ('Mathematics', 'Linear Equations',     'Solving for an unknown with inverse operations; slope and the equation of a line.', 'Grade 9-10'),
    ('Mathematics', 'Quadratic Equations',  'Factorising, completing the square, the quadratic formula and the discriminant.', 'Grade 10-11'),
    ('Mathematics', 'Functions',            'Domain and range, notation, evaluation, composition and inverses.', 'Grade 10-11'),
    ('Mathematics', 'Trigonometry',         'Right-triangle ratios, the unit circle and trigonometric identities.', 'Grade 10-11'),
    ('Mathematics', 'Calculus',             'Limits, differentiation rules and the definite integral.', 'Grade 11-12'),

    -- Physics --------------------------------------------------------------
    ('Physics', 'Units and Measurement',    'SI base units, dimensional analysis, significant figures and uncertainty.', 'Grade 9-10'),
    ('Physics', 'Vectors',                  'Magnitude and direction, resolution into components, vector addition.', 'Grade 9-10'),
    ('Physics', 'Kinematics',               'Displacement, velocity, acceleration and the equations of uniformly accelerated motion.', 'Grade 10-11'),
    ('Physics', 'Newtons Laws',             'Inertia, F = ma, and action-reaction pairs; free-body diagrams.', 'Grade 10-11'),
    ('Physics', 'Work Energy and Power',    'Work done by a force, kinetic and potential energy, conservation of energy, power.', 'Grade 10-11'),
    ('Physics', 'Momentum',                 'Linear momentum, impulse, and conservation in elastic and inelastic collisions.', 'Grade 11-12'),
    ('Physics', 'Electricity',              'Charge, current, potential difference, resistance and Ohms law in circuits.', 'Grade 10-11'),
    ('Physics', 'Waves and Optics',         'Wave speed, frequency and wavelength; reflection, refraction and interference.', 'Grade 11-12'),

    -- Chemistry ------------------------------------------------------------
    ('Chemistry', 'Atomic Structure',       'Protons, neutrons and electrons; atomic number, mass number, isotopes and shells.', 'Grade 9-10'),
    ('Chemistry', 'Periodic Table',         'Groups, periods and the trends driven by effective nuclear charge.', 'Grade 9-10'),
    ('Chemistry', 'Chemical Bonding',       'Ionic, covalent and metallic bonding; intermolecular forces.', 'Grade 10-11'),
    ('Chemistry', 'Stoichiometry',          'The mole, molar mass, balanced equations and limiting reagents.', 'Grade 10-11'),
    ('Chemistry', 'States of Matter',       'Solid, liquid and gas; latent heat, phase change and the kinetic model.', 'Grade 9-10'),
    ('Chemistry', 'Acids and Bases',        'The pH scale, neutralisation, indicators and titration.', 'Grade 10-11'),
    ('Chemistry', 'Redox Reactions',        'Oxidation and reduction as electron transfer; oxidising and reducing agents.', 'Grade 11-12'),
    ('Chemistry', 'Organic Chemistry',      'Homologous series, functional groups, saturation and isomerism.', 'Grade 11-12'),

    -- Biology --------------------------------------------------------------
    ('Biology', 'Cell Structure',           'Organelles and their functions; comparing plant, animal and bacterial cells.', 'Grade 9-10'),
    ('Biology', 'Cell Division',            'The cell cycle, mitosis and meiosis; ploidy and chromosome number.', 'Grade 10-11'),
    ('Biology', 'Genetics',                 'Alleles, genotype and phenotype, Punnett squares and inheritance patterns.', 'Grade 10-11'),
    ('Biology', 'Evolution',                'Heritable variation, natural selection, speciation and the evidence for descent.', 'Grade 11-12'),
    ('Biology', 'Human Digestive System',   'Mechanical and chemical digestion, enzymes, and absorption at the villi.', 'Grade 9-10'),
    ('Biology', 'Human Circulatory System', 'Heart chambers, the double circulation, arteries, veins and capillaries.', 'Grade 9-10'),
    ('Biology', 'Photosynthesis',           'Light-dependent and light-independent reactions; limiting factors.', 'Grade 10-11'),
    ('Biology', 'Ecology',                  'Food chains and webs, trophic levels, energy flow and nutrient cycling.', 'Grade 10-11'),

    -- Computer Science -----------------------------------------------------
    ('Computer Science', 'Binary and Number Representation', 'Base-2 place value, conversion, bit width and the range of representable values.', 'Grade 9-10'),
    ('Computer Science', 'Boolean Logic',    'AND, OR, NOT, truth tables, operator precedence and De Morgans laws.', 'Grade 9-10'),
    ('Computer Science', 'Variables and Data Types', 'Integers, floats, strings and booleans; assignment, mutation and type errors.', 'Grade 9-10'),
    ('Computer Science', 'Control Flow',     'Conditionals, loops, loop bounds and termination conditions.', 'Grade 10-11'),
    ('Computer Science', 'Functions and Recursion', 'Parameters, return values, scope, base cases and the call stack.', 'Grade 10-11'),
    ('Computer Science', 'Arrays and Lists', 'Zero-based indexing, traversal, insertion and deletion.', 'Grade 10-11'),
    ('Computer Science', 'Algorithms and Complexity', 'Searching and sorting; big-O reasoning about how cost grows with input size.', 'Grade 11-12'),
    ('Computer Science', 'Databases',        'Tables, rows, primary and foreign keys, and basic SQL queries.', 'Grade 11-12')
on conflict (subject, name) do nothing;


-- ---------------------------------------------------------------------------
-- 2. Concept edges. Ids are looked up by (subject, name) so the seed never
--    hard-codes a uuid. `prerequisite_of` is what lets the twin say "you are
--    failing Kinematics because you never had Vectors".
-- ---------------------------------------------------------------------------
insert into public.concept_edges (from_concept, to_concept, relation)
select f.id, t.id, e.relation
from (
    values
        -- Mathematics: arithmetic -> algebra -> analysis
        ('Mathematics', 'Number Systems',        'Mathematics', 'Fractions and Decimals',  'prerequisite_of'),
        ('Mathematics', 'Fractions and Decimals','Mathematics', 'Algebra',                 'prerequisite_of'),
        ('Mathematics', 'Algebra',               'Mathematics', 'Linear Equations',        'prerequisite_of'),
        ('Mathematics', 'Linear Equations',      'Mathematics', 'Quadratic Equations',     'prerequisite_of'),
        ('Mathematics', 'Algebra',               'Mathematics', 'Functions',               'prerequisite_of'),
        ('Mathematics', 'Algebra',               'Mathematics', 'Trigonometry',            'prerequisite_of'),
        ('Mathematics', 'Functions',             'Mathematics', 'Calculus',                'prerequisite_of'),
        ('Mathematics', 'Trigonometry',          'Mathematics', 'Calculus',                'prerequisite_of'),

        -- Physics: you cannot do forces without motion, or motion without vectors
        ('Physics', 'Units and Measurement',     'Physics', 'Vectors',                     'prerequisite_of'),
        ('Physics', 'Units and Measurement',     'Physics', 'Electricity',                 'prerequisite_of'),
        ('Physics', 'Vectors',                   'Physics', 'Kinematics',                  'prerequisite_of'),
        ('Physics', 'Kinematics',                'Physics', 'Newtons Laws',                'prerequisite_of'),
        ('Physics', 'Newtons Laws',              'Physics', 'Work Energy and Power',       'prerequisite_of'),
        ('Physics', 'Newtons Laws',              'Physics', 'Momentum',                    'prerequisite_of'),
        ('Physics', 'Kinematics',                'Physics', 'Waves and Optics',            'prerequisite_of'),

        -- Chemistry: structure -> periodicity -> bonding -> everything else
        ('Chemistry', 'Atomic Structure',        'Chemistry', 'Periodic Table',            'prerequisite_of'),
        ('Chemistry', 'Atomic Structure',        'Chemistry', 'Redox Reactions',           'prerequisite_of'),
        ('Chemistry', 'Periodic Table',          'Chemistry', 'Chemical Bonding',          'prerequisite_of'),
        ('Chemistry', 'Periodic Table',          'Chemistry', 'Stoichiometry',             'prerequisite_of'),
        ('Chemistry', 'Chemical Bonding',        'Chemistry', 'States of Matter',          'prerequisite_of'),
        ('Chemistry', 'Chemical Bonding',        'Chemistry', 'Acids and Bases',           'prerequisite_of'),
        ('Chemistry', 'Chemical Bonding',        'Chemistry', 'Organic Chemistry',         'prerequisite_of'),
        ('Chemistry', 'Stoichiometry',           'Chemistry', 'Acids and Bases',           'prerequisite_of'),

        -- Biology
        ('Biology', 'Cell Structure',            'Biology', 'Cell Division',               'prerequisite_of'),
        ('Biology', 'Cell Structure',            'Biology', 'Photosynthesis',              'prerequisite_of'),
        ('Biology', 'Cell Division',             'Biology', 'Genetics',                    'prerequisite_of'),
        ('Biology', 'Genetics',                  'Biology', 'Evolution',                   'prerequisite_of'),
        ('Biology', 'Photosynthesis',            'Biology', 'Ecology',                     'prerequisite_of'),
        ('Biology', 'Human Digestive System',    'Biology', 'Human Circulatory System',    'prerequisite_of'),

        -- Computer Science
        ('Computer Science', 'Binary and Number Representation', 'Computer Science', 'Boolean Logic',            'prerequisite_of'),
        ('Computer Science', 'Variables and Data Types',         'Computer Science', 'Control Flow',             'prerequisite_of'),
        ('Computer Science', 'Variables and Data Types',         'Computer Science', 'Arrays and Lists',         'prerequisite_of'),
        ('Computer Science', 'Boolean Logic',                    'Computer Science', 'Control Flow',             'prerequisite_of'),
        ('Computer Science', 'Control Flow',                     'Computer Science', 'Functions and Recursion',  'prerequisite_of'),
        ('Computer Science', 'Functions and Recursion',          'Computer Science', 'Algorithms and Complexity','prerequisite_of'),
        ('Computer Science', 'Arrays and Lists',                 'Computer Science', 'Algorithms and Complexity','prerequisite_of'),

        -- Cross-subject: where the maths actually gets used
        ('Mathematics', 'Algebra',               'Physics',   'Kinematics',                'applies_to'),
        ('Mathematics', 'Trigonometry',          'Physics',   'Vectors',                   'applies_to'),
        ('Mathematics', 'Calculus',              'Physics',   'Kinematics',                'applies_to'),
        ('Mathematics', 'Algebra',               'Chemistry', 'Stoichiometry',             'applies_to'),
        ('Chemistry',   'Chemical Bonding',      'Biology',   'Photosynthesis',            'applies_to'),
        ('Computer Science', 'Boolean Logic',    'Computer Science', 'Databases',          'applies_to')
) as e(from_subject, from_name, to_subject, to_name, relation)
join public.concepts f on f.subject = e.from_subject and f.name = e.from_name
join public.concepts t on t.subject = e.to_subject   and t.name = e.to_name
on conflict do nothing;


-- ---------------------------------------------------------------------------
-- 3. Question bank (60 -- 12 per subject).
--    `topic` is exactly a concepts.name for the same subject, so every answer
--    lands on a node of the graph above.
--    Guarded on source = 'seed': re-running this migration inserts nothing.
-- ---------------------------------------------------------------------------
insert into public.question_bank
    (subject, topic, text, options, correct_index, difficulty, explanation, distractor_rationale, targets, source)
select
    v.subject, v.topic, v.text, v.options, v.correct_index, v.difficulty,
    v.explanation, v.distractor_rationale, v.targets, 'seed'
from (
    values

    -- =====================================================================
    -- MATHEMATICS
    -- =====================================================================
    ('Mathematics', 'Number Systems',
     'Which of the following numbers is irrational?',
     '["0.75","sqrt(16)","sqrt(2)","-3"]'::jsonb, 2, 'easy',
     'An irrational number cannot be written as a ratio of two integers; its decimal expansion neither terminates nor repeats. sqrt(2) = 1.41421356... never settles.',
     '{"0":"0.75 terminates, so it is exactly 3/4 -- a ratio of two integers. Treats any number with a decimal point as irrational.","1":"sqrt(16) evaluates to 4, an integer. Assumes the radical sign itself makes a number irrational, without evaluating it.","2":"Correct -- sqrt(2) cannot be written as a ratio of integers and its decimal never terminates or repeats.","3":"-3 is an integer, hence rational (-3/1). Confuses ''negative'' with ''not rational''."}'::jsonb,
     'irrational vs rational number identification'),

    ('Mathematics', 'Fractions and Decimals',
     'What is 2/3 + 1/6?',
     '["3/9","1/2","5/6","3/6"]'::jsonb, 2, 'easy',
     'Rewrite with the common denominator 6: 2/3 = 4/6. Then 4/6 + 1/6 = 5/6.',
     '{"0":"Added numerators and denominators straight across: (2+1)/(3+6). The classic ''add across'' fraction error.","1":"Subtracted instead of adding: 2/3 - 1/6 = 1/2. Misread the operator.","2":"Correct -- rewrite 2/3 as 4/6, then 4/6 + 1/6 = 5/6.","3":"Found the common denominator 6 but forgot to scale the numerator, adding 2/6 + 1/6 instead of 4/6 + 1/6."}'::jsonb,
     'scaling the numerator when finding a common denominator'),

    ('Mathematics', 'Fractions and Decimals',
     'What is 0.2 x 0.4?',
     '["0.8","0.08","0.6","8.0"]'::jsonb, 1, 'medium',
     'Multiply the digits (2 x 4 = 8), then count the decimal places in the factors: one each, so two in total. The answer is 0.08.',
     '{"0":"Multiplied 2 x 4 = 8 but placed only one decimal place. Counts the decimal places of a single factor rather than both.","1":"Correct -- 2 x 4 = 8, and each factor has one decimal place, so the product carries two: 0.08.","2":"Added the two numbers instead of multiplying them (0.2 + 0.4 = 0.6).","3":"Multiplied 2 x 4 and dropped the decimal point entirely, treating 0.2 and 0.4 as whole numbers."}'::jsonb,
     'decimal place value in multiplication'),

    ('Mathematics', 'Algebra',
     'Simplify: 3(x + 4) - 2x',
     '["x + 4","x + 12","5x + 12","x + 7"]'::jsonb, 1, 'easy',
     'Distribute first: 3(x + 4) = 3x + 12. Then combine like terms: 3x - 2x = x, giving x + 12.',
     '{"0":"Distributed the 3 onto the x but not onto the 4, giving 3x + 4 - 2x. Incomplete distribution.","1":"Correct -- distribute to get 3x + 12 - 2x, then combine like terms to get x + 12.","2":"Added 3x and 2x instead of subtracting: a sign error on the -2x term.","3":"Added 3 and 4 instead of multiplying them, treating 3(x + 4) as 3x + 7."}'::jsonb,
     'distributive property and combining like terms'),

    ('Mathematics', 'Algebra',
     'If a^2 - b^2 = 40 and a - b = 4, what is a + b?',
     '["10","36","44","160"]'::jsonb, 0, 'hard',
     'a^2 - b^2 factors as (a - b)(a + b). Substituting: 4(a + b) = 40, so a + b = 10.',
     '{"0":"Correct -- a^2 - b^2 = (a - b)(a + b), so 4(a + b) = 40 and a + b = 10.","1":"Subtracted the given values (40 - 4). Reaches for arithmetic on the two givens instead of recognising the difference of squares.","2":"Added the given values (40 + 4). Same root cause: no factorisation attempted.","3":"Multiplied the givens (40 x 4), treating the identity as a product rather than a factorisation to be divided out."}'::jsonb,
     'difference of squares factorisation'),

    ('Mathematics', 'Linear Equations',
     'Solve for x: 2x + 5 = 17',
     '["12","6","11","-6"]'::jsonb, 1, 'easy',
     'Subtract 5 from both sides: 2x = 12. Divide both sides by 2: x = 6.',
     '{"0":"Subtracted 5 correctly but never divided by the coefficient -- reported the value of 2x rather than x.","1":"Correct -- subtract 5 to get 2x = 12, then divide by 2 to get x = 6.","2":"Added 5 instead of subtracting it, then divided: (17 + 5)/2 = 11. Repeats the operation shown instead of applying its inverse.","3":"Flipped the sign when moving the 5 across, solving 2x = 5 - 17 = -12."}'::jsonb,
     'using inverse operations to isolate a variable'),

    ('Mathematics', 'Linear Equations',
     'What is the slope of the straight line passing through (1, 2) and (3, 8)?',
     '["1/3","3","-3","6"]'::jsonb, 1, 'medium',
     'Slope = rise/run = (8 - 2)/(3 - 1) = 6/2 = 3.',
     '{"0":"Computed run over rise (change in x over change in y) -- inverted the slope ratio.","1":"Correct -- slope = (8 - 2)/(3 - 1) = 6/2 = 3.","2":"Subtracted the coordinates in opposite orders top and bottom, (2 - 8)/(3 - 1), producing a spurious sign flip.","3":"Reported the vertical change (6) alone and never divided by the horizontal change. Confuses rise with slope."}'::jsonb,
     'rise over run with a consistent subtraction order'),

    ('Mathematics', 'Quadratic Equations',
     'What are the roots of x^2 - 5x + 6 = 0?',
     '["x = 2 and x = 3","x = -2 and x = -3","x = 1 and x = 6","x = -1 and x = -6"]'::jsonb, 0, 'medium',
     'x^2 - 5x + 6 factors as (x - 2)(x - 3), because -2 and -3 multiply to +6 and sum to -5. Setting each factor to zero gives x = 2 and x = 3.',
     '{"0":"Correct -- (x - 2)(x - 3) = 0, so x = 2 or x = 3.","1":"Factorised correctly to (x - 2)(x - 3) but copied the numbers inside the brackets straight out as the roots, without negating them.","2":"Chose a factor pair that multiplies to 6 but ignored the requirement that it also sum to -5 (1 + 6 = 7).","3":"Both errors at once: wrong factor pair, and the sign of the roots not flipped."}'::jsonb,
     'factorising a quadratic and reading the roots off the factors'),

    ('Mathematics', 'Quadratic Equations',
     'For which positive value of k does x^2 + kx + 9 = 0 have exactly one real root?',
     '["3","6","9","36"]'::jsonb, 1, 'hard',
     'A repeated (single) real root requires the discriminant to vanish: b^2 - 4ac = k^2 - 4(1)(9) = 0, so k^2 = 36 and k = 6 for k > 0.',
     '{"0":"Took the square root of c = 9 and used it directly as k, forgetting the factor of 4 in b^2 - 4ac.","1":"Correct -- set the discriminant k^2 - 4(1)(9) to zero, giving k^2 = 36 and k = 6.","2":"Copied c straight across as the answer, assuming a repeated root means b equals c.","3":"Solved k^2 = 36 correctly but reported k^2 instead of taking the square root."}'::jsonb,
     'discriminant condition for a repeated root'),

    ('Mathematics', 'Functions',
     'If f(x) = x^2 - 1 and g(x) = 2x, what is f(g(2))?',
     '["6","15","12","16"]'::jsonb, 1, 'medium',
     'Work from the inside out. g(2) = 4, then f(4) = 4^2 - 1 = 15.',
     '{"0":"Composed in the wrong order, computing g(f(2)) = g(3) = 6. Applies the outer function first.","1":"Correct -- evaluate the inner function first: g(2) = 4, then f(4) = 16 - 1 = 15.","2":"Evaluated f(2) = 3 and g(2) = 4 separately and multiplied them. Treats composition as a product of outputs.","3":"Found g(2) = 4 and squared it, but forgot to subtract 1 -- dropped the constant term of f."}'::jsonb,
     'inside-out evaluation of a function composition'),

    ('Mathematics', 'Trigonometry',
     'In a right-angled triangle the side opposite angle theta is 3 and the hypotenuse is 5. What is sin(theta)?',
     '["4/5","3/5","3/4","5/3"]'::jsonb, 1, 'medium',
     'SOH: sin(theta) = opposite/hypotenuse = 3/5.',
     '{"0":"Used adjacent/hypotenuse (the adjacent side is 4 in a 3-4-5 triangle). That is cos(theta), not sin(theta).","1":"Correct -- sin(theta) = opposite/hypotenuse = 3/5.","2":"Used opposite/adjacent, which is tan(theta). Picked the wrong ratio from SOH-CAH-TOA.","3":"Inverted the ratio to hypotenuse/opposite. A sine can never exceed 1, which should have flagged the error immediately."}'::jsonb,
     'selecting the correct SOH-CAH-TOA ratio'),

    ('Mathematics', 'Calculus',
     'What is the derivative of f(x) = 4x^3?',
     '["4x^2","12x^2","3x^2","12x^3"]'::jsonb, 1, 'medium',
     'Power rule: multiply by the exponent and reduce the exponent by one. 3 x 4 x^(3-1) = 12x^2.',
     '{"0":"Reduced the exponent but forgot to multiply by the old exponent -- dropped the factor of 3.","1":"Correct -- the power rule gives 3 x 4x^2 = 12x^2.","2":"Differentiated the exponent but forgot to multiply by the coefficient 4.","3":"Multiplied by the exponent but never decreased it, leaving x^3 in place."}'::jsonb,
     'power rule: multiply by the exponent, then decrement it'),

    -- =====================================================================
    -- PHYSICS
    -- =====================================================================
    ('Physics', 'Units and Measurement',
     'Which of these is the SI base unit of mass?',
     '["gram","kilogram","newton","pound"]'::jsonb, 1, 'easy',
     'The kilogram is the SI base unit of mass -- unusual in that its name already contains a prefix.',
     '{"0":"Chose the gram because it carries no prefix. Assumes the base unit must be the prefix-free one; for mass it is not.","1":"Correct -- the kilogram is the SI base unit of mass.","2":"The newton is the unit of force (kg m/s^2). Confuses mass with weight.","3":"The pound is an imperial unit of weight, not an SI unit at all."}'::jsonb,
     'SI base units and the mass vs weight distinction'),

    ('Physics', 'Vectors',
     'Which of the following quantities is a vector?',
     '["Speed","Displacement","Mass","Temperature"]'::jsonb, 1, 'easy',
     'A vector has both magnitude and direction. Displacement specifies how far and in which direction; the others carry magnitude only.',
     '{"0":"Speed is the magnitude of velocity with the direction stripped off -- picked the magnitude and ignored direction, treating velocity as a scalar.","1":"Correct -- displacement has both magnitude and direction, so it is a vector.","2":"Mass is a scalar. Likely confusing mass with weight, which is a force and therefore a vector.","3":"Temperature is a scalar; asking for its direction is meaningless."}'::jsonb,
     'vector vs scalar confusion'),

    ('Physics', 'Vectors',
     'Two forces act on a point: 3 N due east and 4 N due north. What is the magnitude of the resultant force?',
     '["7 N","5 N","1 N","12 N"]'::jsonb, 1, 'medium',
     'The forces are perpendicular, so they combine by Pythagoras: sqrt(3^2 + 4^2) = sqrt(25) = 5 N.',
     '{"0":"Added the magnitudes arithmetically (3 + 4). Treats perpendicular vectors as if they acted along the same line.","1":"Correct -- perpendicular vectors add by Pythagoras: sqrt(3^2 + 4^2) = 5 N.","2":"Subtracted the magnitudes (4 - 3), as if the two forces were antiparallel.","3":"Multiplied the magnitudes. No vector operation produces a resultant by multiplying magnitudes."}'::jsonb,
     'vector addition of perpendicular components'),

    ('Physics', 'Kinematics',
     'A car drives 100 m north in 10 s, then 100 m south in 10 s, returning to its starting point. What is its average velocity for the whole trip?',
     '["10 m/s north","0 m/s","10 m/s","5 m/s"]'::jsonb, 1, 'easy',
     'Average velocity = total displacement / total time. The car ends where it started, so displacement = 0 and average velocity = 0 m/s (its average speed, however, is 10 m/s).',
     '{"0":"Used only the outbound leg and ignored the return trip, so the displacement never cancelled.","1":"Correct -- the car returns to its start, so total displacement is zero and average velocity is 0 m/s.","2":"Computed the average speed (200 m / 20 s). Picked the magnitude of the path length and ignored direction -- treats velocity as a scalar.","3":"Divided one leg''s distance (100 m) by the total time (20 s). Mixed a partial displacement with the full duration."}'::jsonb,
     'displacement vs distance, and velocity vs speed'),

    ('Physics', 'Kinematics',
     'An object is dropped from rest. Taking g = 10 m/s^2 and ignoring air resistance, what is its speed after 3 s?',
     '["30 m/s","45 m/s","10 m/s","90 m/s"]'::jsonb, 0, 'medium',
     'v = u + at with u = 0, so v = 10 x 3 = 30 m/s.',
     '{"0":"Correct -- v = u + at = 0 + (10)(3) = 30 m/s.","1":"Computed the distance fallen, s = (1/2)gt^2 = 45 m, and reported a length as if it were a speed. Grabbed the wrong kinematic equation.","2":"Reported g itself. Confuses acceleration (the speed gained each second) with the final speed.","3":"Multiplied g by t^2 instead of t -- blended the velocity equation with the displacement equation and lost the factor of 1/2 as well."}'::jsonb,
     'distinguishing v = at from s = (1/2)at^2'),

    ('Physics', 'Newtons Laws',
     'A net force accelerates a 2 kg object at 3 m/s^2. What is the magnitude of the net force?',
     '["6 N","1.5 N","5 N","0.67 N"]'::jsonb, 0, 'medium',
     'Newtons second law: F = ma = 2 kg x 3 m/s^2 = 6 N.',
     '{"0":"Correct -- F = ma = (2)(3) = 6 N.","1":"Divided acceleration by mass (3/2). Inverted F = ma into a = F/m and then solved for the wrong variable.","2":"Added mass and acceleration. Combines quantities with different units, which can never be valid.","3":"Divided mass by acceleration (2/3) -- the other way of inverting F = ma."}'::jsonb,
     'applying F = ma without inverting the relationship'),

    ('Physics', 'Newtons Laws',
     'A book rests on a table. The Earth pulls the book down with a gravitational force. According to Newtons third law, what is the reaction to that force?',
     '["The normal force of the table pushing up on the book","The gravitational pull of the book on the Earth","The weight of the table","The friction between the book and the table"]'::jsonb, 1, 'hard',
     'A third-law pair always involves the same two bodies and the same interaction, with the forces acting on different objects. Earth pulls book down; book pulls Earth up, equal in magnitude and opposite in direction.',
     '{"0":"The normal force acts on the same body (the book) and arises from a different interaction (contact, not gravity). Confuses two balanced forces on one object with an action-reaction pair across two objects.","1":"Correct -- the partner of ''Earth pulls book down'' is ''book pulls Earth up'': same interaction, same magnitude, acting on the other body.","2":"Introduces a third object. A Newtons-third-law pair involves exactly the two bodies that are interacting.","3":"Friction is a contact force parallel to the surface and has nothing to do with the gravitational interaction being described."}'::jsonb,
     'action-reaction pairs vs balanced forces on one body'),

    ('Physics', 'Work Energy and Power',
     'A constant 10 N force pushes a box 5 m along the floor, in the same direction as the force. How much work is done by the force?',
     '["2 J","50 J","0 J","15 J"]'::jsonb, 1, 'medium',
     'W = F d cos(theta). The force is along the displacement, so theta = 0 and W = 10 x 5 = 50 J.',
     '{"0":"Divided force by distance instead of multiplying them.","1":"Correct -- W = Fd = 10 N x 5 m = 50 J, since the force acts along the displacement.","2":"Applied cos(90) = 0, the rule for a force perpendicular to the motion, even though the force here is parallel to it.","3":"Added force and distance. Adding quantities with different units is never a valid physical operation."}'::jsonb,
     'work as force times displacement along the force'),

    ('Physics', 'Work Energy and Power',
     'What is the kinetic energy of a 2 kg object moving at 3 m/s?',
     '["9 J","18 J","6 J","3 J"]'::jsonb, 0, 'medium',
     'KE = (1/2)mv^2 = 0.5 x 2 x 3^2 = 9 J.',
     '{"0":"Correct -- KE = (1/2)mv^2 = 0.5 x 2 x 9 = 9 J.","1":"Computed mv^2 and forgot the factor of one half.","2":"Computed mv, which is momentum (6 kg m/s), and labelled it as energy. Did not square the velocity.","3":"Computed (1/2)mv, squaring nothing at all -- the velocity was left to the first power."}'::jsonb,
     'kinetic energy: the factor of one half and the squared velocity'),

    ('Physics', 'Momentum',
     'A 2 kg trolley moving at 3 m/s collides with a stationary 1 kg trolley and they stick together. What is their common velocity afterwards?',
     '["2 m/s","3 m/s","1.5 m/s","6 m/s"]'::jsonb, 0, 'hard',
     'Momentum is conserved: initial p = (2)(3) + (1)(0) = 6 kg m/s. After the collision the combined mass is 3 kg, so v = 6/3 = 2 m/s.',
     '{"0":"Correct -- conserve momentum: 6 kg m/s shared by a combined mass of 3 kg gives 2 m/s.","1":"Assumed the velocity is unchanged by the collision. Ignores that the moving trolley must now drag an extra kilogram along.","2":"Halved the initial velocity, as if the two trolleys simply split the speed evenly -- ignores that their masses differ.","3":"Reported the total momentum (6 kg m/s) as if it were a velocity. Confuses momentum with speed."}'::jsonb,
     'conservation of momentum in a perfectly inelastic collision'),

    ('Physics', 'Electricity',
     'A 12 V supply is connected across a 4 ohm resistor. What current flows?',
     '["3 A","48 A","0.33 A","8 A"]'::jsonb, 0, 'easy',
     'Ohms law: V = IR, so I = V/R = 12/4 = 3 A.',
     '{"0":"Correct -- I = V/R = 12/4 = 3 A.","1":"Multiplied V x R instead of dividing. Misremembers the rearrangement of V = IR.","2":"Divided resistance by voltage (R/V), inverting the relationship.","3":"Subtracted resistance from voltage. Volts and ohms are different quantities and cannot be subtracted."}'::jsonb,
     'rearranging Ohms law V = IR'),

    ('Physics', 'Waves and Optics',
     'A sound wave travels at 340 m/s with a frequency of 170 Hz. What is its wavelength?',
     '["0.5 m","2 m","57800 m","510 m"]'::jsonb, 1, 'medium',
     'v = f x lambda, so lambda = v/f = 340/170 = 2 m.',
     '{"0":"Computed f/v instead of v/f -- inverted the wave equation.","1":"Correct -- lambda = v/f = 340/170 = 2 m.","2":"Multiplied v by f. The wave equation must be divided, not multiplied, to isolate the wavelength.","3":"Added the speed and the frequency. Quantities with different units cannot be added."}'::jsonb,
     'rearranging v = f x lambda'),

    -- =====================================================================
    -- CHEMISTRY
    -- =====================================================================
    ('Chemistry', 'Atomic Structure',
     'In a neutral atom, the number of protons is always equal to which of the following?',
     '["The number of neutrons","The number of electrons","The mass number","The number of nucleons"]'::jsonb, 1, 'easy',
     'A neutral atom has no net charge, so the positive protons must be exactly balanced by the negative electrons.',
     '{"0":"Proton and neutron counts coincide only for some light isotopes; it is not a rule. Confuses the make-up of the mass number with charge balance.","1":"Correct -- neutrality means the positive and negative charges balance, so protons = electrons.","2":"The mass number counts protons plus neutrons, so it exceeds the proton number for every atom except protium.","3":"Nucleons are protons and neutrons together -- the same error as choosing the mass number."}'::jsonb,
     'charge neutrality vs mass number'),

    ('Chemistry', 'Atomic Structure',
     'An atom has 17 protons, 18 neutrons and 17 electrons. What is its mass number?',
     '["17","35","52","18"]'::jsonb, 1, 'medium',
     'Mass number = protons + neutrons = 17 + 18 = 35 (this is chlorine-35). Electrons contribute negligible mass and are not counted.',
     '{"0":"Reported the atomic number (the proton count). Confuses atomic number with mass number.","1":"Correct -- mass number = protons + neutrons = 17 + 18 = 35.","2":"Added protons, neutrons and electrons (17 + 18 + 17). Electrons are ~1/1836 the mass of a nucleon and are never included.","3":"Reported the neutron count on its own."}'::jsonb,
     'mass number = protons + neutrons'),

    ('Chemistry', 'Periodic Table',
     'Moving from left to right across a period, atomic radius generally decreases. Why?',
     '["It increases, because more electrons are added","Nuclear charge increases while electrons enter the same shell, pulling them in more tightly","It stays constant, because the shell number does not change","It decreases, because electrons are removed across a period"]'::jsonb, 1, 'medium',
     'Across a period, each step adds a proton and an electron, but the electron goes into the same outer shell. The rising effective nuclear charge pulls that shell inwards, so the radius shrinks.',
     '{"0":"Assumes more electrons must mean a bigger atom, ignoring that the growing nuclear charge pulls the same shell in more tightly. Counts particles instead of reasoning about attraction.","1":"Correct -- protons are added while the outer electrons stay in the same shell, so effective nuclear charge rises and the radius contracts.","2":"Notices that the shell number is fixed but concludes nothing else changes -- overlooks the increasing nuclear charge.","3":"Right trend, wrong mechanism: electrons are added across a period, not removed. The contraction comes from stronger nuclear pull, not electron loss."}'::jsonb,
     'effective nuclear charge as the cause of periodic trends'),

    ('Chemistry', 'Chemical Bonding',
     'Which type of bond forms when electrons are transferred from a metal to a non-metal?',
     '["Covalent","Ionic","Metallic","Hydrogen"]'::jsonb, 1, 'easy',
     'The metal loses electrons to become a cation and the non-metal gains them to become an anion; the oppositely charged ions attract electrostatically. That is an ionic bond.',
     '{"0":"Covalent bonding shares electrons between two non-metals rather than transferring them. Confuses sharing with transfer.","1":"Correct -- electron transfer produces cations and anions, held together by electrostatic attraction: an ionic bond.","2":"Metallic bonding is a lattice of cations in a sea of delocalised electrons, and involves no non-metal.","3":"A hydrogen bond is a weak intermolecular attraction, not a bond formed by electron transfer."}'::jsonb,
     'ionic vs covalent bond formation'),

    ('Chemistry', 'Chemical Bonding',
     'Which of these substances has the highest boiling point at standard pressure?',
     '["CH4","H2S","H2O","HCl"]'::jsonb, 2, 'hard',
     'Water boils at 100 C, far above H2S (-60 C), HCl (-85 C) and CH4 (-161 C), because O-H bonds plus lone pairs on oxygen give strong hydrogen bonding that must be overcome.',
     '{"0":"CH4 is non-polar with only weak London dispersion forces -- the lowest boiling point of the four, not the highest.","1":"H2S has a larger molar mass than water, so this answer assumes molar mass alone sets boiling point and misses hydrogen bonding entirely.","2":"Correct -- water hydrogen-bonds strongly (highly electronegative O, small H, lone pairs), so far more energy is needed to separate the molecules.","3":"HCl is polar, but chlorine is not electronegative enough for true hydrogen bonding. Confuses ordinary dipole-dipole attraction with hydrogen bonding."}'::jsonb,
     'intermolecular forces vs molar mass when ranking boiling points'),

    ('Chemistry', 'Stoichiometry',
     'How many moles are there in 36 g of water (molar mass = 18 g/mol)?',
     '["2 mol","0.5 mol","36 mol","648 mol"]'::jsonb, 0, 'medium',
     'n = m/M = 36 g / 18 g per mol = 2 mol.',
     '{"0":"Correct -- n = m/M = 36/18 = 2 mol.","1":"Inverted the formula, computing M/m = 18/36 = 0.5. Divided the wrong way round.","2":"Reported the mass in grams as though grams were moles -- skipped the molar mass conversion entirely.","3":"Multiplied mass by molar mass (36 x 18) instead of dividing."}'::jsonb,
     'rearranging n = m/M'),

    ('Chemistry', 'Stoichiometry',
     'For the reaction 2H2 + O2 -> 2H2O, how many moles of O2 are needed to react completely with 4 mol of H2?',
     '["2 mol","4 mol","8 mol","1 mol"]'::jsonb, 0, 'hard',
     'The balanced equation gives a mole ratio of H2 : O2 = 2 : 1. So 4 mol H2 requires 4/2 = 2 mol O2.',
     '{"0":"Correct -- the coefficients give H2 : O2 = 2 : 1, so 4 mol of H2 needs 2 mol of O2.","1":"Assumed a 1:1 ratio and simply copied the amount of H2. Ignores the coefficients in the balanced equation.","2":"Inverted the ratio, multiplying by 2 instead of dividing (used O2 : H2 = 2 : 1).","3":"Read the coefficient of O2 (1) straight off the equation as the answer, ignoring how much H2 was actually supplied. Confuses a coefficient with an amount."}'::jsonb,
     'using mole ratios from a balanced equation'),

    ('Chemistry', 'States of Matter',
     'A pure solid is heated steadily. What happens to its temperature while it is melting?',
     '["It rises steadily throughout","It stays constant until all the solid has melted","It falls while the solid melts","It rises and then falls"]'::jsonb, 1, 'easy',
     'At the melting point the energy supplied goes into breaking the bonds of the lattice (latent heat of fusion) rather than raising kinetic energy, so the temperature plateaus until melting is complete.',
     '{"0":"Assumes any heat added must raise the temperature. Ignores latent heat -- energy going into potential energy (breaking bonds) rather than kinetic energy.","1":"Correct -- during a phase change the absorbed energy breaks intermolecular bonds, so the temperature holds steady at the melting point.","2":"Melting requires heat to be absorbed, but that does not make the substance colder; the temperature is level, not falling.","3":"Confuses the melting plateau with a heating-then-cooling curve. Nothing cools while heat is still being supplied."}'::jsonb,
     'latent heat and the temperature plateau during a phase change'),

    ('Chemistry', 'Acids and Bases',
     'A solution has a pH of 3. What can you say about it?',
     '["It is strongly basic","It is acidic","It is neutral","It is slightly basic"]'::jsonb, 1, 'easy',
     'pH below 7 means an excess of H+ ions. A pH of 3 is a fairly strong acid; each unit is a factor of ten in H+ concentration.',
     '{"0":"Reads the pH scale backwards -- treats a low number as ''a lot of base''. High pH is basic; low pH is acidic.","1":"Correct -- pH < 7 indicates an excess of H+ ions, so the solution is acidic.","2":"Neutral is pH 7 at 25 C, not pH 3.","3":"Still reading the scale in the wrong direction, just less confidently. The sign of the deviation from 7 is what matters."}'::jsonb,
     'direction of the pH scale'),

    ('Chemistry', 'Acids and Bases',
     'What are the products when hydrochloric acid is neutralised by sodium hydroxide?',
     '["Hydrogen gas and a salt","A salt and water","Water only","An acid and a base"]'::jsonb, 1, 'medium',
     'HCl + NaOH -> NaCl + H2O. Acid plus base gives salt plus water.',
     '{"0":"Confuses neutralisation with the acid + metal reaction, which does release hydrogen gas. Here the base supplies OH-, not a metal.","1":"Correct -- acid + base gives salt + water: HCl + NaOH -> NaCl + H2O.","2":"Remembers the H+ + OH- -> H2O step but forgets the spectator ions (Na+ and Cl-), which remain as a dissolved salt.","3":"Names the reactants rather than the products -- has not registered that a chemical change has taken place."}'::jsonb,
     'products of a neutralisation reaction'),

    ('Chemistry', 'Redox Reactions',
     'In a redox reaction, what happens to the oxidising agent?',
     '["It loses electrons and is oxidised","It gains electrons and is reduced","It neither gains nor loses electrons","It gains electrons and is oxidised"]'::jsonb, 1, 'medium',
     'The oxidising agent oxidises something else by taking electrons from it. Taking electrons means the agent itself is reduced (OIL RIG: Reduction Is Gain).',
     '{"0":"Swapped the roles: the species that loses electrons is the reducing agent, not the oxidising agent. Named the agent after what happens to it rather than what it does to others.","1":"Correct -- the oxidising agent takes electrons from another species, so it is itself reduced.","2":"Redox is by definition an electron transfer; a species that neither gains nor loses electrons is a spectator, not an agent.","3":"Identified the electron movement correctly but mislabelled it: gaining electrons is reduction, not oxidation (OIL RIG -- Reduction Is Gain)."}'::jsonb,
     'OIL RIG and the difference between the agent and the species oxidised'),

    ('Chemistry', 'Organic Chemistry',
     'What is the general formula of the alkanes?',
     '["CnH2n","CnH2n+2","CnH2n-2","CnHn"]'::jsonb, 1, 'medium',
     'Alkanes are saturated: every carbon-carbon bond is single, so each chain of n carbons carries the maximum 2n + 2 hydrogens (e.g. C3H8).',
     '{"0":"That is the alkene general formula. Confuses a saturated chain with one that contains a C=C double bond and therefore two fewer hydrogens.","1":"Correct -- alkanes are saturated, so CnH2n+2 (methane CH4, ethane C2H6, propane C3H8).","2":"That is the alkyne formula (one triple bond), which has four fewer hydrogens than the corresponding alkane.","3":"Halves the hydrogen count. Each carbon in a chain bonds to two or three hydrogens, not one -- carbon has four bonds to fill."}'::jsonb,
     'saturation and homologous series general formulae'),

    -- =====================================================================
    -- BIOLOGY
    -- =====================================================================
    ('Biology', 'Cell Structure',
     'Which organelle is the main site of aerobic respiration in a cell?',
     '["Nucleus","Ribosome","Mitochondrion","Chloroplast"]'::jsonb, 2, 'easy',
     'The mitochondrion carries out the Krebs cycle and oxidative phosphorylation, producing most of the cells ATP.',
     '{"0":"The nucleus stores DNA and directs the cell. Confuses the control centre with the energy centre.","1":"Ribosomes assemble proteins. Confuses the site of protein synthesis with the site of energy release.","2":"Correct -- the mitochondrion is where aerobic respiration takes place and most ATP is produced.","3":"Chloroplasts capture light to build glucose in plants. Confuses photosynthesis (storing energy) with respiration (releasing it)."}'::jsonb,
     'respiration vs photosynthesis organelles'),

    ('Biology', 'Cell Structure',
     'Which structure is found in a plant cell but never in an animal cell?',
     '["Cell membrane","Cell wall","Mitochondrion","Ribosome"]'::jsonb, 1, 'medium',
     'Plant cells have a rigid cellulose cell wall outside the membrane. Animal cells have a membrane but no wall.',
     '{"0":"Every cell has a plasma membrane. Confuses the flexible membrane with the rigid cell wall that sits outside it.","1":"Correct -- the cellulose cell wall is present in plant cells and absent from animal cells.","2":"Both plant and animal cells respire aerobically and contain mitochondria -- plants respire too, they do not only photosynthesise.","3":"Ribosomes are universal; even bacteria have them."}'::jsonb,
     'plant vs animal cell structures'),

    ('Biology', 'Cell Division',
     'What does mitosis produce?',
     '["Four genetically different haploid cells","Two genetically identical diploid cells","Two haploid gametes","Four genetically identical diploid cells"]'::jsonb, 1, 'medium',
     'Mitosis is one division that produces two daughter cells genetically identical to the parent and with the same chromosome number.',
     '{"0":"That describes meiosis. Confuses the division that makes gametes with the one that makes body cells.","1":"Correct -- mitosis gives two daughter cells, genetically identical to the parent and to each other, with the chromosome number preserved.","2":"Halving the chromosome number to make gametes is meiosis; mitosis conserves ploidy.","3":"Right identity and ploidy, wrong number: mitosis is a single division producing two cells, not four."}'::jsonb,
     'mitosis vs meiosis outcomes'),

    ('Biology', 'Cell Division',
     'A human body cell contains 46 chromosomes. How many chromosomes does each gamete contain after meiosis?',
     '["46","92","23","22"]'::jsonb, 2, 'hard',
     'Meiosis halves the diploid number: 46 / 2 = 23 chromosomes per haploid gamete (22 autosomes plus one sex chromosome).',
     '{"0":"Assumes the chromosome number is conserved. That is mitosis -- meiosis must halve it, or the count would double every generation.","1":"Doubled the number, describing DNA replication in S phase without the two divisions that follow it.","2":"Correct -- meiosis halves the diploid 46 to the haploid 23 in each gamete.","3":"Halved correctly but counted only the autosomes, forgetting the single sex chromosome each gamete also carries."}'::jsonb,
     'haploid vs diploid chromosome number'),

    ('Biology', 'Genetics',
     'Two heterozygous tall pea plants (Tt x Tt) are crossed, where T (tall) is dominant. What fraction of the offspring show the recessive phenotype?',
     '["0","1/4","1/2","3/4"]'::jsonb, 1, 'medium',
     'The Punnett square gives 1 TT : 2 Tt : 1 tt. Only tt shows the recessive phenotype, so 1/4 of the offspring.',
     '{"0":"Assumes a recessive trait can never reappear when both parents look dominant. Misses that each heterozygote can pass on its hidden t allele.","1":"Correct -- 1 TT : 2 Tt : 1 tt, so 1/4 (the tt plants) show the recessive phenotype.","2":"Reported the fraction of heterozygotes (2/4). Read the genotype ratio instead of the recessive phenotype.","3":"Reported the dominant phenotype fraction (3/4) -- read the wrong outcome off the Punnett square."}'::jsonb,
     'reading a phenotype ratio from a Punnett square'),

    ('Biology', 'Genetics',
     'A pea plant has the genotype Tt, where T (tall) is dominant over t (short). What is its phenotype?',
     '["Tt","Heterozygous","Tall","Recessive"]'::jsonb, 2, 'medium',
     'Phenotype is the observable characteristic. With a dominant T present, the plant is tall.',
     '{"0":"Gave the genotype (the pair of alleles) rather than the phenotype (what you can actually see).","1":"''Heterozygous'' describes the composition of the genotype -- still not an observable trait.","2":"Correct -- the dominant T allele is expressed, so the observable phenotype is tall.","3":"Labels the plant by an allele it carries but does not express. A heterozygote shows the dominant phenotype, not the recessive one."}'::jsonb,
     'genotype vs phenotype'),

    ('Biology', 'Evolution',
     'Natural selection acts on which of the following?',
     '["Changes an individual makes during its lifetime to suit its environment","Heritable variation that already exists in the population","Traits strengthened by use and weakened by disuse","Whatever the species as a whole needs in order to survive"]'::jsonb, 1, 'hard',
     'Selection can only act on variation that is already present and heritable. Individuals with favourable heritable variants leave more offspring, so those variants become more common.',
     '{"0":"Lamarckian reasoning: assumes an individual adapts within its lifetime and passes the change on. Non-heritable change cannot be selected.","1":"Correct -- selection filters existing heritable variation through differential reproductive success.","2":"Use and disuse is Lamarcks discredited mechanism; muscle built in a lifetime is not encoded in gametes.","3":"Teleological reasoning: assumes evolution acts ''for the good of the species''. It has no foresight -- only differential reproduction of individuals."}'::jsonb,
     'Lamarckian vs Darwinian reasoning about adaptation'),

    ('Biology', 'Photosynthesis',
     'What are the raw materials (reactants) of photosynthesis?',
     '["Oxygen and glucose","Carbon dioxide and water","Glucose and water","Carbon dioxide and oxygen"]'::jsonb, 1, 'easy',
     '6CO2 + 6H2O, with light energy captured by chlorophyll, gives C6H12O6 + 6O2.',
     '{"0":"Names the products of photosynthesis (and the reactants of respiration). The equation has been read backwards.","1":"Correct -- carbon dioxide and water are the reactants; glucose and oxygen are the products.","2":"Glucose is a product, not a raw material. Confuses photosynthesis with respiration, which consumes glucose.","3":"Includes oxygen as an input. Oxygen is produced by photosynthesis and consumed by respiration."}'::jsonb,
     'reactants vs products of photosynthesis'),

    ('Biology', 'Photosynthesis',
     'On a bright, warm day the rate of photosynthesis in a greenhouse plateaus even though light and warmth are plentiful. What is the most likely limiting factor?',
     '["Light intensity","Temperature","Carbon dioxide concentration","Oxygen concentration"]'::jsonb, 2, 'medium',
     'A factor that is already in surplus cannot be limiting. With light and temperature adequate, the scarce input is carbon dioxide (only about 0.04% of air).',
     '{"0":"Light is stated to be plentiful. A factor already in surplus cannot be the one capping the rate -- the definition of a limiting factor has not been applied.","1":"The day is stated to be warm. Temperature limits only when it is low enough to slow the enzymes or high enough to denature them.","2":"Correct -- with light and temperature adequate, CO2 is the input in shortest supply, so it limits the rate.","3":"Oxygen is a product of photosynthesis, not a required input, so its concentration does not limit the forward reaction here."}'::jsonb,
     'identifying the limiting factor as the one in short supply'),

    ('Biology', 'Human Digestive System',
     'Where does most absorption of digested nutrients into the blood take place?',
     '["Stomach","Small intestine","Large intestine","Oesophagus"]'::jsonb, 1, 'easy',
     'The small intestine is lined with villi and microvilli, giving an enormous surface area for absorbing digested nutrients into the bloodstream.',
     '{"0":"The stomach churns food and begins protein digestion in acid, but almost no nutrient absorption happens there. Confuses digestion with absorption.","1":"Correct -- the villi of the small intestine provide a huge surface area for nutrient absorption.","2":"The large intestine absorbs water and some minerals, not the bulk of the digested nutrients.","3":"The oesophagus is a transport tube only. Confuses the passage of food with its absorption."}'::jsonb,
     'digestion vs absorption, and the role of surface area'),

    ('Biology', 'Human Circulatory System',
     'Which blood vessel carries deoxygenated blood?',
     '["Aorta","Pulmonary vein","Pulmonary artery","Coronary artery"]'::jsonb, 2, 'medium',
     'The pulmonary artery carries deoxygenated blood from the right ventricle to the lungs. It is the exception to the rule of thumb that arteries carry oxygenated blood.',
     '{"0":"The aorta carries freshly oxygenated blood from the left ventricle to the body.","1":"The pulmonary vein is the other exception: it carries oxygenated blood from the lungs back to the heart. Applying ''veins are always deoxygenated'' fails here.","2":"Correct -- the pulmonary artery takes deoxygenated blood from the right ventricle to the lungs.","3":"Coronary arteries supply the heart muscle itself with oxygenated blood. Assumes ''arteries always carry oxygenated blood'', which is exactly the rule this question tests."}'::jsonb,
     'the pulmonary vessels break the artery/vein oxygenation rule'),

    ('Biology', 'Ecology',
     'Food chains rarely have more than four or five trophic levels. What is the main reason?',
     '["Predators eventually run out of physical space","Producers are too rare to support more levels","Only about 10% of the energy at each level passes to the next; the rest is lost as heat, respiration and waste","Consumers at higher levels reproduce too slowly"]'::jsonb, 2, 'medium',
     'Roughly 90% of the energy at each trophic level is lost (respiration, heat, undigested material), so after a few levels there is not enough energy left to support another population.',
     '{"0":"Space is rarely the binding constraint; the length of a chain is set by the energy available, not the area.","1":"Producers are normally the most abundant level -- the pyramid of biomass is widest at the base. This inverts the pyramid.","2":"Correct -- only about 10% of the energy is transferred upward at each step, so the supply runs out after a few levels.","3":"Reproductive rate is a consequence of low energy availability, not the cause. It does not explain the systematic loss at every step."}'::jsonb,
     'energy loss between trophic levels'),

    -- =====================================================================
    -- COMPUTER SCIENCE
    -- =====================================================================
    ('Computer Science', 'Binary and Number Representation',
     'What is the decimal value of the binary number 1011?',
     '["11","13","1011","7"]'::jsonb, 0, 'easy',
     'Place values from the left are 8, 4, 2, 1: (1 x 8) + (0 x 4) + (1 x 2) + (1 x 1) = 11.',
     '{"0":"Correct -- 8 + 0 + 2 + 1 = 11.","1":"Read the bits in the wrong order, converting 1101 instead of 1011. Place value was applied right-to-left onto the digits as written.","2":"Copied the binary digits as if they were already a decimal number -- no conversion was attempted.","3":"Ignored the leading bit''s place value of 8 and effectively converted only 111. Dropped the most significant bit."}'::jsonb,
     'binary place value and bit ordering'),

    ('Computer Science', 'Binary and Number Representation',
     'How many distinct unsigned values can be represented with 8 bits?',
     '["8","128","255","256"]'::jsonb, 3, 'medium',
     'Each bit doubles the number of patterns, so 8 bits give 2^8 = 256 distinct values, namely 0 through 255.',
     '{"0":"Reported the number of bits rather than the number of patterns those bits can form.","1":"Computed 2^7 -- used one fewer bit, as if the top bit were a sign bit that does not count towards unsigned patterns.","2":"Gave the largest representable value (255) instead of the count of values. The classic off-by-one: zero is also a pattern.","3":"Correct -- 2^8 = 256 distinct patterns, covering 0 to 255."}'::jsonb,
     'off-by-one: 2^n patterns vs a maximum value of 2^n - 1'),

    ('Computer Science', 'Boolean Logic',
     'If A is true and B is false, what is the value of NOT (A AND B)?',
     '["true","false","undefined","the value of A"]'::jsonb, 0, 'easy',
     'A AND B is false (because B is false). NOT false is true.',
     '{"0":"Correct -- A AND B evaluates to false, and NOT false is true.","1":"Applied NOT to A alone (NOT true = false) and never evaluated the AND inside the brackets. Precedence/bracket error.","2":"Assumes a mixed true/false input has no defined result. Boolean operators are total: every combination of inputs has a value.","3":"Returned an operand instead of evaluating the expression down to a single Boolean value."}'::jsonb,
     'operator precedence and bracketing with NOT and AND'),

    ('Computer Science', 'Boolean Logic',
     'By De Morgans laws, NOT (A OR B) is equivalent to which expression?',
     '["NOT A OR NOT B","NOT A AND NOT B","A AND B","NOT A OR B"]'::jsonb, 1, 'hard',
     'De Morgans law: negating a disjunction distributes the NOT onto both operands AND flips OR into AND. NOT(A OR B) = (NOT A) AND (NOT B).',
     '{"0":"Distributed the NOT onto both operands but left the connective as OR. Forgot that the operator must flip when the negation is pushed inside.","1":"Correct -- NOT (A OR B) = (NOT A) AND (NOT B): the statement is true only when neither A nor B is true.","2":"Dropped the negations entirely, producing the opposite kind of statement.","3":"Distributed the NOT onto only the first operand -- a half-applied law, leaving B unnegated."}'::jsonb,
     'De Morgans laws: distribute the NOT and flip the connective'),

    ('Computer Science', 'Variables and Data Types',
     'In Python, what does the expression 7 // 2 evaluate to?',
     '["3.5","3","4","1"]'::jsonb, 1, 'medium',
     'The // operator is floor division: it divides and then takes the floor, so 7 // 2 = 3.',
     '{"0":"Gave true division (7 / 2 = 3.5). Reads // as ordinary division and ignores the flooring.","1":"Correct -- // is floor division, so 7 // 2 = 3.","2":"Rounded 3.5 to the nearest integer. Floor division rounds down (towards negative infinity), it does not round to nearest.","3":"Computed the remainder (7 % 2 = 1). Confuses the modulo operator with floor division."}'::jsonb,
     'floor division vs true division vs modulo'),

    ('Computer Science', 'Control Flow',
     'A while loop in a program never terminates. What is the most likely cause?',
     '["The loop condition was true when the loop started","The variable the condition tests is never updated inside the loop body","The loop is nested inside another loop","The loop body contains an if statement"]'::jsonb, 1, 'easy',
     'A while loop only exits when its condition becomes false. If nothing in the body changes the value the condition depends on, the condition stays true forever.',
     '{"0":"A true condition at the start is the normal case -- that is how every while loop begins. Confuses the entry condition with the exit condition.","1":"Correct -- the body must make progress towards falsifying the condition; if the tested variable never changes, the loop cannot exit.","2":"Nesting changes how many times the body runs, not whether the inner loop can ever exit.","3":"A branch inside the body is ordinary. It only causes a hang if it prevents the update from running -- the missing update is still the real cause."}'::jsonb,
     'loop termination requires progress on the condition variable'),

    ('Computer Science', 'Control Flow',
     'In Python, how many times does the body of `for i in range(1, 5):` execute?',
     '["3","4","5","6"]'::jsonb, 1, 'medium',
     'range(1, 5) yields 1, 2, 3, 4. The stop value is exclusive, so the body runs 5 - 1 = 4 times.',
     '{"0":"Excluded both endpoints, subtracting one too many. Over-corrects for the exclusive stop value.","1":"Correct -- range(1, 5) produces 1, 2, 3, 4: four iterations, because the stop value is exclusive.","2":"Assumed the stop value 5 is included. The classic inclusive-endpoint off-by-one error.","3":"Counted from 0 and also included the endpoint, double-counting at both ends of the range."}'::jsonb,
     'off-by-one on exclusive range bounds'),

    ('Computer Science', 'Functions and Recursion',
     'A recursive function is written without a base case. What happens when it runs?',
     '["It returns 0","It recurses forever until the call stack overflows","It returns its input unchanged","It runs faster, because the base-case check is gone"]'::jsonb, 1, 'hard',
     'The base case is the only thing that stops the recursion. Without it, every call makes another call and the call stack grows until the runtime raises a stack overflow / RecursionError.',
     '{"0":"Assumes the function silently falls back to a default numeric return. Without a base case nothing ever returns at all -- the stack fails first.","1":"Correct -- with no terminating condition, each call spawns another and the call stack grows without bound until it overflows.","2":"Confuses recursion with an identity function. The recursive call never gets a chance to unwind and return anything.","3":"Removing the check does remove one comparison, but the function never terminates, so it is infinitely slower, not faster."}'::jsonb,
     'the base case is what terminates a recursion'),

    ('Computer Science', 'Functions and Recursion',
     'In Python, what does a function return if it reaches the end of its body without hitting a return statement?',
     '["0","None","The value of the last expression evaluated","A runtime error"]'::jsonb, 1, 'medium',
     'Python inserts an implicit `return None` when control falls off the end of a function body.',
     '{"0":"Assumes an implicit numeric default. That habit comes from thinking every function is arithmetic; Python does not default to 0.","1":"Correct -- falling off the end of a Python function returns None implicitly.","2":"That is the behaviour of expression-oriented languages such as Ruby. Python does not return the last expression evaluated.","3":"Reaching the end of a function without a return is completely legal in Python and raises nothing."}'::jsonb,
     'implicit return of None when no return statement runs'),

    ('Computer Science', 'Arrays and Lists',
     'A list contains 5 elements. What is the index of its last element?',
     '["5","4","6","0"]'::jsonb, 1, 'medium',
     'Indexing is zero-based, so a list of length n has valid indices 0 to n - 1. For n = 5 the last index is 4.',
     '{"0":"Used the length as the last index. Forgets that indexing starts at 0, so index 5 is one past the end and would raise an out-of-range error.","1":"Correct -- indices run from 0 to n - 1, so the last element of a 5-element list sits at index 4.","2":"Added one to the length instead of subtracting one -- moved in the wrong direction from n.","3":"Gave the index of the first element. Read the question as asking where the list begins."}'::jsonb,
     'zero-based indexing and the n-1 off-by-one'),

    ('Computer Science', 'Algorithms and Complexity',
     'What is the worst-case time complexity of binary search on a sorted array of n elements?',
     '["O(1)","O(log n)","O(n)","O(n^2)"]'::jsonb, 1, 'hard',
     'Each comparison discards half of the remaining range, so the number of steps needed is about log2(n).',
     '{"0":"Constant time would mean the cost does not grow with n at all -- that is a hash lookup, not a comparison-based search.","1":"Correct -- each step halves the search space, so the worst case takes about log2(n) comparisons.","2":"That is linear search, which inspects elements one by one. Binary search exploits the sorted order to discard half the data per step, so it never has to.","3":"Quadratic cost implies a nested pass over the data. Binary search touches only one element per level of halving."}'::jsonb,
     'why repeated halving gives logarithmic cost'),

    ('Computer Science', 'Databases',
     'What is the purpose of a primary key in a relational database table?',
     '["It sorts the table alphabetically","It uniquely identifies each row in the table","It links the table to an external file","It stores the largest value in the table"]'::jsonb, 1, 'medium',
     'A primary key is a column (or set of columns) whose value is unique and not null for every row, so it identifies exactly one row.',
     '{"0":"Confuses a key with an index or an ORDER BY clause. A primary key constrains uniqueness; it does not determine the order rows are returned in.","1":"Correct -- a primary key uniquely identifies each row, and can be neither null nor duplicated.","2":"That describes a file path or a reference to an external system. Links between tables are made with foreign keys, not primary keys.","3":"Reads ''primary'' as ''largest''. It means the principal identifier of the row, not a maximum value."}'::jsonb,
     'the purpose of a primary key: unique row identity')

) as v(subject, topic, text, options, correct_index, difficulty, explanation, distractor_rationale, targets)
where not exists (
    select 1 from public.question_bank where source = 'seed'
);

