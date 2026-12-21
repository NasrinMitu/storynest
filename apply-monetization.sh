#!/usr/bin/env bash
# Phase 1 monetization atoms. Run from the repo root (next to package.json): bash apply-monetization.sh
set -e
[ -f package.json ] || { echo "Run this from the repo root (next to package.json)."; exit 1; }
mkdir -p "lib"
cat > "lib/mock-store.js" <<'STORYNEST_EOF_1'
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
STORYNEST_EOF_1
mkdir -p "lib"
cat > "lib/monetization-labels.js" <<'STORYNEST_EOF_2'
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
  },
};

/** Look up a label; falls back to English for an unknown language or key. */
export const label = (lang, key) => monetizationLabels[lang]?.[key] ?? monetizationLabels.en[key];

/** Numbers in Bengali digits when the language is Bengali. */
export const localizeNumber = (n, lang) => (lang === "bn" ? toBengaliDigits(n) : String(n));
STORYNEST_EOF_2
mkdir -p "context"
cat > "context/MonetizationContext.jsx" <<'STORYNEST_EOF_3'
"use client";

import { createContext, useCallback, useContext, useEffect, useMemo, useState } from "react";
import { getBookMonetization, mockBundles } from "@/lib/mock-store";

const STORAGE_KEY = "storynest-mock-purchases";
const MonetizationContext = createContext(null);

function readStorage() {
  try {
    const saved = JSON.parse(window.localStorage.getItem(STORAGE_KEY));
    return {
      books: Array.isArray(saved?.books) ? saved.books : [],
      bundles: Array.isArray(saved?.bundles) ? saved.bundles : [],
    };
  } catch {
    return { books: [], bundles: [] };
  }
}

const add = (list, id) => (list.includes(id) ? list : [...list, id]);
const remove = (list, id) => list.filter((x) => x !== id);

/** Mock purchases kept in localStorage. Nothing is charged; this is for building and testing the paywall UI. */
export function MonetizationProvider({ children, bundles = mockBundles }) {
  const [unlockedBookIds, setBooks] = useState([]);
  const [unlockedBundleIds, setBundles] = useState([]);
  const [ready, setReady] = useState(false);

  // Read after mount so server and client render the same HTML.
  useEffect(() => {
    const saved = readStorage();
    setBooks(saved.books);
    setBundles(saved.bundles);
    setReady(true);
    const sync = (e) => {
      if (e.key !== STORAGE_KEY) return;
      const next = readStorage();
      setBooks(next.books);
      setBundles(next.bundles);
    };
    window.addEventListener("storage", sync);
    return () => window.removeEventListener("storage", sync);
  }, []);

  // Save only after the first read, so the empty initial state never overwrites saved purchases.
  useEffect(() => {
    if (!ready) return;
    try {
      window.localStorage.setItem(STORAGE_KEY, JSON.stringify({ books: unlockedBookIds, bundles: unlockedBundleIds }));
    } catch {
      // Storage can be blocked; purchases then last for this visit only.
    }
  }, [ready, unlockedBookIds, unlockedBundleIds]);

  // Free, unlocked on its own, or part of an unlocked bundle. Accepts a book id, or a book object that has monetization fields.
  const isBookUnlocked = useCallback(
    (bookOrId) => {
      const id = typeof bookOrId === "object" && bookOrId !== null ? bookOrId.id : bookOrId;
      if (getBookMonetization(bookOrId).isFree) return true;
      if (unlockedBookIds.includes(id)) return true;
      return bundles.some((b) => unlockedBundleIds.includes(b.id) && b.bookIds.includes(id));
    },
    [unlockedBookIds, unlockedBundleIds, bundles],
  );

  const value = useMemo(
    () => ({
      unlockedBookIds,
      unlockedBundleIds,
      ready,
      isBookUnlocked,
      isBundleUnlocked: (bundleId) => unlockedBundleIds.includes(bundleId),
      unlockBook: (id) => setBooks((l) => add(l, id)),
      lockBook: (id) => setBooks((l) => remove(l, id)),
      toggleBookUnlock: (id) => setBooks((l) => (l.includes(id) ? remove(l, id) : add(l, id))),
      // Unlocking a bundle unlocks every book in it (see isBookUnlocked); locking it takes that access away again.
      unlockBundle: (id) => setBundles((l) => add(l, id)),
      lockBundle: (id) => setBundles((l) => remove(l, id)),
      resetMockPurchases: () => {
        setBooks([]);
        setBundles([]);
      },
    }),
    [unlockedBookIds, unlockedBundleIds, ready, isBookUnlocked],
  );

  return <MonetizationContext.Provider value={value}>{children}</MonetizationContext.Provider>;
}

