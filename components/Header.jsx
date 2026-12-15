"use client";

import { useState } from "react";
import Image from "next/image";
import Link from "next/link";
import { usePathname, useRouter } from "next/navigation";
import { Menu, Search, X } from "lucide-react";
import { createClient } from "@/lib/supabase/client";

const links = [
  { href: "/", label: "Home" },
  { href: "/books", label: "Books" },
  { href: "/favorites", label: "Favorites" },
  { href: "/about", label: "About" },
  { href: "/donate", label: "Donate" },
];

export default function Header({ signedIn = false, isAdmin = false }) {
  const router = useRouter();
  const pathname = usePathname();
  const [menuOpen, setMenuOpen] = useState(false);
  const [searchOpen, setSearchOpen] = useState(false);
  const [query, setQuery] = useState("");
  const [language, setLanguage] = useState("en");

  const submitSearch = (e) => {
    e.preventDefault();
    const q = query.trim();
    router.push(q ? `/books?q=${encodeURIComponent(q)}` : "/books");
    setMenuOpen(false);
  };

  const signOut = async () => {
    await createClient().auth.signOut();
    setMenuOpen(false);
    router.push("/");
    router.refresh();
  };

  const navLinks = isAdmin ? [...links, { href: "/admin", label: "Admin" }] : links;

  const isActive = (href) => (href === "/" ? pathname === "/" : pathname.startsWith(href));

  return (
    <header className="border-b border-secondary-accent/40 bg-[#FFF8F0]">
      <div className="flex flex-wrap items-center justify-between gap-3 px-4 py-3 md:px-12 lg:px-24">
        <Link href="/">
          <Image src="/images/StoryNestLogo.png" alt="StoryNest" width={160} height={48} className="h-10 w-auto md:h-12" priority />
        </Link>

        <div className="flex flex-wrap items-center gap-2 md:gap-3">
          <select
            aria-label="Language"
            value={language}
            onChange={(e) => setLanguage(e.target.value)}
            className="rounded-full border border-muted-gray/50 bg-white px-2 py-1.5 text-sm"
          >
            <option value="en">English</option>
            <option value="bn">বাংলা</option>
          </select>

          <form onSubmit={submitSearch} role="search" className="flex items-center rounded-full border border-muted-gray/50 bg-white">
            <button
              type="button"
              aria-label={searchOpen ? "Close search" : "Open search"}
              aria-expanded={searchOpen}
              onClick={() => setSearchOpen((v) => !v)}
              className="p-2"
            >
              {searchOpen ? <X size={18} /> : <Search size={18} />}
            </button>
            {searchOpen && (
              <input
                autoFocus
                type="search"
                value={query}
                onChange={(e) => setQuery(e.target.value)}
                placeholder="Search books..."
                aria-label="Search books"
                className="w-36 rounded-r-full bg-transparent py-1.5 pr-3 text-sm outline-none md:w-56"
              />
            )}
          </form>

          {signedIn ? (
            <button type="button" onClick={signOut} className="rounded-full bg-primary-accent px-4 py-1.5 text-sm font-semibold text-white hover:bg-primary-accent-hover">
              Sign Out
            </button>
          ) : (
            <>
              <Link href="/sign-up" className="rounded-full bg-primary-accent px-4 py-1.5 text-sm font-semibold text-white hover:bg-primary-accent-hover">
                Sign Up
              </Link>
              <Link href="/sign-in" className="rounded-full px-3 py-1.5 text-sm font-semibold hover:text-primary-accent">
                Sign In
              </Link>
            </>
          )}
        </div>
      </div>

      <nav className="flex items-center justify-between px-4 py-2 md:px-12 lg:px-24">
        <button
          type="button"
          className="p-1 md:hidden"
          aria-label="Toggle menu"
          aria-expanded={menuOpen}
          onClick={() => setMenuOpen((v) => !v)}
        >
          {menuOpen ? <X /> : <Menu />}
        </button>
        <ul className="hidden gap-8 font-semibold md:flex">
          {navLinks.map((l) => (
            <li key={l.href}>
              <Link href={l.href} className={isActive(l.href) ? "text-primary-accent" : "hover:text-primary-accent"}>
                {l.label}
              </Link>
            </li>
          ))}
        </ul>
        <Image src="/images/BirdCharacter.png" alt="" width={56} height={56} className="h-12 w-auto" />
      </nav>

      {menuOpen && (
        <ul className="space-y-1 px-4 pb-3 font-semibold md:hidden">
          {navLinks.map((l) => (
            <li key={l.href}>
              <Link
                href={l.href}
                onClick={() => setMenuOpen(false)}
                className={`block rounded-lg px-3 py-2 ${isActive(l.href) ? "bg-secondary-accent/30 text-primary-accent" : ""}`}
              >
                {l.label}
              </Link>
            </li>
          ))}
        </ul>
      )}
    </header>
  );
}
