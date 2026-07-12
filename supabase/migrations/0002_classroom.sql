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