export function useMonetization() {
  const context = useContext(MonetizationContext);
  if (!context) throw new Error("useMonetization must be used inside MonetizationProvider");
  return context;
}
STORYNEST_EOF_3
mkdir -p "components/monetization"
cat > "components/monetization/PriceBadge.jsx" <<'STORYNEST_EOF_4'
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
  const position = overlay ? "absolute left-2 top-2 z-10 shadow-sm" : "";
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
STORYNEST_EOF_4
mkdir -p "components/monetization"
cat > "components/monetization/BundleSummaryPill.jsx" <<'STORYNEST_EOF_5'
import { label, localizeNumber } from "@/lib/monetization-labels";

/**
 * "2 Free • 4 Paid" chip with a coral "Save 35%" pill next to it.
 *
 * @param {{ freeCount: number, paidCount: number, savingsPercent?: number, lang?: "en" | "bn", className?: string }} props
 */
export default function BundleSummaryPill({ freeCount, paidCount, savingsPercent = 0, lang = "en", className = "" }) {
  const n = (v) => localizeNumber(v, lang);
  return (
    <div className={`flex flex-wrap items-center gap-1.5 ${className}`}>
      <span className="inline-flex shrink-0 items-center whitespace-nowrap rounded-full border border-[#3D2C2E]/15 bg-white px-2.5 py-1 text-xs font-semibold leading-normal text-[#3D2C2E]">
        {n(freeCount)} {label(lang, "free")} • {n(paidCount)} {label(lang, "paid")}
      </span>
      {savingsPercent > 0 && (
        <span className="inline-flex shrink-0 items-center whitespace-nowrap rounded-full bg-[#FF6B6B] px-2.5 py-1 text-xs font-bold leading-normal text-white">
          {label(lang, "save")} {n(savingsPercent)}%
        </span>
      )}
    </div>
  );
}
STORYNEST_EOF_5
mkdir -p "components/monetization"
cat > "components/monetization/BundleCard.jsx" <<'STORYNEST_EOF_6'
import Image from "next/image";
import { Check } from "lucide-react";
import BundleSummaryPill from "@/components/monetization/BundleSummaryPill";
import { AGE_LEVELS } from "@/lib/constants";
import { formatPrice, getBundleStats, toBengaliDigits } from "@/lib/mock-store";
import { label } from "@/lib/monetization-labels";

/**
 * 4:5 cover card for a bundle, with age tag, localized title, summary pills and a price button.
 * The button calls `onUnlock`; once `unlocked` it turns into a green, disabled "Unlocked" state.
 *
 * @param {{ bundle: import("@/lib/mock-store").Bundle, lang?: "en" | "bn", unlocked?: boolean, onUnlock?: () => void, className?: string }} props
 */
export default function BundleCard({ bundle, lang = "en", unlocked = false, onUnlock, className = "" }) {
  const stats = getBundleStats(bundle);
  const ages = AGE_LEVELS[bundle.ageLevel]?.ages.replace("-", "–");
  const title = lang === "bn" ? bundle.titleBn : bundle.title;

  return (
    <article className={`flex w-full max-w-xs flex-col overflow-hidden rounded-2xl border border-[#3D2C2E]/10 bg-white text-[#3D2C2E] shadow-md ${className}`}>
      <div className="relative aspect-[4/5] w-full bg-[#FFF8F0]">
        {/* The mock cover is an SVG, which next/image can't optimize. */}
        <Image src={bundle.coverUrl} alt="" fill unoptimized sizes="320px" className="object-cover" />
      </div>
      <div className="flex flex-1 flex-col gap-3 bg-[#FFF8F0] p-4">
        {ages && (
          <span className="w-fit shrink-0 whitespace-nowrap rounded-full bg-[#FFD166]/40 px-2.5 py-1 text-xs font-bold leading-normal">
            {lang === "bn" ? "বয়স" : "Ages"} {lang === "bn" ? toBengaliDigits(ages) : ages}
          </span>
        )}
        <h3 className="text-lg font-bold leading-snug">{title}</h3>
        <BundleSummaryPill freeCount={stats.freeCount} paidCount={stats.paidCount} savingsPercent={stats.savingsPercent} lang={lang} />
        {unlocked ? (
          <button type="button" disabled className="mt-auto inline-flex w-full items-center justify-center gap-1.5 whitespace-nowrap rounded-full bg-[#06D6A0] px-4 py-2.5 text-sm font-bold leading-normal text-white">
            <Check size={16} strokeWidth={3} aria-hidden="true" />
            {label(lang, "unlocked")}
          </button>
        ) : (
          <button
            type="button"
            onClick={onUnlock}
            className="mt-auto inline-flex w-full items-center justify-center whitespace-nowrap rounded-full bg-[#FF6B6B] px-4 py-2.5 text-sm font-bold leading-normal text-white transition-colors hover:bg-[#E05252]"
          >
            {label(lang, "unlockBundle")} · {formatPrice(bundle.priceUsd, bundle.priceBdt, lang)}
          </button>
        )}
      </div>
    </article>
  );
}
STORYNEST_EOF_6
mkdir -p "app/dev/monetization"
cat > "app/dev/monetization/layout.jsx" <<'STORYNEST_EOF_7'
import { MonetizationProvider } from "@/context/MonetizationContext";

