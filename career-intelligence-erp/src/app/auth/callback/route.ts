import { NextResponse } from 'next/server'
import { createClient, createAdminClient } from '@/lib/supabase/server'

export async function GET(request: Request) {
  const { searchParams, origin } = new URL(request.url)
  const code = searchParams.get('code')
  const next = searchParams.get('next') ?? '/'

  if (code) {
    const supabase = await createClient()
    const adminClient = await createAdminClient()
    const { data, error } = await supabase.auth.exchangeCodeForSession(code)

    if (!error && data.user) {
      // Check if user has an app profile in public.users
      let { data: profile } = await adminClient
        .from('users')
        .select('id, role, status')
        .eq('auth_user_id', data.user.id)
        .single()

      // If this is a first-time Google sign-in user, auto-provision as STUDENT only (never trust query-string role)
      if (!profile) {
        const role = 'STUDENT' as const

        const fullName =
          data.user.user_metadata?.full_name ||
          data.user.user_metadata?.name ||
          data.user.email?.split('@')[0] ||
          'Student'

        const avatarUrl =
          data.user.user_metadata?.avatar_url ||
          data.user.user_metadata?.picture ||
          null

        const { data: newUser, error: createError } = await adminClient
          .from('users')
          .insert({
            auth_user_id: data.user.id,
            email: data.user.email!,
            full_name: fullName,
            avatar_url: avatarUrl,
            role,
            status: 'ACTIVE',
          })
          .select('id, role, status')
          .single()

        if (!createError && newUser) {
          profile = newUser
          await adminClient.from('student_profiles').insert({
            user_id: newUser.id,
          })

          // Log audit
          await adminClient.from('audit_logs').insert({
            actor_user_id: newUser.id,
            action: 'OAUTH_REGISTRATION',
            entity_type: 'users',
            entity_id: newUser.id,
            metadata: { provider: 'google', role },
          })
        }
      }

      if (profile) {
        if (profile.status === 'PENDING') {
          return NextResponse.redirect(`${origin}/pending-approval`)
        }

        // Role-based destination redirect
        const dashboardPaths: Record<string, string> = {
          STUDENT: '/student/dashboard',
          MENTOR: '/mentor/dashboard',
          COUNSELOR: '/mentor/dashboard',
          ADMIN: '/admin/dashboard',
          DEAN_HOD: '/admin/dashboard',
        }
        const redirectPath = dashboardPaths[profile.role] || next
        return NextResponse.redirect(`${origin}${redirectPath}`)
      }
    }
  }

  return NextResponse.redirect(`${origin}/login?error=auth_failed`)
}
