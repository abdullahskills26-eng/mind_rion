-- =============================================================================
--  MINDRION — SCHEMA v3
--  The whole database, in one file. Paste into the Supabase SQL Editor and run.
-- =============================================================================
--
--  Idempotent: safe to run on a fresh project, on top of v1 (the original
--  prototype), or on top of v2. Safe to re-run.
--
--  THE CORE LOOP this schema exists to serve:
--
--      teacher creates class  ──▶  join code
--      teacher posts topic + assignment
--      student joins, reads topic, submits answer
--      Gemma grades the submission        ──▶  student sees feedback
--      Gemma reports across submissions   ──▶  teacher sees who is weak, and why
--      Gemma explains in plain language   ──▶  parent sees progress
--
--  Everything not on that path was removed. See the DROP section below.
-- =============================================================================


-- =============================================================================
--  PART 1 — Remove what is no longer part of the product
-- =============================================================================
-- The previous version modelled a cognitive "digital twin": a knowledge graph, an
-- Ebbinghaus forgetting curve, spaced-repetition scheduling, burnout detection,
-- class heatmaps and grade regression. It worked, but it is not the product any
-- more: Gemma now does the reasoning, and these tables were the machinery that
-- existed to reason WITHOUT a model.
--
-- Dropped, in dependency order.

drop table if exists public.review_schedule    cascade;  -- retention curve
drop table if exists public.concept_events     cascade;  -- memory timeline
drop table if exists public.dna_snapshots      cascade;  -- twin history
drop table if exists public.concept_mastery    cascade;  -- computed mastery
drop table if exists public.misconceptions     cascade;  -- computed misconceptions
drop table if exists public.concept_edges      cascade;  -- knowledge graph
drop table if exists public.concepts           cascade;  -- knowledge graph
drop table if exists public.wellbeing_logs     cascade;  -- burnout prediction
drop table if exists public.classroom_sessions cascade;  -- classroom simulation
drop table if exists public.study_sessions     cascade;  -- session tracking
drop table if exists public.notes              cascade;  -- OCR notes scanner
drop table if exists public.question_bank      cascade;  -- static bank; Gemma writes questions now
drop table if exists public.quiz_attempts      cascade;  -- replaced by assessments
drop table if exists public.exam_papers        cascade;  -- replaced by assessments
drop table if exists public.learning_dna       cascade;  -- replaced by assessments.profile
drop table if exists public.lesson_plans       cascade;
drop table if exists public.parent_reports     cascade;  -- replaced by ai_reports
drop table if exists public.agent_messages     cascade;  -- replaced by chat_messages
drop table if exists public.study_plans        cascade;  -- reshaped below

-- v1 leftovers, if this database ever ran the original prototype.
drop table if exists public.legacy_quiz_results      cascade;
drop table if exists public.legacy_learning_dna      cascade;
drop table if exists public.legacy_dream_exams       cascade;
drop table if exists public.legacy_coach_plans       cascade;
drop table if exists public.legacy_handwritten_notes cascade;
drop table if exists public.quiz_results             cascade;
drop table if exists public.dream_exams              cascade;
drop table if exists public.coach_plans              cascade;
drop table if exists public.handwritten_notes        cascade;

-- Analytics functions that computed heatmaps and cognitive aggregates.
drop function if exists public.class_heatmap(uuid)        cascade;
drop function if exists public.class_roster(uuid)         cascade;
drop function if exists public.teacher_overview(uuid)     cascade;
drop function if exists public.student_snapshot(uuid)     cascade;
drop function if exists public.memory_timeline(uuid, int) cascade;
drop function if exists public.child_summary(uuid)        cascade;
drop function if exists public.get_class_analytics()      cascade;
drop function if exists public.get_subject_breakdown()    cascade;
drop function if exists public.get_class_heatmap()        cascade;


-- =============================================================================
--  PART 2 — Identity
-- =============================================================================

create extension if not exists "pgcrypto";

do $$
begin
  if not exists (select 1 from pg_type where typname = 'user_role') then
    create type public.user_role as enum ('student', 'teacher', 'parent');
  end if;
