#!/usr/bin/env bash
# StoryNest Phase 2. Run from the repo root (next to package.json): bash apply-phase2.sh
set -e
[ -f package.json ] || { echo "Run this from the repo root (next to package.json)."; exit 1; }
mkdir -p "context"
cat > "context/LanguageContext.jsx" <<'STORYNEST_EOF_1'
"use client";

import { createContext, useContext, useEffect, useMemo, useState } from "react";

const STORAGE_KEY = "storynest-lang";
const LANGS = ["en", "bn"];
const LanguageContext = createContext({ lang: "en", setLang: () => {} });

/** Site language ("en" or "bn"), shared by the header's language pill and every localized component. */
export function LanguageProvider({ children }) {
  const [lang, setLangState] = useState("en");

  // Read after mount so server and client render the same HTML.
  useEffect(() => {
    try {
      const saved = window.localStorage.getItem(STORAGE_KEY);
      if (LANGS.includes(saved)) setLangState(saved);
    } catch {
      // Storage can be blocked; the choice then lasts for this visit only.
    }
  }, []);

  useEffect(() => {
    document.documentElement.lang = lang;
  }, [lang]);

  const value = useMemo(
    () => ({
      lang,
      setLang: (next) => {
        if (!LANGS.includes(next)) return;
        setLangState(next);
        try {
          window.localStorage.setItem(STORAGE_KEY, next);
        } catch {}
      },
    }),
    [lang],
  );

  return <LanguageContext.Provider value={value}>{children}</LanguageContext.Provider>;
}

/** Falls back to English outside the provider (for example in /admin). */
export const useLanguage = () => useContext(LanguageContext);
STORYNEST_EOF_1
mkdir -p "components/monetization"
cat > "components/monetization/AccessPills.jsx" <<'STORYNEST_EOF_2'
"use client";

import { usePathname, useSearchParams } from "next/navigation";
import { useLanguage } from "@/context/LanguageContext";
import { ACCESS_FILTERS } from "@/lib/mock-store";
import { label } from "@/lib/monetization-labels";

const keys = { all: "all", free: "free", paid: "paid", bundle: "inBundle" };

/** Reads the current access filter from ?access= (the URL is the single source of truth). */
export function useAccessFilter() {
  const value = useSearchParams().get("access");
  return ACCESS_FILTERS.includes(value) ? value : "all";
}

/**
 * All / Free / Paid / In a Bundle pills. Clicking updates ?access= in place (no page reload),
 * and a hidden input keeps the choice when the surrounding search form is submitted.
 */
export default function AccessPills() {
  const { lang } = useLanguage();
  const pathname = usePathname();
  const access = useAccessFilter();

  const choose = (next) => {
    const params = new URLSearchParams(window.location.search);
    if (next === "all") params.delete("access");
    else params.set("access", next);
    const qs = params.toString();
    window.history.replaceState(null, "", qs ? `${pathname}?${qs}` : pathname);
  };

  return (
    <div className="w-full min-w-0">
      {access !== "all" && <input type="hidden" name="access" value={access} />}
      <div role="group" aria-label={label(lang, "accessFilter")} className="no-scrollbar flex gap-2 overflow-x-auto pb-1">
        {ACCESS_FILTERS.map((value) => {
          const active = access === value;
          return (
            <button
              key={value}
              type="button"
              aria-pressed={active}
              onClick={() => choose(value)}
              className={`shrink-0 whitespace-nowrap rounded-full border px-4 py-1.5 text-sm font-semibold leading-normal transition-colors ${
                active ? "border-[#FF6B6B] bg-[#FF6B6B] text-white" : "border-[#3D2C2E]/15 bg-white text-[#3D2C2E] hover:bg-[#FFD166]/20"
              }`}
            >
              {label(lang, keys[value])}
            </button>
          );
        })}
      </div>
    </div>
  );
}
STORYNEST_EOF_2
mkdir -p "components"
cat > "components/BooksResults.jsx" <<'STORYNEST_EOF_3'
"use client";

import { AnimatePresence, MotionConfig, motion } from "framer-motion";
import BookCard from "@/components/BookCard";
import BooksCarousel from "@/components/BooksCarousel";
import { useAccessFilter } from "@/components/monetization/AccessPills";
import { matchesAccess } from "@/lib/mock-store";

/**
 * Results area of /books. With no filters it shows the carousels; with a search, category, age or
 * access filter it shows an animated grid that re-flows smoothly when the access pill changes.
 */
