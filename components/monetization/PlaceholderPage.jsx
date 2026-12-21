"use client";

import Link from "next/link";
import { useLanguage } from "@/context/LanguageContext";
import { label } from "@/lib/monetization-labels";

/** Temporary landing page for routes that are built in a later phase. */
export default function PlaceholderPage({ titleKey, children }) {
  const { lang } = useLanguage();
  return (
    <section className="mx-auto max-w-2xl px-4 py-16 text-center">
      <h1 className="text-3xl font-extrabold md:text-4xl">{label(lang, titleKey)}</h1>
      <p className="mt-2 text-sm font-bold uppercase tracking-wide text-[#FF6B6B]">{label(lang, "comingSoon")}</p>
      <div className="mt-6 space-y-6 text-lg text-[#3D2C2E]/80">{children}</div>
      <Link href="/books" className="mt-8 inline-block rounded-full bg-primary-accent px-7 py-3 font-semibold text-white transition-colors hover:bg-primary-accent-hover">
        {label(lang, "books")}
      </Link>
    </section>
  );
}