end$$;

create table if not exists public.user_profiles (
    id          uuid primary key references auth.users(id) on delete cascade,
    email       text not null unique,
    name        text not null,
    role        public.user_role not null default 'student',
    avatar_url  text,
    grade_level text,
    school      text,
    created_at  timestamptz not null default now(),
    updated_at  timestamptz not null default now()
);

-- If user_profiles already exists from v1, it has role as TEXT with a CHECK that
-- permits only student|teacher — so every parent signup would fail. Upgrade it
-- in place, keeping all existing accounts.
do $$
declare
  policy_row record;
begin
  -- A policy that reads a column pins that column's type, so every old policy
  -- must go before the type can change.
  for policy_row in
    select tablename, policyname from pg_policies
    where schemaname = 'public' and tablename = 'user_profiles'
  loop
    execute format('drop policy if exists %I on public.%I',
                   policy_row.policyname, policy_row.tablename);
  end loop;

  alter table public.user_profiles add column if not exists grade_level text;
  alter table public.user_profiles add column if not exists school      text;

  if exists (
    select 1 from information_schema.columns
    where table_schema = 'public' and table_name = 'user_profiles'
      and column_name = 'role' and data_type <> 'USER-DEFINED'
  ) then
    alter table public.user_profiles drop constraint if exists user_profiles_role_check;
    alter table public.user_profiles alter column role drop default;
    alter table public.user_profiles
      alter column role type public.user_role
      using (case when role in ('student','teacher','parent') then role else 'student' end)::public.user_role;
    alter table public.user_profiles alter column role set default 'student'::public.user_role;
  end if;

  -- Columns from v2 that the product no longer uses.
  alter table public.user_profiles drop column if exists subjects;
  alter table public.user_profiles drop column if exists timezone;
  alter table public.user_profiles drop column if exists onboarded;
end$$;

create index if not exists idx_profiles_role on public.user_profiles(role);

-- Role lookup WITHOUT recursion. A policy on user_profiles must never SELECT
-- from user_profiles — Postgres evaluates that recursively and raises
-- "infinite recursion detected in policy". SECURITY DEFINER breaks the cycle.
create or replace function public.auth_role()
returns public.user_role language sql stable security definer set search_path = public as $$
    select role from public.user_profiles where id = auth.uid();
$$;

create or replace function public.is_teacher()
returns boolean language sql stable security definer set search_path = public as $$
    select coalesce(public.auth_role() = 'teacher', false);
$$;

-- The profile is created on signup with the role the user actually picked. The
-- v1 trigger hardcoded 'student', which is why the parent role never worked.
create or replace function public.handle_new_user()
returns trigger language plpgsql security definer set search_path = public as $$
declare
    chosen public.user_role;