export default function BooksResults({ books, filtered }) {
  const access = useAccessFilter();
  const visible = books.filter((b) => matchesAccess(b, access));
  const showGrid = filtered || access !== "all";

  const featured = books.filter((b) => b.featured);
  const byCategory = [...new Set(books.map((b) => b.category))].map((c) => [c, books.filter((b) => b.category === c)]);

  return (
    <MotionConfig reducedMotion="user">
      <AnimatePresence mode="wait" initial={false}>
        {showGrid ? (
          <motion.div key="grid" initial={{ opacity: 0 }} animate={{ opacity: 1 }} exit={{ opacity: 0 }} transition={{ duration: 0.15 }} className="px-4 py-8 md:px-12 lg:px-24">
            <p className="mb-4" aria-live="polite">{visible.length} book(s) found.</p>
            {visible.length === 0 ? (
              <p className="py-10 text-center text-lg">No books match this filter. Try another one.</p>
            ) : (
              <motion.ul layout className="grid gap-6 sm:grid-cols-2 md:grid-cols-3 lg:grid-cols-4">
                <AnimatePresence mode="popLayout" initial={false}>
                  {visible.map((book) => (
                    <motion.li
                      key={book.id}
                      layout
                      initial={{ opacity: 0, scale: 0.95 }}
                      animate={{ opacity: 1, scale: 1 }}
                      exit={{ opacity: 0, scale: 0.95 }}
                      transition={{ duration: 0.25 }}
                    >
                      <BookCard book={book} />
                    </motion.li>
                  ))}
                </AnimatePresence>
              </motion.ul>
            )}
          </motion.div>
        ) : (
          <motion.div key="carousels" initial={{ opacity: 0 }} animate={{ opacity: 1 }} exit={{ opacity: 0 }} transition={{ duration: 0.15 }}>
            {featured.length > 0 && <BooksCarousel title="Featured Books" books={featured} />}
            {byCategory.map(([c, list]) => <BooksCarousel key={c} title={c} books={list} />)}
          </motion.div>
        )}
      </AnimatePresence>
    </MotionConfig>
  );
}
STORYNEST_EOF_3
mkdir -p "components/monetization"
cat > "components/monetization/BundleGrid.jsx" <<'STORYNEST_EOF_4'
"use client";

import BundleCard from "@/components/monetization/BundleCard";
import { useLanguage } from "@/context/LanguageContext";
import { useMonetization } from "@/context/MonetizationContext";

/** Responsive grid of bundle cards. One or two bundles are centred instead of stretched. */
export default function BundleGrid({ bundles }) {
  const { lang } = useLanguage();
  const { isBundleUnlocked, unlockBundle } = useMonetization();
  // Column count follows the number of bundles so one or two cards stay full size and centred.
  const layout =
    bundles.length === 1 ? "max-w-xs grid-cols-1" : bundles.length === 2 ? "max-w-2xl grid-cols-1 sm:grid-cols-2" : "grid-cols-1 sm:grid-cols-2 lg:grid-cols-3";

  return (
    <ul className={`mx-auto grid justify-items-center gap-6 ${layout}`}>
      {bundles.map((bundle) => (
        <li key={bundle.id} className="flex w-full justify-center">
          <BundleCard bundle={bundle} lang={lang} unlocked={isBundleUnlocked(bundle.id)} onUnlock={() => unlockBundle(bundle.id)} />
        </li>
      ))}
    </ul>
  );
}
STORYNEST_EOF_4
mkdir -p "components/monetization"
cat > "components/monetization/StoryBundlesSection.jsx" <<'STORYNEST_EOF_5'
"use client";

import Link from "next/link";
import BundleGrid from "@/components/monetization/BundleGrid";
import { useLanguage } from "@/context/LanguageContext";
import { label } from "@/lib/monetization-labels";

/** Home page strip under Featured Books. Renders nothing when there are no bundles. */
export default function StoryBundlesSection({ bundles }) {
  const { lang } = useLanguage();
  if (!bundles.length) return null;

  return (
    <section className="bg-[#FFF8F0] px-4 py-8 md:px-12 lg:px-24" aria-labelledby="story-bundles-heading">
      <div className="mb-6 flex items-center justify-between gap-4">
        <h2 id="story-bundles-heading" className="text-2xl font-bold md:text-3xl">{label(lang, "storyBundles")}</h2>
        <Link href="/bundles" className="shrink-0 whitespace-nowrap text-sm font-semibold text-primary-accent hover:text-primary-accent-hover hover:underline">
          {label(lang, "viewAllBundles")}
        </Link>
      </div>
      <BundleGrid bundles={bundles} />
    </section>
  );
}
STORYNEST_EOF_5
mkdir -p "components/monetization"
cat > "components/monetization/PlaceholderPage.jsx" <<'STORYNEST_EOF_6'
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
STORYNEST_EOF_6
mkdir -p "app/(main)/bundles"
cat > "app/(main)/bundles/page.jsx" <<'STORYNEST_EOF_7'
import BundleGrid from "@/components/monetization/BundleGrid";
import PlaceholderPage from "@/components/monetization/PlaceholderPage";
import { SHOW_MOCK_CATALOG, mockBundles } from "@/lib/mock-store";

