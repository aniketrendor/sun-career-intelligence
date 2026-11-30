'use client'

import { useState } from 'react'
import { useRouter } from 'next/navigation'
import Link from 'next/link'
import { createClient } from '@/lib/supabase/client'
import { Card, CardContent, CardHeader, CardTitle, CardDescription } from '@/components/ui/card'
import { Button } from '@/components/ui/button'
import { Input } from '@/components/ui/input'
import { Lock, CheckCircle2, AlertCircle, ArrowLeft } from 'lucide-react'

export default function UpdatePasswordPage() {
  const router = useRouter()
  const [password, setPassword] = useState('')
  const [confirmPassword, setConfirmPassword] = useState('')
  const [loading, setLoading] = useState(false)
  const [error, setError] = useState<string | null>(null)
  const [success, setSuccess] = useState(false)

  const handleSubmit = async (e: React.FormEvent) => {
    e.preventDefault()
    setError(null)

    if (password.length < 8) {
      setError('Password must be at least 8 characters long.')
      return
    }
    if (password !== confirmPassword) {
      setError('Passwords do not match.')
      return
    }

    setLoading(true)
    try {
      const supabase = createClient()
      const { error: updateErr } = await supabase.auth.updateUser({ password })
      if (updateErr) {
        setError(updateErr.message || 'Failed to update password.')
        return
      }
      setSuccess(true)
      setTimeout(() => router.push('/login'), 2000)
    } catch {
      setError('Unexpected error updating password.')
    } finally {
      setLoading(false)
    }
  }

  return (
    <div className="min-h-screen bg-[#EFE2D0] flex items-center justify-center p-4 font-sans">
      <Card className="w-full max-w-md border-[#DFD7CB] bg-white rounded-3xl shadow-sm">
        <CardHeader className="space-y-2 pb-4">
          <div className="w-10 h-10 rounded-2xl bg-[#FAF6F0] border border-[#DFD7CB] flex items-center justify-center">
            <Lock className="w-5 h-5 text-[#A36B40]" />
          </div>
          <CardTitle className="text-xl font-extrabold text-[#2C2621]">Set New Password</CardTitle>
          <CardDescription className="text-xs text-[#7A7067]">
            Choose a strong password (minimum 8 characters) for your Sandip University Career Intelligence account.
          </CardDescription>
        </CardHeader>

        <CardContent>
          {success ? (
            <div className="p-4 rounded-2xl bg-[#F1F1EB] border border-[#DFD7CB] text-xs text-[#2C2621] flex items-center gap-2.5">
              <CheckCircle2 className="w-4 h-4 text-[#77734B] shrink-0" />
              <span>Password updated successfully! Redirecting to sign in...</span>
            </div>
          ) : (
            <form onSubmit={handleSubmit} className="space-y-4">
              {error && (
                <div className="p-3 rounded-xl bg-red-50 border border-red-200 text-xs text-red-700 flex items-center gap-2">
                  <AlertCircle className="w-4 h-4 shrink-0" />
                  <span>{error}</span>
                </div>
              )}

              <div className="space-y-1.5">
                <label className="text-xs font-bold text-[#2C2621]">New Password</label>
                <Input
                  type="password"
                  required
                  minLength={8}
                  value={password}
                  onChange={(e) => setPassword(e.target.value)}
                  placeholder="Enter new password"
                  className="h-10 rounded-xl border-[#DFD7CB] text-xs"
                />
              </div>

              <div className="space-y-1.5">
                <label className="text-xs font-bold text-[#2C2621]">Confirm Password</label>
                <Input
                  type="password"
                  required
                  minLength={8}
                  value={confirmPassword}
                  onChange={(e) => setConfirmPassword(e.target.value)}
                  placeholder="Re-enter new password"
                  className="h-10 rounded-xl border-[#DFD7CB] text-xs"
                />
              </div>

              <Button
                type="submit"
                disabled={loading}
                className="w-full h-10 rounded-xl bg-[#A36B40] hover:bg-[#8E5B33] text-white font-bold text-xs"
              >
                {loading ? 'Updating Password...' : 'Update Password'}
              </Button>

              <Link
                href="/login"
                className="flex items-center justify-center gap-1.5 text-xs font-semibold text-[#7A7067] hover:text-[#2C2621] pt-1"
              >
                <ArrowLeft className="w-3.5 h-3.5" /> Back to Sign In
              </Link>
            </form>
          )}
        </CardContent>
      </Card>
    </div>
  )
}