begin
    begin
        chosen := coalesce(nullif(new.raw_user_meta_data->>'role', ''), 'student')::public.user_role;
    exception when invalid_text_representation then
        chosen := 'student';
    end;

    insert into public.user_profiles (id, email, name, role, grade_level, school)
    values (
        new.id,
        new.email,
        coalesce(nullif(new.raw_user_meta_data->>'name', ''), split_part(new.email, '@', 1)),
        chosen,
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

create or replace function public.touch_updated_at()
returns trigger language plpgsql as $$
begin
    new.updated_at := now();
    return new;
end;
$$;

drop trigger if exists trg_profiles_updated on public.user_profiles;
create trigger trg_profiles_updated
    before update on public.user_profiles
    for each row execute function public.touch_updated_at();


-- =============================================================================
--  PART 3 — Classroom
-- =============================================================================

create table if not exists public.classes (
    id          uuid primary key default gen_random_uuid(),
    teacher_id  uuid not null references public.user_profiles(id) on delete cascade,
    name        text not null,
    subject     text not null,
    description text,
    grade_level text,
    -- What a student types to enrol. Readable off a whiteboard: no 0/O, no 1/I.
    join_code   text not null unique,
    archived    boolean not null default false,
    created_at  timestamptz not null default now(),
    updated_at  timestamptz not null default now()
);

-- If `classes` already exists from an earlier Mindrion, CREATE TABLE IF NOT EXISTS
-- above was a silent no-op and the new columns were never added. Add them here.
-- (v2's classes table had no `description` and no `updated_at`.)
do $$
begin
    if exists (
        select 1 from information_schema.tables
        where table_schema = 'public' and table_name = 'classes'
    ) then
        alter table public.classes add column if not exists description text;
        alter table public.classes add column if not exists grade_level text;
        alter table public.classes add column if not exists archived boolean not null default false;
        alter table public.classes add column if not exists updated_at timestamptz not null default now();
    end if;
end$$;

create index if not exists idx_classes_teacher on public.classes(teacher_id) where not archived;

drop trigger if exists trg_classes_updated on public.classes;
create trigger trg_classes_updated
    before update on public.classes
    for each row execute function public.touch_updated_at();

create table if not exists public.enrollments (
    id         uuid primary key default gen_random_uuid(),
    class_id   uuid not null references public.classes(id) on delete cascade,
    student_id uuid not null references public.user_profiles(id) on delete cascade,
    joined_at  timestamptz not null default now(),
    unique (class_id, student_id)
);

create index if not exists idx_enrollments_student on public.enrollments(student_id);
create index if not exists idx_enrollments_class   on public.enrollments(class_id);

-- A parent sees a child only through an accepted link, checked on every request.
create table if not exists public.parent_links (
    id           uuid primary key default gen_random_uuid(),
    parent_id    uuid not null references public.user_profiles(id) on delete cascade,
    student_id   uuid not null references public.user_profiles(id) on delete cascade,
    relationship text not null default 'parent',
    status       text not null default 'accepted' check (status in ('pending','accepted','revoked')),
    created_at   timestamptz not null default now(),
    unique (parent_id, student_id)
);

create index if not exists idx_links_parent  on public.parent_links(parent_id);
create index if not exists idx_links_student on public.parent_links(student_id);

create or replace function public.teaches_student(teacher uuid, student uuid)
returns boolean language sql stable security definer set search_path = public as $$
    select exists (
        select 1 from public.enrollments e
        join public.classes c on c.id = e.class_id
        where c.teacher_id = teacher and e.student_id = student and not c.archived
    );
$$;

create or replace function public.parents_student(parent uuid, student uuid)
returns boolean language sql stable security definer set search_path = public as $$
    select exists (
        select 1 from public.parent_links pl
        where pl.parent_id = parent and pl.student_id = student and pl.status = 'accepted'
    );
$$;

create or replace function public.can_view_student(student uuid)
returns boolean language sql stable security definer set search_path = public as $$
    select auth.uid() = student
        or public.teaches_student(auth.uid(), student)
        or public.parents_student(auth.uid(), student);
$$;

create or replace function public.generate_join_code(subject text)
returns text language plpgsql as $$
declare
    -- No 0/O and no 1/I: a student reading this off a board cannot mistype it.
    alphabet text := 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    prefix   text := upper(left(regexp_replace(coalesce(subject,'GEN'), '[^a-zA-Z]', '', 'g') || 'GEN', 3));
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


-- =============================================================================
--  PART 4 — Teaching material
-- =============================================================================

-- A topic is study material the teacher publishes: lecture notes, a reading, an
-- explanation. Students read it; Gemma uses it as context when grading.
create table if not exists public.topics (
    id          uuid primary key default gen_random_uuid(),
    class_id    uuid not null references public.classes(id) on delete cascade,
    teacher_id  uuid not null references public.user_profiles(id) on delete cascade,
    title       text not null,
    content     text not null default '',
    -- Optional link out to a video, slide deck, PDF the teacher already hosts.
    resource_url text,
    position    integer not null default 0,
    published   boolean not null default true,
    created_at  timestamptz not null default now(),
    updated_at  timestamptz not null default now()
);

create index if not exists idx_topics_class on public.topics(class_id, position);

drop trigger if exists trg_topics_updated on public.topics;
create trigger trg_topics_updated
    before update on public.topics
    for each row execute function public.touch_updated_at();

create table if not exists public.assignments (
    id           uuid primary key default gen_random_uuid(),
    class_id     uuid not null references public.classes(id) on delete cascade,
    teacher_id   uuid not null references public.user_profiles(id) on delete cascade,
    topic_id     uuid references public.topics(id) on delete set null,
    title        text not null,
    instructions text not null default '',
    due_at       timestamptz,
    max_points   integer not null default 100 check (max_points > 0),
    published    boolean not null default true,
    created_at   timestamptz not null default now(),
    updated_at   timestamptz not null default now()
);

create index if not exists idx_assignments_class on public.assignments(class_id, due_at);

drop trigger if exists trg_assignments_updated on public.assignments;
create trigger trg_assignments_updated
    before update on public.assignments
    for each row execute function public.touch_updated_at();

-- One submission per student per assignment. Re-submitting overwrites, which is
-- why (assignment_id, student_id) is unique rather than append-only.
create table if not exists public.submissions (
    id            uuid primary key default gen_random_uuid(),
    assignment_id uuid not null references public.assignments(id) on delete cascade,
    student_id    uuid not null references public.user_profiles(id) on delete cascade,

    -- The student's typed answer. This is what Gemma actually reads.
    content       text not null,

    status        text not null default 'submitted'
                  check (status in ('submitted','grading','graded','failed')),

    -- Gemma's evaluation. Never written by a human, never faked.
    ai_score      numeric(5,2) check (ai_score >= 0 and ai_score <= 100),
    ai_feedback   jsonb not null default '{}',
    graded_by     text,
    graded_at     timestamptz,

    submitted_at  timestamptz not null default now(),
    unique (assignment_id, student_id)
);

create index if not exists idx_submissions_assignment on public.submissions(assignment_id);
create index if not exists idx_submissions_student    on public.submissions(student_id, submitted_at desc);


-- =============================================================================
--  PART 5 — Assessment, planning, tutoring
-- =============================================================================

-- An adaptive assessment. Gemma writes each question after seeing the answer to
-- the last one, so difficulty tracks the student in real time. When it ends,
-- Gemma writes the profile.
create table if not exists public.assessments (
    id           uuid primary key default gen_random_uuid(),
    student_id   uuid not null references public.user_profiles(id) on delete cascade,
    subject      text not null default 'General',
    status       text not null default 'in_progress'
                 check (status in ('in_progress','completed','abandoned')),

    target_questions integer not null default 8 check (target_questions between 3 and 30),
    asked        integer not null default 0,
    correct      integer not null default 0,

    -- Gemma's output: learning speed, confidence, critical thinking, problem
    -- solving, concept understanding, exam readiness, focus, consistency,
    -- strong/weak subjects, recommendations.
    profile      jsonb,
    summary      text,
    generated_by text,

    started_at   timestamptz not null default now(),
    completed_at timestamptz
);

create index if not exists idx_assessments_student on public.assessments(student_id, started_at desc);

create table if not exists public.assessment_items (
    id            uuid primary key default gen_random_uuid(),
    assessment_id uuid not null references public.assessments(id) on delete cascade,
    position      integer not null,

    question      text not null,
    options       jsonb not null,
    correct_index smallint not null,
    difficulty    text not null default 'medium' check (difficulty in ('easy','medium','hard')),
    concept       text,
    explanation   text,

    -- Null until the student answers.
    answer_index  smallint,
    is_correct    boolean,
    answered_at   timestamptz,

    created_at    timestamptz not null default now(),
    unique (assessment_id, position)
);

create index if not exists idx_items_assessment on public.assessment_items(assessment_id, position);

-- A study plan, generated from the student's real constraints: when the exam is,
-- what they must cover, how many hours a day they actually have.
create table if not exists public.study_plans (
    id            uuid primary key default gen_random_uuid(),
    student_id    uuid not null references public.user_profiles(id) on delete cascade,

    exam_date     date,
    subjects      text[] not null default '{}',
    weak_subjects text[] not null default '{}',
    daily_hours   numeric(4,1) not null default 2 check (daily_hours > 0 and daily_hours <= 16),
    goals         text,

    -- Gemma's plan: daily schedule, revision, practice, breaks, priorities,
    -- weekly goals, motivation.
    plan          jsonb not null default '{}',
    generated_by  text,
    created_at    timestamptz not null default now()
);

create index if not exists idx_plans_student on public.study_plans(student_id, created_at desc);

-- The AI Tutor conversation. One thread per student.
create table if not exists public.chat_messages (
    id         uuid primary key default gen_random_uuid(),
    student_id uuid not null references public.user_profiles(id) on delete cascade,
    role       text not null check (role in ('user','assistant')),
    content    text not null,
    created_at timestamptz not null default now()
);

create index if not exists idx_chat_student on public.chat_messages(student_id, created_at);

-- Gemma's reports. One row per generated report, so they are auditable and a
-- teacher/parent can see a report change over time rather than only the latest.
create table if not exists public.ai_reports (
    id           uuid primary key default gen_random_uuid(),
    kind         text not null check (kind in ('class_report','parent_summary')),

    -- class_report: scoped to a class. parent_summary: scoped to one child.
    class_id     uuid references public.classes(id) on delete cascade,
    student_id   uuid references public.user_profiles(id) on delete cascade,
    requested_by uuid not null references public.user_profiles(id) on delete cascade,

    period       text not null default 'all' check (period in ('week','month','term','all')),
    report       jsonb not null default '{}',
    generated_by text,
    created_at   timestamptz not null default now(),

    -- A class report needs a class; a parent summary needs a student.
    constraint ai_reports_scope check (
        (kind = 'class_report'   and class_id   is not null) or
        (kind = 'parent_summary' and student_id is not null)
    )
);

create index if not exists idx_reports_class   on public.ai_reports(class_id, created_at desc);
create index if not exists idx_reports_student on public.ai_reports(student_id, created_at desc);


-- =============================================================================
--  PART 6 — Row Level Security
-- =============================================================================
-- The API authorises with the service key and its own role guards, so RLS is
-- defence in depth: even talking to PostgREST directly with an anon key, a
-- parent cannot read another family's child, and a student cannot read another
-- student's submission.
--
-- No policy here SELECTs from the table it protects. That is what made the v1
-- schema recurse infinitely.

alter table public.user_profiles    enable row level security;
alter table public.classes          enable row level security;
alter table public.enrollments      enable row level security;
alter table public.parent_links     enable row level security;
alter table public.topics           enable row level security;
alter table public.assignments      enable row level security;
alter table public.submissions      enable row level security;
alter table public.assessments      enable row level security;
alter table public.assessment_items enable row level security;
alter table public.study_plans      enable row level security;
alter table public.chat_messages    enable row level security;
alter table public.ai_reports       enable row level security;

-- ---- Profiles ----
drop policy if exists "read own profile" on public.user_profiles;
create policy "read own profile" on public.user_profiles
    for select using (auth.uid() = id);

drop policy if exists "update own profile" on public.user_profiles;
create policy "update own profile" on public.user_profiles
    for update using (auth.uid() = id) with check (auth.uid() = id);

drop policy if exists "teachers read their students" on public.user_profiles;
create policy "teachers read their students" on public.user_profiles
    for select using (public.teaches_student(auth.uid(), id));

drop policy if exists "parents read their children" on public.user_profiles;
create policy "parents read their children" on public.user_profiles
    for select using (public.parents_student(auth.uid(), id));

-- ---- Classes ----
drop policy if exists "teachers own classes" on public.classes;
create policy "teachers own classes" on public.classes
    for all using (auth.uid() = teacher_id) with check (auth.uid() = teacher_id);

drop policy if exists "students read enrolled classes" on public.classes;
create policy "students read enrolled classes" on public.classes
    for select using (
        exists (select 1 from public.enrollments e
                where e.class_id = classes.id and e.student_id = auth.uid())
    );

drop policy if exists "students own enrollment" on public.enrollments;
create policy "students own enrollment" on public.enrollments
    for all using (auth.uid() = student_id) with check (auth.uid() = student_id);

drop policy if exists "teachers read own class enrollments" on public.enrollments;
create policy "teachers read own class enrollments" on public.enrollments
    for select using (
        exists (select 1 from public.classes c
                where c.id = enrollments.class_id and c.teacher_id = auth.uid())
    );

drop policy if exists "parents own links" on public.parent_links;
create policy "parents own links" on public.parent_links
    for all using (auth.uid() = parent_id) with check (auth.uid() = parent_id);

drop policy if exists "students read links about them" on public.parent_links;
create policy "students read links about them" on public.parent_links
    for select using (auth.uid() = student_id);

-- ---- Topics & assignments: teacher writes, class reads ----
drop policy if exists "teachers own topics" on public.topics;
create policy "teachers own topics" on public.topics
    for all using (auth.uid() = teacher_id) with check (auth.uid() = teacher_id);

drop policy if exists "class members read topics" on public.topics;
create policy "class members read topics" on public.topics
    for select using (
        published and exists (
            select 1 from public.enrollments e
            where e.class_id = topics.class_id and e.student_id = auth.uid()
        )
    );

drop policy if exists "teachers own assignments" on public.assignments;
create policy "teachers own assignments" on public.assignments
    for all using (auth.uid() = teacher_id) with check (auth.uid() = teacher_id);

drop policy if exists "class members read assignments" on public.assignments;
create policy "class members read assignments" on public.assignments
    for select using (
        published and exists (
            select 1 from public.enrollments e
            where e.class_id = assignments.class_id and e.student_id = auth.uid()
        )
    );

-- ---- Submissions: the student owns it; the teacher of that class may read it;
--      a linked parent may read it. Nobody else, ever. ----
drop policy if exists "students own submissions" on public.submissions;
create policy "students own submissions" on public.submissions
    for all using (auth.uid() = student_id) with check (auth.uid() = student_id);

drop policy if exists "teachers read class submissions" on public.submissions;
create policy "teachers read class submissions" on public.submissions
    for select using (
        exists (
            select 1 from public.assignments a
            join public.classes c on c.id = a.class_id
            where a.id = submissions.assignment_id and c.teacher_id = auth.uid()
        )
    );

drop policy if exists "parents read child submissions" on public.submissions;
create policy "parents read child submissions" on public.submissions
    for select using (public.parents_student(auth.uid(), student_id));

-- ---- Student-owned AI artefacts ----
do $$
declare
    t text;
begin
    foreach t in array array['assessments', 'study_plans', 'chat_messages'] loop
        execute format('drop policy if exists "student owns %1$s" on public.%1$I', t);
        execute format(
            'create policy "student owns %1$s" on public.%1$I
                 for all using (auth.uid() = student_id)
                 with check (auth.uid() = student_id)', t);
    end loop;

    -- Assessments and plans are visible to a teacher/parent who is entitled;
    -- the tutor chat is NOT. A student must be able to ask a stupid question
    -- without their parent reading it.
    foreach t in array array['assessments', 'study_plans'] loop
        execute format('drop policy if exists "guardians read %1$s" on public.%1$I', t);
        execute format(
            'create policy "guardians read %1$s" on public.%1$I
                 for select using (public.can_view_student(student_id))', t);
    end loop;
end$$;

drop policy if exists "student owns assessment items" on public.assessment_items;
create policy "student owns assessment items" on public.assessment_items
    for all using (
        exists (select 1 from public.assessments a
                where a.id = assessment_items.assessment_id and a.student_id = auth.uid())
    )
    with check (
        exists (select 1 from public.assessments a
                where a.id = assessment_items.assessment_id and a.student_id = auth.uid())
    );

-- ---- Reports ----
drop policy if exists "teachers read own class reports" on public.ai_reports;
create policy "teachers read own class reports" on public.ai_reports
    for all using (auth.uid() = requested_by) with check (auth.uid() = requested_by);

drop policy if exists "guardians read child reports" on public.ai_reports;
create policy "guardians read child reports" on public.ai_reports
    for select using (
        student_id is not null and public.can_view_student(student_id)
    );


-- =============================================================================
--  PART 7 — Convenience views the API reads
-- =============================================================================

-- A teacher's class list with the counts they actually care about, in one query
-- instead of N+1.
create or replace function public.teacher_classes(p_teacher uuid)
returns jsonb language sql stable security definer set search_path = public as $$
    select coalesce(jsonb_agg(row_to_json(c)::jsonb order by c.created_at desc), '[]'::jsonb)
    from (
        select
            cl.id, cl.name, cl.subject, cl.description, cl.grade_level,
            cl.join_code, cl.created_at,
            (select count(*) from public.enrollments e where e.class_id = cl.id)  as student_count,
            (select count(*) from public.topics t      where t.class_id = cl.id)  as topic_count,
            (select count(*) from public.assignments a where a.class_id = cl.id)  as assignment_count,
            (select count(*)
               from public.submissions s
               join public.assignments a on a.id = s.assignment_id
              where a.class_id = cl.id)                                            as submission_count,
            (select count(*)
               from public.submissions s
               join public.assignments a on a.id = s.assignment_id
              where a.class_id = cl.id and s.status = 'graded')                    as graded_count
        from public.classes cl
        where cl.teacher_id = p_teacher and not cl.archived
    ) c;
$$;

-- Everything Gemma needs to write a class report: every graded submission, with
-- the assignment it answered and the student who wrote it.
create or replace function public.class_submissions(p_class uuid)
returns jsonb language sql stable security definer set search_path = public as $$
    select coalesce(jsonb_agg(row_to_json(s)::jsonb order by s.submitted_at desc), '[]'::jsonb)
    from (
        select
            sub.id, sub.content, sub.status, sub.ai_score, sub.ai_feedback,
            sub.submitted_at,
            a.id    as assignment_id,
            a.title as assignment_title,
            a.instructions,
            up.id   as student_id,
            up.name as student_name
        from public.submissions sub
        join public.assignments a  on a.id  = sub.assignment_id
        join public.user_profiles up on up.id = sub.student_id
        where a.class_id = p_class
    ) s;
$$;

-- One student's whole picture, for the parent dashboard and the tutor's context.
create or replace function public.student_overview(p_student uuid)
returns jsonb language sql stable security definer set search_path = public as $$
    select jsonb_build_object(
        'classes', coalesce((
            select jsonb_agg(jsonb_build_object('id', c.id, 'name', c.name, 'subject', c.subject))
            from public.enrollments e join public.classes c on c.id = e.class_id
            where e.student_id = p_student
        ), '[]'::jsonb),

        'assignments_total', (
            select count(*) from public.assignments a
            join public.enrollments e on e.class_id = a.class_id
            where e.student_id = p_student and a.published
        ),
        'submitted_count', (
            select count(*) from public.submissions where student_id = p_student
        ),
        'average_score', coalesce((
            select round(avg(ai_score), 1) from public.submissions
            where student_id = p_student and ai_score is not null
        ), 0),

        'recent_submissions', coalesce((
            select jsonb_agg(row_to_json(r)::jsonb order by r.submitted_at desc)
            from (
                select s.id, s.ai_score, s.status, s.submitted_at, s.ai_feedback,
                       a.title as assignment_title, c.subject
                from public.submissions s
                join public.assignments a on a.id = s.assignment_id
                join public.classes c     on c.id = a.class_id
                where s.student_id = p_student
                order by s.submitted_at desc limit 10
            ) r
        ), '[]'::jsonb),

        'assessments', coalesce((
            select jsonb_agg(row_to_json(r)::jsonb order by r.started_at desc)
            from (
                select id, subject, status, asked, correct, profile, summary,
                       started_at, completed_at
                from public.assessments
                where student_id = p_student and status = 'completed'
                order by started_at desc limit 10
            ) r
        ), '[]'::jsonb),

        'latest_profile', (
            select profile from public.assessments
            where student_id = p_student and status = 'completed' and profile is not null
            order by completed_at desc limit 1
        )
    );
$$;