// Placeholder until the full bundles page is built. Kept out of search results meanwhile.
export const metadata = { title: "Bundles", robots: { index: false, follow: true } };

export default function BundlesPage() {
  const bundles = SHOW_MOCK_CATALOG ? mockBundles : [];
  return (
    <PlaceholderPage titleKey="bundles">
      <p>Story bundles let you unlock a whole collection at a lower price. More are on the way.</p>
      {bundles.length > 0 && <BundleGrid bundles={bundles} />}
    </PlaceholderPage>
  );
}
STORYNEST_EOF_7
mkdir -p "app/(main)/library"
cat > "app/(main)/library/page.jsx" <<'STORYNEST_EOF_8'
import PlaceholderPage from "@/components/monetization/PlaceholderPage";

// Placeholder until the real library is built.
export const metadata = { title: "My Library", robots: { index: false, follow: false } };

export default function LibraryPage() {
  return (
    <PlaceholderPage titleKey="myLibrary">
      <p>Your unlocked stories will be collected here.</p>
    </PlaceholderPage>
  );
}
STORYNEST_EOF_8
mkdir -p "components"
cat > "components/BookCard.jsx" <<'STORYNEST_EOF_9'
"use client";

import Image from "next/image";
import Link from "next/link";
import PriceBadge from "@/components/monetization/PriceBadge";
import { useLanguage } from "@/context/LanguageContext";
import { useMonetization } from "@/context/MonetizationContext";
import { getBookMonetization } from "@/lib/mock-store";

export default function BookCard({ book }) {
  const { lang } = useLanguage();
  const { isBookUnlocked } = useMonetization();
  const { isFree, priceUsd, priceBdt } = getBookMonetization(book);

  return (
    <article className="flex h-full flex-col overflow-hidden rounded-2xl bg-white shadow-md transition hover:-translate-y-1 hover:shadow-lg">
      <Link href={`/books/${book.id}`} className="relative block aspect-[3/4] bg-secondary-accent/20">
        <Image
          src={book.image}
          alt={`Cover of ${book.title}`}
          fill
          unoptimized={book.image.endsWith(".svg")}
          sizes="(min-width: 1024px) 25vw, (min-width: 768px) 33vw, (min-width: 640px) 50vw, 100vw"
          className="object-cover"
        />
        <PriceBadge overlay isFree={isFree} unlocked={isBookUnlocked(book)} priceUsd={priceUsd} priceBdt={priceBdt} lang={lang} />
      </Link>
      <div className="flex flex-1 flex-col gap-2 p-4">
        <h3 className="font-bold">
          <Link href={`/books/${book.id}`} className="hover:text-primary-accent">{book.title}</Link>
        </h3>
        <p className="line-clamp-2 text-sm text-text-dark/75">{book.description}</p>
        <Link
          href={`/books/${book.id}/read`}
          className="mt-auto self-start rounded-full bg-primary-accent px-4 py-1.5 text-sm font-semibold text-white hover:bg-primary-accent-hover"
        >
          Read Now
        </Link>
      </div>
    </article>
  );
}
STORYNEST_EOF_9
mkdir -p "components"
cat > "components/Header.jsx" <<'STORYNEST_EOF_10'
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
STORYNEST_EOF_10
mkdir -p "components"
cat > "components/AccountMenu.jsx" <<'STORYNEST_EOF_11'
"use client";

import { useEffect, useLayoutEffect, useRef, useState } from "react";
import Link from "next/link";
import { usePathname, useRouter } from "next/navigation";
import { Lock, User } from "lucide-react";
import { useLanguage } from "@/context/LanguageContext";
import { label } from "@/lib/monetization-labels";
import { createClient } from "@/lib/supabase/client";

const menuItem =
  "block w-full px-4 py-2 text-left text-sm font-medium text-[#3D2C2E] hover:bg-[#FFD166]/20 focus:bg-[#FFD166]/20 focus:outline-none";

