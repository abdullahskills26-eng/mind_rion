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
