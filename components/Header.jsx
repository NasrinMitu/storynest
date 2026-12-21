"use client";

import { useEffect, useRef, useState } from "react";
import Image from "next/image";
import Link from "next/link";
import { usePathname, useRouter } from "next/navigation";
import { ChevronDown, Menu, Search, X } from "lucide-react";
import AccountMenu from "@/components/AccountMenu";
import { useLanguage } from "@/context/LanguageContext";
import { label } from "@/lib/monetization-labels";

const links = [
  { href: "/", key: "home" },
  { href: "/books", key: "books" },
  { href: "/bundles", key: "bundles" },
  { href: "/about", key: "about" },
];

export default function Header({ signedIn = false, isAdmin = false }) {
  const router = useRouter();
  const pathname = usePathname();
  const [menuOpen, setMenuOpen] = useState(false);
  const [searchOpen, setSearchOpen] = useState(false);
  const [query, setQuery] = useState("");
  const { lang, setLang } = useLanguage();
  const searchRef = useRef(null);
  const searchToggleRef = useRef(null);
  const restoreFocus = useRef(false);

  // Close the search box on Escape or when clicking elsewhere.
  useEffect(() => {
    if (!searchOpen) {
      if (restoreFocus.current) {
        restoreFocus.current = false;
        searchToggleRef.current?.focus();
      }
      return;
    }
    const onPointerDown = (e) => {
      if (!searchRef.current?.contains(e.target)) setSearchOpen(false);
    };
    const onKeyDown = (e) => {
      if (e.key === "Escape") {
        restoreFocus.current = true;
        setSearchOpen(false);
      }
    };
    document.addEventListener("pointerdown", onPointerDown);
    document.addEventListener("keydown", onKeyDown);
    return () => {
      document.removeEventListener("pointerdown", onPointerDown);
      document.removeEventListener("keydown", onKeyDown);
    };
  }, [searchOpen]);

  const closeSearch = () => {
    setQuery("");
    setSearchOpen(false);
  };

  const submitSearch = (e) => {
    e.preventDefault();
    const q = query.trim();
    router.push(q ? `/books?q=${encodeURIComponent(q)}` : "/books");
    setMenuOpen(false);
  };

  const navLinks = isAdmin ? [...links, { href: "/admin", key: "admin" }] : links;

  const isActive = (href) => (href === "/" ? pathname === "/" : pathname.startsWith(href));

  return (
    <header className="border-b border-secondary-accent/40 bg-[#FFF8F0]">
      <div className="flex flex-wrap items-center justify-between gap-3 px-4 py-3 md:px-12 lg:px-24">
        <Link href="/">
          <Image src="/images/StoryNestLogo.png" alt="StoryNest" width={160} height={48} className="h-10 w-auto md:h-12" priority />
        </Link>

        <div className="flex flex-wrap items-center gap-2 md:gap-3">
          <div className="relative inline-flex items-center">
            <select
              aria-label="Language"
              value={lang}
              onChange={(e) => setLang(e.target.value)}
              className="h-9 cursor-pointer appearance-none rounded-full border border-[#3D2C2E]/15 bg-white py-1.5 pl-4 pr-9 text-sm font-medium text-[#3D2C2E] hover:border-[#3D2C2E]/30 focus:outline-none focus:ring-2 focus:ring-[#FFD166]/40"
            >
              <option value="en">English</option>
              <option value="bn">বাংলা</option>
            </select>
            <ChevronDown aria-hidden="true" className="pointer-events-none absolute right-3 h-4 w-4 text-[#3D2C2E]/70" />
          </div>

          <div ref={searchRef}>
            {searchOpen ? (
              <form
                onSubmit={submitSearch}
                role="search"
                className="flex h-9 items-center rounded-full border border-[#3D2C2E]/15 bg-white px-3 transition-all focus-within:border-[#FFD166] focus-within:ring-2 focus-within:ring-[#FFD166]/35"
              >
                <button type="submit" aria-label="Search" className="shrink-0 text-[#3D2C2E]/70 hover:text-[#3D2C2E]">
                  <Search size={18} aria-hidden="true" />
                </button>
                <input
                  autoFocus
                  type="text"
                  inputMode="search"
                  enterKeyHint="search"
                  autoComplete="off"
                  value={query}
                  onChange={(e) => setQuery(e.target.value)}
                  placeholder="Search books..."
                  aria-label="Search books"
                  className="w-44 border-0 bg-transparent px-2 text-sm text-[#3D2C2E] outline-none placeholder:text-[#9CA3AF] focus:outline-none focus:ring-0 sm:w-52"
                />
                <button type="button" onClick={closeSearch} aria-label="Close search" className="shrink-0 p-1 text-[#3D2C2E]/50 hover:text-[#3D2C2E]">
                  <X size={16} aria-hidden="true" />
                </button>
              </form>
            ) : (
              <button
                ref={searchToggleRef}
                type="button"
                aria-label="Open search"
                aria-expanded="false"
                onClick={() => setSearchOpen(true)}
                className="flex h-9 w-9 items-center justify-center rounded-full border border-[#3D2C2E]/15 bg-white text-[#3D2C2E]/80 transition-colors hover:border-[#3D2C2E]/30 hover:text-[#3D2C2E]"
              >
                <Search size={18} aria-hidden="true" />
              </button>
            )}
          </div>

          <AccountMenu signedIn={signedIn} isAdmin={isAdmin} onSignedOut={() => setMenuOpen(false)} />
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
                {label(lang, l.key)}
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
                {label(lang, l.key)}
              </Link>
            </li>
          ))}
        </ul>
      )}
    </header>
  );
}
