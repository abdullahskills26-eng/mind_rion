-- =============================================================
-- MINDRION - Supabase Database Schema
-- Run this in your Supabase SQL Editor
-- =============================================================

-- 1. USERS TABLE (extends Supabase Auth)
-- Supabase Auth handles signup/login automatically.
-- This table stores additional profile data linked to auth.users.
CREATE TABLE IF NOT EXISTS public.user_profiles (
    id UUID PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
    name TEXT NOT NULL,
    email TEXT NOT NULL UNIQUE,
    avatar_url TEXT,
    role TEXT NOT NULL DEFAULT 'student' CHECK (role IN ('student', 'teacher')),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- Enable Row Level Security
ALTER TABLE public.user_profiles ENABLE ROW LEVEL SECURITY;

-- Users can read their own profile
CREATE POLICY "Users can view own profile"
    ON public.user_profiles FOR SELECT
    USING (auth.uid() = id);

-- Users can update their own profile
CREATE POLICY "Users can update own profile"
    ON public.user_profiles FOR UPDATE
    USING (auth.uid() = id);

-- Teachers can view all student profiles (for dashboard)
CREATE POLICY "Teachers can view all students"
    ON public.user_profiles FOR SELECT
    USING (
        EXISTS (
            SELECT 1 FROM public.user_profiles up
            WHERE up.id = auth.uid() AND up.role = 'teacher'
        )
    );

-- Auto-create profile on signup (trigger)
CREATE OR REPLACE FUNCTION public.handle_new_user()
RETURNS TRIGGER AS $$
BEGIN
    INSERT INTO public.user_profiles (id, name, email, role, created_at)
    VALUES (
        NEW.id,
        COALESCE(NEW.raw_user_meta_data->>'name', NEW.email),
        NEW.email,
        COALESCE(NEW.raw_user_meta_data->>'role', 'student'),
        NOW()
    );
    RETURN NEW;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

-- Trigger the function every time a user is created in auth.users
DROP TRIGGER IF EXISTS on_auth_user_created ON auth.users;
CREATE TRIGGER on_auth_user_created
    AFTER INSERT ON auth.users
    FOR EACH ROW EXECUTE FUNCTION public.handle_new_user();

-- 2. QUIZ RESULTS TABLE
CREATE TABLE IF NOT EXISTS public.quiz_results (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id UUID NOT NULL REFERENCES public.user_profiles(id) ON DELETE CASCADE,
    quiz_id TEXT NOT NULL,
    quiz_title TEXT NOT NULL DEFAULT '',
    quiz_type TEXT NOT NULL DEFAULT 'baseline' CHECK (quiz_type IN ('baseline', 'dream_exam', 'practice')),
    subject TEXT NOT NULL DEFAULT 'Mixed',
    score INTEGER NOT NULL DEFAULT 0,
    total_questions INTEGER NOT NULL DEFAULT 0,
    selected_answers JSONB NOT NULL DEFAULT '[]',
    question_analysis JSONB NOT NULL DEFAULT '{}',
    completed_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

ALTER TABLE public.quiz_results ENABLE ROW LEVEL SECURITY;

CREATE POLICY "Users can view own quiz results"
    ON public.quiz_results FOR SELECT
    USING (auth.uid() = user_id);

CREATE POLICY "Users can insert own quiz results"
    ON public.quiz_results FOR INSERT
    WITH CHECK (auth.uid() = user_id);

CREATE POLICY "Teachers can view all quiz results"
    ON public.quiz_results FOR SELECT
    USING (
        EXISTS (
            SELECT 1 FROM public.user_profiles up
            WHERE up.id = auth.uid() AND up.role = 'teacher'
        )
    );

-- 3. LEARNING DNA PROFILES TABLE
CREATE TABLE IF NOT EXISTS public.learning_dna (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id UUID NOT NULL REFERENCES public.user_profiles(id) ON DELETE CASCADE UNIQUE,
    learning_speed FLOAT NOT NULL DEFAULT 0.5,
    confidence_level FLOAT NOT NULL DEFAULT 0.5,
    memory_retention FLOAT NOT NULL DEFAULT 0.5,
    attention_span FLOAT NOT NULL DEFAULT 0.5,
    revision_quality FLOAT NOT NULL DEFAULT 0.5,
    critical_thinking FLOAT NOT NULL DEFAULT 0.5,
    misconceptions JSONB NOT NULL DEFAULT '[]',
    forgetting_curve JSONB NOT NULL DEFAULT '[]',
    last_updated TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

ALTER TABLE public.learning_dna ENABLE ROW LEVEL SECURITY;

CREATE POLICY "Users can view own DNA"
    ON public.learning_dna FOR SELECT
    USING (auth.uid() = user_id);

CREATE POLICY "Users can upsert own DNA"
    ON public.learning_dna FOR INSERT
    WITH CHECK (auth.uid() = user_id);

CREATE POLICY "Users can update own DNA"
    ON public.learning_dna FOR UPDATE
    USING (auth.uid() = user_id);

CREATE POLICY "Teachers can view all student DNA"
    ON public.learning_dna FOR SELECT
    USING (
        EXISTS (
            SELECT 1 FROM public.user_profiles up
            WHERE up.id = auth.uid() AND up.role = 'teacher'
        )
    );

-- 4. DREAM EXAMS TABLE (cached generated exams)
CREATE TABLE IF NOT EXISTS public.dream_exams (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id UUID NOT NULL REFERENCES public.user_profiles(id) ON DELETE CASCADE,
    title TEXT NOT NULL DEFAULT 'Dream Exam',
    subject TEXT NOT NULL DEFAULT 'Mixed',
    questions JSONB NOT NULL DEFAULT '[]',
    time_limit_minutes INTEGER NOT NULL DEFAULT 15,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    is_active BOOLEAN NOT NULL DEFAULT true
);

ALTER TABLE public.dream_exams ENABLE ROW LEVEL SECURITY;

CREATE POLICY "Users can view own dream exams"
    ON public.dream_exams FOR SELECT
    USING (auth.uid() = user_id);

CREATE POLICY "Users can insert own dream exams"
    ON public.dream_exams FOR INSERT
    WITH CHECK (auth.uid() = user_id);

-- 5. COACH PLANS TABLE (history)
CREATE TABLE IF NOT EXISTS public.coach_plans (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id UUID NOT NULL REFERENCES public.user_profiles(id) ON DELETE CASCADE,
    available_minutes INTEGER NOT NULL DEFAULT 45,
    plan_text TEXT NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

ALTER TABLE public.coach_plans ENABLE ROW LEVEL SECURITY;

CREATE POLICY "Users can view own coach plans"
    ON public.coach_plans FOR SELECT
    USING (auth.uid() = user_id);

CREATE POLICY "Users can insert own coach plans"
    ON public.coach_plans FOR INSERT
    WITH CHECK (auth.uid() = user_id);

-- 6. HANDWRITTEN NOTES TABLE
CREATE TABLE IF NOT EXISTS public.handwritten_notes (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id UUID NOT NULL REFERENCES public.user_profiles(id) ON DELETE CASCADE,
    filename TEXT NOT NULL,
    storage_path TEXT NOT NULL,
    extracted_text TEXT,
    analysis_result JSONB DEFAULT '{}',
    uploaded_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

ALTER TABLE public.handwritten_notes ENABLE ROW LEVEL SECURITY;

CREATE POLICY "Users can view own notes"
    ON public.handwritten_notes FOR SELECT
    USING (auth.uid() = user_id);

CREATE POLICY "Users can insert own notes"
    ON public.handwritten_notes FOR INSERT
    WITH CHECK (auth.uid() = user_id);

-- 7. INDEXES for performance
CREATE INDEX IF NOT EXISTS idx_quiz_results_user_id ON public.quiz_results(user_id);
CREATE INDEX IF NOT EXISTS idx_quiz_results_completed_at ON public.quiz_results(completed_at DESC);
CREATE INDEX IF NOT EXISTS idx_learning_dna_user_id ON public.learning_dna(user_id);
CREATE INDEX IF NOT EXISTS idx_dream_exams_user_id ON public.dream_exams(user_id);
CREATE INDEX IF NOT EXISTS idx_coach_plans_user_id ON public.coach_plans(user_id);
CREATE INDEX IF NOT EXISTS idx_handwritten_notes_user_id ON public.handwritten_notes(user_id);

-- 8. FUNCTION: Get class analytics for teachers
CREATE OR REPLACE FUNCTION public.get_class_analytics()
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
DECLARE
    result JSONB;
    total_students INTEGER;
    avg_score FLOAT;
    struggling INTEGER;
    top_performers INTEGER;
BEGIN
    -- Count total students
    SELECT COUNT(*) INTO total_students
    FROM public.user_profiles
    WHERE role = 'student';

    -- Average score across all quiz results
    SELECT COALESCE(AVG(score::FLOAT / NULLIF(total_questions, 0)), 0) INTO avg_score
    FROM public.quiz_results;

    -- Students with avg score < 40%
    SELECT COUNT(DISTINCT user_id) INTO struggling
    FROM public.quiz_results
    GROUP BY user_id
    HAVING AVG(score::FLOAT / NULLIF(total_questions, 0)) < 0.4;

    -- Students with avg score > 80%
    SELECT COUNT(DISTINCT user_id) INTO top_performers
    FROM public.quiz_results
    GROUP BY user_id
    HAVING AVG(score::FLOAT / NULLIF(total_questions, 0)) > 0.8;

    -- Handle NULLs
    struggling := COALESCE(struggling, 0);
    top_performers := COALESCE(top_performers, 0);

    result := jsonb_build_object(
        'total_students', total_students,
        'average_score', avg_score,
        'struggling_students', struggling,
        'top_performers', top_performers
    );

    RETURN result;
END;
$$;

-- 9. FUNCTION: Get subject breakdown
CREATE OR REPLACE FUNCTION public.get_subject_breakdown()
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
DECLARE
    result JSONB;
BEGIN
    SELECT jsonb_agg(jsonb_build_object(
        'subject', subject,
        'avg_score', avg_score
    )) INTO result
    FROM (
        SELECT
            subject,
            AVG(score::FLOAT / NULLIF(total_questions, 0)) as avg_score
        FROM public.quiz_results
        GROUP BY subject
    ) sub;
    
    RETURN COALESCE(result, '[]'::JSONB);
END;
$$;

-- 10. FUNCTION: Get class heatmap
CREATE OR REPLACE FUNCTION public.get_class_heatmap()
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
DECLARE
    result JSONB;
BEGIN
    SELECT jsonb_agg(jsonb_build_object(
        'student', up.name,
        'chapter', qr.subject,
        'score', qr.score::FLOAT / NULLIF(qr.total_questions, 1)
    )) INTO result
    FROM public.quiz_results qr
    JOIN public.user_profiles up ON up.id = qr.user_id
    ORDER BY up.name, qr.completed_at DESC;
    
    RETURN COALESCE(result, '[]'::JSONB);
END;
$$;