// Temporary developer route: no nav link, never indexed.
export const metadata = { title: "Monetization demo", robots: { index: false, follow: false } };

export default function DevMonetizationLayout({ children }) {
  return <MonetizationProvider>{children}</MonetizationProvider>;
}
STORYNEST_EOF_7
mkdir -p "app/dev/monetization"
cat > "app/dev/monetization/page.jsx" <<'STORYNEST_EOF_8'
"use client";

import { useState } from "react";
import Image from "next/image";
import BundleCard from "@/components/monetization/BundleCard";
import BundleSummaryPill from "@/components/monetization/BundleSummaryPill";
import PriceBadge from "@/components/monetization/PriceBadge";
import { useMonetization } from "@/context/MonetizationContext";
import { formatPrice, getBundleStats, mockBooks, mockBundles } from "@/lib/mock-store";
import { label } from "@/lib/monetization-labels";

const bundle = mockBundles[0];
const btn = "rounded-full border border-[#3D2C2E]/20 bg-white px-4 py-2 text-sm font-semibold hover:bg-[#FFD166]/20";

function Cover({ src, children }) {
  return (
    <div className="relative aspect-[3/4] w-32 shrink-0 overflow-hidden rounded-xl bg-[#FFF8F0] shadow">
      <Image src={src} alt="" fill unoptimized sizes="128px" className="object-cover" />
      {children}
    </div>
  );
}

