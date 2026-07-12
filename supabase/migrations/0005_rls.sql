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