// Shared by the public Header and the admin nav so both always show the same account menu.
export default function AccountMenu({ signedIn = false, isAdmin = false, onSignedOut }) {
  const router = useRouter();
  const { lang } = useLanguage();
  const pathname = usePathname();
  const [open, setOpen] = useState(false);
  const [shift, setShift] = useState(0);
  const rootRef = useRef(null);
  const buttonRef = useRef(null);
  const menuRef = useRef(null);
  const restoreFocus = useRef(false);
  const openedByKeyboard = useRef(false);

  // Close on outside click or Escape.
  useEffect(() => {
    if (!open) {
      if (restoreFocus.current) {
        restoreFocus.current = false;
        buttonRef.current?.focus();
      }
      return;
    }
    const onPointerDown = (e) => {
      if (!rootRef.current?.contains(e.target)) setOpen(false);
    };
    const onKeyDown = (e) => {
      if (e.key === "Escape") {
        restoreFocus.current = true;
        setOpen(false);
      }
    };
    document.addEventListener("pointerdown", onPointerDown);
    document.addEventListener("keydown", onKeyDown);
    return () => {
      document.removeEventListener("pointerdown", onPointerDown);
      document.removeEventListener("keydown", onKeyDown);
    };
  }, [open]);

  // Close on route change.
  useEffect(() => {
    setOpen(false);
  }, [pathname]);

  // Keep the popover inside the viewport on narrow screens.
  useLayoutEffect(() => {
    if (!open) {
      setShift(0);
      return;
    }
    const r = menuRef.current?.getBoundingClientRect();
    if (!r) return;
    const margin = 8;
    if (r.left < margin) setShift(margin - r.left);
    else if (r.right > window.innerWidth - margin) setShift(window.innerWidth - margin - r.right);
  }, [open]);

  // Opened from the keyboard: move focus to the first item.
  useEffect(() => {
    if (open && openedByKeyboard.current) {
      openedByKeyboard.current = false;
      menuRef.current?.querySelector('[role="menuitem"]')?.focus();
    }
  }, [open]);

  const onMenuKeyDown = (e) => {
    const items = Array.from(menuRef.current?.querySelectorAll('[role="menuitem"]') ?? []);
    const i = items.indexOf(document.activeElement);
    if (e.key === "ArrowDown") items[(i + 1) % items.length]?.focus();
    else if (e.key === "ArrowUp") items[(i - 1 + items.length) % items.length]?.focus();
    else if (e.key === "Home") items[0]?.focus();
    else if (e.key === "End") items[items.length - 1]?.focus();
    else if (e.key === "Tab") setOpen(false);
    else return;
    if (e.key !== "Tab") e.preventDefault();
  };

  const signOut = async () => {
    setOpen(false);
    await createClient().auth.signOut();
    onSignedOut?.();
    router.push("/");
    router.refresh();
  };

  const close = () => setOpen(false);

  return (
    <div ref={rootRef} className="relative">
      <button
        ref={buttonRef}
        type="button"
        aria-label="Account menu"
        aria-haspopup="menu"
        aria-expanded={open}
        onClick={(e) => {
          openedByKeyboard.current = e.detail === 0 && !open;
          setOpen((v) => !v);
        }}
        onKeyDown={(e) => {
          if (e.key === "ArrowDown" && !open) {
            e.preventDefault();
            openedByKeyboard.current = true;
            setOpen(true);
          }
        }}
        className="flex h-9 w-9 items-center justify-center rounded-full border border-[#3D2C2E]/15 bg-white text-[#3D2C2E] transition-colors hover:bg-[#FFD166]/20"
      >
        <User size={18} aria-hidden="true" />
      </button>

      {open && (
        <div
          ref={menuRef}
          role="menu"
          aria-label="Account"
          onKeyDown={onMenuKeyDown}
          style={shift ? { transform: `translateX(${shift}px)` } : undefined}
          className="absolute right-0 z-50 mt-2 w-52 max-w-[calc(100vw-1rem)] overflow-hidden rounded-2xl border border-[#3D2C2E]/10 bg-white py-2 shadow-lg"
        >
          <Link href="/library" role="menuitem" onClick={close} className={`${menuItem} flex items-center justify-between gap-2`}>
            {label(lang, "myLibrary")}
            {!signedIn && <Lock size={14} className="shrink-0 text-[#3D2C2E]/50" aria-label="Sign in required" />}
          </Link>
          <Link href="/favorites" role="menuitem" onClick={close} className={menuItem}>
            {label(lang, "favorites")}
          </Link>
          {signedIn && isAdmin && (
            <Link href="/admin" role="menuitem" onClick={close} className={menuItem}>
              {label(lang, "adminDashboard")}
            </Link>
          )}
          <div role="separator" className="my-1.5 border-t border-[#3D2C2E]/10" />
          {signedIn ? (
            <button type="button" role="menuitem" onClick={signOut} className={`${menuItem} text-[#D64545] hover:bg-red-50/70 focus:bg-red-50/70`}>
              {label(lang, "signOut")}
            </button>
          ) : (
            <>
              <Link href="/sign-in" role="menuitem" onClick={close} className={menuItem}>
                {label(lang, "signIn")}
              </Link>
              <Link href="/sign-up" role="menuitem" onClick={close} className={menuItem}>
                {label(lang, "signUp")}
              </Link>
            </>
          )}
        </div>
      )}
    </div>
  );
}
STORYNEST_EOF_11
mkdir -p "components/monetization"
cat > "components/monetization/PriceBadge.jsx" <<'STORYNEST_EOF_12'
import { Check, Lock } from "lucide-react";
import { label } from "@/lib/monetization-labels";
import { formatPrice } from "@/lib/mock-store";

