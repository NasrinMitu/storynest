#!/usr/bin/env bash
# StoryNest Phase C (bundles manager): run from the repo root. Writes whole files.
set -euo pipefail
mkdir -p "lib"
cat > "lib/mock-store.js" <<'__SN_EOF__'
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
 * @property {"published" | "draft"} status  Drafts are hidden from the public site.
 * @property {boolean} [featured]  Shown in the Home page "Story Bundles" strip. Bundles saved before this field existed count as featured.
 * @property {Record<number, Book>} [bookSnapshots]  Summaries of books picked in /admin that aren't in the mock catalog.
 */

/**
 * A mock order, shaped to map onto a future Supabase `orders` table.
 * @typedef {Object} Order
 * @property {string} id
 * @property {string} createdAt  ISO date.
 * @property {string} userEmail
 * @property {"book" | "bundle"} itemType
 * @property {string} itemId
 * @property {string} itemTitle
 * @property {"bkash" | "nagad" | "card"} gateway
 * @property {"USD" | "BDT"} currency
 * @property {number} amount
 * @property {"paid" | "pending" | "refunded"} status
 */

/** @typedef {"en" | "bn"} Lang */

export const DEFAULT_PREVIEW_PAGES = 2;

/** @type {Monetization} What an existing Supabase book gets when it has no monetization fields. */
export const DEFAULT_MONETIZATION = { isFree: true, priceUsd: 0, priceBdt: 0, previewPages: DEFAULT_PREVIEW_PAGES };

const COVER = "/images/mock/animal-stories.svg";
// Raster version for the reader, which can't optimize SVGs.
const PAGE_ART = "/images/mock/animal-stories.png";
const mockPages = (title) =>
  [
    `Once upon a time, in a quiet green meadow, ${title} began.`,
    "The sun rose slowly and the animals woke up one by one.",
    "Together they found something wonderful hiding behind the hill.",
    "And they all went home happy, just in time for bedtime. The end.",
  ].map((text) => ({ text, illustration: PAGE_ART, secondary: null }));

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
  coverUrl: COVER,
  rating: null,
  featured: false,
  template: "split",
  pages: mockPages(title),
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
    status: "published",
    featured: true,
  },
];

export const DEFAULT_BUNDLE_COVER = COVER;

/** Bundles saved before the Featured switch existed (no value) stay featured. */
export const isBundleFeatured = (bundle) => bundle.featured !== false;

/** @type {Order[]} Sample orders for /admin/orders. */
export const mockOrders = [
  { id: "ord-1004", createdAt: "2026-12-20T14:12:00+06:00", userEmail: "nusrat@example.com", itemType: "bundle", itemId: "bundle-animal-stories", itemTitle: "Animal Stories", gateway: "bkash", currency: "BDT", amount: 634, status: "paid" },
  { id: "ord-1003", createdAt: "2026-12-19T09:40:00+06:00", userEmail: "daniel@example.com", itemType: "book", itemId: "9003", itemTitle: "Bunny's Big Garden", gateway: "card", currency: "USD", amount: 2.99, status: "paid" },
  { id: "ord-1002", createdAt: "2026-12-18T21:05:00+06:00", userEmail: "tania@example.com", itemType: "book", itemId: "9004", itemTitle: "Owl Learns to Share", gateway: "nagad", currency: "BDT", amount: 229, status: "pending" },
  { id: "ord-1001", createdAt: "2026-12-16T11:30:00+06:00", userEmail: "omar@example.com", itemType: "book", itemId: "9005", itemTitle: "The Brave Little Otter", gateway: "card", currency: "USD", amount: 3.99, status: "refunded" },
];

export const GATEWAY_LABELS = { bkash: "bKash", nagad: "Nagad", card: "Card" };

/** "$2.99" or "৳199", always with Western digits (used in admin tables). */
export const formatAmount = (amount, currency) => (currency === "BDT" ? `৳${Math.round(amount).toLocaleString("en-US")}` : `$${Number(amount).toFixed(2)}`);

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

/** The bundle's books in order: from the mock catalog, or from the snapshot saved when the bundle was built in /admin. */
export const getBundleBooks = (bundle) => bundle.bookIds.map((id) => mockBooksById.get(id) ?? bundle.bookSnapshots?.[id]).filter(Boolean);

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

export const isBookInBundle = (bookId, bundles = mockBundles) => bundles.some((b) => b.bookIds.includes(Number(bookId)));

