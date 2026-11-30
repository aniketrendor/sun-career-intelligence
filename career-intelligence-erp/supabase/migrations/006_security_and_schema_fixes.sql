-- ============================================================
-- Migration: 006_security_and_schema_fixes.sql
-- Description: Align missing columns/tables/RPCs/enums and enable RLS on builder tables
-- ============================================================

-- 1. Extend user_role enum for ADMIN and MENTOR aliases used in application code
DO $$ BEGIN
  ALTER TYPE user_role ADD VALUE IF NOT EXISTS 'ADMIN';
EXCEPTION
  WHEN duplicate_object THEN null;
END $$;

DO $$ BEGIN
  ALTER TYPE user_role ADD VALUE IF NOT EXISTS 'MENTOR';
EXCEPTION
  WHEN duplicate_object THEN null;
END $$;

-- 2. Add missing columns queried by application code
ALTER TABLE public.programs
  ADD COLUMN IF NOT EXISTS notes TEXT;

ALTER TABLE public.referral_codes
  ADD COLUMN IF NOT EXISTS auto_refresh BOOLEAN NOT NULL DEFAULT FALSE;

ALTER TABLE public.assessment_attempts
  ADD COLUMN IF NOT EXISTS created_at TIMESTAMPTZ NOT NULL DEFAULT NOW();

