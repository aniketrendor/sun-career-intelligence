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

-- 5. Enable RLS & policies on Migration 005 tables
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