export default function MonetizationDemoPage() {
  const [lang, setLang] = useState("en");
  const m = useMonetization();
  const stats = getBundleStats(bundle);
  const paid = mockBooks.find((b) => !b.isFree);

  return (
    <div className="min-h-screen bg-[#FFF8F0] px-4 py-8 text-[#3D2C2E]">
      <div className="mx-auto max-w-4xl space-y-10">
        <header className="flex flex-wrap items-center justify-between gap-3">
          <h1 className="text-2xl font-extrabold">Monetization atoms (dev only)</h1>
          <div role="group" aria-label="Language" className="inline-flex rounded-full border border-[#3D2C2E]/15 bg-white p-1 text-sm font-semibold">
            {[["en", "English"], ["bn", "বাংলা"]].map(([code, name]) => (
              <button key={code} type="button" aria-pressed={lang === code} onClick={() => setLang(code)}
                className={`rounded-full px-4 py-1 ${lang === code ? "bg-[#FF6B6B] text-white" : "hover:bg-[#FFD166]/20"}`}>
                {name}
              </button>
            ))}
          </div>
        </header>

        <section className="space-y-4">
          <h2 className="text-lg font-bold">PriceBadge</h2>
          <div className="flex flex-wrap gap-4">
            <Cover src={paid.image}><PriceBadge overlay isFree lang={lang} /></Cover>
            <Cover src={paid.image}><PriceBadge overlay unlocked priceUsd={paid.priceUsd} priceBdt={paid.priceBdt} lang={lang} /></Cover>
            <Cover src={paid.image}><PriceBadge overlay priceUsd={paid.priceUsd} priceBdt={paid.priceBdt} lang={lang} /></Cover>
            <div className="flex flex-col items-start justify-center gap-2" data-testid="inline-badges">
              <PriceBadge isFree lang={lang} />
              <PriceBadge unlocked priceUsd={paid.priceUsd} priceBdt={paid.priceBdt} lang={lang} />
              <PriceBadge priceUsd={paid.priceUsd} priceBdt={paid.priceBdt} lang={lang} />
              <PriceBadge priceUsd={1234.5} priceBdt={1299} lang={lang} />
            </div>
          </div>
        </section>

        <section className="space-y-3">
          <h2 className="text-lg font-bold">BundleSummaryPill</h2>
          <BundleSummaryPill freeCount={stats.freeCount} paidCount={stats.paidCount} savingsPercent={stats.savingsPercent} lang="en" />
          <BundleSummaryPill freeCount={stats.freeCount} paidCount={stats.paidCount} savingsPercent={stats.savingsPercent} lang="bn" />
          <p className="text-sm text-[#3D2C2E]/70">
            Paid books separately {formatPrice(stats.separatePriceUsd, stats.separatePriceBdt, lang)} vs bundle {formatPrice(bundle.priceUsd, bundle.priceBdt, lang)} = {stats.savingsPercent}% saved.
          </p>
        </section>

        <section className="space-y-4">
          <h2 className="text-lg font-bold">BundleCard</h2>
          <div className="flex flex-wrap items-start gap-6">
            <BundleCard bundle={bundle} lang={lang} unlocked={m.isBundleUnlocked(bundle.id)} onUnlock={() => m.unlockBundle(bundle.id)} />
            <div className="space-y-3">
              <div className="flex flex-wrap gap-2">
                <button type="button" className={btn} onClick={() => (m.isBundleUnlocked(bundle.id) ? m.lockBundle(bundle.id) : m.unlockBundle(bundle.id))}>Toggle bundle unlock</button>
                <button type="button" className={btn} onClick={m.resetMockPurchases}>Reset mock purchases</button>
              </div>
              <ul className="space-y-1.5 text-sm" aria-label="Books in bundle">
                {mockBooks.map((b) => (
                  <li key={b.id} className="flex items-center gap-2">
                    <PriceBadge isFree={b.isFree} unlocked={m.isBookUnlocked(b.id)} priceUsd={b.priceUsd} priceBdt={b.priceBdt} lang={lang} />
                    <span>{b.title}</span>
                    {!b.isFree && (
                      <button type="button" className="text-xs font-semibold text-[#FF6B6B] underline" onClick={() => m.toggleBookUnlock(b.id)}>toggle</button>
                    )}
                  </li>
                ))}
              </ul>
              <p className="text-xs text-[#3D2C2E]/70">Direct unlocks: [{m.unlockedBookIds.join(", ")}] · Bundles: [{m.unlockedBundleIds.join(", ")}] · {label(lang, "preview")}: {paid.previewPages}</p>
            </div>
          </div>
        </section>
      </div>
    </div>
  );
}
STORYNEST_EOF_8
mkdir -p "public/images/mock"
cat > "public/images/mock/animal-stories.svg" <<'STORYNEST_EOF_9'
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 400 500" role="img" aria-label="Watercolor meadow with a fox, a bear and a bunny">
  <defs>
    <linearGradient id="sky" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#FFE9C7"/><stop offset="1" stop-color="#FFF8F0"/></linearGradient>
    <filter id="soft"><feGaussianBlur stdDeviation="1.2"/></filter>
  </defs>
  <rect width="400" height="500" fill="url(#sky)"/>
  <circle cx="310" cy="95" r="44" fill="#FFD166" opacity=".85" filter="url(#soft)"/>
  <path d="M0 330 Q110 270 220 320 T400 300 V500 H0Z" fill="#9FE3C8" opacity=".9"/>
  <path d="M0 390 Q140 335 260 385 T400 370 V500 H0Z" fill="#06D6A0" opacity=".55"/>
  <g filter="url(#soft)" opacity=".95">
    <ellipse cx="110" cy="360" rx="42" ry="34" fill="#F4A259"/><circle cx="110" cy="318" r="26" fill="#F4A259"/>
    <path d="M90 300 L96 272 L110 296Z M130 300 L124 272 L110 296Z" fill="#F4A259"/><circle cx="102" cy="318" r="3" fill="#3D2C2E"/><circle cx="118" cy="318" r="3" fill="#3D2C2E"/>
    <ellipse cx="215" cy="385" rx="52" ry="42" fill="#B08968"/><circle cx="215" cy="335" r="32" fill="#B08968"/>
    <circle cx="192" cy="311" r="11" fill="#B08968"/><circle cx="238" cy="311" r="11" fill="#B08968"/>
    <circle cx="205" cy="333" r="3.5" fill="#3D2C2E"/><circle cx="225" cy="333" r="3.5" fill="#3D2C2E"/><ellipse cx="215" cy="346" rx="7" ry="5" fill="#3D2C2E"/>
    <ellipse cx="314" cy="395" rx="30" ry="26" fill="#F7E1E1"/><circle cx="314" cy="362" r="19" fill="#F7E1E1"/>
    <ellipse cx="305" cy="326" rx="6" ry="20" fill="#F7E1E1"/><ellipse cx="323" cy="326" rx="6" ry="20" fill="#F7E1E1"/>
    <circle cx="308" cy="361" r="2.6" fill="#3D2C2E"/><circle cx="320" cy="361" r="2.6" fill="#3D2C2E"/>
  </g>
</svg>
STORYNEST_EOF_9
echo "Done: 9 files written (all new, nothing overwritten). Open /dev/monetization after npm run dev."
