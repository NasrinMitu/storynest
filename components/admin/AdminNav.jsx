"use client";

import Image from "next/image";
import Link from "next/link";
import AccountMenu from "@/components/AccountMenu";

export default function AdminNav() {
  return (
    <header className="flex flex-wrap items-center justify-between gap-3 border-b border-secondary-accent/40 bg-[#FFF8F0] px-4 py-3 md:px-12">
      <div className="flex items-center gap-4">
        <Link href="/admin" aria-label="Admin dashboard">
          <Image src="/images/StoryNestLogo.png" alt="StoryNest" width={140} height={42} className="h-10 w-auto" />
        </Link>
        <span className="rounded-full bg-support-green/20 px-3 py-1 text-xs font-bold uppercase tracking-wide">Admin</span>
      </div>
      <nav className="flex items-center gap-4 text-sm font-semibold">
        <Link href="/admin" className="hover:text-primary-accent">Dashboard</Link>
        <Link href="/" className="hover:text-primary-accent">View site</Link>
        {/* The admin layout only renders for the signed-in admin. */}
        <AccountMenu signedIn isAdmin />
      </nav>
    </header>
  );
}