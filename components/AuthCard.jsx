"use client";

import { useState } from "react";
import Image from "next/image";
import Link from "next/link";
import { Mail } from "lucide-react";
import { FaFacebook } from "react-icons/fa";
import { FcGoogle } from "react-icons/fc";
import DemoForm from "./DemoForm";

const button = "flex w-full items-center justify-center gap-3 rounded-full border border-muted-gray/50 py-2.5 font-semibold hover:border-primary-accent";

export default function AuthCard({ mode }) {
  const signUp = mode === "sign-up";
  const [emailOpen, setEmailOpen] = useState(false);
  const [notice, setNotice] = useState("");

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
            <DemoForm message="Email sign-in isn't connected yet." className="space-y-3">
              <input
                autoFocus
                type="email"
                required
                autoComplete="email"
                placeholder="you@example.com"
                aria-label="Email address"
                className="w-full rounded-full border border-muted-gray/50 px-4 py-2.5"
              />
              <button type="submit" className="w-full rounded-full bg-primary-accent py-2.5 font-semibold text-white hover:bg-primary-accent-hover">
                {signUp ? "Sign Up" : "Sign In"}
              </button>
            </DemoForm>
          )}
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