const base = "inline-flex shrink-0 items-center gap-1 whitespace-nowrap rounded-full px-2.5 py-1 text-xs font-bold leading-normal";

/**
 * Price pill for book covers and cards.
 * Free books show "Free"; paid books show "Unlocked" once owned, otherwise a lock and the price.
 * Pass `overlay` to pin it to the top-left of a `relative` cover.
 *
 * @param {{ isFree?: boolean, unlocked?: boolean, priceUsd?: number, priceBdt?: number, lang?: "en" | "bn", overlay?: boolean, className?: string }} props
 */
export default function PriceBadge({ isFree = false, unlocked = false, priceUsd = 0, priceBdt = 0, lang = "en", overlay = false, className = "" }) {
  const position = overlay ? "absolute left-3 top-3 z-10 shadow-sm" : "";
  const cls = `${base} ${position} ${className}`;

  if (isFree) return <span className={`${cls} bg-[#06D6A0] text-white`}>{label(lang, "free")}</span>;

  if (unlocked) {
    return (
      <span className={`${cls} border border-[#06D6A0] bg-[#FFF8F0] text-[#06A67A]`}>
        <Check size={12} strokeWidth={3} aria-hidden="true" />
        {label(lang, "unlocked")}
      </span>
    );
  }

  return (
    <span className={`${cls} bg-[#FFD166] text-[#3D2C2E]`}>
      <Lock size={12} strokeWidth={2.5} aria-hidden="true" />
      {formatPrice(priceUsd, priceBdt, lang)}
    </span>
  );
}
STORYNEST_EOF_12
mkdir -p "lib"
cat > "lib/mock-store.js" <<'STORYNEST_EOF_13'
// Mock monetization data and helpers (Phase 1). Pure module: safe to import from server and client code.
// The React context that stores "purchases" lives in context/MonetizationContext.jsx.

/**
 * @typedef {Object} Monetization
 * @property {boolean} isFree
 * @property {number} priceUsd
 * @property {number} priceBdt
 * @property {number} previewPages  Pages readable before the paywall.
 */

/**
 * A book as used by the UI (see lib/books.js toBook) plus the monetization fields.
 * @typedef {Object} Book
 * @property {number} id  books.id is a bigint in Supabase.
 * @property {string} title
 * @property {string} author
 * @property {string} category
 * @property {number} ageLevel
 * @property {string} description
 * @property {string} image
 * @property {boolean} isFree
 * @property {number} priceUsd
 * @property {number} priceBdt
 * @property {number} previewPages
 */

/**
 * @typedef {Object} Bundle
 * @property {string} id
 * @property {string} slug
 * @property {string} title
 * @property {string} titleBn
 * @property {string} description
 * @property {string} descriptionBn
 * @property {string} coverUrl
 * @property {number} ageLevel  1 to 5
 * @property {number} priceUsd
 * @property {number} priceBdt
 * @property {number[]} bookIds
 */

/** @typedef {"en" | "bn"} Lang */

export const DEFAULT_PREVIEW_PAGES = 2;

/** @type {Monetization} What an existing Supabase book gets when it has no monetization fields. */
export const DEFAULT_MONETIZATION = { isFree: true, priceUsd: 0, priceBdt: 0, previewPages: DEFAULT_PREVIEW_PAGES };

const COVER = "/images/mock/animal-stories.svg";
const mock = (id, title, author, isFree, priceUsd, priceBdt) => ({
  id,
  title,
  author,
  category: "Animals",
  ageLevel: 2,
  description: `${title}: a gentle animal tale for bedtime.`,
  image: COVER,
  isFree,
  priceUsd,
  priceBdt,
  previewPages: DEFAULT_PREVIEW_PAGES,
});

