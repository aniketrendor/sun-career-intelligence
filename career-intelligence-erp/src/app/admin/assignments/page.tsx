import { redirect } from 'next/navigation'

export default async function AdminAssignmentsRedirect({
  searchParams,
}: {
  searchParams: Promise<{ counselor?: string }>
}) {
  const params = await searchParams
  if (params?.counselor) {
    redirect(`/admin/students?counselor=${encodeURIComponent(params.counselor)}`)
  }
  redirect('/admin/students')
}
