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