// Ids start at 9001 so they can't collide with real rows in the books table.
/** @type {Book[]} 2 free + 4 paid */
export const mockBooks = [
  mock(9001, "Fox and the Moon", "Mira Hale", true, 0, 0),
  mock(9002, "The Sleepy Bear", "Mira Hale", true, 0, 0),
  mock(9003, "Bunny's Big Garden", "Tom Reyes", false, 2.99, 199),
  mock(9004, "Owl Learns to Share", "Tom Reyes", false, 3.49, 229),
  mock(9005, "The Brave Little Otter", "Anika Rahman", false, 3.99, 249),
  mock(9006, "Hedgehog's Winter Party", "Anika Rahman", false, 4.49, 299),
];

// Paid books: $14.96 / ৳976. Bundle at 65% of that = $9.72 / ৳634, i.e. 35% off.
/** @type {Bundle[]} */
export const mockBundles = [
  {
    id: "bundle-animal-stories",
    slug: "animal-stories",
    title: "Animal Stories",
    titleBn: "পশুপাখির গল্প",
    description: "Six cozy tales about foxes, bears, bunnies and friends. Two to start with, four to unlock.",
    descriptionBn: "শিয়াল, ভালুক, খরগোশ আর বন্ধুদের নিয়ে ছয়টি আরামদায়ক গল্প।",
    coverUrl: COVER,
    ageLevel: 2,
    priceUsd: 9.72,
    priceBdt: 634,
    bookIds: mockBooks.map((b) => b.id),
  },
];

const mockBooksById = new Map(mockBooks.map((b) => [b.id, b]));

/** Monetization fields for a book. Uses the book's own fields, then the mock catalog, then the free default. */
export function getBookMonetization(bookOrId) {
  const book = typeof bookOrId === "object" && bookOrId !== null ? bookOrId : { id: bookOrId };
  const source = typeof book.isFree === "boolean" ? book : (mockBooksById.get(book.id) ?? DEFAULT_MONETIZATION);
  return {
    isFree: source.isFree,
    priceUsd: source.priceUsd ?? 0,
    priceBdt: source.priceBdt ?? 0,
    previewPages: source.previewPages ?? DEFAULT_PREVIEW_PAGES,
  };
}

/** Returns the book with monetization fields filled in (existing Supabase books become free). */
export function withMonetization(book) {
  return { ...book, ...getBookMonetization(book) };
}

export const getBundleBooks = (bundle) => bundle.bookIds.map((id) => mockBooksById.get(id)).filter(Boolean);

const BN_DIGITS = "০১২৩৪৫৬৭৮৯";
export const toBengaliDigits = (value) => String(value).replace(/\d/g, (d) => BN_DIGITS[d]);

/** English: "$2.99". Bengali: "৳১৯৯" (Bengali digits). */
export function formatPrice(priceUsd, priceBdt, lang = "en") {
  if (lang === "bn") return `৳${toBengaliDigits(Math.round(priceBdt).toLocaleString("en-US"))}`;
  return `$${Number(priceUsd).toFixed(2)}`;
}

/** Whole-number percent saved by paying `bundlePrice` instead of `separatePrice`. */
export function savingsPercent(bundlePrice, separatePrice) {
  if (!(separatePrice > 0) || bundlePrice >= separatePrice) return 0;
  return Math.round((1 - bundlePrice / separatePrice) * 100);
}

/** Counts and the dynamic saving for a bundle: bundle price vs buying its paid books one by one. */
export function getBundleStats(bundle) {
  const books = getBundleBooks(bundle);
  const paid = books.filter((b) => !b.isFree);
  return {
    freeCount: books.length - paid.length,
    paidCount: paid.length,
    separatePriceUsd: paid.reduce((s, b) => s + b.priceUsd, 0),
    separatePriceBdt: paid.reduce((s, b) => s + b.priceBdt, 0),
    savingsPercent: savingsPercent(bundle.priceUsd, paid.reduce((s, b) => s + b.priceUsd, 0)),
  };
}

/**
 * The mock catalog (ids 9001+) is shown next to real books in development.
 * In production it stays hidden unless NEXT_PUBLIC_SHOW_MOCK_CATALOG=true.
 */
export const SHOW_MOCK_CATALOG = process.env.NODE_ENV !== "production" || process.env.NEXT_PUBLIC_SHOW_MOCK_CATALOG === "true";

export const ACCESS_FILTERS = ["all", "free", "paid", "bundle"];

export const isBookInBundle = (bookId) => mockBundles.some((b) => b.bookIds.includes(bookId));

/** Does the book pass the access filter ("all" | "free" | "paid" | "bundle")? */
export function matchesAccess(book, access) {
  if (access === "free") return getBookMonetization(book).isFree;
  if (access === "paid") return !getBookMonetization(book).isFree;
  if (access === "bundle") return isBookInBundle(book.id);
  return true;
}

