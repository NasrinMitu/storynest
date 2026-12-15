"use client";

import { useState } from "react";
import Image from "next/image";
import Link from "next/link";
import { useRouter } from "next/navigation";
import { Mail } from "lucide-react";
import { FaFacebook } from "react-icons/fa";
import { FcGoogle } from "react-icons/fc";
import { createClient } from "@/lib/supabase/client";
import { isSupabaseConfigured } from "@/lib/supabase/config";

const button = "flex w-full items-center justify-center gap-3 rounded-full border border-muted-gray/50 py-2.5 font-semibold hover:border-primary-accent";
const input = "w-full rounded-full border border-muted-gray/50 px-4 py-2.5";

export default function AuthCard({ mode, next = "/" }) {
  const signUp = mode === "sign-up";
  const router = useRouter();
  const [emailOpen, setEmailOpen] = useState(Boolean(next !== "/"));
  const [notice, setNotice] = useState("");
  const [error, setError] = useState("");
  const [busy, setBusy] = useState(false);

  const submit = async (e) => {
    e.preventDefault();
    setError("");
    setNotice("");
    if (!isSupabaseConfigured) return setError("Supabase isn't configured yet. Add your keys to .env.local.");
    const form = new FormData(e.currentTarget);
    const email = String(form.get("email")).trim();
    const password = String(form.get("password"));
    setBusy(true);
    const supabase = createClient();
    try {
      if (signUp) {
        const { data, error: err } = await supabase.auth.signUp({ email, password });
        if (err) throw err;
        if (data.session) {
          router.push(next);
          router.refresh();
        } else {
          setNotice("Almost there! Check your email for a confirmation link.");
        }
      } else {
        const { error: err } = await supabase.auth.signInWithPassword({ email, password });
        if (err) throw err;
        router.push(next);
        router.refresh();
      }
    } catch (err) {
      setError(err.message || "Something went wrong. Please try again.");
    } finally {
      setBusy(false);
    }
  };

  return (
    <div className="px-4 py-12">
      <div className="mx-auto grid max-w-4xl overflow-hidden rounded-3xl bg-white shadow-xl md:grid-cols-2">
        <div className="relative min-h-56 bg-secondary-accent/20 md:min-h-[30rem]">
          <Image src="/images/signup_image.png" alt="" fill priority sizes="(min-width: 768px) 448px, 100vw" className="object-cover" />
        </div>
        <div className="flex flex-col justify-center gap-3 p-8">
          <h1 className="mb-2 text-3xl font-bold">{signUp ? "Create your account" : "Welcome back"}</h1>
          <button type="button" className={button} onClick={() => setNotice("Google sign-in isn't connected yet.")}>
            <FcGoogle size={20} /> Continue with Google
          </button>
          <button type="button" className={button} onClick={() => setNotice("Facebook sign-in isn't connected yet.")}>
            <FaFacebook size={20} className="text-blue-600" /> Continue with Facebook
          </button>
          <button type="button" className={button} aria-expanded={emailOpen} onClick={() => setEmailOpen((v) => !v)}>
            <Mail size={20} /> Continue with Email
          </button>
          {emailOpen && (
            <form onSubmit={submit} className="space-y-3">
              <input name="email" type="email" required autoComplete="email" placeholder="you@example.com" aria-label="Email address" className={input} />
              <input
                name="password"
                type="password"
                required
                minLength={6}
                autoComplete={signUp ? "new-password" : "current-password"}
                placeholder="Password"
                aria-label="Password"
                className={input}
              />
              <button type="submit" disabled={busy} className="w-full rounded-full bg-primary-accent py-2.5 font-semibold text-white hover:bg-primary-accent-hover disabled:opacity-60">
                {busy ? "Please wait…" : signUp ? "Sign Up" : "Sign In"}
              </button>
            </form>
          )}
          {error && <p role="alert" className="text-sm font-semibold text-red-600">{error}</p>}
          <p role="status" className="text-sm font-semibold text-primary-accent-hover empty:hidden">{notice}</p>
          <p className="mt-2 text-center text-sm">
            {signUp ? "Already have an account?" : "New to StoryNest?"}{" "}
            <Link href={signUp ? "/sign-in" : "/sign-up"} className="font-semibold text-primary-accent underline">
              {signUp ? "Sign In" : "Sign Up"}
            </Link>
          </p>
        </div>
      </div>
    </div>
  );
}
