import { redirect } from 'next/navigation'
import { createClient, createAdminClient } from '@/lib/supabase/server'

export const dynamic = 'force-dynamic'

export default async function OnboardingPage() {
  const supabase = await createClient()
  const { data: { user } } = await supabase.auth.getUser()

  if (!user) {
    redirect('/login')
  }

  const adminClient = await createAdminClient()
  let { data: profile } = await adminClient
    .from('users')
    .select('id, role, status')
    .eq('auth_user_id', user.id)
    .maybeSingle()

  // Auto-provision missing profile strictly as STUDENT
  if (!profile) {
    const fullName =
      (user.user_metadata as any)?.full_name ||
      (user.user_metadata as any)?.name ||
      user.email?.split('@')[0] ||
      'Student'

    const { data: newUser } = await adminClient
      .from('users')
      .insert({
        auth_user_id: user.id,
        email: user.email!,
        full_name: fullName,
        role: 'STUDENT',
        status: 'ACTIVE',
      })
      .select('id, role, status')
      .single()

    if (newUser) {
      await adminClient
        .from('student_profiles')
        .upsert({ user_id: newUser.id }, { onConflict: 'user_id' })
      profile = newUser
    }
  }

  if (!profile) {
    redirect('/login')
  }

  if (profile.status === 'PENDING') {
    redirect('/pending-approval')
  }

  if (['ADMIN', 'DEAN_HOD'].includes(profile.role)) {
    redirect('/admin/dashboard')
  }

  if (['MENTOR', 'COUNSELOR'].includes(profile.role)) {
    redirect('/mentor/dashboard')
  }

  redirect('/student/dashboard')
}