/** Mock books that match the same ?q= / category / age filters as the database query. */
export function filterMockBooks({ q = "", category = "", age = "" } = {}) {
  const term = q.trim().toLowerCase();
  return mockBooks.filter(
    (b) =>
      (!category || b.category === category) &&
      (!age || String(b.ageLevel) === String(age)) &&
      (!term || [b.title, b.author, b.category, b.description].some((v) => v.toLowerCase().includes(term))),
  );
}
STORYNEST_EOF_13
mkdir -p "lib"
cat > "lib/monetization-labels.js" <<'STORYNEST_EOF_14'
import { toBengaliDigits } from "@/lib/mock-store";

// No central i18n dictionary exists yet, so the monetization strings live here.
export const monetizationLabels = {
  en: {
    free: "Free",
    unlocked: "Unlocked",
    preview: "Preview",
    unlockBundle: "Unlock Bundle",
    save: "Save",
    myLibrary: "My Library",
    bundles: "Bundles",
    paid: "Paid",
    paywallHeadline: "Unlock the rest of this story",
    paywallSubtext: "You've reached the end of the free preview.",
    // Navigation and account menu
    home: "Home",
    books: "Books",
    about: "About",
    admin: "Admin",
    favorites: "Favorites",
    adminDashboard: "Admin Dashboard",
    signIn: "Sign In",
    signUp: "Sign Up",
    signOut: "Sign Out",
    // Discovery
    storyBundles: "Story Bundles",
    viewAllBundles: "View All Bundles",
    all: "All",
    inBundle: "In a Bundle",
    accessFilter: "Access",
    comingSoon: "Coming soon",
  },
  bn: {
    free: "ফ্রি",
    unlocked: "আনলক করা",
    preview: "প্রিভিউ",
    unlockBundle: "বান্ডেল আনলক করুন",
    save: "সাশ্রয়",
    myLibrary: "আমার লাইব্রেরি",
    bundles: "বান্ডেলসমূহ",
    paid: "পেইড",
    paywallHeadline: "পুরো গল্পটি আনলক করুন",
    paywallSubtext: "ফ্রি প্রিভিউ শেষ হয়েছে। পুরো গল্প পড়তে আনলক করুন।",
    home: "হোম",
    books: "বই",
    about: "আমাদের সম্পর্কে",
    admin: "অ্যাডমিন",
    favorites: "প্রিয় বই",
    adminDashboard: "অ্যাডমিন ড্যাশবোর্ড",
    signIn: "সাইন ইন",
    signUp: "সাইন আপ",
    signOut: "সাইন আউট",
    storyBundles: "গল্পের বান্ডেল",
    viewAllBundles: "সব বান্ডেল দেখুন",
    all: "সব",
    inBundle: "বান্ডেলে আছে",
    accessFilter: "অ্যাক্সেস",
    comingSoon: "শীঘ্রই আসছে",
  },
};

/** Look up a label; falls back to English for an unknown language or key. */
export const label = (lang, key) => monetizationLabels[lang]?.[key] ?? monetizationLabels.en[key];

/** Numbers in Bengali digits when the language is Bengali. */
export const localizeNumber = (n, lang) => (lang === "bn" ? toBengaliDigits(n) : String(n));
STORYNEST_EOF_14
mkdir -p "app/(main)/books"
cat > "app/(main)/books/page.jsx" <<'STORYNEST_EOF_15'
import Link from "next/link";
import BooksResults from "@/components/BooksResults";
import Notice from "@/components/Notice";
import AccessPills from "@/components/monetization/AccessPills";
import { getBooks } from "@/lib/books";
import { AGE_LEVELS, CATEGORIES } from "@/lib/constants";
import { SHOW_MOCK_CATALOG, filterMockBooks, withMonetization } from "@/lib/mock-store";

const first = (v) => String(Array.isArray(v) ? v[0] : (v ?? "")).trim();

export async function generateMetadata({ searchParams }) {
  const sp = await searchParams;
  return {
    title: "Books",
    alternates: { canonical: "/books" },
    // Search result pages shouldn't be indexed, but their links can still be followed.
    ...(first(sp.q) && { robots: { index: false, follow: true } }),
  };
}
const field = "rounded-full border border-muted-gray/50 bg-white px-3 py-2 text-sm";

