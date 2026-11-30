'use server'

import { revalidatePath } from 'next/cache'
import { createClient, createAdminClient } from '@/lib/supabase/server'
import {
  STAGE1,
  SECTOR_CONTEXTS,
  DISCOVERY_CASES,
  STAGE2_ACTIVITIES,
  Stage1Question,
  SectorContext,
  DiscoveryCase,
} from '@/lib/data/su-career-data'

export interface AssessmentSnapshotPayload {
  stage1Questions: Stage1Question[]
  sectorContexts: Record<string, SectorContext[]>
  discoveryCases: DiscoveryCase[]
  stage2Activities: Record<string, string[]>
}

export interface LoadedAssessmentSnapshot {
  assessmentId: string | null
  slug: string
  name: string
  versionNumber: string
  status: 'DRAFT' | 'PUBLISHED'
  payload: AssessmentSnapshotPayload
}

const DEFAULT_PAYLOAD: AssessmentSnapshotPayload = {
  stage1Questions: STAGE1,
  sectorContexts: SECTOR_CONTEXTS,
  discoveryCases: DISCOVERY_CASES,
  stage2Activities: STAGE2_ACTIVITIES,
}

export async function getPublishedAssessmentSnapshot(
  slug: string = 'sun-career-2stage'
): Promise<LoadedAssessmentSnapshot> {
  try {
    const adminClient = await createAdminClient()

    const { data: assessment } = await adminClient
      .from('master_assessments')
      .select('id, slug, name, status, current_version')
      .eq('slug', slug)
      .maybeSingle()

    if (!assessment) {
      return {
        assessmentId: null,
        slug,
        name: 'SUN Two-Stage Career Exploration Assessment',
        versionNumber: '1.0',
        status: 'PUBLISHED',
        payload: DEFAULT_PAYLOAD,
      }
    }

    const { data: snapshot } = await adminClient
      .from('assessment_version_snapshots')
      .select('version_number, snapshot_data')
      .eq('assessment_id', assessment.id)
      .order('published_at', { ascending: false })
      .limit(1)
      .maybeSingle()

    const raw = (snapshot?.snapshot_data || {}) as Partial<AssessmentSnapshotPayload>
    const payload: AssessmentSnapshotPayload = {
      stage1Questions:
        Array.isArray(raw.stage1Questions) && raw.stage1Questions.length > 0
          ? raw.stage1Questions
          : STAGE1,
      sectorContexts:
        raw.sectorContexts && Object.keys(raw.sectorContexts).length > 0
          ? raw.sectorContexts
          : SECTOR_CONTEXTS,
      discoveryCases:
        Array.isArray(raw.discoveryCases) && raw.discoveryCases.length > 0
          ? raw.discoveryCases
          : DISCOVERY_CASES,
      stage2Activities:
        raw.stage2Activities && Object.keys(raw.stage2Activities).length > 0
          ? raw.stage2Activities
          : STAGE2_ACTIVITIES,
    }

    return {
      assessmentId: assessment.id,
      slug: assessment.slug,
      name: assessment.name,
      versionNumber: snapshot?.version_number || assessment.current_version || '1.0',
      status: assessment.status === 'DRAFT' ? 'DRAFT' : 'PUBLISHED',
      payload,
    }
  } catch (err) {
    console.error('Error loading published assessment snapshot:', err)
    return {
      assessmentId: null,
      slug,
      name: 'SUN Two-Stage Career Exploration Assessment',
      versionNumber: '1.0',
      status: 'PUBLISHED',
      payload: DEFAULT_PAYLOAD,
    }
  }
}

export async function publishAssessmentSnapshotAction(input: {
  slug?: string
  name: string
  versionNumber: string
  payload: AssessmentSnapshotPayload
}): Promise<{ success: boolean; versionNumber?: string; error?: string }> {
  const supabase = await createClient()
  const { data: { user } } = await supabase.auth.getUser()
  if (!user) return { success: false, error: 'Authentication required.' }

  const { data: caller } = await supabase
    .from('users')
    .select('id, role, status')
    .eq('auth_user_id', user.id)
    .single()

  if (!caller || caller.status !== 'ACTIVE' || !['ADMIN', 'DEAN_HOD'].includes(caller.role)) {
    return { success: false, error: 'Unauthorized: Administrator access required.' }
  }

  const slug = input.slug || 'sun-career-2stage'
  const adminClient = await createAdminClient()

  // Ensure master_assessments row exists
  const { data: master, error: masterErr } = await adminClient
    .from('master_assessments')
    .upsert(
      {
        slug,
        name: input.name,
        status: 'PUBLISHED',
        current_version: input.versionNumber,
        updated_at: new Date().toISOString(),
      },
      { onConflict: 'slug' }
    )
    .select('id')
    .single()

  if (masterErr || !master) {
    console.error('Failed to upsert master_assessments:', masterErr)
    return { success: false, error: 'Failed to update assessment record.' }
  }

  const totalQuestions = (input.payload.stage1Questions?.length || 0) + 20

  const { error: snapErr } = await adminClient
    .from('assessment_version_snapshots')
    .upsert(
      {
        assessment_id: master.id,
        version_number: input.versionNumber,
        snapshot_data: input.payload,
        total_questions: totalQuestions,
        published_at: new Date().toISOString(),
      },
      { onConflict: 'assessment_id,version_number' }
    )

  if (snapErr) {
    console.error('Failed to save assessment snapshot:', snapErr)
    return { success: false, error: 'Failed to publish assessment snapshot.' }
  }

  await adminClient.from('audit_logs').insert({
    actor_user_id: caller.id,
    action: 'ASSESSMENT_SNAPSHOT_PUBLISHED',
    entity_type: 'master_assessments',
    entity_id: master.id,
    metadata: { slug, version: input.versionNumber, totalQuestions },
  })

  revalidatePath('/admin/assessments')
  revalidatePath(`/admin/assessments/${slug}/builder`)
  revalidatePath('/student/assessment')

  return { success: true, versionNumber: input.versionNumber }
}