-- 3. Create fresher_leads table if not present (and ensure student_id column exists if table was created manually)
CREATE TABLE IF NOT EXISTS public.fresher_leads (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  student_id UUID REFERENCES public.users(id) ON DELETE CASCADE,
  referral_code_id UUID REFERENCES public.referral_codes(id) ON DELETE SET NULL,
  key_code VARCHAR(100),
  full_name VARCHAR(255),
  email VARCHAR(255),
  phone VARCHAR(50),
  stream VARCHAR(100),
  notes TEXT,
  status VARCHAR(50) NOT NULL DEFAULT 'NEW',
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

ALTER TABLE public.fresher_leads
  ADD COLUMN IF NOT EXISTS student_id UUID REFERENCES public.users(id) ON DELETE CASCADE;
ALTER TABLE public.fresher_leads
  ADD COLUMN IF NOT EXISTS referral_code_id UUID REFERENCES public.referral_codes(id) ON DELETE SET NULL;

CREATE INDEX IF NOT EXISTS idx_fresher_leads_student_id ON public.fresher_leads(student_id);
CREATE INDEX IF NOT EXISTS idx_fresher_leads_referral_code_id ON public.fresher_leads(referral_code_id);

ALTER TABLE public.fresher_leads ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "fresher_leads_select_policy" ON public.fresher_leads;
CREATE POLICY "fresher_leads_select_policy" ON public.fresher_leads
  FOR SELECT USING (
    student_id = (SELECT id FROM public.users WHERE auth_user_id = auth.uid())
    OR EXISTS (
      SELECT 1 FROM public.users u
      WHERE u.auth_user_id = auth.uid()
        AND u.role::text IN ('ADMIN', 'DEAN_HOD', 'COUNSELOR', 'MENTOR')
        AND u.status = 'ACTIVE'
    )
  );

DROP POLICY IF EXISTS "fresher_leads_insert_policy" ON public.fresher_leads;
CREATE POLICY "fresher_leads_insert_policy" ON public.fresher_leads
  FOR INSERT WITH CHECK (
    student_id = (SELECT id FROM public.users WHERE auth_user_id = auth.uid())
  );

-- 4. Atomic increment_referral_usage RPC
CREATE OR REPLACE FUNCTION public.increment_referral_usage(code_id UUID)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  UPDATE public.referral_codes
  SET usage_count = COALESCE(usage_count, 0) + 1
  WHERE id = code_id;
END;
$$;

-- 5. Ensure Migration 005 tables exist (idempotent) before enabling RLS
DO $$ BEGIN
  CREATE TYPE assessment_builder_status AS ENUM ('DRAFT', 'PUBLISHED', 'ARCHIVED');
EXCEPTION
  WHEN duplicate_object THEN null;
END $$;

DO $$ BEGIN
  CREATE TYPE question_difficulty_level AS ENUM ('EASY', 'MEDIUM', 'HARD');
EXCEPTION
  WHEN duplicate_object THEN null;
END $$;

CREATE TABLE IF NOT EXISTS public.question_bank (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  code VARCHAR(50) UNIQUE NOT NULL,
  level INTEGER NOT NULL DEFAULT 0,
  level_name VARCHAR(100) NOT NULL DEFAULT 'Explore',
  case_type VARCHAR(150),
  ug_case TEXT NOT NULL,
  pg_case TEXT NOT NULL,
  prompt TEXT NOT NULL,
  instructions TEXT,
  response_limit INTEGER NOT NULL DEFAULT 3,
  difficulty question_difficulty_level NOT NULL DEFAULT 'MEDIUM',
  is_active BOOLEAN NOT NULL DEFAULT TRUE,
  tags TEXT[] DEFAULT '{}',
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS public.question_bank_options (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  question_id UUID NOT NULL REFERENCES public.question_bank(id) ON DELETE CASCADE,
  key_label VARCHAR(10) NOT NULL,
  option_text TEXT NOT NULL,
  is_opt_out BOOLEAN NOT NULL DEFAULT FALSE,
  order_index INTEGER NOT NULL DEFAULT 0,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS public.option_dimension_scores (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  option_id UUID NOT NULL REFERENCES public.question_bank_options(id) ON DELETE CASCADE,
  dimension_code VARCHAR(10) NOT NULL,
  dimension_name VARCHAR(150) NOT NULL,
  score_delta NUMERIC(4,2) NOT NULL DEFAULT 1.0,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  UNIQUE(option_id, dimension_code)
);

CREATE TABLE IF NOT EXISTS public.master_assessments (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  slug VARCHAR(150) UNIQUE NOT NULL,
  name VARCHAR(255) NOT NULL,
  purpose TEXT,
  target_group VARCHAR(150),
  status assessment_builder_status NOT NULL DEFAULT 'PUBLISHED',
  time_limit_minutes INTEGER DEFAULT 45,
  attempt_limit INTEGER NOT NULL DEFAULT 1,
  randomize_questions BOOLEAN NOT NULL DEFAULT FALSE,
  randomize_options BOOLEAN NOT NULL DEFAULT FALSE,
  current_version VARCHAR(20) NOT NULL DEFAULT '1.0',
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS public.assessment_version_snapshots (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  assessment_id UUID NOT NULL REFERENCES public.master_assessments(id) ON DELETE RESTRICT,
  version_number VARCHAR(20) NOT NULL,
  snapshot_data JSONB NOT NULL,
  total_questions INTEGER NOT NULL,
  published_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  change_notes TEXT,
  UNIQUE(assessment_id, version_number)
);

CREATE TABLE IF NOT EXISTS public.student_versioned_attempts (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  student_id UUID NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
  assessment_id UUID NOT NULL REFERENCES public.master_assessments(id) ON DELETE RESTRICT,
  version_id UUID REFERENCES public.assessment_version_snapshots(id) ON DELETE RESTRICT,
  pathway VARCHAR(10) NOT NULL DEFAULT 'UG',
  stream VARCHAR(50),
  status attempt_status NOT NULL DEFAULT 'COMPLETED',
  started_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  completed_at TIMESTAMPTZ DEFAULT NOW(),
  time_spent_seconds INTEGER DEFAULT 0,
  dimension_scores JSONB DEFAULT '{}',
  candidate_domains JSONB DEFAULT '[]',
  final_domains JSONB DEFAULT '[]',
  matched_programs JSONB DEFAULT '[]',
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

INSERT INTO public.master_assessments (id, slug, name, purpose, target_group, status, time_limit_minutes, attempt_limit, current_version)
VALUES (
  'a1000000-0000-0000-0000-000000000001',
  'sun-career-2stage',
  'SUN Two-Stage Career Exploration Assessment',
  'Holistic 20-dimensional broad psychometric profiling followed by 20 personalized domain task evaluations.',
  'UG Class 12 & PG Graduates',
  'PUBLISHED',
  45,
  1,
  '1.0'
) ON CONFLICT (slug) DO NOTHING;

-- Enable RLS & policies on Migration 005 tables
ALTER TABLE public.question_bank ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.question_bank_options ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.option_dimension_scores ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.master_assessments ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.assessment_version_snapshots ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.student_versioned_attempts ENABLE ROW LEVEL SECURITY;

-- Read access for authenticated users on published assessments/snapshots
DROP POLICY IF EXISTS "master_assessments_read" ON public.master_assessments;
CREATE POLICY "master_assessments_read" ON public.master_assessments
  FOR SELECT USING (auth.uid() IS NOT NULL);

DROP POLICY IF EXISTS "master_assessments_admin_write" ON public.master_assessments;
CREATE POLICY "master_assessments_admin_write" ON public.master_assessments
  FOR ALL USING (
    EXISTS (
      SELECT 1 FROM public.users u
      WHERE u.auth_user_id = auth.uid()
        AND u.role::text IN ('ADMIN', 'DEAN_HOD')
        AND u.status = 'ACTIVE'
    )
  );

DROP POLICY IF EXISTS "assessment_version_snapshots_read" ON public.assessment_version_snapshots;
CREATE POLICY "assessment_version_snapshots_read" ON public.assessment_version_snapshots
  FOR SELECT USING (auth.uid() IS NOT NULL);

DROP POLICY IF EXISTS "assessment_version_snapshots_admin_write" ON public.assessment_version_snapshots;
CREATE POLICY "assessment_version_snapshots_admin_write" ON public.assessment_version_snapshots
  FOR ALL USING (
    EXISTS (
      SELECT 1 FROM public.users u
      WHERE u.auth_user_id = auth.uid()
        AND u.role::text IN ('ADMIN', 'DEAN_HOD')
        AND u.status = 'ACTIVE'
    )
  );

DROP POLICY IF EXISTS "question_bank_admin_only" ON public.question_bank;
CREATE POLICY "question_bank_admin_only" ON public.question_bank
  FOR ALL USING (
    EXISTS (
      SELECT 1 FROM public.users u
      WHERE u.auth_user_id = auth.uid()
        AND u.role::text IN ('ADMIN', 'DEAN_HOD')
        AND u.status = 'ACTIVE'
    )
  );

DROP POLICY IF EXISTS "question_bank_options_admin_only" ON public.question_bank_options;
CREATE POLICY "question_bank_options_admin_only" ON public.question_bank_options
  FOR ALL USING (
    EXISTS (
      SELECT 1 FROM public.users u
      WHERE u.auth_user_id = auth.uid()
        AND u.role::text IN ('ADMIN', 'DEAN_HOD')
        AND u.status = 'ACTIVE'
    )
  );

DROP POLICY IF EXISTS "option_dimension_scores_admin_only" ON public.option_dimension_scores;
CREATE POLICY "option_dimension_scores_admin_only" ON public.option_dimension_scores
  FOR ALL USING (
    EXISTS (
      SELECT 1 FROM public.users u
      WHERE u.auth_user_id = auth.uid()
        AND u.role::text IN ('ADMIN', 'DEAN_HOD')
        AND u.status = 'ACTIVE'
    )
  );

ALTER TABLE public.student_versioned_attempts
  ADD COLUMN IF NOT EXISTS student_id UUID REFERENCES public.users(id) ON DELETE CASCADE;

DROP POLICY IF EXISTS "student_versioned_attempts_select" ON public.student_versioned_attempts;
CREATE POLICY "student_versioned_attempts_select" ON public.student_versioned_attempts
  FOR SELECT USING (
    student_id = (SELECT id FROM public.users WHERE auth_user_id = auth.uid())
    OR EXISTS (
      SELECT 1 FROM public.users u
      WHERE u.auth_user_id = auth.uid()
        AND u.role::text IN ('ADMIN', 'DEAN_HOD', 'COUNSELOR', 'MENTOR')
        AND u.status = 'ACTIVE'
    )
  );

DROP POLICY IF EXISTS "student_versioned_attempts_insert" ON public.student_versioned_attempts;
CREATE POLICY "student_versioned_attempts_insert" ON public.student_versioned_attempts
  FOR INSERT WITH CHECK (
    student_id = (SELECT id FROM public.users WHERE auth_user_id = auth.uid())
  );

-- 6. Add INSERT policy for audit_logs so authenticated actors can log their own actions
DROP POLICY IF EXISTS "audit_logs_insert_policy" ON public.audit_logs;
CREATE POLICY "audit_logs_insert_policy" ON public.audit_logs
  FOR INSERT WITH CHECK (
    actor_user_id = (SELECT id FROM public.users WHERE auth_user_id = auth.uid())
  );
