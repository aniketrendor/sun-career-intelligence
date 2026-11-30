'use client'

import { useActionState, useEffect } from 'react'
import { useFormStatus } from 'react-dom'
import Link from 'next/link'
import { useRouter } from 'next/navigation'
import { toast } from 'sonner'
import { GraduationCap, Mail, Lock, User, Globe } from 'lucide-react'
import { signUpWithEmail, type AuthActionResult } from '@/lib/actions/auth.actions'
import { Button } from '@/components/ui/button'
import { Input } from '@/components/ui/input'
import { Label } from '@/components/ui/label'
import { Card, CardContent, CardHeader } from '@/components/ui/card'

function SubmitButton({ label }: { label: string }) {
  const { pending } = useFormStatus()
  return (
    <Button type="submit" className="w-full" isLoading={pending}>
      {!pending && label}
    </Button>
  )
}

const initialState: AuthActionResult = { success: false }

export default function SignUpPage() {
  const router = useRouter()
  const [state, formAction] = useActionState(signUpWithEmail, initialState)

  useEffect(() => {
    if (state.success) {
      toast.success('Account created successfully!')
      if (state.redirectTo) {
        router.push(state.redirectTo)
      } else {
        router.push('/onboarding')
      }
    } else if (state.error) {
      toast.error(state.error)
    }
  }, [state, router])

  return (
    <div className="min-h-screen bg-gradient-to-br from-slate-50 via-blue-50 to-indigo-50 flex items-center justify-center p-4">
      <div className="w-full max-w-md space-y-6">
        <div className="text-center space-y-3">
          <div className="inline-flex items-center justify-center w-16 h-16 bg-primary rounded-2xl shadow-lg">
            <GraduationCap className="w-8 h-8 text-white" />
          </div>
          <div>
            <h1 className="text-2xl font-bold text-gray-900">Create Account</h1>
            <p className="text-sm text-gray-500 mt-1">Career Intelligence ERP</p>
          </div>
        </div>

        <Card className="shadow-xl border-0 bg-white/80 backdrop-blur-sm">
          <CardHeader className="pb-2">
            <h2 className="text-lg font-semibold text-center text-gray-800">Student Registration</h2>
            <p className="text-xs text-center text-gray-500">
              Mentor &amp; Admin accounts are provisioned by your institution —{' '}
              <Link href="/login" className="text-blue-600 hover:underline font-medium">
                Sign in here
              </Link>
            </p>
          </CardHeader>
          <CardContent className="space-y-5">
            {/* Google */}
            <form action={async (_formData: FormData) => { const { signInWithGoogle } = await import('@/lib/actions/auth.actions'); await signInWithGoogle() }}>
              <Button type="submit" variant="outline" className="w-full gap-3 h-11">
                <Globe className="w-5 h-5 text-blue-500" />
                Continue with Google
              </Button>
            </form>

            <div className="relative">
              <div className="absolute inset-0 flex items-center">
                <span className="w-full border-t" />
              </div>
              <div className="relative flex justify-center text-xs uppercase">
                <span className="bg-white px-2 text-muted-foreground">Or with email</span>
              </div>
            </div>

            <form action={formAction} className="space-y-4">
              <div className="space-y-2">
                <Label htmlFor="full_name">Full Name</Label>
                <div className="relative">
                  <User className="absolute left-3 top-3 h-4 w-4 text-gray-400" />
                  <Input id="full_name" name="full_name" placeholder="Aarav Deshmukh" className="pl-10" required />
                </div>
              </div>

              <div className="space-y-2">
                <Label htmlFor="email">Email</Label>
                <div className="relative">
                  <Mail className="absolute left-3 top-3 h-4 w-4 text-gray-400" />
                  <Input id="email" name="email" type="email" placeholder="you@university.edu" className="pl-10" required />
                </div>
              </div>

              <div className="space-y-2">
                <Label htmlFor="password">Password</Label>
                <div className="relative">
                  <Lock className="absolute left-3 top-3 h-4 w-4 text-gray-400" />
                  <Input id="password" name="password" type="password" placeholder="Min. 8 characters" className="pl-10" required minLength={8} />
                </div>
              </div>

              <SubmitButton label="Create Student Account" />
            </form>

            <p className="text-center text-sm text-gray-500">
              Already have an account?{' '}
              <Link href="/login" className="text-primary font-medium hover:underline">
                Sign in
              </Link>
            </p>
          </CardContent>
        </Card>
      </div>
    </div>
  )
}