/** Does the book pass the access filter ("all" | "free" | "paid" | "bundle")? */
export function matchesAccess(book, access, bundles = mockBundles) {
  if (access === "free") return getBookMonetization(book).isFree;
  if (access === "paid") return !getBookMonetization(book).isFree;
  if (access === "bundle") return isBookInBundle(book.id, bundles);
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

/** A mock book with its pages, or null. Only used while the mock catalog is visible. */
export const getMockBook = (id) => (SHOW_MOCK_CATALOG ? (mockBooksById.get(Number(id)) ?? null) : null);

export const getBundleBySlug = (slug, bundles = mockBundles) => bundles.find((b) => b.slug === slug) ?? null;

/** The first bundle that contains the book, or null. Pass the published bundles from useMonetization(). */
export const getBundleForBook = (bookId, bundles = mockBundles) => bundles.find((b) => b.bookIds.includes(Number(bookId))) ?? null;

/** Lower-case, dash-separated slug for a bundle title. */
export const slugify = (text) => text.toLowerCase().trim().replace(/[^a-z0-9]+/g, "-").replace(/^-+|-+$/g, "") || "bundle";
__SN_EOF__
mkdir -p "lib"
cat > "lib/books.js" <<'__SN_EOF__'
import { createClient } from "@/lib/supabase/server";
import { isSupabaseConfigured } from "@/lib/supabase/config";
import { isAdminUser } from "@/lib/admin";
import { normalizeStatus, toBook } from "@/lib/book-model";
import { SHOW_MOCK_CATALOG, getMockBook, mockBooks, withMonetization } from "@/lib/mock-store";

// Drafts and archived books stay off the public site. Rows from before the status column count as published.
const isPublished = (row) => normalizeStatus(row.status) === "published";

const empty = { books: [], error: isSupabaseConfigured ? null : "Supabase isn't configured yet. Add your keys to .env.local." };

export async function getBooks({ q = "", category = "", age = "" } = {}) {
  if (!isSupabaseConfigured) return empty;
  const supabase = await createClient();
  let query = supabase.from("books").select("*").order("created_at", { ascending: false });

  if (category) query = query.eq("category", category);
  const ageNum = Number(age);
  if (Number.isInteger(ageNum) && ageNum >= 1 && ageNum <= 5) query = query.eq("age_level", ageNum);
  // Strip characters that have meaning inside a PostgREST filter, then match several columns.
  const term = q.replace(/[,()%*\\]/g, " ").trim();
  if (term) {
    query = query.or(["title", "author", "category", "description"].map((c) => `${c}.ilike.%${term}%`).join(","));
  }

  const { data, error } = await query;
  if (error) return { books: [], error: error.message };
  return { books: data.filter(isPublished).map(toBook), error: null };
}

export async function getFeaturedBooks() {
  if (!isSupabaseConfigured) return empty;
  const supabase = await createClient();
  const { data, error } = await supabase
    .from("books")
    .select("*")
    .eq("featured", true)
    .order("created_at", { ascending: false });
  if (error) return { books: [], error: error.message };
  return { books: data.filter(isPublished).map(toBook), error: null };
}

// Returns the book with its pages, or null when the id is invalid or missing.
// Drafts and archived books are only returned to the signed-in admin (for previews and the editor).
export async function getBookWithPages(id) {
  const mockBook = getMockBook(id);
  if (mockBook) return mockBook;
  if (!isSupabaseConfigured || !/^\d+$/.test(String(id))) return null;
  const supabase = await createClient();
  const { data } = await supabase.from("books").select("*, book_pages(*)").eq("id", id).maybeSingle();
  if (!data) return null;
  if (!isPublished(data) && !isAdminUser((await supabase.auth.getUser()).data.user)) return null;
  return toBook(data);
}

// Every book for /admin/books, whatever its status. Pages are only counted here; the editor loads them.
export async function getAdminBooks() {
  if (!isSupabaseConfigured) return empty;
  const supabase = await createClient();
  const { data, error } = await supabase.from("books").select("*, book_pages(id)").order("created_at", { ascending: false });
  if (error) return { books: [], error: error.message };
  return { books: data.map(toBook), error: null };
}

// Which optional column groups exist yet, plus the collection names already in use (for the form's suggestions).
export async function getBookSchemaSupport() {
  const pricing = await hasPricingColumns();
  if (!isSupabaseConfigured) return { pricing, crud: false, collections: [] };
  const supabase = await createClient();
  const { data, error } = await supabase.from("books").select("status, title_bn, description_bn, collections");
  if (error) return { pricing, crud: false, collections: [] };
  const collections = [...new Set(data.flatMap((r) => (Array.isArray(r.collections) ? r.collections : [])))].sort((a, b) => a.localeCompare(b));
  return { pricing, crud: true, collections };
}

// True once the pricing migration has been run (the books table has the pricing columns).
export async function hasPricingColumns() {
  if (!isSupabaseConfigured) return false;
  const supabase = await createClient();
  const { error } = await supabase.from("books").select("is_free").limit(1);
  return !error;
}

// Books an admin can add to a bundle: every database book, plus the mock catalog while it is visible.
export async function getPickerBooks() {
  const { books } = await getBooks();
  return [...books, ...(SHOW_MOCK_CATALOG ? mockBooks : [])].map((b) => {
    const m = withMonetization(b);
    return { id: m.id, title: m.title, author: m.author ?? "", image: m.image, category: m.category, isFree: m.isFree, priceUsd: m.priceUsd, priceBdt: m.priceBdt, previewPages: m.previewPages, description: "" };
  });
}
__SN_EOF__
mkdir -p "components/monetization"
cat > "components/monetization/StoryBundlesSection.jsx" <<'__SN_EOF__'
"use client";

import Link from "next/link";
import BundleGrid from "@/components/monetization/BundleGrid";
import { useLanguage } from "@/context/LanguageContext";
import { useMonetization } from "@/context/MonetizationContext";
import { isBundleFeatured } from "@/lib/mock-store";
import { label } from "@/lib/monetization-labels";

/** Home page strip under Featured Books (up to 3 published bundles with the Featured switch on). Renders nothing when there are none. */
export default function StoryBundlesSection() {
  const { lang } = useLanguage();
  const bundles = useMonetization().publishedBundles.filter(isBundleFeatured).slice(0, 3);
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
__SN_EOF__
mkdir -p "components/admin"
cat > "components/admin/BundlesAdminList.jsx" <<'__SN_EOF__'
"use client";

import { useMemo, useState } from "react";
import Image from "next/image";
import Link from "next/link";
import { Star } from "lucide-react";
import { useMonetization } from "@/context/MonetizationContext";
import { AGE_LEVELS } from "@/lib/constants";
import { formatAmount, getBundleStats, isBundleFeatured } from "@/lib/mock-store";
import ConfirmDialog from "./ConfirmDialog";

const TABS = [
  ["all", "All", () => true],
  ["published", "Published", (b) => b.status !== "draft"],
  ["draft", "Draft", (b) => b.status === "draft"],
];

/** Bundles table for /admin/bundles. Bundles are stored in this browser (see MonetizationContext) and show on the public site right away. */
export default function BundlesAdminList() {
  const { bundles, deleteBundle } = useMonetization();
  const [tab, setTab] = useState("all");
  const [toDelete, setToDelete] = useState(null);

  const counts = useMemo(() => Object.fromEntries(TABS.map(([k, , fn]) => [k, bundles.filter(fn).length])), [bundles]);
  const rows = bundles.filter(TABS.find(([k]) => k === tab)[2]);

  return (
    <>
      <div className="mb-2 flex flex-wrap items-center justify-between gap-3">
        <h1 className="flex items-center gap-3 text-3xl font-bold">
          Bundles
          <span aria-label={`${bundles.length} bundles in total`} className="rounded-full bg-[#FFD166]/50 px-3 py-0.5 text-base font-bold">{bundles.length}</span>
        </h1>
        <Link href="/admin/bundles/new" className="rounded-full bg-[#FF6B6B] px-5 py-2.5 font-semibold text-white hover:bg-[#E05252]">
          + New Bundle
        </Link>
      </div>
      <p className="mb-6 text-sm text-[#3D2C2E]/70">Preview data. Bundles are saved in this browser only and show on the public site right away.</p>

      <div role="tablist" aria-label="Bundle status" className="no-scrollbar mb-4 flex gap-2 overflow-x-auto pb-1">
        {TABS.map(([key, text]) => (
          <button
            key={key}
            type="button"
            role="tab"
            aria-selected={tab === key}
            onClick={() => setTab(key)}
            className={`flex shrink-0 items-center gap-2 whitespace-nowrap rounded-full border px-4 py-2 text-sm font-semibold transition-colors duration-200 ${tab === key ? "border-[#FF6B6B] bg-[#FF6B6B] text-white" : "border-[#3D2C2E]/15 bg-white hover:bg-[#FFD166]/20"}`}
          >
            {text}
            <span className={`rounded-full px-2 py-0.5 text-xs font-bold transition-colors duration-200 ${tab === key ? "bg-white/25" : "bg-[#3D2C2E]/8"}`}>{counts[key]}</span>
          </button>
        ))}
      </div>

      {rows.length === 0 ? (
        <p className="rounded-2xl bg-white p-10 text-center shadow">
          {bundles.length === 0 ? (
            <>No bundles yet. Click “+ New Bundle” to create one.</>
          ) : (
            <>No {tab === "draft" ? "draft" : "published"} bundles. <button type="button" onClick={() => setTab("all")} className="font-semibold text-[#E05252] hover:underline">Show all</button></>
          )}
        </p>
      ) : (
        <div className="relative overflow-x-auto rounded-2xl bg-white shadow">
          <table className="w-full min-w-[56rem] text-left text-sm">
            <thead className="bg-[#FFD166]/25 text-xs uppercase tracking-wide">
              <tr>
                {["Cover", "Bundle", "Mix", "Price (USD / BDT)", "Savings", "Status", "Actions"].map((h) => <th key={h} scope="col" className="px-4 py-3">{h}</th>)}
              </tr>
            </thead>
            <tbody className="divide-y divide-[#FFD166]/30">
              {rows.map((b) => {
                const st = getBundleStats(b);
                const published = b.status !== "draft";
                return (
                  <tr key={b.id}>
                    <td className="px-4 py-3">
                      <div className="relative aspect-[4/5] w-12 overflow-hidden rounded-lg bg-[#FFD166]/20">
                        <Image src={b.coverUrl} alt="" fill unoptimized sizes="48px" className="object-cover" />
                      </div>
                    </td>
                    <td className="px-4 py-3">
                      <Link href={`/admin/bundles/${encodeURIComponent(b.id)}/edit`} className="block max-w-[16rem] truncate font-semibold hover:text-[#E05252] hover:underline">{b.title}</Link>
                      {b.titleBn && b.titleBn !== b.title && <span className="block max-w-[16rem] truncate text-[#3D2C2E]/70">{b.titleBn}</span>}
                      <span className="block text-xs text-[#3D2C2E]/55">/{b.slug} · Age {b.ageLevel}{AGE_LEVELS[b.ageLevel] ? ` (${AGE_LEVELS[b.ageLevel].ages})` : ""}</span>
                    </td>
                    <td className="px-4 py-3">
                      <span className="whitespace-nowrap rounded-full bg-[#3D2C2E]/8 px-2.5 py-1 text-xs font-bold">{st.freeCount} Free • {st.paidCount} Paid</span>
                    </td>
                    <td className="whitespace-nowrap px-4 py-3">{formatAmount(b.priceUsd, "USD")} / {formatAmount(b.priceBdt, "BDT")}</td>
                    <td className="px-4 py-3">
                      {st.savingsPercent > 0 ? (
                        <span className="whitespace-nowrap rounded-full bg-[#FF6B6B]/15 px-2.5 py-1 text-xs font-bold text-[#E05252]">Save {st.savingsPercent}%</span>
                      ) : (
                        <span className="text-[#9CA3AF]">0%</span>
                      )}
                    </td>
                    <td className="px-4 py-3">
                      <span className="flex items-center gap-2">
                        <span className={`whitespace-nowrap rounded-full px-2.5 py-1 text-xs font-bold ${published ? "bg-[#06D6A0]/20 text-[#1f6b55]" : "bg-[#FFD166]/50 text-[#3D2C2E]"}`}>{published ? "Published" : "Draft"}</span>
                        {isBundleFeatured(b) && (
                          <span title="Featured on the Home page" aria-label="Featured" role="img">
                            <Star size={16} aria-hidden="true" className="fill-[#FFD166] text-[#E0A800]" />
                          </span>
                        )}
                      </span>
                    </td>
                    <td className="px-4 py-3">
                      <span className="flex items-start gap-4">
                        <Link href={`/admin/bundles/${encodeURIComponent(b.id)}/edit`} aria-label={`Edit ${b.title}`} className="font-semibold text-[#E05252] hover:underline">Edit</Link>
                        <button type="button" aria-label={`Delete ${b.title}`} onClick={() => setToDelete(b)} className="font-semibold text-[#D64545] hover:underline">Delete</button>
                      </span>
                    </td>
                  </tr>
                );
              })}
            </tbody>
          </table>
        </div>
      )}

      <ConfirmDialog
        open={Boolean(toDelete)}
        title={toDelete ? `Delete “${toDelete.title}”?` : ""}
        confirmLabel="Delete Bundle"
        danger
        onConfirm={() => (deleteBundle(toDelete.id), setToDelete(null))}
        onCancel={() => setToDelete(null)}
      >
        The bundle is removed from the site right away. The books inside it are not deleted.
      </ConfirmDialog>
    </>
  );
}
__SN_EOF__
mkdir -p "components/admin"
cat > "components/admin/BundleForm.jsx" <<'__SN_EOF__'
"use client";

import { useState } from "react";
import Image from "next/image";
import Link from "next/link";
import { useRouter } from "next/navigation";
import { Reorder, useDragControls } from "framer-motion";
import { ArrowDown, ArrowUp, GripVertical, ImagePlus, Plus, Search, Trash2 } from "lucide-react";
import { useMonetization } from "@/context/MonetizationContext";
import { AGE_LEVELS } from "@/lib/constants";
import { DEFAULT_BUNDLE_COVER, formatAmount, isBundleFeatured, savingsPercent, slugify } from "@/lib/mock-store";
import ConfirmDialog from "./ConfirmDialog";

const input = "mt-1 w-full rounded-xl border border-[#3D2C2E]/15 bg-white px-3 py-2 font-normal focus:border-[#FF6B6B] focus:outline-none focus:ring-2 focus:ring-[#FF6B6B]/20";
const card = "space-y-4 rounded-2xl border border-[#3D2C2E]/10 bg-white p-6 shadow-sm";
const smallButton = "inline-flex items-center gap-1 rounded-full border border-[#3D2C2E]/15 bg-white px-3 py-1.5 text-sm font-semibold hover:border-[#FF6B6B] disabled:pointer-events-none disabled:opacity-40";

// Shrinks a picked image to a small JPEG data URL so it fits in localStorage.
function shrinkImage(file, maxWidth = 640) {
  return new Promise((resolve, reject) => {
    const url = URL.createObjectURL(file);
    const img = new window.Image();
    img.onload = () => {
      const scale = Math.min(1, maxWidth / img.width);
      const canvas = document.createElement("canvas");
      canvas.width = Math.round(img.width * scale);
      canvas.height = Math.round(img.height * scale);
      canvas.getContext("2d").drawImage(img, 0, 0, canvas.width, canvas.height);
      URL.revokeObjectURL(url);
      resolve(canvas.toDataURL("image/jpeg", 0.8));
    };
    img.onerror = () => {
      URL.revokeObjectURL(url);
      reject(new Error("That file couldn't be read as an image."));
    };
    img.src = url;
  });
}

const sum = (books, key) => books.reduce((s, b) => s + (b.isFree ? 0 : b[key]), 0);

function PriceBadge({ book }) {
  return book.isFree ? (
    <span className="rounded-full bg-[#06D6A0] px-2 py-0.5 text-[11px] font-bold text-[#3D2C2E]">Free</span>
  ) : (
    <span className="whitespace-nowrap rounded-full bg-[#FFD166] px-2 py-0.5 text-[11px] font-bold text-[#3D2C2E]">{formatAmount(book.priceUsd, "USD")} / {formatAmount(book.priceBdt, "BDT")}</span>
  );
}

function Thumb({ src, className = "h-14 w-10" }) {
  return (
    <div className={`relative shrink-0 overflow-hidden rounded bg-[#FFD166]/20 ${className}`}>
      <Image src={src} alt="" fill unoptimized={src.endsWith(".svg")} sizes="40px" className="object-cover" />
    </div>
  );
}

function Switch({ checked, onChange, label, hint }) {
  return (
    <div className="flex items-center justify-between gap-4">
      <div>
        <p id={`sw-${label}`} className="text-sm font-semibold">{label}</p>
        {hint && <p className="text-xs text-[#3D2C2E]/60">{hint}</p>}
      </div>
      <button
        type="button"
        role="switch"
        aria-checked={checked}
        aria-labelledby={`sw-${label}`}
        onClick={() => onChange(!checked)}
        className={`relative h-7 w-12 shrink-0 rounded-full transition-colors duration-200 ${checked ? "bg-[#06D6A0]" : "bg-[#9CA3AF]/60"}`}
      >
        <span className={`absolute left-0.5 top-0.5 h-6 w-6 rounded-full bg-white shadow transition-transform duration-200 ${checked ? "translate-x-5" : ""}`} />
      </button>
    </div>
  );
}

function SelectedItem({ book, index, count, onMove, onRemove }) {
  const controls = useDragControls();
  return (
    <Reorder.Item value={book.id} dragListener={false} dragControls={controls} className="flex flex-wrap items-center gap-2 rounded-xl bg-[#FFF8F0] p-2">
      <span aria-hidden="true" onPointerDown={(e) => controls.start(e)} style={{ touchAction: "none" }} className="cursor-grab text-[#9CA3AF] active:cursor-grabbing">
        <GripVertical size={16} />
      </span>
      <span className="w-5 text-center text-sm font-bold text-[#E05252]">{index + 1}</span>
      <Thumb src={book.image} className="h-12 w-9" />
      <span className="min-w-0 flex-1">
        <span className="block truncate font-semibold">{book.title}</span>
        <PriceBadge book={book} />
      </span>
      <button type="button" className={smallButton} disabled={index === 0} onClick={() => onMove(index, -1)} aria-label={`Move ${book.title} up`}><ArrowUp size={14} aria-hidden="true" /></button>
      <button type="button" className={smallButton} disabled={index === count - 1} onClick={() => onMove(index, 1)} aria-label={`Move ${book.title} down`}><ArrowDown size={14} aria-hidden="true" /></button>
      <button type="button" className={`${smallButton} text-[#D64545]`} onClick={() => onRemove(book.id)} aria-label={`Remove ${book.title} from the bundle`}><Trash2 size={14} aria-hidden="true" /></button>
    </Reorder.Item>
  );
}

/** Shared by /admin/bundles/new (no `initial`) and /admin/bundles/[id]/edit. Saves to the mock store, so the public pages update live. */
export default function BundleForm({ initial, books }) {
  const router = useRouter();
  const { bundles, saveBundle, deleteBundle } = useMonetization();
  const editing = Boolean(initial);

  const [f, setF] = useState({
    title: initial?.title ?? "",
    titleBn: initial?.titleBn ?? "",
    slug: initial?.slug ?? "",
    description: initial?.description ?? "",
    descriptionBn: initial?.descriptionBn ?? "",
    ageLevel: initial?.ageLevel ?? 2,
    priceUsd: initial ? String(initial.priceUsd) : "",
    priceBdt: initial ? String(initial.priceBdt) : "",
  });
  const [slugTouched, setSlugTouched] = useState(editing); // an existing bundle's link never changes by itself
  const [published, setPublished] = useState(initial ? initial.status !== "draft" : true);
  const [featured, setFeatured] = useState(initial ? isBundleFeatured(initial) : true);
  const [cover, setCover] = useState(initial?.coverUrl ?? null);
  const [ids, setIds] = useState(initial?.bookIds ?? []);
  const [query, setQuery] = useState("");
  const [dragOver, setDragOver] = useState(false);
  const [error, setError] = useState("");
  const [confirmDelete, setConfirmDelete] = useState(false);

  const set = (k) => (e) => setF((v) => ({ ...v, [k]: e.target.value }));
  const setTitle = (e) => {
    const title = e.target.value;
    setF((v) => ({ ...v, title, ...(slugTouched ? {} : { slug: title.trim() ? slugify(title) : "" }) }));
  };
  const setSlug = (e) => {
    setSlugTouched(true);
    setF((v) => ({ ...v, slug: e.target.value.toLowerCase().replace(/[^a-z0-9-]+/g, "-") }));
  };

  const byId = new Map(books.map((b) => [b.id, b]));
  // Books already in an edited bundle that aren't in the picker (for example after the mock catalog was hidden) keep their saved details.
  (initial ? Object.values(initial.bookSnapshots ?? {}) : []).forEach((b) => byId.has(b.id) || byId.set(b.id, b));
  const selected = ids.map((id) => byId.get(id)).filter(Boolean);

  const freeCount = selected.filter((b) => b.isFree).length;
  const paidCount = selected.length - freeCount;
  const sumUsd = sum(selected, "priceUsd");
  const sumBdt = sum(selected, "priceBdt");
  const usd = Number(f.priceUsd);
  const bdt = Number(f.priceBdt);
  const pctUsd = savingsPercent(usd, sumUsd);
  const pctBdt = savingsPercent(bdt, sumBdt);

  const term = query.trim().toLowerCase();
  const shown = books.filter((b) => !term || b.title.toLowerCase().includes(term) || (b.author ?? "").toLowerCase().includes(term));

  const toggle = (id) => setIds((l) => (l.includes(id) ? l.filter((x) => x !== id) : [...l, id]));
  const move = (i, step) =>
    setIds((l) => {
      const j = i + step;
      if (j < 0 || j >= l.length) return l;
      const next = [...l];
      [next[i], next[j]] = [next[j], next[i]];
      return next;
    });

  const chooseCover = async (file) => {
    if (!file) return;
    if (!file.type.startsWith("image/")) return setError("Please choose an image file.");
    try {
      setCover(await shrinkImage(file));
      setError("");
    } catch (err) {
      setError(err.message);
    }
  };
  const pickCover = (e) => {
    const file = e.target.files?.[0];
    e.target.value = "";
    chooseCover(file);
  };

  const save = (e) => {
    e.preventDefault();
    const title = f.title.trim();
    if (!title) return setError("The English title is required.");
    if (!selected.length) return setError("Add at least one book to the bundle.");
    if (paidCount > 0 && !(usd > 0 && bdt > 0)) return setError("Enter the bundle price in both USD and BDT.");
    if (paidCount === 0 && (usd < 0 || bdt < 0)) return setError("Prices can't be negative.");

    const others = bundles.filter((b) => b.id !== initial?.id);
    const taken = new Set(others.map((b) => b.slug));
    let slug = f.slug.replace(/^-+|-+$/g, "") || slugify(title);
    if (taken.has(slug)) {
      if (slugTouched) return setError(`The slug “${slug}” is already used by “${others.find((b) => b.slug === slug).title}”.`);
      const base = slug;
      for (let n = 2; taken.has(slug); n++) slug = `${base}-${n}`;
    }

    saveBundle({
      id: initial?.id ?? `bundle-${Date.now()}`,
      slug,
      title,
      titleBn: f.titleBn.trim() || title,
      description: f.description.trim(),
      descriptionBn: f.descriptionBn.trim() || f.description.trim(),
      coverUrl: cover || DEFAULT_BUNDLE_COVER,
      ageLevel: Number(f.ageLevel),
      priceUsd: usd || 0,
      priceBdt: bdt || 0,
      status: published ? "published" : "draft",
      featured,
      bookIds: ids,
      bookSnapshots: Object.fromEntries(selected.map((b) => [b.id, b])),
    });
    router.push("/admin/bundles");
  };

  const pill = (text) => <span className="rounded-full bg-[#FF6B6B] px-2.5 py-1 text-xs font-bold text-white">{text}</span>;
  // "equal to or higher": no saving at all.
  const noSaving = (price, total) => total > 0 && price > 0 && price >= total;

  return (
    <form onSubmit={save} className="space-y-6" noValidate>
      <div className="flex flex-wrap items-center justify-between gap-3">
        <h1 className="text-3xl font-bold">{editing ? "Edit bundle" : "New bundle"}</h1>
        <Link href="/admin/bundles" className="text-sm font-semibold text-[#E05252] hover:underline">← Back to bundles</Link>
      </div>

      <div className="grid grid-cols-1 gap-6 lg:grid-cols-3">
        <div className="space-y-6 lg:col-span-2">
          <section className={card} aria-labelledby="details-heading">
            <h2 id="details-heading" className="text-xl font-bold">Details</h2>
            <div className="grid grid-cols-1 gap-4 sm:grid-cols-2">
              <label className="text-sm font-semibold">Title (English)
                <input className={input} value={f.title} onChange={setTitle} aria-required="true" />
              </label>
              <label className="text-sm font-semibold">Title (বাংলা)
                <input className={input} value={f.titleBn} onChange={set("titleBn")} lang="bn" />
              </label>
              <div className="sm:col-span-2">
                <label className="text-sm font-semibold" htmlFor="bundle-slug">Slug</label>
                <div className="mt-1 flex items-center gap-2">
                  <span className="shrink-0 text-sm text-[#3D2C2E]/60">/bundles/</span>
                  <input id="bundle-slug" className={`${input} mt-0`} value={f.slug} onChange={setSlug} placeholder="auto-from-title" />
                  {slugTouched && (
                    <button type="button" className={`${smallButton} shrink-0`} onClick={() => (setSlugTouched(false), setF((v) => ({ ...v, slug: v.title.trim() ? slugify(v.title) : "" })))}>
                      Auto
                    </button>
                  )}
                </div>
                <p className="mt-1 text-xs text-[#3D2C2E]/60">{slugTouched ? "Custom link. Changing it breaks old links to this bundle." : "Follows the English title until you edit it."}</p>
              </div>
              <label className="text-sm font-semibold">Description (English)
                <textarea className={input} rows={4} value={f.description} onChange={set("description")} />
              </label>
              <label className="text-sm font-semibold">Description (বাংলা)
                <textarea className={input} rows={4} value={f.descriptionBn} onChange={set("descriptionBn")} lang="bn" />
              </label>
              <label className="text-sm font-semibold">Age level
                <select className={input} value={f.ageLevel} onChange={set("ageLevel")}>
                  {Object.entries(AGE_LEVELS).map(([n, l]) => <option key={n} value={n}>{n} · {l.name} (ages {l.ages})</option>)}
                </select>
              </label>
            </div>
          </section>

          <section className={card} aria-labelledby="picker-heading">
            <h2 id="picker-heading" className="text-xl font-bold">Books</h2>
            <div className="grid grid-cols-1 gap-6 md:grid-cols-2">
              <div>
                <h3 className="mb-2 text-sm font-bold uppercase tracking-wide text-[#3D2C2E]/60">Available</h3>
                <div className="relative mb-2">
                  <Search size={16} aria-hidden="true" className="pointer-events-none absolute left-3 top-1/2 -translate-y-1/2 text-[#9CA3AF]" />
                  <input type="search" aria-label="Search books by title or author" placeholder="Search title or author…" value={query} onChange={(e) => setQuery(e.target.value)} className="h-10 w-full rounded-full border border-[#3D2C2E]/15 bg-white pl-9 pr-3 text-sm focus:border-[#FF6B6B] focus:outline-none focus:ring-2 focus:ring-[#FF6B6B]/20" />
                </div>
                <ul className="max-h-96 space-y-2 overflow-y-auto pr-1">
                  {shown.map((b) => {
                    const on = ids.includes(b.id);
                    return (
                      <li key={b.id} className="flex items-center gap-3 rounded-xl border border-[#3D2C2E]/10 p-2">
                        <Thumb src={b.image} />
                        <div className="min-w-0 flex-1">
                          <p className="truncate font-semibold">{b.title}</p>
                          {b.author && <p className="truncate text-xs text-[#3D2C2E]/60">{b.author}</p>}
                          <PriceBadge book={b} />
                        </div>
                        <button type="button" aria-pressed={on} aria-label={`${on ? "Remove" : "Add"} ${b.title}`} onClick={() => toggle(b.id)} className={`${smallButton} shrink-0 ${on ? "border-[#06D6A0] text-[#1f6b55]" : ""}`}>
                          {on ? "Added" : <><Plus size={14} aria-hidden="true" /> Add</>}
                        </button>
                      </li>
                    );
                  })}
                  {books.length === 0 && <li className="text-sm text-[#3D2C2E]/70">No books yet. Create a book first.</li>}
                  {books.length > 0 && shown.length === 0 && <li className="text-sm text-[#3D2C2E]/70">No books match “{query}”.</li>}
                </ul>
              </div>

              <div>
                <h3 className="mb-2 text-sm font-bold uppercase tracking-wide text-[#3D2C2E]/60">In this bundle ({selected.length})</h3>
                {selected.length === 0 ? (
                  <p className="text-sm text-[#3D2C2E]/70">Nothing added yet.</p>
                ) : (
                  <Reorder.Group as="ol" axis="y" values={selected.map((b) => b.id)} onReorder={setIds} aria-label="Books in this bundle" className="space-y-2">
                    {selected.map((b, i) => (
                      <SelectedItem key={b.id} book={b} index={i} count={selected.length} onMove={move} onRemove={toggle} />
                    ))}
                  </Reorder.Group>
                )}
                {selected.length > 1 && <p className="mt-2 text-xs text-[#3D2C2E]/55">Drag the handle or use the arrows to reorder.</p>}
              </div>
            </div>
          </section>
        </div>

        <aside className="space-y-6 lg:sticky lg:top-24 lg:col-span-1 lg:max-h-[calc(100vh-7rem)] lg:self-start lg:overflow-y-auto lg:p-1">
          <section className={card} aria-labelledby="cover-heading">
            <h2 id="cover-heading" className="text-xl font-bold">Cover</h2>
            <label
              onDragOver={(e) => (e.preventDefault(), setDragOver(true))}
              onDragLeave={() => setDragOver(false)}
              onDrop={(e) => (e.preventDefault(), setDragOver(false), chooseCover(e.dataTransfer.files?.[0]))}
              className={`flex aspect-[4/5] w-full cursor-pointer flex-col items-center justify-center gap-2 overflow-hidden rounded-2xl border-2 border-dashed bg-[#FFF8F0] text-center text-sm transition-colors ${dragOver ? "border-[#FF6B6B] bg-[#FF6B6B]/5" : "border-[#9CA3AF] hover:border-[#FF6B6B]"}`}
            >
              {cover ? (
                <Image src={cover} alt="Cover preview" width={240} height={300} unoptimized className="h-full w-full object-cover" />
              ) : (
                <>
                  <ImagePlus aria-hidden="true" />
                  <span className="px-3">Drag an image here or click to choose</span>
                </>
              )}
              <input type="file" accept="image/*" aria-label="Cover image" className="sr-only" onChange={pickCover} />
            </label>
            {cover && (
              <div className="flex flex-wrap gap-2">
                <label className={`${smallButton} cursor-pointer`}>
                  Replace
                  <input type="file" accept="image/*" aria-label="Replace cover image" className="sr-only" onChange={pickCover} />
                </label>
                <button type="button" className={smallButton} onClick={() => setCover(null)}>Remove</button>
              </div>
            )}
            {!cover && <p className="text-xs text-[#3D2C2E]/60">No cover? A default one is used.</p>}
          </section>

          <section className={card} aria-labelledby="mix-heading">
            <h2 id="mix-heading" className="text-xl font-bold">Mix summary</h2>
            <div role="status" data-testid="bundle-summary" className="space-y-1">
              <p className="inline-block rounded-full bg-[#FFD166]/40 px-4 py-2 text-sm font-bold">{freeCount} Free • {paidCount} Paid</p>
              <p className="text-sm">Paid sum: <strong>{formatAmount(sumUsd, "USD")}</strong> <span className="text-[#3D2C2E]/70">({formatAmount(sumBdt, "BDT")})</span></p>
              {selected.length === 0 && <p className="text-sm text-[#3D2C2E]/70">Add at least one book to see the mix and the savings.</p>}
              {selected.length > 0 && paidCount === 0 && <p className="text-sm text-[#3D2C2E]/70">All of these books are free, so there is nothing to save.</p>}
            </div>
          </section>

          <section className={card} aria-labelledby="price-heading">
            <h2 id="price-heading" className="text-xl font-bold">Bundle price</h2>
            <div>
              <label className="text-sm font-semibold">Bundle Price (USD)
                <input className={input} type="number" min="0" step="0.01" inputMode="decimal" placeholder="9.72" value={f.priceUsd} onChange={set("priceUsd")} />
              </label>
              <div className="mt-2 flex min-h-7 flex-wrap items-center gap-2 text-sm" aria-live="polite">
                {pctUsd > 0 && pill(`${pctUsd}% saved`)}
                {noSaving(usd, sumUsd) && <span className="font-semibold text-amber-700">Not cheaper than buying the paid books separately ({formatAmount(sumUsd, "USD")}).</span>}
              </div>
            </div>
            <div>
              <label className="text-sm font-semibold">Bundle Price (BDT)
                <input className={input} type="number" min="0" step="1" inputMode="numeric" placeholder="634" value={f.priceBdt} onChange={set("priceBdt")} />
              </label>
              <div className="mt-2 flex min-h-7 flex-wrap items-center gap-2 text-sm" aria-live="polite">
                {pctBdt > 0 && pill(`${pctBdt}% saved`)}
                {noSaving(bdt, sumBdt) && <span className="font-semibold text-amber-700">Not cheaper than buying the paid books separately ({formatAmount(sumBdt, "BDT")}).</span>}
              </div>
            </div>
          </section>

          <section className={card} aria-labelledby="vis-heading">
            <h2 id="vis-heading" className="text-xl font-bold">Visibility</h2>
            <Switch label="Published" hint={published ? "Visible on the site" : "Draft: hidden from the site"} checked={published} onChange={setPublished} />
            <Switch label="Featured" hint="Shown in the Home page Story Bundles strip" checked={featured} onChange={setFeatured} />
          </section>

          <section className={card} aria-label="Actions">
            {error && <p role="alert" className="rounded-xl bg-red-50 p-3 text-sm font-semibold text-red-700">{error}</p>}
            <button type="submit" className="w-full rounded-full bg-[#FF6B6B] px-8 py-3 font-semibold text-white hover:bg-[#E05252]">
              {editing ? "Save Bundle" : "Create Bundle"}
            </button>
            <div className="flex items-center justify-between gap-3">
              <Link href="/admin/bundles" className="font-semibold hover:underline">Cancel</Link>
              {editing && (
                <button type="button" onClick={() => setConfirmDelete(true)} className="inline-flex items-center gap-1 font-semibold text-[#D64545] hover:underline">
                  <Trash2 size={16} aria-hidden="true" /> Delete Bundle
                </button>
              )}
            </div>
          </section>
        </aside>
      </div>

      <ConfirmDialog
        open={confirmDelete}
        title={editing ? `Delete “${initial.title}”?` : ""}
        confirmLabel="Delete Bundle"
        danger
        onConfirm={() => (deleteBundle(initial.id), router.push("/admin/bundles"))}
        onCancel={() => setConfirmDelete(false)}
      >
        The bundle is removed from the site right away. The books inside it are not deleted.
      </ConfirmDialog>
    </form>
  );
}
__SN_EOF__
mkdir -p "components/admin"
cat > "components/admin/BundleBuilder.jsx" <<'__SN_EOF__'
"use client";

import Link from "next/link";
import { useMonetization } from "@/context/MonetizationContext";
import BundleForm from "./BundleForm";

/** Create (no bundleId) or edit (bundleId) a bundle. Bundles live in browser storage, so the lookup happens on the client. */
export default function BundleBuilder({ bundleId, books }) {
  const { ready, bundles } = useMonetization();
  const existing = bundleId ? bundles.find((b) => b.id === bundleId) : null;

  if (bundleId && !existing) {
    return ready ? (
      <p className="rounded-2xl bg-white p-10 text-center shadow">
        That bundle wasn&apos;t found. <Link href="/admin/bundles" className="font-semibold text-[#E05252] hover:underline">Back to bundles</Link>
      </p>
    ) : (
      <div aria-busy="true" className="min-h-60" />
    );
  }
  return <BundleForm key={existing?.id ?? "new"} initial={existing} books={books} />;
}
__SN_EOF__
echo "Phase C applied: 6 files written."