export default async function BooksPage({ searchParams }) {
  const sp = await searchParams;
  const q = first(sp.q);
  const category = first(sp.category);
  const age = first(sp.age);
  const filtered = Boolean(q || category || age);

  const { books: dbBooks, error } = await getBooks({ q, category, age });
  const { books: all } = filtered ? await getBooks() : { books: dbBooks };
  const categories = [...new Set([...CATEGORIES, ...all.map((b) => b.category)])];
  // Books without monetization fields come back as free. The mock catalog only shows in development (see lib/mock-store.js).
  const books = [...dbBooks, ...(SHOW_MOCK_CATALOG ? filterMockBooks({ q, category, age }) : [])].map(withMonetization);

  return (
    <div className="px-0 py-8">
      <h1 className="sr-only">Books</h1>
      <form method="get" role="search" className="flex flex-wrap items-center gap-3 px-4 md:px-12 lg:px-24">
        <input name="q" type="search" defaultValue={q} placeholder="Search books..." aria-label="Search books" className={`${field} min-w-48 flex-1`} />
        <select name="category" defaultValue={category} aria-label="Category" className={field}>
          <option value="">All categories</option>
          {categories.map((c) => <option key={c}>{c}</option>)}
        </select>
        <select name="age" defaultValue={age} aria-label="Age level" className={field}>
          <option value="">All ages</option>
          {Object.entries(AGE_LEVELS).map(([n, l]) => <option key={n} value={n}>Level {n}: {l.name} ({l.ages})</option>)}
        </select>
        <button type="submit" className="rounded-full bg-primary-accent px-5 py-2 text-sm font-semibold text-white hover:bg-primary-accent-hover">Filter</button>
        {filtered && <Link href="/books" className="text-sm font-semibold text-primary-accent underline">Clear</Link>}
        <AccessPills />
      </form>

      {error && <Notice>Couldn&apos;t load books: {error}</Notice>}

      {!error && books.length === 0 ? (
        <p className="px-4 py-16 text-center text-lg">
          {filtered ? "No books matched. Try different words or filters." : "No books yet. Check back soon!"}
        </p>
      ) : (
        <BooksResults books={books} filtered={filtered} />
      )}
    </div>
  );
}
STORYNEST_EOF_15
mkdir -p "app/(main)"
cat > "app/(main)/page.jsx" <<'STORYNEST_EOF_16'
import HeroSection from "@/components/HeroSection";
import ExploreAgeLevels from "@/components/ExploreAgeLevels";
import BooksCarousel from "@/components/BooksCarousel";
import WhyStorynest from "@/components/WhyStorynest";
import Notice from "@/components/Notice";
import StoryBundlesSection from "@/components/monetization/StoryBundlesSection";
import { getFeaturedBooks } from "@/lib/books";
import { SHOW_MOCK_CATALOG, mockBundles } from "@/lib/mock-store";

export default async function HomePage() {
  const { books, error } = await getFeaturedBooks();
  return (
    <>
      <HeroSection />
      <ExploreAgeLevels />
      {error && <Notice>Couldn&apos;t load books: {error}</Notice>}
      {books.length > 0 && <BooksCarousel title="Featured Books" books={books} />}
      <StoryBundlesSection bundles={SHOW_MOCK_CATALOG ? mockBundles : []} />
      <WhyStorynest />
    </>
  );
}
STORYNEST_EOF_16
mkdir -p "app/(main)"
cat > "app/(main)/layout.jsx" <<'STORYNEST_EOF_17'
export const dynamic = "force-dynamic";

import Header from "@/components/Header";
import Footer from "@/components/Footer";
import { FavoritesProvider } from "@/context/FavoritesContext";
import { LanguageProvider } from "@/context/LanguageContext";
import { MonetizationProvider } from "@/context/MonetizationContext";
import { isAdminUser } from "@/lib/admin";
import { isSupabaseConfigured } from "@/lib/supabase/config";
import { createClient } from "@/lib/supabase/server";

export default async function MainLayout({ children }) {
  let user = null;
  if (isSupabaseConfigured) {
    const supabase = await createClient();
    user = (await supabase.auth.getUser()).data.user;
  }

  return (
    <LanguageProvider>
      <MonetizationProvider>
        <FavoritesProvider>
          <div className="flex min-h-screen flex-col">
            <Header signedIn={Boolean(user)} isAdmin={isAdminUser(user)} />
            <main className="flex-1">{children}</main>
            <Footer />
          </div>
        </FavoritesProvider>
      </MonetizationProvider>
    </LanguageProvider>
  );
}
STORYNEST_EOF_17
if ! grep -q "no-scrollbar" app/globals.css; then
cat >> app/globals.css <<'STORYNEST_EOF_CSS'

/* Hide the scrollbar on horizontally scrolling rows (e.g. filter pills). */
@utility no-scrollbar {
  scrollbar-width: none;
  &::-webkit-scrollbar {
    display: none;
  }
}
STORYNEST_EOF_CSS
fi
echo "Done: 8 files created, 9 files replaced, globals.css updated. Restart npm run dev."
