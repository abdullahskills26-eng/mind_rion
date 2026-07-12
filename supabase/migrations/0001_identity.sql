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
