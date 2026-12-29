#!/usr/bin/env bash
# StoryNest Backend Phase 4 files. Run from the repo root: bash apply-backend-phase4.sh (after Backend Phases 1-3)
set -e
[ -f package.json ] || { echo "Run this from the repo root"; exit 1; }
mkdir -p "lib/supabase"
cat > "lib/supabase/admin.js" <<'__SN_EOF__'
import "server-only";
import { createClient } from "@supabase/supabase-js";
import { supabaseUrl } from "./config";

// Service-role Supabase client. It BYPASSES row-level security, so it is strictly server-only:
// "server-only" makes the build fail if a client component ever imports this file, and the key is read from
// SUPABASE_SERVICE_ROLE_KEY (never a NEXT_PUBLIC_ variable). Use it only after you have checked who the user is,
// and only for work RLS can't express (an exact page count, signed URLs for private artwork, bundle contents).

/** True when SUPABASE_SERVICE_ROLE_KEY is set, so callers can degrade gracefully instead of throwing. */
export const hasServiceRole = () => Boolean(supabaseUrl && process.env.SUPABASE_SERVICE_ROLE_KEY);

/** A fresh service-role client (no session is stored or refreshed). Throws if the key is missing. */
export function createAdminClient() {
  const key = process.env.SUPABASE_SERVICE_ROLE_KEY;
  if (!supabaseUrl || !key) throw new Error("SUPABASE_SERVICE_ROLE_KEY is not set. Add it to .env.local (server-side only).");
  return createClient(supabaseUrl, key, { auth: { persistSession: false, autoRefreshToken: false } });
}
__SN_EOF__
mkdir -p "lib"
cat > "lib/bundle-model.js" <<'__SN_EOF__'
import { DEFAULT_BUNDLE_COVER } from "@/lib/mock-store";
import { toBook } from "@/lib/book-model";

// Turns a bundles row (joined with bundle_books -> books) into the shape the bundle components use.
// Safe on the server and in the browser.

const percentSaved = (price, separate) => (separate > 0 && price < separate ? Math.round((1 - price / separate) * 100) : 0);

/** Counts and savings for a bundle, computed from its books. Prices are integer cents (USD) and whole taka (BDT). */
export function bundleStats(books, priceUsdCents) {
  const paid = books.filter((b) => !b.isFree);
  const paidSumUsdCents = paid.reduce((s, b) => s + b.priceUsdCents, 0);
  const paidSumBdt = paid.reduce((s, b) => s + b.priceBdt, 0);
  return {
    freeCount: books.length - paid.length,
    paidCount: paid.length,
    paidSumUsdCents,
    paidSumBdt,
    separatePriceUsd: paidSumUsdCents / 100,
    separatePriceBdt: paidSumBdt,
    savingsPercent: percentSaved(priceUsdCents, paidSumUsdCents),
  };
}

export function toBundle(row) {
  const books = [...(row.bundle_books ?? [])]
    .sort((a, b) => (a.sort_order ?? 0) - (b.sort_order ?? 0))
    .map((l) => l.books)
    .filter(Boolean) // a book the visitor may not see (draft / archived) simply isn't listed
    .map((r) => toBook(r));
  const priceUsdCents = row.price_usd_cents ?? 0;
  return {
    id: row.id,
    slug: row.slug,
    title: row.title,
    // The public site falls back to English when there is no Bengali text; the admin form uses the *Raw fields.
    titleBn: row.title_bn || row.title,
    descriptionBn: row.description_bn || row.description || "",
    titleBnRaw: row.title_bn ?? "",
    descriptionBnRaw: row.description_bn ?? "",
    description: row.description ?? "",
    coverUrl: row.cover_url || DEFAULT_BUNDLE_COVER,
    hasCover: Boolean(row.cover_url),
    ageLevel: row.age_level ?? 3,
    priceUsdCents,
    priceUsd: priceUsdCents / 100,
    priceBdt: Number(row.price_bdt ?? 0),
    status: row.is_published ? "published" : "draft",
    featured: Boolean(row.featured),
    createdAt: row.created_at ?? null,
    bookIds: books.map((b) => b.id),
    // getBundleBooks() in lib/mock-store.js reads these, so every existing bundle component works with real rows.
    bookSnapshots: Object.fromEntries(books.map((b) => [b.id, b])),
    stats: bundleStats(books, priceUsdCents),
    // Filled in by lib/bundles.js decorate(): what the signed-in user owns.
    isUnlocked: false,
    unlockedBookIds: [],
  };
}
__SN_EOF__
mkdir -p "lib"
cat > "lib/bundles.js" <<'__SN_EOF__'
import "server-only";
import { isAdminUser } from "@/lib/admin";
import { toBundle } from "@/lib/bundle-model";
import { normalizeStatus, toBook } from "@/lib/book-model";
import { isSupabaseConfigured } from "@/lib/supabase/config";
import { createAdminClient, hasServiceRole } from "@/lib/supabase/admin";
import { createClient } from "@/lib/supabase/server";

const BUNDLE_SELECT = "*, bundle_books(book_id, sort_order, books(*))";
const NO_ACCESS = { signedIn: false, userId: null, bookIds: [], bundleIds: [] };

/** Published bundles for visitors (the admin passes includeDrafts to see every bundle). Row-level security still applies. */
export async function getBundles({ includeDrafts = false } = {}) {
  if (!isSupabaseConfigured) return [];
  const supabase = await createClient();
  let query = supabase.from("bundles").select(BUNDLE_SELECT).order("created_at", { ascending: false });
  if (!includeDrafts) query = query.eq("is_published", true);
  const { data, error } = await query;
  if (error) return [];
  return data.map(toBundle);
}

export async function getBundleBySlug(slug) {
  if (!isSupabaseConfigured || !slug) return null;
  const supabase = await createClient();
  const { data } = await supabase.from("bundles").select(BUNDLE_SELECT).eq("slug", slug).eq("is_published", true).maybeSingle();
  return data ? toBundle(data) : null;
}

/** One bundle by id for /admin/bundles/[id]/edit, drafts included (RLS only returns drafts to the admin). */
export async function getAdminBundle(id) {
  if (!isSupabaseConfigured || !/^\d+$/.test(String(id))) return null;
  const supabase = await createClient();
  const { data } = await supabase.from("bundles").select(BUNDLE_SELECT).eq("id", id).maybeSingle();
  return data ? toBundle(data) : null;
}

/**
 * What the signed-in user owns: paid orders (access switched on) for single books and for bundles.
 * `bookIds` already includes every book inside an owned bundle. Pass the supabase client and user you already have.
 */
export async function getAccess(supabase, user) {
  if (!isSupabaseConfigured || !user) return NO_ACCESS;
  const { data: orders } = await supabase
    .from("orders")
    .select("item_type, book_id, bundle_id")
    .eq("user_id", user.id)
    .eq("status", "paid")
    .eq("access_granted", true);
  const bundleIds = [...new Set((orders ?? []).filter((o) => o.item_type === "bundle").map((o) => o.bundle_id))];
  const bookIds = new Set((orders ?? []).filter((o) => o.item_type === "book").map((o) => o.book_id));
  if (bundleIds.length) {
    // The ids come from this user's own orders. The service role (when set) sees the contents of a bundle that was unpublished after purchase.
    const reader = hasServiceRole() ? createAdminClient() : supabase;
    const { data } = await reader.from("bundle_books").select("book_id").in("bundle_id", bundleIds);
    for (const row of data ?? []) bookIds.add(row.book_id);
  }
  return { signedIn: true, userId: user.id, bookIds: [...bookIds], bundleIds };
}

/** Adds isUnlocked / unlockedBookIds to each bundle for this user. Free books always count as unlocked. */
export function decorate(bundles, access) {
  const owned = new Set(access.bookIds);
  const ownedBundles = new Set(access.bundleIds);
  return bundles.map((b) => {
    const unlockedBookIds = b.bookIds.filter((id) => b.bookSnapshots[id].isFree || owned.has(id));
    const everyPaidOwned = b.stats.paidCount > 0 && b.bookIds.every((id) => b.bookSnapshots[id].isFree || owned.has(id));
    return { ...b, unlockedBookIds, isUnlocked: ownedBundles.has(b.id) || everyPaidOwned };
  });
}

/** Everything the shared layouts need: the user, what they own, and the bundles to show (drafts too for the admin). */
export async function getMonetizationData({ includeDrafts = false } = {}) {
  let user = null;
  let supabase = null;
  if (isSupabaseConfigured) {
    supabase = await createClient();
    user = (await supabase.auth.getUser()).data.user;
  }
  const access = await getAccess(supabase, user);
  const bundles = decorate(await getBundles({ includeDrafts: includeDrafts && isAdminUser(user) }), access);
  return { user, access, bundles };
}

/** The signed-in user's library: bundles they bought, and every book they can read (bought alone or inside a bundle). */
export async function getLibrary(supabase, user) {
  if (!user) return { signedIn: false, bundles: [], books: [] };
  const access = await getAccess(supabase, user);
  // Reads are limited to ids from the user's own orders. The service role is only used so that a bundle or book that was
  // unpublished after purchase still shows up; without it, row-level security decides.
  const reader = hasServiceRole() ? createAdminClient() : supabase;
  const [{ data: bundleRows }, { data: bookRows }] = await Promise.all([
    access.bundleIds.length ? reader.from("bundles").select(BUNDLE_SELECT).in("id", access.bundleIds) : { data: [] },
    access.bookIds.length ? reader.from("books").select("*").in("id", access.bookIds) : { data: [] },
  ]);
  const live = (b) => normalizeStatus(b.status) === "published"; // drafts and archived books have no public page to open
  const books = (bookRows ?? []).map((r) => toBook(r)).filter(live).sort((a, b) => String(b.createdAt).localeCompare(String(a.createdAt)));
  const bundles = decorate((bundleRows ?? []).map(toBundle), access).map((b) => ({ ...b, isUnlocked: true }));
  return { signedIn: true, bundles, books };
}
__SN_EOF__
mkdir -p "lib"
cat > "lib/reader-data.js" <<'__SN_EOF__'
import "server-only";
import { isAdminUser } from "@/lib/admin";
import { normalizeStatus, toBook } from "@/lib/book-model";
import { parseRef } from "@/lib/media-refs";
import { getMockBook } from "@/lib/mock-store";
import { PAID_MEDIA_BUCKET, isSupabaseConfigured } from "@/lib/supabase/config";
import { createAdminClient, hasServiceRole } from "@/lib/supabase/admin";
import { createClient } from "@/lib/supabase/server";

const SIGNED_URL_SECONDS = 60 * 60;
const LOCKED_PAGE = Object.freeze({ text: "", illustration: "", secondary: null, locked: true });

export async function getReaderTitle(id) {
  if (getMockBook(id)) return getMockBook(id).title;
  if (!isSupabaseConfigured || !/^\d+$/.test(String(id))) return null;
  const { data } = await (await createClient()).from("books").select("title").eq("id", id).maybeSingle();
  return data?.title ?? null;
}

/**
 * The book for /books/[id]/read.
 *  - Metadata and pages come through the visitor's own session, so row-level security decides which pages they may read.
 *  - The exact page count comes from the service role (a visitor can't count rows RLS hides).
 *  - Private artwork ("paid/..." paths) on the allowed pages becomes a 1-hour signed URL. Locked pages never leave the
 *    server: they are replaced by empty placeholders, so the reader shows "Preview: 2 / 14" without any text or path.
 * Returns { book, hasAccess } or null. `hasAccess` is undefined for the dev-only mock catalog.
 */
export async function getReaderBook(id) {
  const mock = getMockBook(id);
  if (mock) return { book: { ...mock, totalPages: mock.pages.length }, hasAccess: undefined };
  if (!isSupabaseConfigured || !/^\d+$/.test(String(id))) return null;

  const supabase = await createClient();
  const { data } = await supabase.from("books").select("*, book_pages(*)").eq("id", id).maybeSingle();
  if (!data) return null;
  const admin = isAdminUser((await supabase.auth.getUser()).data.user);
  if (normalizeStatus(data.status) !== "published" && !admin) return null;

  const book = toBook(data);
  const allowed = book.pages;

  // Exact total, whatever RLS hides. Without the service key the count falls back to what this visitor can see.
  const service = hasServiceRole() ? createAdminClient() : null;
  let total = allowed.length;
  if (service) {
    const { count, error } = await service.from("book_pages").select("*", { head: true, count: "exact" }).eq("book_id", book.id);
    if (!error && typeof count === "number") total = Math.max(count, allowed.length);
  } else if (process.env.NODE_ENV === "production") {
    console.warn("SUPABASE_SERVICE_ROLE_KEY is not set: the reader can't show locked page counts or sign private artwork.");
  }

  // Sign private artwork for the pages RLS let through (split, double_image and full_image all use illustration; double_image adds secondary).
  const paths = [...new Set(allowed.flatMap((p) => [p.illustration, p.secondary]).filter((r) => parseRef(r)?.bucket === PAID_MEDIA_BUCKET && !parseRef(r).pending))];
  const signed = new Map();
  if (paths.length) {
    const signer = service ?? supabase; // the admin's own session can sign too
    const { data: rows } = await signer.storage.from(PAID_MEDIA_BUCKET).createSignedUrls(paths, SIGNED_URL_SECONDS);
    for (const row of rows ?? []) if (row.signedUrl) signed.set(row.path, row.signedUrl);
  }
  // A storage path never reaches the browser: unsigned private refs become empty.
  const url = (r) => {
    if (!r) return r ?? null;
    if (parseRef(r)?.bucket === PAID_MEDIA_BUCKET) return signed.get(r) ?? "";
    return r;
  };
  const pages = allowed.map((p) => ({ text: p.text, illustration: url(p.illustration), secondary: url(p.secondary) }));
  while (pages.length < total) pages.push(LOCKED_PAGE);

  const { book_pages: _omit, ...rest } = book;
  return { book: { ...rest, pages, pageCount: total, totalPages: total }, hasAccess: allowed.length >= total };
}
__SN_EOF__
mkdir -p "app/admin/_actions"
cat > "app/admin/_actions/bundles.js" <<'__SN_EOF__'
"use server";

import { revalidatePath } from "next/cache";
import { requireAdmin } from "@/lib/auth/admin";
import { MEDIA_BUCKET } from "@/lib/supabase/config";
import { parseRef } from "@/lib/media-refs";
import { cleanSlug, slugify } from "@/lib/slug";

function refresh(slug) {
  for (const p of ["/", "/books", "/bundles", "/library", "/admin", "/admin/bundles", "/admin/books"]) revalidatePath(p);
  if (slug) revalidatePath(`/bundles/${slug}`);
}

const ids = (list) => [...new Set((Array.isArray(list) ? list : []).map(Number).filter((n) => Number.isInteger(n) && n > 0))];
const whole = (v) => {
  const n = Number(v);
  return Number.isFinite(n) && n >= 0 ? Math.round(n) : null;
};

function clean(input) {
  const s = (v, max) => (typeof v === "string" ? v.trim().slice(0, max) : "");
  const cents = whole(Number(input?.priceUsd) * 100);
  const bdt = whole(input?.priceBdt);
  const age = Number(input?.ageLevel);
  return {
    row: {
      title: s(input?.title, 120),
      title_bn: s(input?.titleBn, 120) || null,
      description: s(input?.description, 1000) || null,
      description_bn: s(input?.descriptionBn, 1000) || null,
      cover_url: typeof input?.coverUrl === "string" && input.coverUrl ? input.coverUrl : null,
      age_level: Number.isInteger(age) && age >= 1 && age <= 5 ? age : 3,
      price_usd_cents: cents ?? 0,
      price_bdt: bdt ?? 0,
      featured: input?.featured !== false,
      is_published: input?.published !== false,
    },
    badPrice: cents === null || bdt === null,
  };
}

// Replaces the books of a bundle with exactly `bookIds`, in that order (sort_order = position).
async function syncBooks(supabase, bundleId, bookIds) {
  const { data: have, error } = await supabase.from("bundle_books").select("book_id").eq("bundle_id", bundleId);
  if (error) return error.message;
  const drop = (have ?? []).map((l) => l.book_id).filter((b) => !bookIds.includes(b));
  if (drop.length) {
    const { error: e } = await supabase.from("bundle_books").delete().eq("bundle_id", bundleId).in("book_id", drop);
    if (e) return e.message;
  }
  if (bookIds.length) {
    const { error: e } = await supabase.from("bundle_books").upsert(bookIds.map((book_id, i) => ({ bundle_id: bundleId, book_id, sort_order: i })), { onConflict: "bundle_id,book_id" });
    if (e) return e.message;
  }
  return null;
}

// A cover is a public URL in storynest-media (uploaded from the browser with the admin session) or an external / starter image.
function coverProblem(url) {
  if (!url) return null;
  const r = parseRef(url);
  return r?.bucket && r.bucket !== MEDIA_BUCKET ? "Bundle covers must be public images." : null;
}

async function removeCover(supabase, url) {
  const r = parseRef(url);
  if (r?.bucket === MEDIA_BUCKET) await supabase.storage.from(MEDIA_BUCKET).remove([r.path]); // best effort
}

function validate(input, { row, badPrice }, bookIds) {
  if (!row.title) return "A title is required.";
  if (!bookIds.length) return "Add at least one book to the bundle.";
  if (badPrice) return "Prices must be zero or more.";
  return coverProblem(row.cover_url);
}

/** input: { title, titleBn, description, descriptionBn, coverUrl, ageLevel, priceUsd (dollars), priceBdt, featured, published, slug?, bookIds: [] } */
export async function createBundle(input) {
  const { supabase } = await requireAdmin();
  const parsed = clean(input);
  const bookIds = ids(input?.bookIds);
  const problem = validate(input, parsed, bookIds);
  if (problem) return { error: problem };

  const custom = cleanSlug(input?.slug);
  const base = custom || slugify(parsed.row.title, "bundle");
  for (let attempt = 0; attempt < 5; attempt++) {
    const slug = attempt === 0 ? base : `${base}-${attempt + 1}`;
    const { data, error } = await supabase.from("bundles").insert({ ...parsed.row, slug }).select("id, slug").single();
    if (error?.code === "23505") {
      if (custom) return { error: "That web address (slug) is already used by another bundle." };
      continue;
    }
    if (error) return { error: error.message };
    const syncError = await syncBooks(supabase, data.id, bookIds);
    if (syncError) {
      await supabase.from("bundles").delete().eq("id", data.id);
      return { error: syncError };
    }
    refresh(data.slug);
    return { id: data.id, slug: data.slug };
  }
  return { error: "Couldn't find a free slug. Try a different title." };
}

export async function updateBundle(id, input) {
  const { supabase } = await requireAdmin();
  if (!Number.isInteger(Number(id))) return { error: "Invalid bundle id." };
  const parsed = clean(input);
  const bookIds = ids(input?.bookIds);
  const problem = validate(input, parsed, bookIds);
  if (problem) return { error: problem };

  const { data: old } = await supabase.from("bundles").select("slug, cover_url").eq("id", id).maybeSingle();
  if (!old) return { error: "Bundle not found." };
  const slug = cleanSlug(input?.slug) || old.slug;
  const { error } = await supabase.from("bundles").update({ ...parsed.row, slug }).eq("id", id);
  if (error) return { error: error.code === "23505" ? "That web address (slug) is already used by another bundle." : error.message };
  const syncError = await syncBooks(supabase, Number(id), bookIds);
  if (syncError) return { error: syncError };
  if (old.cover_url && old.cover_url !== parsed.row.cover_url) await removeCover(supabase, old.cover_url);
  refresh(old.slug);
  refresh(slug);
  return { id: Number(id), slug };
}

/** Publishes or unpublishes (back to draft) one bundle. */
export async function toggleBundlePublished(id, published) {
  const { supabase } = await requireAdmin();
  if (!Number.isInteger(Number(id))) return { error: "Invalid bundle id." };
  const { data, error } = await supabase.from("bundles").update({ is_published: Boolean(published) }).eq("id", id).select("slug");
  if (error) return { error: error.message };
  if (!data?.length) return { error: "Not updated. Are you signed in as the admin?" };
  refresh(data[0].slug);
  return { ok: true };
}

export async function deleteBundle(id) {
  const { supabase } = await requireAdmin();
  if (!Number.isInteger(Number(id))) return { error: "Invalid bundle id." };
  const { data: old } = await supabase.from("bundles").select("slug, cover_url").eq("id", id).maybeSingle();
  const { data, error } = await supabase.from("bundles").delete().eq("id", id).select("id"); // bundle_books rows cascade
  if (error) return { error: error.code === "23503" ? "This bundle has orders, so it can't be deleted. Unpublish it instead." : error.message };
  if (!data?.length) return { error: "Not deleted. Are you signed in as the admin?" };
  if (old?.cover_url) await removeCover(supabase, old.cover_url);
  refresh(old?.slug);
  return { ok: true };
}

/** Used by the book editor: makes `bundleIds` exactly the set of bundles that list this book (appended at the end of each bundle). */
export async function setBookBundles(bookId, bundleIds) {
  const { supabase } = await requireAdmin();
  if (!Number.isInteger(Number(bookId))) return { error: "Invalid book id." };
  const want = ids(bundleIds);
  const { data: have, error } = await supabase.from("bundle_books").select("bundle_id").eq("book_id", bookId);
  if (error) return { error: error.message };
  const had = (have ?? []).map((r) => r.bundle_id);
  const drop = had.filter((b) => !want.includes(b));
  if (drop.length) {
    const { error: e } = await supabase.from("bundle_books").delete().eq("book_id", bookId).in("bundle_id", drop);
    if (e) return { error: e.message };
  }
  for (const bundleId of want.filter((b) => !had.includes(b))) {
    const { data: last } = await supabase.from("bundle_books").select("sort_order").eq("bundle_id", bundleId).order("sort_order", { ascending: false }).limit(1);
    const { error: e } = await supabase.from("bundle_books").insert({ bundle_id: bundleId, book_id: bookId, sort_order: (last?.[0]?.sort_order ?? -1) + 1 });
    if (e) return { error: e.message };
  }
  refresh();
  return { ok: true };
}
__SN_EOF__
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
 * @property {string} id  Order number, for example "SN-1042".
 * @property {string} customerEmail
 * @property {"book" | "bundle"} itemType
 * @property {string} itemId
 * @property {string} itemTitle
 * @property {{ id: number | string, title: string }[]} unlockedItems  The book(s) this order unlocks (every book in a bundle).
 * @property {"bKash / SSLCommerz" | "Moneybag" | "Paddle" | "Creem"} gateway
 * @property {string} transactionId  For example "TXN-8F92A1C4".
 * @property {"BDT" | "USD"} currency
 * @property {number} amount
 * @property {"paid" | "pending" | "failed" | "refunded"} status
 * @property {boolean} accessGranted  Whether the customer can currently read what they bought.
 * @property {string} createdAt  ISO timestamp.
 * @property {"bkash" | "nagad" | "card"} [paymentMethod]  What the buyer picked in the checkout preview.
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

export const ORDER_GATEWAYS = ["bKash / SSLCommerz", "Moneybag", "Paddle", "Creem"];
export const ORDER_STATUSES = ["pending", "paid", "failed", "refunded"];

/** The payment processor an order goes through, from what the buyer picks in the checkout preview. */
export const gatewayFor = (method, currency) => (method === "bkash" ? "bKash / SSLCommerz" : currency === "USD" ? "Paddle" : "Moneybag");

const unlocked = (...books) => books.map((b) => ({ id: b.id, title: b.title }));
const seedBook = (id) => mockBooks.find((b) => b.id === id);

/** @type {Order[]} Sample orders for /admin/orders: every status and every gateway. */
export const mockOrders = [
  { id: "SN-1048", customerEmail: "nusrat@example.com", itemType: "bundle", itemId: "bundle-animal-stories", itemTitle: "Animal Stories", unlockedItems: unlocked(...mockBooks), gateway: "bKash / SSLCommerz", transactionId: "TXN-8F92A1C4", currency: "BDT", amount: 634, status: "paid", accessGranted: true, createdAt: "2026-12-23T18:20:00+06:00" },
  { id: "SN-1047", customerEmail: "daniel@example.com", itemType: "book", itemId: "9003", itemTitle: "Bunny's Big Garden", unlockedItems: unlocked(seedBook(9003)), gateway: "Paddle", transactionId: "TXN-27D0B5E1", currency: "USD", amount: 2.99, status: "paid", accessGranted: true, createdAt: "2026-12-22T09:40:00+06:00" },
  { id: "SN-1046", customerEmail: "tania@example.com", itemType: "book", itemId: "9004", itemTitle: "Owl Learns to Share", unlockedItems: unlocked(seedBook(9004)), gateway: "Moneybag", transactionId: "TXN-C41E7A90", currency: "BDT", amount: 229, status: "pending", accessGranted: false, createdAt: "2026-12-22T21:05:00+06:00" },
  { id: "SN-1045", customerEmail: "omar@example.com", itemType: "book", itemId: "9005", itemTitle: "The Brave Little Otter", unlockedItems: unlocked(seedBook(9005)), gateway: "Creem", transactionId: "TXN-5B3D9F02", currency: "USD", amount: 3.99, status: "refunded", accessGranted: false, createdAt: "2026-12-20T11:30:00+06:00" },
  { id: "SN-1044", customerEmail: "farhana@example.com", itemType: "book", itemId: "9006", itemTitle: "Hedgehog's Winter Party", unlockedItems: unlocked(seedBook(9006)), gateway: "bKash / SSLCommerz", transactionId: "TXN-9A60E3D7", currency: "BDT", amount: 299, status: "failed", accessGranted: false, createdAt: "2026-12-19T15:52:00+06:00" },
  { id: "SN-1043", customerEmail: "liam@example.com", itemType: "bundle", itemId: "bundle-animal-stories", itemTitle: "Animal Stories", unlockedItems: unlocked(...mockBooks), gateway: "Paddle", transactionId: "TXN-D1F84B36", currency: "USD", amount: 9.72, status: "paid", accessGranted: true, createdAt: "2026-12-18T07:15:00+06:00" },
  { id: "SN-1042", customerEmail: "sadia@example.com", itemType: "book", itemId: "9005", itemTitle: "The Brave Little Otter", unlockedItems: unlocked(seedBook(9005)), gateway: "Moneybag", transactionId: "TXN-70AC2E85", currency: "BDT", amount: 249, status: "paid", accessGranted: true, createdAt: "2026-12-15T20:48:00+06:00" },
  { id: "SN-1041", customerEmail: "noah@example.com", itemType: "book", itemId: "9006", itemTitle: "Hedgehog's Winter Party", unlockedItems: unlocked(seedBook(9006)), gateway: "Creem", transactionId: "TXN-E2B71C58", currency: "USD", amount: 4.49, status: "pending", accessGranted: false, createdAt: "2026-12-12T13:05:00+06:00" },
];

/** Brings an order saved by an earlier version (userEmail, "bkash"/"nagad"/"card", ord-... ids) up to the current shape. */
export function normalizeOrder(o) {
  if (o.customerEmail && o.transactionId && o.unlockedItems) return o;
  const method = ["bkash", "nagad", "card"].includes(o.gateway) ? o.gateway : o.paymentMethod;
  const legacyGateway = ORDER_GATEWAYS.includes(o.gateway) ? o.gateway : gatewayFor(method, o.currency);
  const number = String(o.id ?? "").replace(/\D/g, "").slice(-8).padStart(8, "0");
  return {
    ...o,
    customerEmail: o.customerEmail ?? o.userEmail ?? "guest",
    gateway: legacyGateway,
    paymentMethod: method,
    transactionId: o.transactionId ?? `TXN-${number}`,
    unlockedItems: o.unlockedItems ?? (o.itemType === "book" ? [{ id: Number(o.itemId), title: o.itemTitle }] : []),
    accessGranted: o.accessGranted ?? o.status === "paid",
  };
}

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
  // Live bundles (lib/bundle-model.js) carry stats computed from the database; mock bundles are computed here.
  if (bundle.stats) return bundle.stats;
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
import { PAID_MEDIA_BUCKET, isSupabaseConfigured } from "@/lib/supabase/config";
import { isAdminUser } from "@/lib/admin";
import { normalizeStatus, toBook } from "@/lib/book-model";
import { parseRef } from "@/lib/media-refs";
import { getMockBook } from "@/lib/mock-store";

const empty = { books: [], error: isSupabaseConfigured ? null : "Supabase isn't configured yet. Add your keys to .env.local." };
const COLLECTION_JOIN = "collection_books(sort_order, collections(id, slug, title, title_bn, is_active))";

// Only active collections are shown to visitors; the admin sees all of them (RLS also enforces this).
const withActiveCollections = (b) => ({ ...b, collections: b.collectionLinks.filter((c) => c.isActive).map((c) => c.title), collectionLinks: b.collectionLinks.filter((c) => c.isActive) });

/** Live, active books for the public site. Filters: q (text), category (name), age (1-5), collection (slug). */
export async function getBooks({ q = "", category = "", age = "", collection = "" } = {}) {
  if (!isSupabaseConfigured) return empty;
  const supabase = await createClient();
  // !inner keeps only books that belong to the chosen collection.
  const join = collection ? COLLECTION_JOIN.replace("collection_books(", "collection_books!inner(").replace("collections(", "collections!inner(") : COLLECTION_JOIN;
  let query = supabase.from("books").select(`*, ${join}`).eq("status", "active").order("created_at", { ascending: false });

  if (category) query = query.eq("category", category);
  if (collection) query = query.eq("collection_books.collections.slug", collection).eq("collection_books.collections.is_active", true);
  const ageNum = Number(age);
  if (Number.isInteger(ageNum) && ageNum >= 1 && ageNum <= 5) query = query.eq("age_level", ageNum);
  // Strip characters that have meaning inside a PostgREST filter, then match several columns.
  const term = q.replace(/[,()%*\\]/g, " ").trim();
  if (term) {
    query = query.or(["title", "author", "category", "description"].map((c) => `${c}.ilike.%${term}%`).join(","));
  }

  const { data, error } = await query;
  if (error) return { books: [], error: error.message };
  return { books: data.map((r) => withActiveCollections(toBook(r))), error: null };
}

export async function getFeaturedBooks() {
  if (!isSupabaseConfigured) return empty;
  const supabase = await createClient();
  const { data, error } = await supabase
    .from("books")
    .select(`*, ${COLLECTION_JOIN}`)
    .eq("status", "active")
    .eq("featured", true)
    .order("created_at", { ascending: false });
  if (error) return { books: [], error: error.message };
  return { books: data.map((r) => withActiveCollections(toBook(r))), error: null };
}

// Turns "paid/..." storage paths into short-lived signed URLs. Only a session that may read the paid bucket (the admin) gets them;
// for everyone else the paths are left alone and the image simply doesn't load. Returns the same pages with `illustrationRef` / `secondaryRef` kept.
async function signPaidPages(supabase, book) {
  const paths = [...new Set(book.pages.flatMap((p) => [p.illustration, p.secondary]).filter((r) => parseRef(r)?.bucket === PAID_MEDIA_BUCKET && !parseRef(r).pending))];
  const signed = new Map();
  if (paths.length) {
    const { data } = await supabase.storage.from(PAID_MEDIA_BUCKET).createSignedUrls(paths, 60 * 60);
    for (const row of data ?? []) if (row.signedUrl) signed.set(row.path, row.signedUrl);
  }
  const sign = (r) => (r && signed.has(r) ? signed.get(r) : r);
  return { ...book, pages: book.pages.map((p) => ({ ...p, illustrationRef: p.illustration, secondaryRef: p.secondary, illustration: sign(p.illustration), secondary: sign(p.secondary) })) };
}

// Returns the book with its pages, or null when the id is invalid or missing.
// Drafts and archived books are only returned to the signed-in admin (for previews and the editor).
// Row-level security already limits which pages come back to the visitor (free pages, previews, purchased books).
export async function getBookWithPages(id) {
  const mockBook = getMockBook(id);
  if (mockBook) return mockBook;
  if (!isSupabaseConfigured || !/^\d+$/.test(String(id))) return null;
  const supabase = await createClient();
  const { data } = await supabase.from("books").select(`*, book_pages(*), ${COLLECTION_JOIN}`).eq("id", id).maybeSingle();
  if (!data) return null;
  const admin = isAdminUser((await supabase.auth.getUser()).data.user);
  if (normalizeStatus(data.status) !== "published" && !admin) return null;
  let book = toBook(data);
  if (!admin) book = withActiveCollections(book);
  return admin ? signPaidPages(supabase, book) : book;
}

// Every book for /admin/books, whatever its status. Pages are only counted here; the editor loads them.
export async function getAdminBooks() {
  if (!isSupabaseConfigured) return empty;
  const supabase = await createClient();
  const { data, error } = await supabase.from("books").select(`*, book_pages(id), ${COLLECTION_JOIN}`).order("created_at", { ascending: false });
  if (error) return { books: [], error: error.message };
  return { books: data.map(toBook), error: null };
}

/** Categories for filters and the editor, in the admin's order. Falls back to [] when the table is empty or unreachable. */
export async function getCategories() {
  if (!isSupabaseConfigured) return [];
  const supabase = await createClient();
  const { data } = await supabase.from("categories").select("id, slug, name, name_bn, color, sort_order").order("sort_order").order("name");
  return (data ?? []).map((c) => ({ id: c.id, slug: c.slug, name: c.name, nameBn: c.name_bn ?? "", color: c.color, sortOrder: c.sort_order }));
}

/** Collections (all of them for the admin, active ones for visitors, by RLS), with the ids of their books in order. */
export async function getCollections() {
  if (!isSupabaseConfigured) return [];
  const supabase = await createClient();
  const { data } = await supabase
    .from("collections")
    .select("id, slug, title, title_bn, description, description_bn, cover_url, is_active, created_at, collection_books(book_id, sort_order)")
    .order("created_at", { ascending: false });
  return (data ?? []).map((c) => ({
    id: c.id,
    slug: c.slug,
    title: c.title,
    titleBn: c.title_bn ?? "",
    description: c.description ?? "",
    descriptionBn: c.description_bn ?? "",
    coverUrl: c.cover_url,
    isActive: c.is_active,
    bookIds: [...(c.collection_books ?? [])].sort((a, b) => a.sort_order - b.sort_order).map((l) => l.book_id),
  }));
}

// Books an admin can add to a bundle: every real book that isn't archived (drafts can be bundled before they go live).
export async function getPickerBooks() {
  if (!isSupabaseConfigured) return [];
  const supabase = await createClient();
  const { data } = await supabase.from("books").select("*").neq("status", "archived").order("title");
  return (data ?? []).map((r) => {
    const b = toBook(r);
    return { id: b.id, title: b.title, author: b.author ?? "", image: b.image, category: b.category, isFree: b.isFree, priceUsd: b.priceUsd, priceUsdCents: b.priceUsdCents, priceBdt: b.priceBdt, previewPages: b.previewPages, status: b.status, description: "" };
  });
}

/** Real books (any status) for the collection book picker. Light fields only. */
export async function getBookOptions() {
  if (!isSupabaseConfigured) return [];
  const supabase = await createClient();
  const { data } = await supabase.from("books").select("id, title, author, cover_url, status").order("title");
  return (data ?? []).map((b) => ({ id: b.id, title: b.title, author: b.author, image: b.cover_url, status: normalizeStatus(b.status) }));
}

/** { [categoryName]: number of books } across every status, for the categories screen. */
export async function getCategoryCounts() {
  if (!isSupabaseConfigured) return {};
  const supabase = await createClient();
  const { data } = await supabase.from("books").select("category");
  const counts = {};
  for (const r of data ?? []) if (r.category) counts[r.category] = (counts[r.category] ?? 0) + 1;
  return counts;
}
__SN_EOF__
mkdir -p "lib"
cat > "lib/monetization-labels.js" <<'__SN_EOF__'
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
    // Bundles pages
    bundlesSubtitle: "Try 2 stories free, unlock the rest together and save.",
    allAges: "All Ages",
    agesLabel: "Ages",
    ageFilter: "Age level",
    noBundlesForAge: "No bundles for this age level yet. Try another age group.",
    storiesUnlocked: "{n} of {total} stories unlocked",
    unlockRemaining: "Unlock {n} Remaining Stories — {price}",
    unlockRemainingOne: "Unlock 1 Remaining Story — {price}",
    allStoriesUnlocked: "All Stories Unlocked",
    unlockAll: "Unlock All",
    remainingLeft: "{n} left",
    readFree: "Read Free",
    readNow: "Read Now",
    storiesInBundle: "Stories in this bundle",
    separately: "{price} separately",
    // Book details
    readFreePreview: "Read Free Preview ({n} pages)",
    readFreePreviewOne: "Read Free Preview (1 page)",
    buyBook: "Buy Book — {price}",
    thisBookAlone: "This book alone",
    allPaidInBundle: "All {n} paid stories in the bundle",
    viewBundle: "View bundle",
    // Reader paywall
    finishAdventure: "Want to finish this adventure?",
    askGrownUp: "Ask a grown-up to unlock the rest of this story.",
    unlockThisBook: "Unlock This Book",
    getFullBundle: "Get Full Bundle (Best Value)",
    saveAmount: "Save {pct}%",
    signInRestore: "Sign In to Restore Purchase",
    previewProgress: "Preview: {n} / {total}",
    previewComplete: "Preview Complete",
    // My Library
    myBundles: "My Bundles",
    unlockedBooks: "Unlocked Books",
    libraryIntro: "Everything you've unlocked, ready to read.",
    exploreBundles: "Explore Story Bundles",
    libraryEmpty: "Your library is waiting for its first story. Unlock a bundle or a book and it will show up here.",
    libraryEmptyBundles: "No bundles unlocked yet. Bundles bring a whole set of stories home at a lower price.",
    libraryEmptyBooks: "No unlocked books yet. Books you buy, or get through a bundle, will appear here.",
    librarySignedOut: "Sign in to see the stories you've unlocked. You can also browse our story bundles.",
    signInToLibrary: "Sign In",
    checkoutSoon: "Online checkout isn't open yet. Your library will unlock automatically once payments go live.",
    // Checkout preview
    checkoutBook: "Unlock this story",
    checkoutBundle: "Unlock the full bundle",
    singleBook: "Single Book",
    fullBundle: "Full Bundle (Save {pct}%)",
    currencyLabel: "Currency",
    payWith: "Pay with",
    card: "Card",
    previewCheckoutNote: "Checkout preview: no payment is taken yet.",
    simulatePurchase: "Unlock — {price}",
    includesStories: "Includes {n} stories",
    purchaseDone: "Unlocked! Enjoy the story.",
    purchaseDoneBundle: "Bundle unlocked! Enjoy the stories.",
    startReading: "Start Reading",
    goToLibrary: "Go to My Library",
    close: "Close",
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
    bundlesSubtitle: "২টি গল্প বিনামূল্যে পড়ুন, বাকিগুলো একসাথে আনলক করুন আর সাশ্রয় করুন।",
    allAges: "সব বয়স",
    agesLabel: "বয়স",
    ageFilter: "বয়সের স্তর",
    noBundlesForAge: "এই বয়সের জন্য এখনো কোনো বান্ডেল নেই। অন্য বয়স বেছে নিন।",
    storiesUnlocked: "{total}টির মধ্যে {n}টি গল্প আনলক করা",
    unlockRemaining: "বাকি {n}টি গল্প আনলক করুন — {price}",
    unlockRemainingOne: "বাকি ১টি গল্প আনলক করুন — {price}",
    allStoriesUnlocked: "সব গল্প আনলক করা হয়েছে",
    unlockAll: "সব আনলক করুন",
    remainingLeft: "আরও {n}টি বাকি",
    readFree: "ফ্রি পড়ুন",
    readNow: "এখন পড়ুন",
    storiesInBundle: "এই বান্ডেলের গল্পগুলো",
    separately: "আলাদাভাবে {price}",
    readFreePreview: "ফ্রি প্রিভিউ পড়ুন ({n} পৃষ্ঠা)",
    readFreePreviewOne: "ফ্রি প্রিভিউ পড়ুন (১ পৃষ্ঠা)",
    buyBook: "বই কিনুন — {price}",
    thisBookAlone: "শুধু এই বইটি",
    allPaidInBundle: "বান্ডেলে সব {n}টি পেইড গল্প",
    viewBundle: "বান্ডেল দেখুন",
    finishAdventure: "গল্পের বাকি অংশ পড়তে চাও?",
    askGrownUp: "পুরো গল্পটি আনলক করতে বড় কাউকে বলো।",
    unlockThisBook: "এই বইটি আনলক করুন",
    getFullBundle: "পুরো বান্ডেল নিন (সেরা মূল্য)",
    saveAmount: "সাশ্রয় {pct}%",
    signInRestore: "কেনা বই ফিরে পেতে সাইন ইন করুন",
    previewProgress: "প্রিভিউ: {n} / {total}",
    previewComplete: "প্রিভিউ শেষ",
    myBundles: "আমার বান্ডেল",
    unlockedBooks: "আনলক করা বই",
    libraryIntro: "তোমার আনলক করা সব গল্প, পড়ার জন্য তৈরি।",
    exploreBundles: "গল্পের বান্ডেল দেখুন",
    libraryEmpty: "তোমার লাইব্রেরি প্রথম গল্পের অপেক্ষায়। একটি বান্ডেল বা বই আনলক করলে এখানে দেখা যাবে।",
    libraryEmptyBundles: "এখনো কোনো বান্ডেল আনলক করা হয়নি। বান্ডেলে কম দামে একসাথে অনেক গল্প পাওয়া যায়।",
    libraryEmptyBooks: "এখনো কোনো বই আনলক করা হয়নি। কেনা বা বান্ডেলের বইগুলো এখানে দেখা যাবে।",
    librarySignedOut: "তোমার আনলক করা গল্পগুলো দেখতে সাইন ইন করো। চাইলে আমাদের গল্পের বান্ডেলও ঘুরে দেখতে পারো।",
    signInToLibrary: "সাইন ইন",
    checkoutSoon: "অনলাইন চেকআউট এখনো চালু হয়নি। পেমেন্ট চালু হলে তোমার লাইব্রেরি নিজে থেকেই আনলক হবে।",
    checkoutBook: "এই গল্পটি আনলক করুন",
    checkoutBundle: "পুরো বান্ডেল আনলক করুন",
    singleBook: "একটি বই",
    fullBundle: "পুরো বান্ডেল (সাশ্রয় {pct}%)",
    currencyLabel: "মুদ্রা",
    payWith: "পেমেন্ট মাধ্যম",
    card: "কার্ড",
    previewCheckoutNote: "চেকআউট প্রিভিউ: এখনো কোনো টাকা কাটা হয় না।",
    simulatePurchase: "আনলক করুন — {price}",
    includesStories: "{n}টি গল্প আছে",
    purchaseDone: "আনলক হয়েছে! গল্পটি উপভোগ করো।",
    purchaseDoneBundle: "বান্ডেল আনলক হয়েছে! গল্পগুলো উপভোগ করো।",
    startReading: "পড়া শুরু করুন",
    goToLibrary: "আমার লাইব্রেরিতে যান",
    close: "বন্ধ করুন",
  },
};

/** Look up a label; falls back to English for an unknown language or key. */
export const label = (lang, key) => monetizationLabels[lang]?.[key] ?? monetizationLabels.en[key];

/** Numbers in Bengali digits when the language is Bengali. */
export const localizeNumber = (n, lang) => (lang === "bn" ? toBengaliDigits(n) : String(n));

/** A label with {placeholders} filled in. Numbers become Bengali digits in Bengali; strings are used as-is. */
export const fmt = (lang, key, vars = {}) =>
  label(lang, key).replace(/\{(\w+)\}/g, (_, k) => (typeof vars[k] === "number" ? localizeNumber(vars[k], lang) : String(vars[k] ?? "")));
__SN_EOF__
mkdir -p "context"
cat > "context/MonetizationContext.jsx" <<'__SN_EOF__'
"use client";

import { createContext, useCallback, useContext, useEffect, useMemo, useState } from "react";
import { SHOW_MOCK_CATALOG, getBookMonetization, mockOrders, normalizeOrder } from "@/lib/mock-store";

const ORDERS_KEY = "storynest-mock-orders";
const MonetizationContext = createContext(null);

function read(key, fallback) {
  try {
    const saved = JSON.parse(window.localStorage.getItem(key));
    return saved && typeof saved === "object" ? { ...fallback, ...saved } : fallback;
  } catch {
    return fallback;
  }
}

function write(key, value) {
  try {
    window.localStorage.setItem(key, JSON.stringify(value));
  } catch {
    // Storage can be blocked or full; changes then last for this visit only.
  }
}

const list = (v) => (Array.isArray(v) ? v : []);

const NO_ACCESS = { signedIn: false, bookIds: [], bundleIds: [] };

/**
 * `bundles` (live Supabase rows, drafts only for the admin) and `access` (what the signed-in user has paid for) come from
 * the server layouts via lib/bundles.js getMonetizationData(), so unlock state is never read from the browser.
 * Only the admin Orders screen still keeps mock orders in localStorage (replaced when real payments arrive in Phase 5).
 */
export function MonetizationProvider({ children, bundles = [], access = NO_ACCESS }) {
  const [newOrders, setNewOrders] = useState([]);
  const [orderPatches, setOrderPatches] = useState({}); // admin changes to an order: { [id]: { status, accessGranted } }
  const [ordersReady, setOrdersReady] = useState(false);
  const [unlockRequest, setUnlockRequest] = useState(null);
  const openUnlock = useCallback((request) => setUnlockRequest(request), []);
  const closeUnlock = useCallback(() => setUnlockRequest(null), []);

  // Read after mount so server and client render the same HTML.
  useEffect(() => {
    const load = () => {
      const o = read(ORDERS_KEY, {});
      setNewOrders(list(o.orders).map(normalizeOrder));
      setOrderPatches(o.patches && typeof o.patches === "object" && !Array.isArray(o.patches) ? o.patches : {});
    };
    load();
    setOrdersReady(true);
    const sync = (e) => {
      if (e.key === ORDERS_KEY) load();
    };
    window.addEventListener("storage", sync);
    return () => window.removeEventListener("storage", sync);
  }, []);

  // Save only after the first read, so the empty initial state never overwrites saved data.
  useEffect(() => {
    if (ordersReady) write(ORDERS_KEY, { orders: newOrders, patches: orderPatches });
  }, [ordersReady, newOrders, orderPatches]);

  const publishedBundles = useMemo(() => bundles.filter((b) => b.status !== "draft"), [bundles]);
  const unlockedBooks = useMemo(() => new Set(access.bookIds), [access.bookIds]);
  const unlockedBundles = useMemo(() => new Set(access.bundleIds), [access.bundleIds]);

  const orders = useMemo(
    () =>
      [...(SHOW_MOCK_CATALOG ? mockOrders : []), ...newOrders]
        .map((o) => ({ ...o, ...orderPatches[o.id] }))
        .sort((a, b) => new Date(b.createdAt) - new Date(a.createdAt)),
    [newOrders, orderPatches],
  );

  // Free, or covered by a paid order (the book itself or a bundle containing it). Accepts a book id or a book object.
  const isBookUnlocked = useCallback(
    (bookOrId) => {
      const id = typeof bookOrId === "object" && bookOrId !== null ? bookOrId.id : bookOrId;
      return getBookMonetization(bookOrId).isFree || unlockedBooks.has(Number(id));
    },
    [unlockedBooks],
  );

  const value = useMemo(
    () => ({
      ready: true,
      signedIn: access.signedIn,
      isBookUnlocked,
      isBundleUnlocked: (bundleId) => unlockedBundles.has(bundleId) || Boolean(bundles.find((b) => b.id === bundleId)?.isUnlocked),

      // Bundles: `bundles` includes drafts (admin layout only), `publishedBundles` is what the public site shows.
      bundles,
      publishedBundles,

      // Mock orders for /admin/orders (browser only until Phase 5). Changing one doesn't change real access.
      orders,
      addOrder: (order) => {
        const last = orders.reduce((n, o) => Math.max(n, Number(/(\d+)$/.exec(o.id)?.[1]) || 0), 1000);
        const txn = Array.from(crypto.getRandomValues(new Uint8Array(4)), (b) => b.toString(16).padStart(2, "0")).join("").toUpperCase();
        const created = { id: `SN-${last + 1}`, transactionId: `TXN-${txn}`, createdAt: new Date().toISOString(), status: "paid", accessGranted: true, unlockedItems: [], ...order };
        setNewOrders((l) => [...l, created]);
        return created;
      },
      setOrderAccess: (order, granted) => setOrderPatches((p) => ({ ...p, [order.id]: { ...p[order.id], accessGranted: granted } })),
      refundOrder: (order) => setOrderPatches((p) => ({ ...p, [order.id]: { ...p[order.id], status: "refunded", accessGranted: false } })),

      // The checkout dialog. openUnlock({ book: { id, title, priceUsd, priceBdt } }) or openUnlock({ bundleId }).
      unlockRequest,
      openUnlock,
      closeUnlock,
    }),
    [access.signedIn, isBookUnlocked, unlockedBundles, bundles, publishedBundles, orders, unlockRequest, openUnlock, closeUnlock],
  );

  return <MonetizationContext.Provider value={value}>{children}</MonetizationContext.Provider>;
}

export function useMonetization() {
  const context = useContext(MonetizationContext);
  if (!context) throw new Error("useMonetization must be used inside MonetizationProvider");
  return context;
}
__SN_EOF__
mkdir -p "components/admin"
cat > "components/admin/BundleForm.jsx" <<'__SN_EOF__'
"use client";

import { useEffect, useRef, useState } from "react";
import Image from "next/image";
import Link from "next/link";
import { useRouter } from "next/navigation";
import { Reorder, useDragControls } from "framer-motion";
import { ArrowDown, ArrowUp, GripVertical, ImagePlus, Plus, Search, Trash2 } from "lucide-react";
import { createBundle, deleteBundle, updateBundle } from "@/app/admin/_actions/bundles";
import { AGE_LEVELS } from "@/lib/constants";
import { extOf } from "@/lib/media-refs";
import { formatAmount, savingsPercent, slugify } from "@/lib/mock-store";
import { createClient } from "@/lib/supabase/client";
import { MEDIA_BUCKET } from "@/lib/supabase/config";
import ConfirmDialog from "./ConfirmDialog";

const input = "mt-1 w-full rounded-xl border border-[#3D2C2E]/15 bg-white px-3 py-2 font-normal focus:border-[#FF6B6B] focus:outline-none focus:ring-2 focus:ring-[#FF6B6B]/20";
const card = "space-y-4 rounded-2xl border border-[#3D2C2E]/10 bg-white p-6 shadow-sm";
const smallButton = "inline-flex items-center gap-1 rounded-full border border-[#3D2C2E]/15 bg-white px-3 py-1.5 text-sm font-semibold hover:border-[#FF6B6B] disabled:pointer-events-none disabled:opacity-40";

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

/** Shared by /admin/bundles/new (no `initial`) and /admin/bundles/[id]/edit. Saves to Supabase through guarded server actions. */
export default function BundleForm({ initial, books }) {
  const router = useRouter();
  const editing = Boolean(initial);

  const [f, setF] = useState({
    title: initial?.title ?? "",
    titleBn: initial?.titleBnRaw ?? "",
    slug: initial?.slug ?? "",
    description: initial?.description ?? "",
    descriptionBn: initial?.descriptionBnRaw ?? "",
    ageLevel: initial?.ageLevel ?? 2,
    priceUsd: initial ? String(initial.priceUsd) : "",
    priceBdt: initial ? String(initial.priceBdt) : "",
  });
  const [slugTouched, setSlugTouched] = useState(editing); // an existing bundle's link never changes by itself
  const [published, setPublished] = useState(initial ? initial.status !== "draft" : true);
  const [featured, setFeatured] = useState(initial ? initial.featured : true);
  const [cover, setCover] = useState(initial?.hasCover ? initial.coverUrl : null); // what the preview shows
  const [coverFile, setCoverFile] = useState(null); // a newly picked file, uploaded on save
  const blobUrl = useRef(null);
  const [saving, setSaving] = useState(false);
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

  useEffect(() => () => blobUrl.current && URL.revokeObjectURL(blobUrl.current), []);
  const chooseCover = (file) => {
    if (!file) return;
    if (!file.type.startsWith("image/")) return setError("Please choose an image file.");
    if (file.size > 8 * 1024 * 1024) return setError("That image is over 8 MB. Choose a smaller one.");
    if (blobUrl.current) URL.revokeObjectURL(blobUrl.current);
    blobUrl.current = URL.createObjectURL(file);
    setCoverFile(file);
    setCover(blobUrl.current);
    setError("");
  };
  const removeCover = () => {
    setCoverFile(null);
    setCover(null);
  };
  const pickCover = (e) => {
    const file = e.target.files?.[0];
    e.target.value = "";
    chooseCover(file);
  };

  const save = async (e) => {
    e.preventDefault();
    if (saving) return;
    const title = f.title.trim();
    if (!title) return setError("The English title is required.");
    if (!selected.length) return setError("Add at least one book to the bundle.");
    if (paidCount > 0 && !(usd > 0 && bdt > 0)) return setError("Enter the bundle price in both USD and BDT.");
    if (paidCount === 0 && (usd < 0 || bdt < 0)) return setError("Prices can't be negative.");

    setSaving(true);
    setError("");
    let uploaded = null;
    try {
      let coverUrl = coverFile ? null : cover && cover !== blobUrl.current ? cover : null;
      if (coverFile) {
        // Straight from the browser to the public bucket with the admin session (Server Actions only take small JSON).
        const supabase = createClient();
        const path = `bundles/${crypto.randomUUID()}.${extOf(coverFile.name)}`;
        const { error: upErr } = await supabase.storage.from(MEDIA_BUCKET).upload(path, coverFile, { contentType: coverFile.type, cacheControl: "31536000" });
        if (upErr) throw new Error(`Couldn't upload the cover: ${upErr.message}`);
        uploaded = path;
        coverUrl = supabase.storage.from(MEDIA_BUCKET).getPublicUrl(path).data.publicUrl;
      }
      const payload = {
        title,
        titleBn: f.titleBn,
        slug: f.slug,
        description: f.description,
        descriptionBn: f.descriptionBn,
        coverUrl,
        ageLevel: Number(f.ageLevel),
        priceUsd: usd || 0,
        priceBdt: bdt || 0,
        featured,
        published,
        bookIds: ids,
      };
      const res = editing ? await updateBundle(initial.id, payload) : await createBundle(payload);
      if (res?.error) throw new Error(res.error);
      router.push("/admin/bundles");
      router.refresh();
    } catch (err) {
      if (uploaded) await createClient().storage.from(MEDIA_BUCKET).remove([uploaded]); // best effort: don't leave an orphan file
      setError(err.message || "Something went wrong. Nothing was saved.");
      setSaving(false);
    }
  };

  const doDelete = async () => {
    setSaving(true);
    const res = await deleteBundle(initial.id);
    if (res?.error) {
      setSaving(false);
      setConfirmDelete(false);
      return setError(res.error);
    }
    router.push("/admin/bundles");
    router.refresh();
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
                <button type="button" className={smallButton} onClick={removeCover}>Remove</button>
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
            <button type="submit" disabled={saving} className="w-full rounded-full bg-[#FF6B6B] px-8 py-3 font-semibold text-white hover:bg-[#E05252] disabled:opacity-60">
              {saving ? "Saving…" : editing ? "Save Bundle" : "Create Bundle"}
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
        onConfirm={doDelete}
        onCancel={() => setConfirmDelete(false)}
      >
        The bundle and its cover are removed from the site right away. The books inside it are not deleted. A bundle that has orders can&apos;t be deleted; unpublish it instead.
      </ConfirmDialog>
    </form>
  );
}
__SN_EOF__
mkdir -p "components/admin"
cat > "components/admin/BundleBuilder.jsx" <<'__SN_EOF__'
import BundleForm from "./BundleForm";

/** Create (no `initial`) or edit (`initial` = the bundle row loaded on the server). */
export default function BundleBuilder({ initial = null, books }) {
  return <BundleForm key={initial?.id ?? "new"} initial={initial} books={books} />;
}
__SN_EOF__
mkdir -p "components/admin"
cat > "components/admin/BundlesAdminList.jsx" <<'__SN_EOF__'
"use client";

import { useMemo, useState } from "react";
import Image from "next/image";
import Link from "next/link";
import { useRouter } from "next/navigation";
import { Star } from "lucide-react";
import { deleteBundle, toggleBundlePublished } from "@/app/admin/_actions/bundles";
import { AGE_LEVELS } from "@/lib/constants";
import { formatAmount, getBundleStats } from "@/lib/mock-store";
import ConfirmDialog from "./ConfirmDialog";

const TABS = [
  ["all", "All", () => true],
  ["published", "Published", (b) => b.status !== "draft"],
  ["draft", "Draft", (b) => b.status === "draft"],
];

/** Bundles table for /admin/bundles. `bundles` are the live Supabase rows (drafts included), loaded on the server. */
export default function BundlesAdminList({ bundles, loadError = "" }) {
  const router = useRouter();
  const [tab, setTab] = useState("all");
  const [toDelete, setToDelete] = useState(null);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState(loadError);

  const run = async (fn) => {
    setBusy(true);
    setError("");
    const res = await fn();
    setBusy(false);
    if (res?.error) {
      setError(res.error);
      return false;
    }
    router.refresh();
    return true;
  };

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
      <p className="mb-6 text-sm text-[#3D2C2E]/70">Published bundles show on the public site right away.</p>
      {error && <p role="alert" className="mb-4 rounded-xl bg-red-50 p-3 text-sm font-semibold text-red-700">{error}</p>}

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
                        <button type="button" disabled={busy} aria-label={`${published ? "Unpublish" : "Publish"} ${b.title}`} title={published ? "Click to unpublish" : "Click to publish"} onClick={() => run(() => toggleBundlePublished(b.id, !published))} className={`whitespace-nowrap rounded-full px-2.5 py-1 text-xs font-bold disabled:opacity-60 ${published ? "bg-[#06D6A0]/20 text-[#1f6b55]" : "bg-[#FFD166]/50 text-[#3D2C2E]"}`}>{published ? "Published" : "Draft"}</button>
                        {b.featured && (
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
        busy={busy}
        onConfirm={async () => {
          if (await run(() => deleteBundle(toDelete.id))) setToDelete(null);
        }}
        onCancel={() => setToDelete(null)}
      >
        The bundle is removed from the site right away. The books inside it are not deleted.
      </ConfirmDialog>
    </>
  );
}
__SN_EOF__
mkdir -p "components/admin"
cat > "components/admin/BookBuilder.jsx" <<'__SN_EOF__'
"use client";

import { useEffect, useRef, useState } from "react";
import Link from "next/link";
import { useRouter } from "next/navigation";
import { Archive, ArchiveRestore, ArrowDown, ArrowLeftRight, ArrowUp, Copy, ExternalLink, ImagePlus, Lock, Trash2, X } from "lucide-react";
import { useMonetization } from "@/context/MonetizationContext";
import { createClient } from "@/lib/supabase/client";
import { MEDIA_BUCKET } from "@/lib/supabase/config";
import { extOf, pageBucket } from "@/lib/media-refs";
import { bulkUpdateBookStatus, createBook, deleteBook, duplicateBook, updateBook } from "@/app/admin/_actions/books";
import { setBookBundles } from "@/app/admin/_actions/bundles";
import { STATUS_LABELS } from "@/lib/book-model";
import { splitStory } from "@/lib/splitStory";
import { AGE_LEVELS, DEFAULT_TEMPLATE, PLACEHOLDER_COVER, TEMPLATES } from "@/lib/constants";
import ConfirmDialog from "./ConfirmDialog";
import TemplateCard from "./TemplateCard";

const MAX_BYTES = 10 * 1024 * 1024; // matches the bucket limit in schema.sql
const input = "mt-1 w-full rounded-xl border border-muted-gray/50 bg-white px-3 py-2 font-normal";
const smallButton = "inline-flex items-center gap-1 rounded-full border border-muted-gray/50 bg-white px-3 py-1.5 text-sm font-semibold hover:border-primary-accent disabled:pointer-events-none disabled:opacity-40";

let seq = 0;
const newKey = () => `page-${++seq}`;
const byName = (a, b) => a.name.localeCompare(b.name, undefined, { numeric: true });

// One page (or one spread). `file/url/preview` is the main (left) image, `*2` is the right-hand image of an Open Spread.
const blankPage = (over = {}) => ({
  key: newKey(),
  text: "",
  file: null,
  url: null,
  preview: null,
  file2: null,
  url2: null,
  preview2: null,
  ...over,
});

// One image slot of an Open Spread card.
function ImageSlot({ label, preview, alt, onPick, addLabel, onClear }) {
  return (
    <div className="space-y-2">
      <p className="text-xs font-bold uppercase tracking-wide text-text-dark/60">{label}</p>
      <div className="flex aspect-[4/3] items-center justify-center overflow-hidden rounded-xl bg-secondary-accent/20 text-sm text-text-dark/60">
        {preview ? (
          // eslint-disable-next-line @next/next/no-img-element
          <img src={preview} alt={alt} className="h-full w-full object-contain" />
        ) : (
          "No image"
        )}
      </div>
      <div className="flex flex-wrap gap-2">
        <label className={`${smallButton} cursor-pointer`}>
          {preview ? "Replace" : addLabel}
          <input type="file" accept="image/*" className="sr-only" onChange={(e) => { onPick(Array.from(e.target.files)); e.target.value = ""; }} />
        </label>
        {preview && onClear && (
          <button type="button" className={`${smallButton} text-red-600`} onClick={onClear}>Remove right image</button>
        )}
      </div>
    </div>
  );
}

function AltText({ label, value, onChange }) {
  return (
    <details className="rounded-xl border border-muted-gray/40 px-3 py-2">
      <summary className="cursor-pointer text-sm font-semibold">
        Optional Read-to-Me / Alt text{value.trim() && <span className="ml-2 text-xs font-bold text-support-green">added</span>}
      </summary>
      <textarea
        aria-label={label}
        className="mt-2 min-h-20 w-full rounded-xl border border-muted-gray/50 p-3"
        value={value}
        onChange={(e) => onChange(e.target.value)}
        placeholder="Describe the picture, or type the words so “Read to Me” can say them aloud."
      />
    </details>
  );
}

// categoryOptions: [{ name }] from the categories table. collectionOptions: [{ id, title }] from the collections table.
export default function BookBuilder({ initial, initialTemplate, categoryOptions = [], collectionOptions = [] }) {
  const router = useRouter();
  const { bundles } = useMonetization();
  const editing = Boolean(initial);

  const [template, setTemplate] = useState(initial?.template ?? initialTemplate ?? DEFAULT_TEMPLATE);
  const [meta, setMeta] = useState({
    title: initial?.title ?? "",
    titleBn: initial?.titleBn ?? "",
    author: initial?.author ?? "",
    category: initial?.category ?? categoryOptions[0]?.name ?? "",
    ageLevel: initial?.ageLevel ?? 3,
    description: initial?.description ?? "",
    descriptionBn: initial?.descriptionBn ?? "",
    featured: initial?.featured ?? false,
  });
  const [cover, setCover] = useState({ file: null, url: initial?.coverUrl ?? null, preview: initial?.coverUrl ?? null });
  const [pages, setPages] = useState(() =>
    (initial?.pages ?? []).map((p) =>
      // `url` is what gets saved (a public URL or a private "paid/…" path); `preview` is what the thumbnail shows (a signed URL for private pages).
      blankPage({ text: p.text, url: p.illustrationRef ?? p.illustration, preview: p.illustration, url2: p.secondaryRef ?? p.secondary, preview2: p.secondary }),
    ),
  );
  const [pricing, setPricing] = useState({
    isFree: initial?.isFree ?? true,
    priceUsd: initial && !initial.isFree ? (initial.priceUsdCents / 100).toFixed(2) : "",
    priceBdt: initial && !initial.isFree ? String(initial.priceBdt) : "",
    previewPages: String(initial?.previewPages ?? 2),
  });
  const [collectionIds, setCollectionIds] = useState(initial?.collectionIds ?? []);
  const [bundleIds, setBundleIds] = useState(() => new Set(initial ? bundles.filter((b) => b.bookIds.includes(initial.id)).map((b) => b.id) : []));
  const [coverRatio, setCoverRatio] = useState("3/4");
  const [status, setBookStatus] = useState(initial?.status ?? "draft");
  const [confirm, setConfirm] = useState(null); // "delete" | null
  const [actionBusy, setActionBusy] = useState(false);
  const [actionError, setActionError] = useState("");
  const [splitOpen, setSplitOpen] = useState(false);
  const [story, setStory] = useState("");
  const [mode, setMode] = useState("blank");
  const [splitMessage, setSplitMessage] = useState("");
  const [error, setError] = useState("");
  const [progress, setProgress] = useState("");
  const [saving, setSaving] = useState(false);
  const [savingAs, setSavingAs] = useState("");

  const isSplit = template === "split";
  const isSpread = template === "double_image";
  const unit = isSpread ? "Spread" : "Page";

  // Remember every blob: preview URL so they can be released when the page closes.
  const blobs = useRef(new Set());
  useEffect(() => {
    const set = blobs.current;
    return () => set.forEach((u) => URL.revokeObjectURL(u));
  }, []);
  const preview = (file) => {
    const u = URL.createObjectURL(file);
    blobs.current.add(u);
    return u;
  };
  const release = (u) => {
    if (u && blobs.current.delete(u)) URL.revokeObjectURL(u);
  };

  const setPrice = (k) => (e) => setPricing((v) => ({ ...v, [k]: e.target.value }));
  const previewCount = Math.max(0, Math.floor(Number(pricing.previewPages)) || 0);

  const setField = (k) => (e) => setMeta((m) => ({ ...m, [k]: e.target.type === "checkbox" ? e.target.checked : e.target.value }));

  const toggleBundle = (id) =>
    setBundleIds((s) => {
      const next = new Set(s);
      next.has(id) ? next.delete(id) : next.add(id);
      return next;
    });
  const addCollection = (id) => setCollectionIds((l) => (l.includes(id) ? l : [...l, id]));

  // Switching templates keeps the pages. Right-hand images only exist in Open Spread, so leaving it asks first.
  const changeTemplate = (next) => {
    if (next === template) return;
    if (isSpread && pages.some((p) => p.preview2)) {
      if (!window.confirm("Only Open Spread uses right-hand images. Switching will remove them from this book. Continue?")) return;
      setPages((prev) =>
        prev.map((p) => {
          release(p.preview2);
          return { ...p, file2: null, url2: null, preview2: null };
        }),
      );
    }
    setTemplate(next);
    setSplitOpen(false);
    setError("");
  };

  // Keeps only usable image files and reports the rest.
  const pickImages = (fileList) => {
    const good = [];
    const skipped = [];
    for (const f of fileList) {
      if (!f.type.startsWith("image/")) skipped.push(`${f.name} (not an image)`);
      else if (f.size > MAX_BYTES) skipped.push(`${f.name} (over 10 MB)`);
      else good.push(f);
    }
    setError(skipped.length ? `Skipped: ${skipped.join(", ")}` : "");
    return good;
  };

  const chooseCover = (fileList) => {
    const [file] = pickImages(fileList);
    if (!file) return;
    release(cover.preview);
    setCover({ file, url: cover.url, preview: preview(file) });
  };

  const addPages = (fileList) => {
    const files = pickImages(fileList).sort(byName);
    if (!files.length) return;

    if (!isSpread) {
      const added = files.map((file) => blankPage({ file, preview: preview(file) }));
      setPages((prev) => [...prev, ...added]);
      return;
    }

    // Open Spread: pair files in order (1st = left, 2nd = right). A last spread that has no right image yet gets filled first.
    const next = [...pages];
    const queue = [...files];
    const tail = next[next.length - 1];
    if (tail && !tail.preview2) {
      const file2 = queue.shift();
      next[next.length - 1] = { ...tail, file2, url2: null, preview2: preview(file2) };
    }
    while (queue.length) {
      const left = queue.shift();
      const right = queue.shift();
      next.push(blankPage({ file: left, preview: preview(left), ...(right ? { file2: right, preview2: preview(right) } : {}) }));
    }
    setPages(next);
  };

  // side 1 = main/left image, side 2 = right image of an Open Spread
  const replaceImage = (key, fileList, side = 1) => {
    const [file] = pickImages(fileList);
    if (!file) return;
    setPages((prev) =>
      prev.map((p) => {
        if (p.key !== key) return p;
        if (side === 2) {
          release(p.preview2);
          return { ...p, file2: file, preview2: preview(file) };
        }
        release(p.preview);
        return { ...p, file, preview: preview(file) };
      }),
    );
  };

  const clearRight = (key) =>
    setPages((prev) =>
      prev.map((p) => {
        if (p.key !== key) return p;
        release(p.preview2);
        return { ...p, file2: null, url2: null, preview2: null };
      }),
    );

  const swapSides = (key) =>
    setPages((prev) =>
      prev.map((p) =>
        p.key === key
          ? { ...p, file: p.file2, url: p.url2, preview: p.preview2, file2: p.file, url2: p.url, preview2: p.preview }
          : p,
      ),
    );

  const setText = (key, text) => setPages((prev) => prev.map((p) => (p.key === key ? { ...p, text } : p)));

  const move = (i, step) =>
    setPages((prev) => {
      const j = i + step;
      if (j < 0 || j >= prev.length) return prev;
      const next = [...prev];
      [next[i], next[j]] = [next[j], next[i]];
      return next;
    });

  const removePage = (key) =>
    setPages((prev) => {
      const gone = prev.find((p) => p.key === key);
      release(gone?.preview);
      release(gone?.preview2);
      return prev.filter((p) => p.key !== key);
    });

  const applySplit = () => {
    const chunks = splitStory(story, mode);
    if (!chunks.length) return setSplitMessage("Paste some story text first.");
    const needImages = Math.max(0, chunks.length - pages.length);
    setPages((prev) => {
      const next = [...prev];
      chunks.forEach((text, i) => {
        if (next[i]) next[i] = { ...next[i], text };
        else next.push(blankPage({ text }));
      });
      return next;
    });
    setSplitMessage(
      `Split into ${chunks.length} page${chunks.length === 1 ? "" : "s"}.` +
        (needImages ? ` ${needImages} new card${needImages === 1 ? " needs" : "s need"} an image.` : "") +
        (pages.length > chunks.length ? ` Cards ${chunks.length + 1}–${pages.length} were left as they were.` : ""),
    );
  };

  const dropHandlers = (onFiles) => ({
    onDragOver: (e) => e.preventDefault(),
    onDrop: (e) => {
      e.preventDefault();
      onFiles(Array.from(e.dataTransfer.files));
    },
  });

  // target: "draft" | "published" | "keep" (save changes without touching the current status).
  const submit = async (target) => {
    setError("");
    const nextStatus = target === "keep" ? status : target;
    const publishing = nextStatus === "published";

    const title = meta.title.trim();
    const author = meta.author.trim();
    const category = meta.category.trim();
    if (!title) return setError("A title is required.");
    if (publishing && (!author || !meta.category.trim())) return setError("Title, author and category are required to publish. Save as Draft to finish later.");
    if (publishing && pages.length === 0) return setError("Add at least one page before publishing. Save as Draft to finish later.");
    for (const [i, p] of pages.entries()) {
      if (!p.file && !p.url) return setError(`${unit} ${i + 1} needs ${isSpread ? "a left" : "an"} image.`);
      if (isSplit && !p.text.trim()) return setError(`Page ${i + 1} needs some story text.`);
    }

    const priceUsd = Number(pricing.priceUsd);
    const priceBdt = Number(pricing.priceBdt);
    if (!pricing.isFree) {
      if (!(priceUsd > 0) || !(priceBdt > 0)) return setError("A paid book needs a price in both USD and BDT.");
      if (!Number.isFinite(Number(pricing.previewPages)) || Number(pricing.previewPages) < 0) return setError("Preview pages can't be negative.");
    }
    const priceFields = pricing.isFree
      ? { isFree: true, priceUsdCents: 0, priceBdt: 0, previewPages: previewCount }
      : { isFree: false, priceUsdCents: Math.round(priceUsd * 100), priceBdt: Math.round(priceBdt), previewPages: previewCount };

    setSaving(true);
    setSavingAs(target);
    const supabase = createClient();
    const uploaded = []; // { bucket, path } of every file this save uploaded, so a failed save can remove them

    // Files go straight from the browser to storage with the admin's session. Where they go depends on the page:
    // covers, free books and the preview pages of paid books -> public storynest-media (saved as a public URL);
    // later pages of a paid book -> private storynest-paid-media (saved as a "paid/…" path). The server re-checks the placement when saving.
    const upload = async (file, bucket, folder) => {
      const path = `${folder}/${crypto.randomUUID()}.${extOf(file.name)}`;
      const { error: err } = await supabase.storage.from(bucket).upload(path, file, { contentType: file.type, cacheControl: bucket === MEDIA_BUCKET ? "31536000" : "3600" });
      if (err) throw new Error(`Couldn't upload ${file.name}: ${err.message}`);
      uploaded.push({ bucket, path });
      return bucket === MEDIA_BUCKET ? supabase.storage.from(bucket).getPublicUrl(path).data.publicUrl : path;
    };
    const uploadPage = (file, pageNumber) => {
      const bucket = pageBucket(priceFields, pageNumber);
      return upload(file, bucket, bucket === MEDIA_BUCKET ? "pages" : "paid/pending");
    };

    try {
      const newCount =
        pages.filter((p) => p.file).length + (isSpread ? pages.filter((p) => p.file2).length : 0) + (cover.file ? 1 : 0);
      setProgress(newCount ? `Uploading ${newCount} image${newCount === 1 ? "" : "s"}…` : "Saving…");

      // Cover, page images and right-hand images all upload in parallel; allSettled lets us
      // clean up the ones that did succeed if another fails.
      const results = await Promise.allSettled([
        cover.file ? upload(cover.file, MEDIA_BUCKET, "covers") : Promise.resolve(cover.url),
        ...pages.map((p, i) => (p.file ? uploadPage(p.file, i + 1) : Promise.resolve(p.url))),
        ...(isSpread ? pages.map((p, i) => (p.file2 ? uploadPage(p.file2, i + 1) : Promise.resolve(p.preview2 ? p.url2 : null))) : []),
      ]);
      const failed = results.find((r) => r.status === "rejected");
      if (failed) throw failed.reason;
      const urls = results.map((r) => r.value);
      const coverUrl = urls[0];
      const pageUrls = urls.slice(1, 1 + pages.length);
      const secondUrls = isSpread ? urls.slice(1 + pages.length) : [];

      setProgress("Saving…");
      const payload = {
        title,
        titleBn: meta.titleBn.trim(),
        author,
        category,
        ageLevel: Number(meta.ageLevel),
        description: meta.description.trim(),
        descriptionBn: meta.descriptionBn.trim(),
        coverUrl: coverUrl || null,
        featured: meta.featured,
        template,
        status: nextStatus,
        ...priceFields,
        collectionIds,
        pages: pages.map((p, i) => ({ text: p.text.trim(), illustration: pageUrls[i], secondary: isSpread ? secondUrls[i] || null : null })),
      };
      const res = editing ? await updateBook(initial.id, payload) : await createBook(payload);
      if (res?.error) throw new Error(res.error);
      const savedId = res.id;

      // Bundle membership lives in bundle_books; the book is already saved, so a failure here is reported without losing it.
      if (savedId) {
        const bres = await setBookBundles(savedId, [...bundleIds]);
        if (bres?.error) throw new Error(`The book was saved, but its bundles weren't updated: ${bres.error}`);
      }

      router.push("/admin/books");
      router.refresh();
    } catch (err) {
      for (const f of uploaded) await supabase.storage.from(f.bucket).remove([f.path]); // best effort
      setError(err.message || "Something went wrong. Nothing was saved.");
      setSaving(false);
      setSavingAs("");
      setProgress("");
    }
  };

  // ----- Edit-page actions (the same helpers /admin/books uses) -----
  const runAction = async (fn) => {
    setActionBusy(true);
    setActionError("");
    await fn();
    setActionBusy(false);
  };
  const onDuplicate = () =>
    runAction(async () => {
      const res = await duplicateBook(initial.id);
      if (res.error) return setActionError(res.error);
      router.push(`/admin/books/${res.id}/edit`);
      router.refresh();
    });
  const onToggleArchive = () =>
    runAction(async () => {
      const next = status === "archived" ? "published" : "archived";
      const res = await bulkUpdateBookStatus([initial.id], next);
      if (res.error) return setActionError(res.error);
      setBookStatus(next);
      router.refresh();
    });
  const onDelete = async () => {
    setActionBusy(true);
    setActionError("");
    const res = await deleteBook([initial.id]);
    if (res.error) {
      setActionBusy(false);
      return setActionError(res.error);
    }
    router.push("/admin/books");
    router.refresh();
  };

  // Paid books: the first `previewCount` pages are the free preview, the rest sit behind the paywall.
  const accessBadge = (i) =>
    pricing.isFree ? null : i < previewCount ? (
      <span className="inline-flex items-center rounded-full bg-[#06D6A0] px-2.5 py-0.5 text-xs font-bold text-white">Public Preview</span>
    ) : (
      <span className="inline-flex items-center gap-1 rounded-full bg-[#FFD166]/60 px-2.5 py-0.5 text-xs font-bold text-[#3D2C2E]">
        <Lock size={12} aria-hidden="true" /> Locked Paid
      </span>
    );

  const moveButtons = (p, i) => (
    <>
      <button type="button" className={smallButton} disabled={i === 0} onClick={() => move(i, -1)}><ArrowUp size={16} aria-hidden="true" /> Move up</button>
      <button type="button" className={smallButton} disabled={i === pages.length - 1} onClick={() => move(i, 1)}><ArrowDown size={16} aria-hidden="true" /> Move down</button>
      <button type="button" className={`${smallButton} text-red-600`} onClick={() => removePage(p.key)}><Trash2 size={16} aria-hidden="true" /> Remove</button>
    </>
  );

  return (
    <form onSubmit={(e) => e.preventDefault()} className="space-y-8" noValidate>
      <div className="flex flex-wrap items-center justify-between gap-3">
        <h1 className="flex flex-wrap items-center gap-3 text-3xl font-bold">
          {editing ? "Edit book" : "New book"}
          {editing && (
            <span className={`rounded-full px-3 py-1 text-xs font-bold ${status === "published" ? "bg-[#06D6A0]/20 text-[#1f6b55]" : status === "draft" ? "bg-[#FFD166]/50" : "bg-[#9CA3AF]/25 text-[#3D2C2E]/70"}`}>{STATUS_LABELS[status]}</span>
          )}
        </h1>
        <Link href="/admin/books" className="text-sm font-semibold text-primary-accent hover:underline">← Back to books</Link>
      </div>

      {editing && (
        <div className="space-y-2">
          <div role="group" aria-label="Book actions" className="flex flex-wrap gap-2">
            <a href={`/books/${initial.id}/read`} target="_blank" rel="noopener" className={smallButton}><ExternalLink size={16} aria-hidden="true" /> View in Reader</a>
            <button type="button" className={smallButton} disabled={actionBusy || saving} onClick={onDuplicate}><Copy size={16} aria-hidden="true" /> Duplicate Book</button>
            <button type="button" className={smallButton} disabled={actionBusy || saving} onClick={onToggleArchive}>
              {status === "archived" ? <ArchiveRestore size={16} aria-hidden="true" /> : <Archive size={16} aria-hidden="true" />} {status === "archived" ? "Restore" : "Archive"}
            </button>
            <button type="button" className={`${smallButton} text-red-600`} disabled={actionBusy || saving} onClick={() => (setActionError(""), setConfirm("delete"))}><Trash2 size={16} aria-hidden="true" /> Delete Book</button>
          </div>
          {actionError && !confirm && <p role="alert" className="rounded-xl bg-red-50 p-3 text-sm font-semibold text-red-700">{actionError}</p>}
        </div>
      )}

      <fieldset disabled={saving} className="grid gap-6 rounded-2xl bg-white p-6 shadow md:grid-cols-[1fr_240px]">
        <legend className="sr-only">Book details</legend>

        <div className="md:col-span-2">
          <p id="template-label" className="text-sm font-semibold">Book template</p>
          <div role="group" aria-labelledby="template-label" className="mt-2 grid gap-3 md:grid-cols-3">
            {Object.keys(TEMPLATES).map((t) => (
              <TemplateCard key={t} template={t} selected={template === t} onSelect={changeTemplate} />
            ))}
          </div>
        </div>

        <div className="grid gap-4 sm:grid-cols-2">
          <label className="text-sm font-semibold">Title (English)
            <input className={input} value={meta.title} onChange={setField("title")} aria-required="true" />
          </label>
          <label className="text-sm font-semibold">Title (বাংলা)
            <input className={input} value={meta.titleBn} onChange={setField("titleBn")} lang="bn" />
          </label>
          <label className="text-sm font-semibold">Author
            <input className={input} value={meta.author} onChange={setField("author")} aria-required="true" />
          </label>
          <label className="text-sm font-semibold">Category
            <input className={input} list="categories" value={meta.category} onChange={setField("category")} aria-required="true" />
            <datalist id="categories">{categoryOptions.map((c) => <option key={c.name} value={c.name} />)}</datalist>
          </label>
          <label className="text-sm font-semibold">Age level
            <select className={input} value={meta.ageLevel} onChange={setField("ageLevel")}>
              {Object.entries(AGE_LEVELS).map(([n, l]) => <option key={n} value={n}>{n} · {l.name} (ages {l.ages})</option>)}
            </select>
          </label>
          <label className="flex items-center gap-3 self-end pb-2 text-sm font-semibold">
            <input type="checkbox" checked={meta.featured} onChange={setField("featured")} className="h-5 w-5 accent-primary-accent" />
            Featured on the home page
          </label>
          <label className="text-sm font-semibold sm:col-span-2">Description (English)
            <textarea className={input} rows={4} value={meta.description} onChange={setField("description")} />
          </label>
          <label className="text-sm font-semibold sm:col-span-2">Description (বাংলা)
            <textarea className={input} rows={4} value={meta.descriptionBn} onChange={setField("descriptionBn")} lang="bn" />
          </label>

          <div className="sm:col-span-2">
            <p id="collections-label" className="text-sm font-semibold">Collections</p>
            <div className="mt-1 flex flex-wrap items-center gap-2 rounded-xl border border-muted-gray/50 bg-white px-2 py-2">
              {collectionIds.map((cid) => {
                const c = collectionOptions.find((o) => o.id === cid);
                return (
                  <span key={cid} className="inline-flex items-center gap-1 rounded-full bg-[#FFD166]/40 py-0.5 pl-3 pr-1 text-sm font-semibold">
                    {c?.title ?? `Collection ${cid}`}
                    <button type="button" aria-label={`Remove collection ${c?.title ?? cid}`} onClick={() => setCollectionIds((l) => l.filter((x) => x !== cid))} className="flex h-5 w-5 items-center justify-center rounded-full hover:bg-[#3D2C2E]/10">
                      <X size={12} aria-hidden="true" />
                    </button>
                  </span>
                );
              })}
              <select
                aria-labelledby="collections-label"
                value=""
                onChange={(e) => e.target.value && addCollection(Number(e.target.value))}
                disabled={collectionOptions.every((o) => collectionIds.includes(o.id))}
                className="min-w-[10rem] flex-1 bg-transparent px-1 py-1 text-sm font-normal focus:outline-none disabled:opacity-50"
              >
                <option value="">{collectionOptions.length === 0 ? "No collections yet" : collectionIds.length ? "Add another…" : "Add to a collection…"}</option>
                {collectionOptions.filter((o) => !collectionIds.includes(o.id)).map((o) => <option key={o.id} value={o.id}>{o.title}</option>)}
              </select>
            </div>
            <p className="mt-1 text-xs text-text-dark/60"><Link href="/admin/collections" className="font-semibold text-primary-accent hover:underline">Manage collections</Link></p>
          </div>

          <div className="sm:col-span-2">
            <p id="bundles-label" className="text-sm font-semibold">Bundles</p>
            {bundles.length === 0 ? (
              <p className="mt-1 text-sm text-text-dark/60">No bundles yet. <Link href="/admin/bundles/new" className="font-semibold text-primary-accent hover:underline">Create one</Link> to group stories.</p>
            ) : (
              <div role="group" aria-labelledby="bundles-label" className="mt-1 flex flex-wrap gap-2">
                {bundles.map((b) => (
                  <button
                    key={b.id}
                    type="button"
                    aria-pressed={bundleIds.has(b.id)}
                    onClick={() => toggleBundle(b.id)}
                    className={`rounded-full border px-3 py-1 text-sm font-semibold ${bundleIds.has(b.id) ? "border-[#FF6B6B] bg-[#FF6B6B]/12 text-[#E05252]" : "border-muted-gray/50 bg-white hover:border-primary-accent"}`}
                  >
                    {bundleIds.has(b.id) ? "✓ " : "+ "}{b.title}{b.status === "draft" ? " (draft)" : ""}
                  </button>
                ))}
              </div>
            )}
          </div>
        </div>

        <div>
          <div className="flex items-center justify-between gap-2">
            <p className="text-sm font-semibold">Cover image</p>
            <div role="group" aria-label="Cover preview ratio" className="inline-flex rounded-full border border-muted-gray/50 bg-white p-0.5 text-xs font-bold">
              {[["3/4", "3:4"], ["4/5", "4:5"]].map(([v, text]) => (
                <button key={v} type="button" aria-pressed={coverRatio === v} onClick={() => setCoverRatio(v)} className={`rounded-full px-2.5 py-1 ${coverRatio === v ? "bg-primary-accent text-white" : "hover:bg-[#FFD166]/20"}`}>{text}</button>
              ))}
            </div>
          </div>
          <label {...dropHandlers(chooseCover)} style={{ aspectRatio: coverRatio }} className="mt-1 flex cursor-pointer flex-col items-center justify-center gap-2 overflow-hidden rounded-xl border-2 border-dashed border-muted-gray bg-primary-bg text-center text-sm hover:border-primary-accent">
            {cover.preview ? (
              // eslint-disable-next-line @next/next/no-img-element
              <img src={cover.preview} alt="Cover preview" className="h-full w-full object-cover" />
            ) : (
              <>
                <ImagePlus aria-hidden="true" />
                <span className="px-3">Drop a cover here or click to choose</span>
              </>
            )}
            <input type="file" accept="image/*" className="sr-only" onChange={(e) => { chooseCover(Array.from(e.target.files)); e.target.value = ""; }} />
          </label>
        </div>
      </fieldset>

      <fieldset disabled={saving} className="space-y-4 rounded-2xl bg-white p-6 shadow">
        <legend className="sr-only">Pricing and access</legend>
        <h2 className="text-2xl font-bold">Pricing &amp; Access</h2>
        <div role="group" aria-label="Access" className="inline-grid grid-cols-2 gap-1 rounded-full border border-muted-gray/50 bg-white p-1 text-sm font-semibold">
          {[[true, "Free"], [false, "Paid"]].map(([value, text]) => (
            <button
              key={text}
              type="button"
              aria-pressed={pricing.isFree === value}
              onClick={() => setPricing((v) => ({ ...v, isFree: value }))}
              className={`rounded-full px-6 py-1.5 ${pricing.isFree === value ? "bg-primary-accent text-white" : "hover:bg-[#FFD166]/20"}`}
            >
              {text}
            </button>
          ))}
        </div>
        {!pricing.isFree && (
          <div className="grid gap-4 sm:grid-cols-3">
            <label className="text-sm font-semibold">USD price
              <input className={input} type="number" min="0" step="0.01" inputMode="decimal" placeholder="1.99" value={pricing.priceUsd} onChange={setPrice("priceUsd")} />
            </label>
            <label className="text-sm font-semibold">BDT price
              <input className={input} type="number" min="0" step="1" inputMode="numeric" placeholder="199" value={pricing.priceBdt} onChange={setPrice("priceBdt")} />
            </label>
            <label className="text-sm font-semibold">Preview pages
              <input className={input} type="number" min="0" step="1" inputMode="numeric" value={pricing.previewPages} onChange={setPrice("previewPages")} />
            </label>
          </div>
        )}
      </fieldset>

      <section className="space-y-4" aria-labelledby="pages-heading">
        <div className="flex flex-wrap items-end justify-between gap-3">
          <h2 id="pages-heading" className="text-2xl font-bold">{isSpread ? "Spreads" : "Pages"} <span className="text-base font-normal text-text-dark/60">({pages.length})</span></h2>
          {isSplit && (
            <button type="button" onClick={() => setSplitOpen((v) => !v)} aria-expanded={splitOpen} className={smallButton}>
              {splitOpen ? "Hide" : "Paste Full Story"}
            </button>
          )}
        </div>

        {isSplit && splitOpen && (
          <div className="space-y-3 rounded-2xl bg-secondary-accent/25 p-5">
            <label className="block text-sm font-semibold">Paste the whole story
              <textarea className={input} rows={8} value={story} onChange={(e) => setStory(e.target.value)} placeholder="Once upon a time…" />
            </label>
            <fieldset className="flex flex-wrap items-center gap-5 text-sm">
              <legend className="sr-only">Split mode</legend>
              <label className="flex items-center gap-2"><input type="radio" name="mode" checked={mode === "blank"} onChange={() => setMode("blank")} className="accent-primary-accent" /> Blank line between pages</label>
              <label className="flex items-center gap-2"><input type="radio" name="mode" checked={mode === "dashes"} onChange={() => setMode("dashes")} className="accent-primary-accent" /> <code>---</code> on its own line</label>
              <button type="button" onClick={applySplit} className="rounded-full bg-primary-accent px-5 py-2 font-semibold text-white hover:bg-primary-accent-hover">Split into Pages</button>
            </fieldset>
            <p role="status" className="text-sm font-semibold empty:hidden">{splitMessage}</p>
          </div>
        )}

        <label {...dropHandlers(addPages)} className="flex cursor-pointer flex-col items-center gap-2 rounded-2xl border-2 border-dashed border-muted-gray bg-white p-8 text-center hover:border-primary-accent">
          <ImagePlus aria-hidden="true" />
          {isSplit && (
            <>
              <span className="font-semibold">Drop all page illustrations here, or click to choose</span>
              <span className="text-sm text-text-dark/60">New files are sorted by name (2.png before 10.png) and added at the end.</span>
            </>
          )}
          {isSpread && (
            <>
              <span className="font-semibold">Drop all spread images here, or click to choose</span>
              <span className="text-sm text-text-dark/60">Files are sorted by name (2.png before 10.png), then paired into spreads: 1st = left page, 2nd = right page, and so on.</span>
            </>
          )}
          {template === "full_image" && (
            <>
              <span className="font-semibold">Drop all page images here, or click to choose</span>
              <span className="text-sm text-text-dark/60">New files are sorted by name (2.png before 10.png) and added at the end, one page per image.</span>
            </>
          )}
          <input type="file" accept="image/*" multiple className="sr-only" onChange={(e) => { addPages(Array.from(e.target.files)); e.target.value = ""; }} />
        </label>

        <ol className="space-y-4">
          {pages.flatMap((p, i) => [
            ...(!pricing.isFree && i === previewCount
              ? [
                  <li key={`paywall-${p.key}`} aria-label="Paywall starts here" className="flex items-center gap-3 text-xs font-bold uppercase tracking-wide text-amber-700">
                    <span aria-hidden="true" className="h-px flex-1 bg-amber-400" />
                    <span>— Paywall starts below this line —</span>
                    <span aria-hidden="true" className="h-px flex-1 bg-amber-400" />
                  </li>,
                ]
              : []),
            isSplit ? (
              <li key={p.key} className="grid gap-4 rounded-2xl bg-white p-4 shadow md:grid-cols-[220px_1fr]">
                <div className="space-y-2">
                  <p className="flex flex-wrap items-center gap-2 text-sm font-bold uppercase tracking-wide text-primary-accent">Page {i + 1} {accessBadge(i)}</p>
                  <div className="flex aspect-[4/3] items-center justify-center overflow-hidden rounded-xl bg-secondary-accent/20 text-sm text-text-dark/60">
                    {p.preview ? (
                      // eslint-disable-next-line @next/next/no-img-element
                      <img src={p.preview} alt={`Illustration for page ${i + 1}`} className="h-full w-full object-contain" />
                    ) : (
                      "No image yet"
                    )}
                  </div>
                  <label className={`${smallButton} cursor-pointer`}>
                    {p.preview ? "Replace image" : "Add image"}
                    <input type="file" accept="image/*" className="sr-only" onChange={(e) => { replaceImage(p.key, Array.from(e.target.files)); e.target.value = ""; }} />
                  </label>
                </div>
                <div className="flex flex-col gap-3">
                  <textarea
                    aria-label={`Story text for page ${i + 1}`}
                    className="min-h-32 w-full flex-1 rounded-xl border border-muted-gray/50 p-3"
                    value={p.text}
                    onChange={(e) => setText(p.key, e.target.value)}
                    placeholder="Write what happens on this page…"
                  />
                  <div className="flex flex-wrap gap-2">{moveButtons(p, i)}</div>
                </div>
              </li>
            ) : isSpread ? (
              <li key={p.key} className="space-y-3 rounded-2xl bg-white p-4 shadow">
                <div className="flex flex-wrap items-center justify-between gap-2">
                  <p className="flex flex-wrap items-center gap-2 text-sm font-bold uppercase tracking-wide text-primary-accent">Spread {i + 1} {accessBadge(i)}</p>
                  <div className="flex flex-wrap gap-2">
                    <button type="button" className={smallButton} disabled={!p.preview2} onClick={() => swapSides(p.key)}>
                      <ArrowLeftRight size={16} aria-hidden="true" /> Swap sides
                    </button>
                    {moveButtons(p, i)}
                  </div>
                </div>
                <div className="grid gap-4 sm:grid-cols-2">
                  <ImageSlot
                    label="Left page"
                    preview={p.preview}
                    alt={`Left image of spread ${i + 1}`}
                    addLabel="Add Left Image"
                    onPick={(files) => replaceImage(p.key, files, 1)}
                  />
                  <ImageSlot
                    label="Right page"
                    preview={p.preview2}
                    alt={`Right image of spread ${i + 1}`}
                    addLabel="Add Right Image"
                    onPick={(files) => replaceImage(p.key, files, 2)}
                    onClear={() => clearRight(p.key)}
                  />
                </div>
                <AltText label={`Read-to-Me / alt text for spread ${i + 1}`} value={p.text} onChange={(t) => setText(p.key, t)} />
              </li>
            ) : (
              <li key={p.key} className="grid gap-4 rounded-2xl bg-white p-4 shadow md:grid-cols-[minmax(0,420px)_1fr]">
                <div className="space-y-2">
                  <p className="flex flex-wrap items-center gap-2 text-sm font-bold uppercase tracking-wide text-primary-accent">Page {i + 1} {accessBadge(i)}</p>
                  <div className="flex aspect-video items-center justify-center overflow-hidden rounded-xl bg-secondary-accent/20 text-sm text-text-dark/60">
                    {p.preview ? (
                      // eslint-disable-next-line @next/next/no-img-element
                      <img src={p.preview} alt={`Image for page ${i + 1}`} className="h-full w-full object-contain" />
                    ) : (
                      "No image yet"
                    )}
                  </div>
                  <label className={`${smallButton} cursor-pointer`}>
                    {p.preview ? "Replace image" : "Add image"}
                    <input type="file" accept="image/*" className="sr-only" onChange={(e) => { replaceImage(p.key, Array.from(e.target.files)); e.target.value = ""; }} />
                  </label>
                </div>
                <div className="flex flex-col gap-3">
                  <div className="flex flex-wrap gap-2">{moveButtons(p, i)}</div>
                  <AltText label={`Read-to-Me / alt text for page ${i + 1}`} value={p.text} onChange={(t) => setText(p.key, t)} />
                </div>
              </li>
            ),
          ])}
        </ol>
      </section>

      <div className="sticky bottom-0 z-10 -mx-4 space-y-2 border-t border-[#3D2C2E]/10 bg-[#FFF8F0]/90 px-4 py-3 backdrop-blur-md md:-mx-6 md:px-6">
        {error && <p role="alert" className="rounded-xl bg-red-50 p-3 text-sm font-semibold text-red-700">{error}</p>}
        <div className="flex flex-wrap items-center gap-3">
          {editing && (
            <button type="button" disabled={saving} onClick={() => submit("keep")} className="rounded-full bg-primary-accent px-7 py-2.5 font-semibold text-white hover:bg-primary-accent-hover disabled:opacity-60">
              {saving && savingAs === "keep" ? progress || "Saving…" : "Save Changes"}
            </button>
          )}
          {(!editing || status !== "draft") && (
            <button type="button" disabled={saving} onClick={() => submit("draft")} className={`rounded-full border border-primary-accent px-7 py-2.5 font-semibold text-primary-accent hover:bg-primary-accent/10 disabled:opacity-60`}>
              {saving && savingAs === "draft" ? progress || "Saving…" : "Save as Draft"}
            </button>
          )}
          {(!editing || status !== "published") && (
            <button type="button" disabled={saving} onClick={() => submit("published")} className={editing ? "rounded-full border border-[#06D6A0] bg-[#06D6A0]/15 px-7 py-2.5 font-semibold hover:bg-[#06D6A0]/30 disabled:opacity-60" : "rounded-full bg-primary-accent px-7 py-2.5 font-semibold text-white hover:bg-primary-accent-hover disabled:opacity-60"}>
              {saving && savingAs === "published" ? progress || "Saving…" : "Publish Book"}
            </button>
          )}
          <Link href="/admin/books" className="font-semibold hover:underline">Cancel</Link>
        </div>
      </div>

      <ConfirmDialog
        open={confirm === "delete"}
        title={editing ? `Delete “${initial.title}”?` : ""}
        confirmLabel="Delete Book"
        danger
        busy={actionBusy}
        error={actionError}
        onConfirm={onDelete}
        onCancel={() => !actionBusy && setConfirm(null)}
      >
        This permanently deletes the book, all of its pages and their uploaded images, and removes it from any bundle. This can&apos;t be undone.
      </ConfirmDialog>
    </form>
  );
}
__SN_EOF__
mkdir -p "components/admin"
cat > "components/admin/BooksManager.jsx" <<'__SN_EOF__'
"use client";

import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import Image from "next/image";
import Link from "next/link";
import { useRouter } from "next/navigation";
import { AnimatePresence, motion } from "framer-motion";
import { Archive, ArchiveRestore, Copy, Eye, MoreHorizontal, Pencil, Search, Star, Trash2, X } from "lucide-react";
import { useMonetization } from "@/context/MonetizationContext";
import { STATUS_LABELS } from "@/lib/book-model";
import { bulkUpdateBookStatus, deleteBook, duplicateBook, setBookFeatured } from "@/app/admin/_actions/books";
import { AGE_LEVELS, PLACEHOLDER_COVER, TEMPLATES } from "@/lib/constants";
import ConfirmDialog from "./ConfirmDialog";
import TemplateCard, { TemplateBadge } from "./TemplateCard";

const TABS = [
  ["all", "All", () => true],
  ["active", "Active", (b) => b.status === "published"],
  ["free", "Free", (b) => b.isFree],
  ["paid", "Paid", (b) => !b.isFree],
  ["draft", "Draft", (b) => b.status === "draft"],
  ["archived", "Archived", (b) => b.status === "archived"],
];
const SORTS = [
  ["newest", "Newest"],
  ["title", "Title"],
  ["pages", "Pages"],
  ["price", "Price"],
];
const STATUS_STYLE = {
  published: "bg-[#06D6A0]/20 text-[#1f6b55]",
  draft: "bg-[#FFD166]/50 text-[#3D2C2E]",
  archived: "bg-[#9CA3AF]/25 text-[#3D2C2E]/70",
};
const field = "h-10 rounded-full border border-[#3D2C2E]/15 bg-white px-3 text-sm focus:border-[#FF6B6B] focus:outline-none focus:ring-2 focus:ring-[#FF6B6B]/20";
const menuItem = "flex w-full items-center gap-2 px-4 py-2 text-left text-sm font-medium hover:bg-[#FFD166]/20 focus:bg-[#FFD166]/20 focus:outline-none";

const priceText = (b) => `$${b.priceUsd.toFixed(2)} / ৳${Math.round(b.priceBdt)}`;

/** The "..." popover. Fixed-positioned so the table's horizontal scroll area can't clip it. */
function RowMenu({ book, onDuplicate, onArchive, onDelete, busy }) {
  const [pos, setPos] = useState(null);
  const btnRef = useRef(null);
  const menuRef = useRef(null);
  const byKeyboard = useRef(false);
  const open = Boolean(pos);

  const close = useCallback((restore = false) => {
    setPos(null);
    if (restore) btnRef.current?.focus();
  }, []);

  useEffect(() => {
    if (!open) return;
    const down = (e) => {
      if (!menuRef.current?.contains(e.target) && !btnRef.current?.contains(e.target)) setPos(null);
    };
    const key = (e) => e.key === "Escape" && close(true);
    // Scrolling (the page or the table's own horizontal scroll) moves the button, so the menu follows it.
    const follow = () => {
      const r = btnRef.current?.getBoundingClientRect();
      if (!r || r.bottom < 0 || r.top > window.innerHeight || r.right < 0 || r.left > window.innerWidth) return setPos(null);
      const h = menuRef.current?.getBoundingClientRect().height ?? 0;
      const flip = r.bottom + h + 8 > window.innerHeight && r.top - h - 4 > 0;
      setPos({ top: flip ? r.top - h - 4 : r.bottom + 4, left: Math.max(8, Math.min(r.right - 192, window.innerWidth - 200)) });
    };
    document.addEventListener("pointerdown", down);
    document.addEventListener("keydown", key);
    window.addEventListener("scroll", follow, true);
    window.addEventListener("resize", follow);
    return () => {
      document.removeEventListener("pointerdown", down);
      document.removeEventListener("keydown", key);
      window.removeEventListener("scroll", follow, true);
      window.removeEventListener("resize", follow);
    };
  }, [open, close]);

  // Flip above the button when there is no room below, and move focus in when opened from the keyboard.
  useEffect(() => {
    if (!open || !menuRef.current || !btnRef.current) return;
    const m = menuRef.current.getBoundingClientRect();
    const r = btnRef.current.getBoundingClientRect();
    if (r.bottom + m.height + 8 > window.innerHeight && r.top - m.height - 4 > 0) setPos((p) => ({ ...p, top: r.top - m.height - 4 }));
    if (byKeyboard.current) {
      byKeyboard.current = false;
      menuRef.current.querySelector('[role="menuitem"]')?.focus();
    }
  }, [open]);

  const toggle = (e) => {
    if (open) return close();
    const r = e.currentTarget.getBoundingClientRect();
    byKeyboard.current = e.detail === 0;
    setPos({ top: r.bottom + 4, left: Math.max(8, Math.min(r.right - 192, window.innerWidth - 200)) });
  };

  const onMenuKey = (e) => {
    const items = Array.from(menuRef.current?.querySelectorAll('[role="menuitem"]') ?? []);
    const i = items.indexOf(document.activeElement);
    if (e.key === "ArrowDown") items[(i + 1) % items.length]?.focus();
    else if (e.key === "ArrowUp") items[(i - 1 + items.length) % items.length]?.focus();
    else if (e.key === "Tab") return close();
    else return;
    e.preventDefault();
  };

  const run = (fn) => () => {
    close();
    fn(book);
  };
  const archived = book.status === "archived";

  return (
    <>
      <button
        ref={btnRef}
        type="button"
        aria-label={`Actions for ${book.title}`}
        aria-haspopup="menu"
        aria-expanded={open}
        disabled={busy}
        onClick={toggle}
        className="flex h-9 w-9 items-center justify-center rounded-full hover:bg-[#FFD166]/25 disabled:opacity-40"
      >
        <MoreHorizontal size={18} aria-hidden="true" />
      </button>
      {open && (
        <div
          ref={menuRef}
          role="menu"
          aria-label={`Actions for ${book.title}`}
          onKeyDown={onMenuKey}
          style={{ position: "fixed", top: pos.top, left: pos.left }}
          className="z-50 w-48 overflow-hidden rounded-2xl border border-[#3D2C2E]/10 bg-white py-2 shadow-lg"
        >
          <Link href={`/books/${book.id}/read`} target="_blank" rel="noopener" role="menuitem" onClick={() => close()} className={menuItem}>
            <Eye size={16} aria-hidden="true" /> Preview
          </Link>
          <Link href={`/admin/books/${book.id}/edit`} role="menuitem" onClick={() => close()} className={menuItem}>
            <Pencil size={16} aria-hidden="true" /> Edit
          </Link>
          <button type="button" role="menuitem" onClick={run(onDuplicate)} className={menuItem}>
            <Copy size={16} aria-hidden="true" /> Duplicate
          </button>
          <button type="button" role="menuitem" onClick={run(onArchive)} className={menuItem}>
            {archived ? <ArchiveRestore size={16} aria-hidden="true" /> : <Archive size={16} aria-hidden="true" />} {archived ? "Restore" : "Archive"}
          </button>
          <div role="separator" className="my-1 border-t border-[#3D2C2E]/10" />
          <button type="button" role="menuitem" onClick={run(onDelete)} className={`${menuItem} text-[#D64545] hover:bg-red-50/70 focus:bg-red-50/70`}>
            <Trash2 size={16} aria-hidden="true" /> Delete
          </button>
        </div>
      )}
    </>
  );
}

// categoryOptions: [{ name }], collectionOptions: [{ id, title }] come from the categories and collections tables.
export default function BooksManager({ books, categoryOptions = [], collectionOptions = [], initialQuery = "", loadError = null }) {
  const router = useRouter();
  const { bundles } = useMonetization();
  const [rows, setRows] = useState(books);
  const [tab, setTab] = useState("all");
  const [q, setQ] = useState(initialQuery);
  const [filters, setFilters] = useState({ age: "", category: "", template: "", collection: "" });
  const [sort, setSort] = useState("newest");
  const [selected, setSelected] = useState(() => new Set());
  const [confirm, setConfirm] = useState(null); // { ids, label }
  const [busy, setBusy] = useState(false);
  const [dialogError, setDialogError] = useState("");
  const [notice, setNotice] = useState(null); // { type: "ok" | "error", text }
  const selectAllRef = useRef(null);

  useEffect(() => setRows(books), [books]);

  const view = rows;

  const bundlesByBook = useMemo(() => {
    const map = new Map();
    for (const bundle of bundles) for (const id of bundle.bookIds) map.set(id, [...(map.get(id) ?? []), bundle]);
    return map;
  }, [bundles]);

  const categories = useMemo(() => [...new Set([...categoryOptions.map((c) => c.name), ...view.map((b) => b.category).filter(Boolean)])], [view]);
  const collectionNames = useMemo(() => [...new Set([...collectionOptions.map((c) => c.title), ...view.flatMap((b) => b.collections)])].sort((a, b) => a.localeCompare(b)), [view]);

  const counts = useMemo(() => Object.fromEntries(TABS.map(([key, , fn]) => [key, view.filter(fn).length])), [view]);

  const visible = useMemo(() => {
    const tabFn = TABS.find(([key]) => key === tab)[2];
    const term = q.trim().toLowerCase();
    const list = view.filter((b) => {
      if (!tabFn(b)) return false;
      if (term && ![b.title, b.titleBn, b.author].some((v) => v?.toLowerCase().includes(term))) return false;
      if (filters.age && String(b.ageLevel) !== filters.age) return false;
      if (filters.category && b.category !== filters.category) return false;
      if (filters.template && b.template !== filters.template) return false;
      if (filters.collection) {
        const [kind, ...rest] = filters.collection.split(":");
        const value = rest.join(":");
        if (kind === "c" && !b.collections.includes(value)) return false;
        if (kind === "b" && !(bundlesByBook.get(b.id) ?? []).some((x) => x.id === value)) return false;
      }
      return true;
    });
    const price = (b) => (b.isFree ? 0 : b.priceUsd);
    const sorters = {
      newest: (a, b) => String(b.createdAt ?? "").localeCompare(String(a.createdAt ?? "")) || b.id - a.id,
      title: (a, b) => a.title.localeCompare(b.title, undefined, { sensitivity: "base" }),
      pages: (a, b) => b.pageCount - a.pageCount,
      price: (a, b) => price(a) - price(b),
    };
    return list.sort(sorters[sort]);
  }, [view, tab, q, filters, sort, bundlesByBook]);

  // Drop selections for rows that no longer exist.
  useEffect(() => {
    setSelected((s) => {
      const ids = new Set(rows.map((b) => b.id));
      const next = new Set([...s].filter((id) => ids.has(id)));
      return next.size === s.size ? s : next;
    });
  }, [rows]);

  const visibleIds = visible.map((b) => b.id);
  const selectedVisible = visibleIds.filter((id) => selected.has(id)).length;
  const allSelected = visibleIds.length > 0 && selectedVisible === visibleIds.length;
  useEffect(() => {
    if (selectAllRef.current) selectAllRef.current.indeterminate = selectedVisible > 0 && !allSelected;
  }, [selectedVisible, allSelected]);

  const toggleAll = () => setSelected(allSelected ? new Set() : new Set(visibleIds));
  const toggleOne = (id) =>
    setSelected((s) => {
      const next = new Set(s);
      next.has(id) ? next.delete(id) : next.add(id);
      return next;
    });

  const say = (text, type = "ok") => setNotice({ text, type });
  const plural = (n) => `${n} book${n === 1 ? "" : "s"}`;

  const changeStatus = async (ids, status) => {
    setBusy(true);
    const res = await bulkUpdateBookStatus(ids, status);
    setBusy(false);
    if (res.error) return say(res.error, "error");
    setRows((r) => r.map((b) => (ids.includes(b.id) ? { ...b, status } : b)));
    setSelected(new Set());
    say(`${plural(ids.length)} moved to ${STATUS_LABELS[status]}.`);
    router.refresh();
  };

  const toggleFeatured = async (book) => {
    const next = !book.featured;
    setRows((r) => r.map((b) => (b.id === book.id ? { ...b, featured: next } : b)));
    const res = await setBookFeatured([book.id], next);
    if (res.error) {
      setRows((r) => r.map((b) => (b.id === book.id ? { ...b, featured: !next } : b)));
      return say(res.error, "error");
    }
    router.refresh();
  };

  const duplicate = async (book) => {
    setBusy(true);
    say(`Duplicating “${book.title}”…`);
    const res = await duplicateBook(book.id);
    setBusy(false);
    if (res.error) return say(res.error, "error");
    router.push(`/admin/books/${res.id}/edit`);
    router.refresh();
  };

  const confirmDelete = async () => {
    setBusy(true);
    setDialogError("");
    const ids = confirm.ids;
    const res = await deleteBook(ids);
    if (res.error) {
      setBusy(false);
      return setDialogError(res.error);
    }
    // bundle_books rows for the deleted books are removed by the database (ON DELETE CASCADE).
    setBusy(false);
    setConfirm(null);
    setRows((r) => r.filter((b) => !ids.includes(b.id)));
    setSelected(new Set());
    say(`Deleted ${plural(ids.length)}.`);
    router.refresh();
  };

  const askDelete = (ids, label) => {
    setDialogError("");
    setConfirm({ ids, label });
  };

  const hasFilters = q || filters.age || filters.category || filters.template || filters.collection;
  const clearFilters = () => {
    setQ("");
    setFilters({ age: "", category: "", template: "", collection: "" });
  };
  const setFilter = (k) => (e) => setFilters((f) => ({ ...f, [k]: e.target.value }));

  return (
    <>
      <div className="mb-6 flex flex-wrap items-center justify-between gap-3">
        <h1 className="flex items-center gap-3 text-3xl font-bold">
          Books
          <span aria-label={`${rows.length} books in total`} className="rounded-full bg-[#FFD166]/50 px-3 py-0.5 text-base font-bold">{rows.length}</span>
        </h1>
        <Link href="/admin/books/new" className="rounded-full bg-[#FF6B6B] px-5 py-2.5 font-semibold text-white hover:bg-[#E05252]">
          + Add Book
        </Link>
      </div>

      <section aria-labelledby="templates-heading" className="mb-8">
        <h2 id="templates-heading" className="mb-3 text-xl font-bold">Create from Template</h2>
        <div className="grid grid-cols-1 gap-4 md:grid-cols-3">
          {Object.keys(TEMPLATES).map((t) => (
            <TemplateCardLink key={t} template={t} />
          ))}
        </div>
      </section>

      {loadError && <p role="alert" className="mb-4 rounded-xl bg-red-50 p-4 text-red-700">Couldn&apos;t load books: {loadError}</p>}
      <div aria-live="polite">
        {notice && (
          <p role={notice.type === "error" ? "alert" : "status"} className={`mb-4 flex items-start justify-between gap-3 rounded-xl p-3 text-sm font-semibold ${notice.type === "error" ? "bg-red-50 text-red-700" : "bg-[#06D6A0]/15"}`}>
            <span>{notice.text}</span>
            <button type="button" aria-label="Dismiss message" onClick={() => setNotice(null)}><X size={16} aria-hidden="true" /></button>
          </p>
        )}
      </div>

      <div role="tablist" aria-label="Book status" className="no-scrollbar mb-4 flex gap-2 overflow-x-auto pb-1">
        {TABS.map(([key, text]) => (
          <button
            key={key}
            type="button"
            role="tab"
            aria-selected={tab === key}
            onClick={() => setTab(key)}
            className={`flex shrink-0 items-center gap-2 whitespace-nowrap rounded-full border px-4 py-2 text-sm font-semibold transition-colors ${tab === key ? "border-[#FF6B6B] bg-[#FF6B6B] text-white" : "border-[#3D2C2E]/15 bg-white hover:bg-[#FFD166]/20"}`}
          >
            {text}
            <span className={`rounded-full px-2 py-0.5 text-xs font-bold ${tab === key ? "bg-white/25" : "bg-[#3D2C2E]/8"}`}>{counts[key]}</span>
          </button>
        ))}
      </div>

      <div className="mb-4 flex flex-wrap items-center gap-2">
        <div role="search" className="relative min-w-[14rem] flex-1">
          <Search size={16} aria-hidden="true" className="pointer-events-none absolute left-3.5 top-1/2 -translate-y-1/2 text-[#9CA3AF]" />
          <input type="search" aria-label="Search books by title or author" placeholder="Search title or author…" value={q} onChange={(e) => setQ(e.target.value)} className={`${field} w-full pl-10`} />
        </div>
        <select aria-label="Age level" value={filters.age} onChange={setFilter("age")} className={field}>
          <option value="">All ages</option>
          {Object.entries(AGE_LEVELS).map(([n, l]) => <option key={n} value={n}>{n} · ages {l.ages}</option>)}
        </select>
        <select aria-label="Category" value={filters.category} onChange={setFilter("category")} className={field}>
          <option value="">All categories</option>
          {categories.map((c) => <option key={c} value={c}>{c}</option>)}
        </select>
        <select aria-label="Template" value={filters.template} onChange={setFilter("template")} className={field}>
          <option value="">All templates</option>
          {Object.entries(TEMPLATES).map(([k, t]) => <option key={k} value={k}>{t.name}</option>)}
        </select>
        <select aria-label="Collection" value={filters.collection} onChange={setFilter("collection")} className={field}>
          <option value="">All collections</option>
          {collectionNames.length > 0 && (
            <optgroup label="Collections">{collectionNames.map((c) => <option key={c} value={`c:${c}`}>{c}</option>)}</optgroup>
          )}
          {bundles.length > 0 && (
            <optgroup label="Bundles">{bundles.map((b) => <option key={b.id} value={`b:${b.id}`}>{b.title}</option>)}</optgroup>
          )}
        </select>
        <select aria-label="Sort by" value={sort} onChange={(e) => setSort(e.target.value)} className={field}>
          {SORTS.map(([k, text]) => <option key={k} value={k}>Sort: {text}</option>)}
        </select>
      </div>

      <AnimatePresence initial={false}>
        {selected.size > 0 && (
          <motion.div
            key="bulk"
            initial={{ opacity: 0, height: 0 }}
            animate={{ opacity: 1, height: "auto" }}
            exit={{ opacity: 0, height: 0 }}
            transition={{ duration: 0.18 }}
            className="overflow-hidden"
          >
            <div role="toolbar" aria-label="Bulk actions" className="mb-4 flex flex-wrap items-center gap-2 rounded-2xl border border-[#FF6B6B]/30 bg-[#FF6B6B]/10 p-3">
              <span className="mr-2 text-sm font-bold">{selected.size} selected</span>
              <button type="button" disabled={busy} onClick={() => changeStatus([...selected], "published")} className="rounded-full bg-white px-4 py-1.5 text-sm font-semibold hover:bg-[#06D6A0]/20 disabled:opacity-50">Publish</button>
              <button type="button" disabled={busy} onClick={() => changeStatus([...selected], "draft")} className="rounded-full bg-white px-4 py-1.5 text-sm font-semibold hover:bg-[#FFD166]/30 disabled:opacity-50">Set as Draft</button>
              <button type="button" disabled={busy} onClick={() => changeStatus([...selected], "archived")} className="rounded-full bg-white px-4 py-1.5 text-sm font-semibold hover:bg-[#9CA3AF]/25 disabled:opacity-50">Archive</button>
              <button type="button" disabled={busy} onClick={() => askDelete([...selected], plural(selected.size))} className="rounded-full bg-white px-4 py-1.5 text-sm font-semibold text-[#D64545] hover:bg-red-50 disabled:opacity-50">Delete</button>
              <button type="button" onClick={() => setSelected(new Set())} className="ml-auto text-sm font-semibold hover:underline">Clear selection</button>
            </div>
          </motion.div>
        )}
      </AnimatePresence>

      {!loadError && visible.length === 0 ? (
        <p className="rounded-2xl bg-white p-10 text-center shadow">
          {rows.length === 0 ? (
            "No books yet. Click “+ Add Book” to add your first story."
          ) : (
            <>No books match these filters. <button type="button" onClick={() => (clearFilters(), setTab("all"))} className="font-semibold text-[#E05252] hover:underline">Clear filters</button></>
          )}
        </p>
      ) : (
        <div className="relative overflow-x-auto rounded-2xl bg-white shadow">
          <table className="w-full min-w-[64rem] text-left text-sm">
            <thead className="bg-[#FFD166]/25 text-xs uppercase tracking-wide">
              <tr>
                <th scope="col" className="w-10 px-4 py-3">
                  <input ref={selectAllRef} type="checkbox" aria-label="Select all books" checked={allSelected} onChange={toggleAll} className="h-4 w-4 accent-[#FF6B6B]" />
                </th>
                {["Book", "Template", "Access / Price", "Pages", "Collections / Bundles", "Status"].map((h) => (
                  <th key={h} scope="col" className="px-4 py-3">{h}</th>
                ))}
                <th scope="col" className="w-12 px-4 py-3"><span className="sr-only">Actions</span></th>
              </tr>
            </thead>
            <tbody className="divide-y divide-[#FFD166]/30">
              {visible.map((b) => {
                const tags = [...b.collections.map((name) => ({ key: `c-${name}`, name, bundle: false })), ...(bundlesByBook.get(b.id) ?? []).map((x) => ({ key: `b-${x.id}`, name: x.title, bundle: true }))];
                return (
                  <tr key={b.id} aria-selected={selected.has(b.id)} className={selected.has(b.id) ? "bg-[#FF6B6B]/5" : undefined}>
                    <td className="px-4 py-3">
                      <input type="checkbox" aria-label={`Select ${b.title}`} checked={selected.has(b.id)} onChange={() => toggleOne(b.id)} className="h-4 w-4 accent-[#FF6B6B]" />
                    </td>
                    <td className="px-4 py-3">
                      <div className="flex items-center gap-3">
                        <div className="relative h-16 w-12 shrink-0 overflow-hidden rounded bg-[#FFD166]/20">
                          <Image src={b.coverUrl || PLACEHOLDER_COVER} alt="" fill sizes="48px" className="object-cover" />
                        </div>
                        <div className="min-w-0">
                          <Link href={`/admin/books/${b.id}/edit`} className="block max-w-[16rem] truncate font-semibold hover:text-[#E05252] hover:underline">{b.title}</Link>
                          {b.titleBn && <span className="block max-w-[16rem] truncate text-xs text-[#3D2C2E]/70">{b.titleBn}</span>}
                          <span className="block max-w-[16rem] truncate text-xs text-[#3D2C2E]/60">{b.author}</span>
                        </div>
                      </div>
                    </td>
                    <td className="px-4 py-3"><TemplateBadge template={b.template} /></td>
                    <td className="px-4 py-3">
                      {b.isFree ? (
                        <span className="inline-block rounded-full bg-[#06D6A0] px-2.5 py-1 text-xs font-bold text-[#3D2C2E]">Free</span>
                      ) : (
                        <span className="inline-flex flex-col items-start">
                          <span className="whitespace-nowrap rounded-full bg-[#FFD166] px-2.5 py-1 text-xs font-bold text-[#3D2C2E]">{priceText(b)}</span>
                          <span className="mt-0.5 text-[11px] text-[#3D2C2E]/60">{b.previewPages} preview</span>
                        </span>
                      )}
                    </td>
                    <td className="px-4 py-3 tabular-nums">{b.pageCount}</td>
                    <td className="px-4 py-3">
                      {tags.length === 0 ? (
                        <span className="text-[#9CA3AF]">—</span>
                      ) : (
                        <span className="flex max-w-[14rem] flex-wrap gap-1">
                          {tags.slice(0, 2).map((t) => (
                            <span key={t.key} className={`max-w-[9rem] truncate rounded-full px-2 py-0.5 text-xs font-semibold ${t.bundle ? "bg-[#FF6B6B]/12 text-[#E05252]" : "bg-[#9CA3AF]/20"}`}>{t.name}</span>
                          ))}
                          {tags.length > 2 && <span title={tags.slice(2).map((t) => t.name).join(", ")} className="rounded-full bg-[#9CA3AF]/20 px-2 py-0.5 text-xs font-semibold">+{tags.length - 2}</span>}
                        </span>
                      )}
                    </td>
                    <td className="px-4 py-3">
                      <span className="flex items-center gap-2">
                        <span className={`whitespace-nowrap rounded-full px-2.5 py-1 text-xs font-bold ${STATUS_STYLE[b.status]}`}>{STATUS_LABELS[b.status]}</span>
                        <button
                          type="button"
                          aria-pressed={Boolean(b.featured)}
                          aria-label={b.featured ? `Remove ${b.title} from featured` : `Feature ${b.title}`}
                          title={b.featured ? "Featured" : "Not featured"}
                          onClick={() => toggleFeatured(b)}
                          className="flex h-8 w-8 items-center justify-center rounded-full hover:bg-[#FFD166]/25"
                        >
                          <Star size={18} aria-hidden="true" className={b.featured ? "fill-[#FFD166] text-[#E0A800]" : "text-[#9CA3AF]"} />
                        </button>
                      </span>
                    </td>
                    <td className="px-4 py-3">
                      <RowMenu
                        book={b}
                        busy={busy}
                        onDuplicate={duplicate}
                        onArchive={(book) => changeStatus([book.id], book.status === "archived" ? "published" : "archived")}
                        onDelete={(book) => askDelete([book.id], `“${book.title}”`)}
                      />
                    </td>
                  </tr>
                );
              })}
            </tbody>
          </table>
        </div>
      )}

      <ConfirmDialog
        open={Boolean(confirm)}
        title={confirm ? `Delete ${confirm.label}?` : ""}
        confirmLabel="Delete"
        danger
        busy={busy}
        error={dialogError}
        onConfirm={confirmDelete}
        onCancel={() => !busy && setConfirm(null)}
      >
        This permanently deletes {confirm && confirm.ids.length === 1 ? "the book" : "these books"}, all of their pages and their uploaded images, and removes {confirm && confirm.ids.length === 1 ? "it" : "them"} from any bundle. This can&apos;t be undone.
      </ConfirmDialog>
    </>
  );
}

// The template strip: same visual cards as the editor, as links.
function TemplateCardLink({ template }) {
  return <TemplateCard template={template} href={`/admin/books/new?template=${template}`} />;
}
__SN_EOF__
mkdir -p "components"
cat > "components/BookActions.jsx" <<'__SN_EOF__'
"use client";

import { useState } from "react";
import Link from "next/link";
import { Heart, Share2 } from "lucide-react";
import BundleUpsell from "@/components/monetization/BundleUpsell";
import { useFavorites } from "@/context/FavoritesContext";
import { useLanguage } from "@/context/LanguageContext";
import { useMonetization } from "@/context/MonetizationContext";
import { formatPrice, getBookMonetization } from "@/lib/mock-store";
import { fmt, label } from "@/lib/monetization-labels";

export default function BookActions({ id, title, monetization }) {
  const { isFavorite, toggleFavorite, ready } = useFavorites();
  const { lang } = useLanguage();
  const { isBookUnlocked, openUnlock } = useMonetization();
  const [status, setStatus] = useState("");
  const liked = isFavorite(id);

  // Books without monetization fields are free.
  const m = getBookMonetization({ id, ...monetization });
  const locked = !isBookUnlocked({ id, ...m });

  const share = async () => {
    const url = window.location.href;
    try {
      if (navigator.share) {
        await navigator.share({ title, url });
      } else {
        await navigator.clipboard.writeText(url);
        setStatus("Link copied!");
      }
    } catch (error) {
      if (error?.name !== "AbortError") setStatus("Couldn't share. Copy the address from your browser.");
    }
  };

  const round = "rounded-full border border-muted-gray/50 bg-white p-2.5 hover:border-primary-accent";
  const primary = "rounded-full bg-primary-accent px-7 py-2.5 font-semibold text-white hover:bg-primary-accent-hover";

  return (
    <div className="space-y-4">
      <div className="space-y-2">
        <div className="flex flex-wrap items-center gap-3">
          <button
            type="button"
            disabled={!ready}
            onClick={() => toggleFavorite(id)}
            aria-pressed={liked}
            aria-label={liked ? "Remove from favorites" : "Add to favorites"}
            className={round}
          >
            <Heart className={liked ? "fill-primary-accent text-primary-accent" : ""} />
          </button>
          <button type="button" onClick={share} aria-label="Share this book" className={round}>
            <Share2 />
          </button>
          {locked ? (
            <>
              {m.previewPages > 0 && (
                <Link href={`/books/${id}/read`} className={primary}>
                  {fmt(lang, m.previewPages === 1 ? "readFreePreviewOne" : "readFreePreview", { n: m.previewPages })}
                </Link>
              )}
              <button
                type="button"
                onClick={() => openUnlock({ book: { id, title, priceUsd: m.priceUsd, priceBdt: m.priceBdt } })}
                className="rounded-full border-2 border-[#FFD166] bg-[#FFD166]/20 px-6 py-2 font-semibold text-[#3D2C2E] transition-colors hover:bg-[#FFD166]/40"
              >
                {fmt(lang, "buyBook", { price: formatPrice(m.priceUsd, m.priceBdt, lang) })}
              </button>
            </>
          ) : (
            <Link href={`/books/${id}/read`} className={primary}>
              {lang === "bn" ? label(lang, "readNow") : "Read Now"}
            </Link>
          )}
        </div>
        <p role="status" className="text-sm text-text-dark/70">{status}</p>
      </div>
      {locked && <BundleUpsell bookId={id} priceUsd={m.priceUsd} priceBdt={m.priceBdt} />}
    </div>
  );
}
__SN_EOF__
mkdir -p "components"
cat > "components/Reader.jsx" <<'__SN_EOF__'
"use client";

import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import Image from "next/image";
import Link from "next/link";
import { AnimatePresence, motion, useReducedMotion } from "framer-motion";
import {
  ArrowLeft,
  ChevronLeft,
  ChevronRight,
  Home,
  ImageOff,
  LayoutGrid,
  Lock,
  Maximize,
  Minimize,
  Moon,
  Proportions,
  RectangleHorizontal,
  Sparkles,
  Sun,
  Volume2,
  VolumeX,
} from "lucide-react";
import { useLanguage } from "@/context/LanguageContext";
import { useMonetization } from "@/context/MonetizationContext";
import { formatPrice, getBookMonetization, getBundleForBook, getBundleStats } from "@/lib/mock-store";
import { fmt, label as t } from "@/lib/monetization-labels";

const PREFS_KEY = "storynest-reader-prefs";
const HINT_KEY = "storynest-reader-hint-seen";
const FONT_SIZES = [
  { id: "sm", label: "Small", cls: "text-xl lg:text-2xl" },
  { id: "md", label: "Medium", cls: "text-2xl lg:text-4xl" },
  { id: "lg", label: "Large", cls: "text-3xl lg:text-5xl" },
];

// Warm cream and warm dark themes (StoryNest palette). Class strings are written out in full so Tailwind can see them.
const THEMES = {
  light: {
    root: "bg-[#FFF8F0] text-[#3D2C2E]",
    bar: "bg-[#FFF8F0]/90 border-[#3D2C2E]/10",
    btn: "border-[#3D2C2E]/20 hover:bg-[#FFD166]/40",
    track: "bg-[#3D2C2E]/15",
    well: "bg-[#3D2C2E]/10",
    muted: "text-[#3D2C2E]/70",
    lockedTrack: "bg-[repeating-linear-gradient(45deg,rgba(61,44,46,0.35)_0_4px,transparent_4px_8px)]",
    lockedTile: "bg-[#3D2C2E]/10 text-[#3D2C2E]/70",
  },
  dark: {
    root: "bg-[#1E1B18] text-[#F5EDE2]",
    bar: "bg-[#1E1B18]/90 border-[#F5EDE2]/15",
    btn: "border-[#F5EDE2]/25 hover:bg-[#F5EDE2]/10",
    track: "bg-[#F5EDE2]/20",
    well: "bg-black/40",
    muted: "text-[#F5EDE2]/70",
    lockedTrack: "bg-[repeating-linear-gradient(45deg,rgba(245,237,226,0.4)_0_4px,transparent_4px_8px)]",
    lockedTile: "bg-[#F5EDE2]/10 text-[#F5EDE2]/70",
  },
};

function IconButton({ label, onClick, pressed, active, disabled, theme, children, className = "" }) {
  return (
    <button
      type="button"
      onClick={onClick}
      aria-label={label}
      title={label}
      aria-pressed={pressed}
      disabled={disabled}
      className={`inline-flex h-9 min-w-9 shrink-0 disabled:pointer-events-none disabled:opacity-35 items-center justify-center rounded-full border px-2 text-sm font-bold transition-colors ${
        active ? "border-transparent bg-[#FFD166] text-[#3D2C2E]" : theme.btn
      } ${className}`}
    >
      {children}
    </button>
  );
}

function Illustration({ src, alt, fit, broken, onBroken, priority, sizes }) {
  if (broken) {
    return (
      <div className="flex h-full w-full flex-col items-center justify-center gap-2 text-center opacity-70">
        <ImageOff aria-hidden="true" />
        <span className="text-sm font-semibold">Illustration unavailable</span>
      </div>
    );
  }
  return (
    <Image
      src={src}
      alt={alt}
      fill
      priority={priority}
      sizes={sizes}
      onError={onBroken}
      className={fit === "cover" ? "object-cover" : "object-contain"}
    />
  );
}

// Shown in place of the first locked page. Every button stops the click so it doesn't toggle the reader bars.
function PaywallSlide({ dark, lang, priceText, bundle, savings, signedIn, onUnlock, onToggle }) {
  const stopClick = (e) => e.stopPropagation();
  return (
    <div
      onClick={onToggle}
      className={`flex h-full w-full overflow-y-auto px-6 pb-32 pt-24 ${dark ? "bg-[#1E1B18] text-[#F5EDE2]" : "bg-[#FFF8F0] text-[#3D2C2E]"}`}
    >
      <div
        className={`m-auto flex w-full max-w-md flex-col items-center gap-5 rounded-3xl border p-8 text-center ${
          dark ? "border-[#F5EDE2]/15 bg-[#F5EDE2]/5 shadow-[0_0_60px_rgba(255,209,102,0.12)]" : "border-[#3D2C2E]/10 bg-white shadow-lg"
        }`}
      >
        <div className="relative flex h-20 w-20 items-center justify-center rounded-full bg-[#FFD166]/40 text-[#FFD166]">
          <Sparkles size={38} aria-hidden="true" className={dark ? "text-[#FFD166]" : "text-[#E0A800]"} />
          <span className="absolute -bottom-1 -right-1 flex h-8 w-8 items-center justify-center rounded-full bg-[#FF6B6B] text-white shadow">
            <Lock size={16} aria-hidden="true" />
          </span>
        </div>
        <h2 className="text-2xl font-extrabold leading-snug sm:text-3xl">{t(lang, "finishAdventure")}</h2>
        <p className={`text-lg leading-relaxed ${dark ? "text-[#F5EDE2]/75" : "text-[#3D2C2E]/75"}`}>{t(lang, "askGrownUp")}</p>

        <div className="flex w-full flex-col gap-3 pt-1">
          <button
            type="button"
            onClick={(e) => {
              e.stopPropagation();
              onUnlock();
            }}
            className="w-full rounded-full bg-[#FF6B6B] px-6 py-3 text-base font-bold leading-normal text-white transition-colors hover:bg-[#E05252]"
          >
            {t(lang, "unlockThisBook")} · {priceText}
          </button>
          {bundle && (
            <Link
              href={`/bundles/${bundle.slug}`}
              onClick={stopClick}
              className={`w-full rounded-full border-2 border-[#FFD166] px-6 py-2.5 text-base font-bold leading-snug transition-colors ${
                dark ? "bg-[#FFD166]/10 text-[#F5EDE2] hover:bg-[#FFD166]/20" : "bg-[#FFD166]/20 text-[#3D2C2E] hover:bg-[#FFD166]/40"
              }`}
            >
              {t(lang, "getFullBundle")}
              {savings > 0 && <span className="block text-sm font-semibold opacity-80">{fmt(lang, "saveAmount", { pct: savings })}</span>}
            </Link>
          )}
          {!signedIn && (
            <Link href="/sign-in" onClick={stopClick} className={`text-sm font-semibold underline underline-offset-4 ${dark ? "text-[#F5EDE2]/70" : "text-[#3D2C2E]/60"}`}>
              {t(lang, "signInRestore")}
            </Link>
          )}
        </div>
      </div>
    </div>
  );
}

// Position of a view ({ page, side }) inside the list of reading steps.
function stepIndex(steps, v) {
  const exact = steps.findIndex((s) => s.page === v.page && s.side === v.side);
  if (exact >= 0) return exact;
  return Math.max(0, steps.findIndex((s) => s.page === v.page));
}

/**
 * `book.pages` has one entry per page of the whole book: the pages this reader may see, then empty placeholders for the locked ones
 * (the server never sends locked text or artwork). `hasAccess` is the server's verdict (row-level security), not browser storage.
 */
export default function Reader({ book, hasAccess, signedIn = false }) {
  const template = book.template ?? "split";
  const isSplit = template === "split";
  const isDouble = template === "double_image";
  const total = book.pages.length;
  const reduceMotion = useReducedMotion();
  const { lang } = useLanguage();
  const { isBookUnlocked, openUnlock, publishedBundles } = useMonetization();

  // Paid books that aren't unlocked can be read up to `previewPages`; the next slide is the paywall.
  const money = getBookMonetization(book);
  const previewPages = Math.max(0, Math.min(money.previewPages, total));
  const locked = !(hasAccess ?? isBookUnlocked(book)) && total > previewPages;
  const bundle = getBundleForBook(book.id, publishedBundles);

  // `page` is the index into book.pages. `side` (0 = left, 1 = right) only matters for Open Spread on small screens,
  // where each spread is read one image at a time.
  const [view, setView] = useState({ page: 0, side: 0, dir: 1 });
  const [isDesktop, setIsDesktop] = useState(false);
  const [fontIdx, setFontIdx] = useState(1);
  const [dark, setDark] = useState(false);
  const [fit, setFit] = useState(isSplit ? "cover" : "contain");
  const [speaking, setSpeaking] = useState(false);
  const [canSpeak, setCanSpeak] = useState(false);
  const [canFullscreen, setCanFullscreen] = useState(false);
  const [fullscreen, setFullscreen] = useState(false);
  const [drawerOpen, setDrawerOpen] = useState(false);
  const [broken, setBroken] = useState({});
  const [showControls, setShowControls] = useState(true);
  const [hint, setHint] = useState(false);

  const textPanelRef = useRef(null);
  const trackRef = useRef(null);
  const dragging = useRef(false);
  const touchStart = useRef(null);
  const prefsLoaded = useRef(false);

  const { dir } = view;
  const theme = dark ? THEMES.dark : THEMES.light;

  const steps = useMemo(() => {
    if (isDouble && !isDesktop) {
      return book.pages.flatMap((p, i) => (p.secondary ? [{ page: i, side: 0 }, { page: i, side: 1 }] : [{ page: i, side: 0 }]));
    }
    return book.pages.map((_, i) => ({ page: i, side: 0 }));
  }, [book.pages, isDouble, isDesktop]);
  const fullLast = steps.length - 1;
  // While locked, the first locked step is the paywall slide and the furthest the reader can go.
  const lockIdx = locked ? steps.findIndex((s) => s.page >= previewPages) : -1;
  const last = lockIdx >= 0 ? lockIdx : fullLast;
  const idx = Math.min(stepIndex(steps, view), last);
  const { page, side } = steps[idx] ?? { page: 0, side: 0 };
  const onPaywall = lockIdx >= 0 && idx === lockIdx;
  // Never read the locked page's text or artwork while the paywall is showing.
  const current = onPaywall ? { text: "", illustration: "", secondary: null } : book.pages[page];
  const stepOfPage = (i) => Math.max(0, steps.findIndex((s) => s.page === i && s.side === 0));

  const goTo = useCallback(
    (target) =>
      setView((v) => {
        const cur = Math.min(stepIndex(steps, v), last);
        const n = Math.min(last, Math.max(0, typeof target === "function" ? target(cur) : target));
        return n === cur ? v : { ...steps[n], dir: n > cur ? 1 : -1 };
      }),
    [steps, last],
  );

  // Browser-only features and saved preferences are read after mount, so server and client HTML match.
  useEffect(() => {
    setCanSpeak("speechSynthesis" in window && "SpeechSynthesisUtterance" in window);
    setCanFullscreen(Boolean(document.fullscreenEnabled));
    try {
      const saved = JSON.parse(window.localStorage.getItem(PREFS_KEY));
      if (saved) {
        if ([0, 1, 2].includes(saved.fontIdx)) setFontIdx(saved.fontIdx);
        if (typeof saved.dark === "boolean") setDark(saved.dark);
        // Storybook Split and the picture-only templates remember their own fit/fill choice.
        const savedFit = isSplit ? saved.fit : saved.fitBaked;
        if (savedFit === "cover" || savedFit === "contain") setFit(savedFit);
      }
    } catch {
      // Storage unavailable or corrupt; defaults are fine.
    }
    prefsLoaded.current = true;

    // One-time hint (first visit only) that fades out by itself.
    let timer;
    try {
      if (!window.localStorage.getItem(HINT_KEY)) {
        window.localStorage.setItem(HINT_KEY, "1");
        setHint(true);
        timer = setTimeout(() => setHint(false), 2500);
      }
    } catch {
      // No storage: skip the hint rather than showing it on every visit.
    }
    return () => clearTimeout(timer);
  }, []);

  useEffect(() => {
    if (!prefsLoaded.current) return;
    try {
      let old = {};
      try {
        old = JSON.parse(window.localStorage.getItem(PREFS_KEY)) || {};
      } catch {
        // Corrupt value: start fresh.
      }
      window.localStorage.setItem(PREFS_KEY, JSON.stringify({ ...old, fontIdx, dark, [isSplit ? "fit" : "fitBaked"]: fit }));
    } catch {
      // Ignore storage errors.
    }
  }, [fontIdx, dark, fit, isSplit]);

  useEffect(() => {
    const sync = () => setFullscreen(Boolean(document.fullscreenElement));
    document.addEventListener("fullscreenchange", sync);
    return () => document.removeEventListener("fullscreenchange", sync);
  }, []);

  // Open Spread shows two pages at once from 1024px up; below that it steps through one image at a time.
  useEffect(() => {
    const mq = window.matchMedia("(min-width: 1024px)");
    const sync = () => setIsDesktop(mq.matches);
    sync();
    mq.addEventListener("change", sync);
    return () => mq.removeEventListener("change", sync);
  }, []);
  useEffect(() => {
    if (isDesktop) setView((v) => (v.side ? { ...v, side: 0 } : v));
  }, [isDesktop]);

  // Keyboard: arrows turn pages, Escape closes the thumbnail drawer.
  useEffect(() => {
    const onKey = (e) => {
      if (e.altKey || e.ctrlKey || e.metaKey) return;
      if (e.key === "ArrowLeft") goTo((p) => p - 1);
      else if (e.key === "ArrowRight") goTo((p) => p + 1);
      else if (e.key === "Escape") setDrawerOpen(false);
    };
    window.addEventListener("keydown", onKey);
    return () => window.removeEventListener("keydown", onKey);
  }, [goTo]);

  // Stop reading aloud whenever the page changes, and when leaving the reader.
  useEffect(() => {
    window.speechSynthesis?.cancel();
    setSpeaking(false);
    if (textPanelRef.current) textPanelRef.current.scrollTop = 0;
  }, [page, side]);

  useEffect(() => {
    if (!onPaywall) return;
    window.speechSynthesis?.cancel();
    setSpeaking(false);
  }, [onPaywall]);

  useEffect(() => {
    const stop = () => window.speechSynthesis?.cancel();
    window.addEventListener("pagehide", stop);
    return () => {
      window.removeEventListener("pagehide", stop);
      stop();
    };
  }, []);

  const toggleSpeech = () => {
    if (onPaywall) return;
    const synth = window.speechSynthesis;
    if (speaking) {
      synth.cancel();
      setSpeaking(false);
      return;
    }
    const utterance = new SpeechSynthesisUtterance(current.text);
    utterance.rate = 0.9;
    utterance.onend = () => setSpeaking(false);
    utterance.onerror = () => setSpeaking(false);
    synth.cancel();
    synth.speak(utterance);
    setSpeaking(true);
  };

  // Tap or click the book to hide/show the bars. Ignored while the user is selecting text.
  const toggleControls = () => {
    if (window.getSelection()?.toString()) return;
    setHint(false);
    setDrawerOpen(false);
    setShowControls((v) => !v);
  };
  const stop = (e) => e.stopPropagation();

  const toggleFullscreen = () => {
    if (document.fullscreenElement) document.exitFullscreen?.().catch(() => {});
    else document.documentElement.requestFullscreen?.().catch(() => {});
  };

  // Progress bar: click or drag to jump to a page.
  const pageFromX = (x) => {
    const r = trackRef.current.getBoundingClientRect();
    const ratio = Math.min(1, Math.max(0, (x - r.left) / (r.width || 1)));
    return Math.round(ratio * fullLast);
  };
  const onScrubDown = (e) => {
    e.currentTarget.setPointerCapture?.(e.pointerId);
    dragging.current = true;
    goTo(pageFromX(e.clientX));
  };
  const onScrubMove = (e) => dragging.current && goTo(pageFromX(e.clientX));
  const onScrubUp = () => {
    dragging.current = false;
  };
  const onScrubKey = (e) => {
    if (e.key === "Home") {
      e.preventDefault();
      goTo(0);
    } else if (e.key === "End") {
      e.preventDefault();
      goTo(last);
    }
  };

  // Swipe: left = next page, right = previous page. Ignored on the progress bar and thumbnail drawer.
  const onTouchStart = (e) => {
    if (e.target.closest("[data-no-swipe]")) return (touchStart.current = null);
    const t = e.touches[0];
    touchStart.current = { x: t.clientX, y: t.clientY };
  };
  const onTouchEnd = (e) => {
    const s = touchStart.current;
    touchStart.current = null;
    if (!s) return;
    const t = e.changedTouches[0];
    const dx = t.clientX - s.x;
    const dy = t.clientY - s.y;
    if (Math.abs(dx) > 50 && Math.abs(dx) > Math.abs(dy) * 1.5) goTo((p) => (dx < 0 ? p + 1 : p - 1));
  };

  if (total === 0) {
    return (
      <main className="flex min-h-screen flex-col items-center justify-center gap-4 bg-primary-bg px-4 text-center">
        <h1 className="text-2xl font-bold">{book.title}</h1>
        <p>This story doesn&apos;t have any pages yet.</p>
        <Link href={`/books/${book.id}`} className="rounded-full bg-primary-accent px-6 py-2 font-semibold text-white hover:bg-primary-accent-hover">
          Back to the book
        </Link>
      </main>
    );
  }

  const shift = reduceMotion ? 0 : 48;
  const textVariants = {
    enter: (d) => ({ opacity: 0, x: d * shift }),
    center: { opacity: 1, x: 0 },
    exit: (d) => ({ opacity: 0, x: -d * shift }),
  };
  const progress = fullLast > 0 ? (idx / fullLast) * 100 : 100;
  const lockedFrom = lockIdx >= 0 && fullLast > 0 ? (lockIdx / fullLast) * 100 : 100;
  const hasText = Boolean(current.text?.trim());
  const unitLabel = isDouble ? (isDesktop ? "Spread" : "Image") : "Page";
  const progressText = onPaywall
    ? t(lang, "previewComplete")
    : locked
      ? fmt(lang, "previewProgress", { n: page + 1, total })
      : `${unitLabel} ${idx + 1} of ${steps.length}`;
  const renderImage = (src, alt, sizes, priority = false) => (
    <Illustration
      src={src}
      alt={alt}
      fit={fit}
      priority={priority}
      sizes={sizes}
      broken={broken[src]}
      onBroken={() => setBroken((b) => ({ ...b, [src]: true }))}
    />
  );
  const pageAlt = current.text?.trim() || `${isDouble ? "Spread" : "Page"} ${page + 1} of ${book.title}`;
  const thumb = (src, sizes, cls) =>
    broken[src] ? (
      <span className="flex h-full w-full items-center justify-center"><ImageOff size={18} aria-hidden="true" /></span>
    ) : (
      <Image src={src} alt="" fill sizes={sizes} className={cls} onError={() => setBroken((b) => ({ ...b, [src]: true }))} />
    );
  const fontSize = FONT_SIZES[fontIdx];
  const nextFont = FONT_SIZES[(fontIdx + 1) % FONT_SIZES.length];
  const pill = `inline-flex h-10 items-center gap-1 rounded-full border px-3 text-sm font-bold transition-colors disabled:pointer-events-none disabled:opacity-35 sm:px-4 ${theme.btn}`;
  const edge = `fixed top-1/2 z-30 hidden h-12 w-12 -translate-y-1/2 items-center justify-center rounded-full border shadow backdrop-blur-md transition-opacity duration-300 disabled:pointer-events-none disabled:opacity-0 lg:flex ${
    showControls ? "opacity-60 hover:opacity-100" : "pointer-events-none opacity-0"
  } ${theme.bar} ${theme.btn}`;
  const barMotion = "transition-[transform,opacity] duration-300 ease-out motion-reduce:transition-none";
  const sizes = "(min-width: 1024px) 50vw, 100vw";

  return (
    <main className={`relative h-screen w-full overflow-hidden supports-[height:100dvh]:h-dvh ${theme.root}`} onTouchStart={onTouchStart} onTouchEnd={onTouchEnd}>
      {/* ---------- Top bar ---------- */}
      <header
        data-no-swipe
        inert={!showControls}
        onClick={stop}
        className={`fixed inset-x-0 top-0 z-40 flex items-center justify-between gap-2 border-b px-2 py-2 backdrop-blur-md sm:px-4 ${barMotion} ${theme.bar} ${
          showControls ? "translate-y-0 opacity-100" : "pointer-events-none -translate-y-full opacity-0"
        }`}
      >
        <div className="flex min-w-0 items-center gap-1 sm:gap-2">
          <Link href={`/books/${book.id}`} aria-label="Back to book details" title="Back" className={`inline-flex h-9 shrink-0 items-center gap-1 rounded-full border px-2 text-sm font-bold sm:px-3 ${theme.btn}`}>
            <ArrowLeft size={18} aria-hidden="true" />
            <span className="hidden sm:inline">Back</span>
          </Link>
          <Link href="/" aria-label="Home" title="Home" className={`inline-flex h-9 shrink-0 items-center gap-1 rounded-full border px-2 text-sm font-bold sm:px-3 ${theme.btn}`}>
            <Home size={18} aria-hidden="true" />
            <span className="hidden md:inline">Home</span>
          </Link>
          <h1 title={book.title} className="min-w-0 truncate pl-1 text-sm font-bold sm:text-base">{book.title}</h1>
        </div>

        <div className="flex shrink-0 items-center gap-1 sm:gap-2">
          {canSpeak && (hasText || (onPaywall && isSplit)) && (
            <IconButton theme={theme} label={speaking ? "Stop reading aloud" : "Read to me"} pressed={speaking} active={speaking} disabled={onPaywall} onClick={toggleSpeech} className={speaking ? "bg-[#06D6A0]!" : ""}>
              {speaking ? <VolumeX size={18} aria-hidden="true" /> : <Volume2 size={18} aria-hidden="true" />}
            </IconButton>
          )}
          {isSplit && (
            <IconButton theme={theme} label={`Text size: ${fontSize.label}. Click for ${nextFont.label}`} onClick={() => setFontIdx((i) => (i + 1) % FONT_SIZES.length)}>
              <span aria-hidden="true">
                A<span className="text-xs">a</span>
                <span className="ml-0.5 text-[10px] uppercase">{fontSize.id}</span>
              </span>
            </IconButton>
          )}
          <IconButton theme={theme} label={dark ? "Switch to day mode" : "Switch to bedtime mode"} pressed={dark} active={dark} onClick={() => setDark((d) => !d)}>
            {dark ? <Sun size={18} aria-hidden="true" /> : <Moon size={18} aria-hidden="true" />}
          </IconButton>
          <IconButton theme={theme} label={fit === "cover" ? "Show the whole image" : "Fill the panel with the image"} pressed={fit === "contain"} active={fit === "contain"} onClick={() => setFit((f) => (f === "cover" ? "contain" : "cover"))}>
            {fit === "cover" ? <Proportions size={18} aria-hidden="true" /> : <RectangleHorizontal size={18} aria-hidden="true" />}
          </IconButton>
          {canFullscreen && (
            <IconButton theme={theme} label={fullscreen ? "Exit fullscreen" : "Fullscreen"} pressed={fullscreen} onClick={toggleFullscreen} className="max-sm:hidden">
              {fullscreen ? <Minimize size={18} aria-hidden="true" /> : <Maximize size={18} aria-hidden="true" />}
            </IconButton>
          )}
        </div>
      </header>

      {onPaywall ? (
        <PaywallSlide
          dark={dark}
          lang={lang}
          priceText={formatPrice(money.priceUsd, money.priceBdt, lang)}
          bundle={bundle}
          savings={bundle ? getBundleStats(bundle).savingsPercent : 0}
          signedIn={signedIn}
          onUnlock={() => openUnlock({ book: { id: book.id, title: book.title, priceUsd: money.priceUsd, priceBdt: money.priceBdt } })}
          onToggle={toggleControls}
        />
      ) : isSplit ? (
        <>
          {/* ---------- Open book: text left, full-bleed illustration right ---------- */}
          <div onClick={toggleControls} className="grid h-full w-full grid-cols-1 grid-rows-2 overflow-hidden lg:grid-cols-2 lg:grid-rows-1">
            <section
              ref={textPanelRef}
              className="relative order-2 flex min-h-0 flex-col overflow-y-auto px-8 pb-28 pt-8 sm:px-14 lg:order-1 lg:pb-32 lg:pt-24"
            >
              <div className="my-auto w-full">
                <AnimatePresence mode="wait" custom={dir} initial={false}>
                  <motion.p
                    key={page}
                    custom={dir}
                    variants={textVariants}
                    initial="enter"
                    animate="center"
                    exit="exit"
                    transition={{ duration: reduceMotion ? 0 : 0.25, ease: "easeOut" }}
                    aria-live="polite"
                    className={`mx-auto max-w-xl whitespace-pre-line text-center leading-relaxed ${fontSize.cls}`}
                  >
                    {current.text}
                  </motion.p>
                </AnimatePresence>
              </div>
              {/* soft shadow on the inner edge of the left page */}
              <div aria-hidden="true" className="pointer-events-none absolute inset-y-0 right-0 hidden w-8 bg-gradient-to-r from-transparent to-black/10 lg:block" />
            </section>

            <div className={`relative order-1 h-full w-full overflow-hidden lg:order-2 lg:border-l lg:border-black/20 ${theme.well}`}>
              <AnimatePresence initial={false}>
                <motion.div
                  key={page}
                  className="absolute inset-0"
                  initial={{ opacity: 0 }}
                  animate={{ opacity: 1 }}
                  exit={{ opacity: 0 }}
                  transition={{ duration: reduceMotion ? 0 : 0.35 }}
                >
                  <Illustration
                    src={current.illustration}
                    alt={`Illustration for page ${page + 1} of ${book.title}`}
                    fit={fit}
                    priority
                    sizes={sizes}
                    broken={broken[current.illustration]}
                    onBroken={() => setBroken((b) => ({ ...b, [current.illustration]: true }))}
                  />
                </motion.div>
              </AnimatePresence>
              {/* book-spine shadow down the centre seam (desktop) */}
              <div aria-hidden="true" className="pointer-events-none absolute inset-y-0 left-0 z-10 hidden w-12 bg-gradient-to-r from-black/35 via-black/10 to-transparent lg:block" />
            </div>
          </div>
        </>
      ) : (
        /* ---------- Picture-only templates: the words are part of the artwork ---------- */
        <div onClick={toggleControls} className={`relative h-full w-full overflow-hidden ${theme.root}`}>
          <AnimatePresence initial={false}>
            <motion.div
              key={`${page}-${side}`}
              className="absolute inset-0"
              initial={{ opacity: 0 }}
              animate={{ opacity: 1 }}
              exit={{ opacity: 0 }}
              transition={{ duration: reduceMotion ? 0 : 0.35 }}
            >
              {isDouble ? (
                <>
                  {/* Desktop: two pages side by side. A lone left image is centred. */}
                  <div className="relative hidden h-full w-full lg:block">
                    <div className={`absolute inset-y-0 w-1/2 ${current.secondary ? "left-0" : "left-1/4"}`}>
                      {renderImage(current.illustration, `${pageAlt} (left page)`, "50vw")}
                    </div>
                    {current.secondary && (
                      <>
                        <div className="absolute inset-y-0 right-0 w-1/2">
                          {renderImage(current.secondary, `${pageAlt} (right page)`, "50vw")}
                        </div>
                        {/* book-spine shadow down the centre seam */}
                        <div aria-hidden="true" className="pointer-events-none absolute inset-y-0 left-1/2 z-10 w-24 -translate-x-1/2 bg-[linear-gradient(to_right,transparent,rgba(0,0,0,0.3)_50%,transparent)]" />
                        <div aria-hidden="true" className="pointer-events-none absolute inset-y-0 left-1/2 z-10 w-px bg-black/25" />
                      </>
                    )}
                  </div>
                  {/* Mobile: one image at a time, left then right. */}
                  <div className="relative h-full w-full lg:hidden">
                    {side === 1 && current.secondary
                      ? renderImage(current.secondary, `${pageAlt} (right page)`, "100vw")
                      : renderImage(current.illustration, `${pageAlt} (left page)`, "100vw")}
                  </div>
                </>
              ) : (
                renderImage(current.illustration, pageAlt, "100vw", true)
              )}
            </motion.div>
          </AnimatePresence>
        </div>
      )}

      {/* ---------- Edge buttons (desktop) ---------- */}
      <button type="button" data-no-swipe inert={!showControls} onClick={() => goTo((p) => p - 1)} disabled={idx === 0} aria-label="Previous page (left edge)" className={`${edge} left-3`}>
        <ChevronLeft aria-hidden="true" />
      </button>
      <button type="button" data-no-swipe inert={!showControls} onClick={() => goTo((p) => p + 1)} disabled={idx === last} aria-label="Next page (right edge)" className={`${edge} right-3`}>
        <ChevronRight aria-hidden="true" />
      </button>

      {/* ---------- Thumbnail drawer + bottom bar ---------- */}
      <AnimatePresence>
        {drawerOpen && (
          <motion.div
            key="backdrop"
            className="fixed inset-0 z-30 bg-black/30"
            initial={{ opacity: 0 }}
            animate={{ opacity: 1 }}
            exit={{ opacity: 0 }}
            onClick={(e) => {
              e.stopPropagation();
              setDrawerOpen(false);
            }}
            data-no-swipe
          />
        )}
      </AnimatePresence>

      <div
        data-no-swipe
        inert={!showControls}
        onClick={stop}
        className={`fixed inset-x-0 bottom-0 z-40 ${barMotion} ${showControls ? "translate-y-0 opacity-100" : "pointer-events-none translate-y-full opacity-0"}`}
      >
        <AnimatePresence>
          {drawerOpen && (
            <motion.div
              key="drawer"
              role="dialog"
              aria-label="Page thumbnails"
              className={`max-h-[50vh] overflow-y-auto border-t p-4 backdrop-blur-md ${theme.bar} ${dark ? "bg-[#1E1B18]/95" : "bg-[#FFF8F0]/95"}`}
              initial={{ y: reduceMotion ? 0 : "100%", opacity: reduceMotion ? 0 : 1 }}
              animate={{ y: 0, opacity: 1 }}
              exit={{ y: reduceMotion ? 0 : "100%", opacity: reduceMotion ? 0 : 1 }}
              transition={{ duration: reduceMotion ? 0 : 0.25, ease: "easeOut" }}
            >
              <ul
                className={
                  isSplit
                    ? "grid grid-cols-3 gap-3 sm:grid-cols-4 md:grid-cols-6 lg:grid-cols-8"
                    : isDouble
                      ? "grid grid-cols-2 gap-3 sm:grid-cols-3 md:grid-cols-4 lg:grid-cols-5"
                      : "grid grid-cols-2 gap-3 sm:grid-cols-3 md:grid-cols-4 lg:grid-cols-6"
                }
              >
                {book.pages.map((p, i) =>
                  locked && i >= previewPages ? (
                    // Locked pages never load their artwork here; the tile only shows how many pages remain.
                    <li key={i}>
                      <button
                        type="button"
                        onClick={() => {
                          goTo(last);
                          setDrawerOpen(false);
                        }}
                        aria-label={`Page ${i + 1} is locked`}
                        aria-current={i === page ? "page" : undefined}
                        className={`relative flex w-full flex-col items-center justify-center gap-0.5 overflow-hidden rounded-lg backdrop-blur-sm ${theme.lockedTile} ${
                          isSplit ? "aspect-[4/3]" : isDouble ? "aspect-[8/3]" : "aspect-video"
                        } ${i === page ? "ring-4 ring-[#FF6B6B]" : "ring-1 ring-black/10 hover:ring-2 hover:ring-[#FFD166]"}`}
                      >
                        <Lock size={18} aria-hidden="true" />
                        <span className="text-xs font-bold">{i + 1}</span>
                      </button>
                    </li>
                  ) : !isSplit ? (
                    <li key={i}>
                      <button
                        type="button"
                        autoFocus={i === page}
                        onClick={() => {
                          goTo(stepOfPage(i));
                          setDrawerOpen(false);
                        }}
                        aria-label={`Go to ${isDouble ? "spread" : "page"} ${i + 1}`}
                        aria-current={i === page ? "page" : undefined}
                        className={`relative block w-full overflow-hidden rounded-lg ${theme.root} ${isDouble ? "aspect-[8/3]" : "aspect-video"} ${
                          i === page ? "ring-4 ring-[#FF6B6B]" : "ring-1 ring-black/15 hover:ring-2 hover:ring-[#FFD166]"
                        }`}
                      >
                        {isDouble ? (
                          <span className="grid h-full w-full grid-cols-2">
                            <span className="relative block">{thumb(p.illustration, "160px", "object-contain")}</span>
                            <span className="relative block border-l border-black/20">{p.secondary && thumb(p.secondary, "160px", "object-contain")}</span>
                          </span>
                        ) : (
                          thumb(p.illustration, "240px", "object-contain")
                        )}
                        <span className="absolute bottom-1 left-1 rounded-full bg-[#3D2C2E]/80 px-2 py-0.5 text-xs font-bold text-white">{i + 1}</span>
                      </button>
                    </li>
                  ) : (
                  <li key={i}>
                    <button
                      type="button"
                      autoFocus={i === page}
                      onClick={() => {
                        goTo(stepOfPage(i));
                        setDrawerOpen(false);
                      }}
                      aria-label={`Go to page ${i + 1}`}
                      aria-current={i === page ? "page" : undefined}
                      className={`relative block aspect-[4/3] w-full overflow-hidden rounded-lg ${theme.well} ${
                        i === page ? "ring-4 ring-[#FF6B6B]" : "ring-1 ring-black/10 hover:ring-2 hover:ring-[#FFD166]"
                      }`}
                    >
                      {broken[p.illustration] ? (
                        <span className="flex h-full items-center justify-center"><ImageOff size={18} aria-hidden="true" /></span>
                      ) : (
                        <Image src={p.illustration} alt="" fill sizes="160px" className="object-cover" onError={() => setBroken((b) => ({ ...b, [p.illustration]: true }))} />
                      )}
                      <span className="absolute bottom-1 left-1 rounded-full bg-[#3D2C2E]/80 px-2 py-0.5 text-xs font-bold text-white">{i + 1}</span>
                    </button>
                  </li>
                  ),
                )}
              </ul>
            </motion.div>
          )}
        </AnimatePresence>

        <nav aria-label="Page navigation" className={`flex items-center gap-2 border-t px-2 py-2 backdrop-blur-md sm:gap-4 sm:px-4 ${theme.bar}`}>
          <button type="button" className={pill} onClick={() => goTo((p) => p - 1)} disabled={idx === 0} aria-label="Previous page">
            <ChevronLeft size={18} aria-hidden="true" />
            <span className="hidden sm:inline">Previous</span>
          </button>

          <div className="min-w-0 flex-1">
            <p className={`mb-1 text-center text-xs font-bold ${theme.muted}`}>{progressText}</p>
            <div
              ref={trackRef}
              role="slider"
              tabIndex={0}
              aria-label="Reading progress"
              aria-valuemin={1}
              aria-valuemax={steps.length}
              aria-valuenow={idx + 1}
              aria-valuetext={progressText}
              onPointerDown={onScrubDown}
              onPointerMove={onScrubMove}
              onPointerUp={onScrubUp}
              onPointerCancel={onScrubUp}
              onKeyDown={onScrubKey}
              className="relative flex h-6 cursor-pointer touch-none items-center"
            >
              <div className={`relative h-2 w-full overflow-hidden rounded-full ${theme.track}`}>
                {locked && <div aria-hidden="true" className={`absolute inset-y-0 right-0 ${theme.lockedTrack}`} style={{ width: `${100 - lockedFrom}%` }} />}
                <div className="relative h-full rounded-full bg-[#FF6B6B]" style={{ width: `${progress}%` }} />
              </div>
              <div
                aria-hidden="true"
                className="absolute top-1/2 h-5 w-5 -translate-x-1/2 -translate-y-1/2 rounded-full border-2 border-[#FF6B6B] bg-[#FFD166] shadow"
                style={{ left: `${progress}%` }}
              />
            </div>
          </div>

          <button type="button" className={pill} onClick={() => goTo((p) => p + 1)} disabled={idx === last} aria-label="Next page">
            <span className="hidden sm:inline">Next</span>
            <ChevronRight size={18} aria-hidden="true" />
          </button>
          <IconButton theme={theme} label={drawerOpen ? "Close page thumbnails" : "Show page thumbnails"} pressed={drawerOpen} active={drawerOpen} onClick={() => setDrawerOpen((o) => !o)} className="h-10! min-w-10!">
            <LayoutGrid size={20} aria-hidden="true" />
          </IconButton>
        </nav>
      </div>

      <AnimatePresence>
        {hint && (
          <motion.p
            key="hint"
            role="status"
            initial={{ opacity: 0, y: -8 }}
            animate={{ opacity: 1, y: 0 }}
            exit={{ opacity: 0 }}
            transition={{ duration: reduceMotion ? 0 : 0.4 }}
            className="pointer-events-none fixed left-1/2 top-20 z-40 -translate-x-1/2 whitespace-nowrap rounded-full bg-[#3D2C2E]/85 px-4 py-2 text-sm font-semibold text-white shadow-lg"
          >
            Tap anywhere to hide controls
          </motion.p>
        )}
      </AnimatePresence>
    </main>
  );
}
__SN_EOF__
mkdir -p "components/monetization"
cat > "components/monetization/BundleUpsell.jsx" <<'__SN_EOF__'
"use client";

import Link from "next/link";
import { useLanguage } from "@/context/LanguageContext";
import { useMonetization } from "@/context/MonetizationContext";
import { formatPrice, getBundleForBook, getBundleStats } from "@/lib/mock-store";
import { fmt, label, localizeNumber } from "@/lib/monetization-labels";

/** "Part of the … Bundle" card with a single-book vs bundle price comparison. Renders nothing if the book isn't in a bundle. */
export default function BundleUpsell({ bookId, priceUsd, priceBdt }) {
  const { lang } = useLanguage();
  const { publishedBundles } = useMonetization();
  const bundle = getBundleForBook(bookId, publishedBundles);
  if (!bundle) return null;

  const stats = getBundleStats(bundle);
  const n = (v) => localizeNumber(v, lang);
  const pct = n(stats.savingsPercent);

  return (
    <Link
      href={`/bundles/${bundle.slug}`}
      className="block rounded-2xl border-2 border-[#FFD166] bg-[#FFF8F0] p-4 text-[#3D2C2E] transition-colors hover:bg-[#FFD166]/15 sm:p-5"
    >
      <p className="leading-relaxed">
        {lang === "bn" ? (
          <>
            <strong>{bundle.titleBn}</strong> বান্ডেলের অংশ ({n(stats.freeCount)}টি ফ্রি + {n(stats.paidCount)}টি পেইড) — {n(stats.paidCount)}টিই আনলক করে {pct}% সাশ্রয় করুন
          </>
        ) : (
          <>
            Part of the <strong>{bundle.title}</strong> Bundle ({stats.freeCount} free + {stats.paidCount} paid) — unlock all {stats.paidCount} and save {pct}%
          </>
        )}
      </p>
      <dl className="mt-3 grid grid-cols-2 gap-3 text-sm">
        <div className="rounded-xl bg-white p-3">
          <dt className="text-[#3D2C2E]/70">{label(lang, "thisBookAlone")}</dt>
          <dd className="mt-0.5 text-lg font-extrabold">{formatPrice(priceUsd, priceBdt, lang)}</dd>
        </div>
        <div className="rounded-xl bg-white p-3">
          <dt className="text-[#3D2C2E]/70">{fmt(lang, "allPaidInBundle", { n: stats.paidCount })}</dt>
          <dd className="mt-0.5 text-lg font-extrabold text-[#06A67A]">
            {formatPrice(bundle.priceUsd, bundle.priceBdt, lang)}{" "}
            <s className="text-sm font-medium text-[#3D2C2E]/60">{formatPrice(stats.separatePriceUsd, stats.separatePriceBdt, lang)}</s>
          </dd>
        </div>
      </dl>
      <p className="mt-3 text-sm font-bold text-[#FF6B6B]">{label(lang, "viewBundle")} →</p>
    </Link>
  );
}
__SN_EOF__
mkdir -p "components/monetization"
cat > "components/monetization/LibraryView.jsx" <<'__SN_EOF__'
"use client";

import { useState } from "react";
import Link from "next/link";
import { AnimatePresence, MotionConfig, motion } from "framer-motion";
import { Sparkles } from "lucide-react";
import BookCard from "@/components/BookCard";
import BundleCard from "@/components/monetization/BundleCard";
import { useLanguage } from "@/context/LanguageContext";
import { useMonetization } from "@/context/MonetizationContext";
import { label, localizeNumber } from "@/lib/monetization-labels";

/** Everything the signed-in reader has paid for: bundles, and every book (bought alone or inside a bundle). Loaded from orders on the server. */
export default function LibraryView({ signedIn, bundles, books }) {
  const { lang } = useLanguage();
  const { openUnlock } = useMonetization();
  const [tab, setTab] = useState("bundles");

  const tabs = [
    { id: "bundles", text: label(lang, "myBundles"), count: bundles.length },
    { id: "books", text: label(lang, "unlockedBooks"), count: books.length },
  ];
  const items = tab === "bundles" ? bundles : books;
  const emptyKey = bundles.length + books.length === 0 ? "libraryEmpty" : tab === "bundles" ? "libraryEmptyBundles" : "libraryEmptyBooks";

  return (
    <MotionConfig reducedMotion="user">
      <section className="mx-auto max-w-6xl px-4 py-10 md:px-8 md:py-14">
        <div className="mb-8 text-center">
          <h1 className="text-3xl font-extrabold text-[#3D2C2E] md:text-5xl">{label(lang, "myLibrary")}</h1>
          <p className="mx-auto mt-3 max-w-xl text-lg text-[#3D2C2E]/80">{label(lang, "libraryIntro")}</p>
        </div>

        <div role="tablist" hidden={!signedIn} aria-label={label(lang, "myLibrary")} className="no-scrollbar mb-8 flex justify-start gap-2 overflow-x-auto pb-1 sm:justify-center">
          {tabs.map((t) => {
            const active = tab === t.id;
            return (
              <button
                key={t.id}
                type="button"
                role="tab"
                id={`library-tab-${t.id}`}
                aria-selected={active}
                aria-controls="library-panel"
                onClick={() => setTab(t.id)}
                className={`relative shrink-0 whitespace-nowrap rounded-full border px-5 py-2 text-sm font-semibold leading-normal transition-colors ${
                  active ? "border-transparent text-white" : "border-[#3D2C2E]/15 bg-white text-[#3D2C2E] hover:bg-[#FFD166]/20"
                }`}
              >
                {active && <motion.span layoutId="library-tab-pill" className="absolute inset-0 rounded-full bg-[#FF6B6B]" transition={{ type: "spring", stiffness: 500, damping: 40 }} />}
                <span className="relative">{t.text} ({localizeNumber(t.count, lang)})</span>
              </button>
            );
          })}
        </div>

        <div id="library-panel" role="tabpanel" aria-labelledby={`library-tab-${tab}`} className="min-h-48">
          {!signedIn ? (
            <div className="mx-auto flex max-w-md flex-col items-center gap-5 rounded-3xl border border-[#3D2C2E]/10 bg-white p-10 text-center">
              <span className="flex h-16 w-16 items-center justify-center rounded-full bg-[#FFD166]/40 text-[#3D2C2E]">
                <Sparkles size={30} aria-hidden="true" />
              </span>
              <p className="text-lg leading-relaxed text-[#3D2C2E]/80">{label(lang, "librarySignedOut")}</p>
              <Link href="/sign-in?next=/library" className="rounded-full bg-[#FF6B6B] px-7 py-3 font-bold leading-normal text-white transition-colors hover:bg-[#E05252]">{label(lang, "signInToLibrary")}</Link>
              <Link href="/bundles" className="text-sm font-semibold underline underline-offset-4">{label(lang, "exploreBundles")}</Link>
            </div>
          ) : (
            <AnimatePresence mode="wait" initial={false}>
              <motion.div key={tab} initial={{ opacity: 0, y: 8 }} animate={{ opacity: 1, y: 0 }} exit={{ opacity: 0, y: -8 }} transition={{ duration: 0.2 }}>
                {items.length === 0 ? (
                  <div className="mx-auto flex max-w-md flex-col items-center gap-5 rounded-3xl border border-[#3D2C2E]/10 bg-white p-10 text-center">
                    <span className="flex h-16 w-16 items-center justify-center rounded-full bg-[#FFD166]/40 text-[#3D2C2E]">
                      <Sparkles size={30} aria-hidden="true" />
                    </span>
                    <p className="text-lg leading-relaxed text-[#3D2C2E]/80">{label(lang, emptyKey)}</p>
                    <Link href="/bundles" className="rounded-full bg-[#FF6B6B] px-7 py-3 font-bold leading-normal text-white transition-colors hover:bg-[#E05252]">
                      {label(lang, "exploreBundles")}
                    </Link>
                  </div>
                ) : tab === "bundles" ? (
                  <ul className="grid grid-cols-1 justify-items-center gap-6 sm:grid-cols-2 lg:grid-cols-3">
                    {bundles.map((bundle) => (
                      <li key={bundle.id} className="flex w-full justify-center">
                        <BundleCard bundle={bundle} lang={lang} unlocked onUnlock={() => openUnlock({ bundleId: bundle.id })} href={`/bundles/${bundle.slug}`} />
                      </li>
                    ))}
                  </ul>
                ) : (
                  <ul className="grid grid-cols-1 gap-6 sm:grid-cols-2 md:grid-cols-3 lg:grid-cols-4">
                    {books.map((book) => (
                      <li key={book.id}>
                        <BookCard book={book} />
                      </li>
                    ))}
                  </ul>
                )}
              </motion.div>
            </AnimatePresence>
          )}
        </div>
      </section>
    </MotionConfig>
  );
}
__SN_EOF__
mkdir -p "components/monetization"
cat > "components/monetization/UnlockModal.jsx" <<'__SN_EOF__'
"use client";

import { useEffect, useMemo, useRef, useState } from "react";
import Link from "next/link";
import { AnimatePresence, motion, useReducedMotion } from "framer-motion";
import { Check, X } from "lucide-react";
import { useLanguage } from "@/context/LanguageContext";
import { useMonetization } from "@/context/MonetizationContext";
import { getBundleBooks, getBundleForBook, getBundleStats } from "@/lib/mock-store";
import { fmt, label, localizeNumber } from "@/lib/monetization-labels";

const GATEWAYS = { BDT: ["bkash", "nagad", "card"], USD: ["card"] };
const gatewayText = (lang, g) => (g === "bkash" ? "bKash" : g === "nagad" ? "Nagad" : label(lang, "card"));
const CONFETTI = ["#FF6B6B", "#FFD166", "#06D6A0", "#FFF8F0", "#E05252"];

function Pill({ active, onClick, children }) {
  return (
    <button
      type="button"
      aria-pressed={active}
      onClick={onClick}
      className={`shrink-0 whitespace-nowrap rounded-full border px-4 py-1.5 text-sm font-semibold leading-normal transition-colors ${
        active ? "border-[#FF6B6B] bg-[#FF6B6B] text-white" : "border-[#3D2C2E]/15 bg-white text-[#3D2C2E] hover:bg-[#FFD166]/20"
      }`}
    >
      {children}
    </button>
  );
}

function Confetti() {
  const pieces = useMemo(() => Array.from({ length: 26 }, (_, i) => ({ i, x: (i * 37) % 100, delay: (i % 7) * 0.05, size: 6 + (i % 4) * 2, color: CONFETTI[i % CONFETTI.length], rot: (i * 53) % 360 })), []);
  return (
    <div aria-hidden="true" className="pointer-events-none absolute inset-0 overflow-hidden">
      {pieces.map((p) => (
        <motion.span
          key={p.i}
          className="absolute top-0 rounded-sm"
          style={{ left: `${p.x}%`, width: p.size, height: p.size * 1.6, background: p.color }}
          initial={{ y: -20, opacity: 1, rotate: 0 }}
          animate={{ y: 360, opacity: 0, rotate: p.rot + 360 }}
          transition={{ duration: 1.6, delay: p.delay, ease: "easeIn" }}
        />
      ))}
    </div>
  );
}

/** The dialog itself. Mounted only while a request is open, so state resets every time. */
function UnlockDialog({ request, onClose }) {
  const { lang } = useLanguage();
  const reduceMotion = useReducedMotion();
  const { publishedBundles, bundles } = useMonetization();
  const dialogRef = useRef(null);
  const closeRef = useRef(onClose);
  closeRef.current = onClose;
  const [done, setDone] = useState(false);
  const [notice, setNotice] = useState("");

  const book = request.book ?? null;
  const bundle = request.bundleId ? bundles.find((b) => b.id === request.bundleId) : getBundleForBook(book.id, publishedBundles);
  const stats = bundle ? getBundleStats(bundle) : null;
  const canToggle = Boolean(book && bundle);
  const [mode, setMode] = useState(book ? "book" : "bundle");
  const [currency, setCurrency] = useState(lang === "bn" ? "BDT" : "USD");
  const [gateway, setGateway] = useState(lang === "bn" ? "bkash" : "card");

  const pickCurrency = (c) => {
    setCurrency(c);
    if (!GATEWAYS[c].includes(gateway)) setGateway(GATEWAYS[c][0]);
  };

  const item = mode === "book" ? book : bundle;
  const itemTitle = mode === "book" ? book?.title : bundle?.title;
  const amount = currency === "BDT" ? item.priceBdt : item.priceUsd;
  const priceText = currency === "BDT" ? `৳${localizeNumber(Math.round(amount), lang)}` : `$${Number(amount).toFixed(2)}`;
  const readHref = mode === "book" ? `/books/${book.id}/read` : (() => {
    const first = getBundleBooks(bundle).find((b) => !b.isFree) ?? getBundleBooks(bundle)[0];
    return first ? `/books/${first.id}/read` : "/library";
  })();

  // Escape closes. Arrow keys are swallowed so the reader underneath doesn't turn pages. Focus stays inside the dialog.
  useEffect(() => {
    const opener = document.activeElement;
    const onKey = (e) => {
      if (e.key === "Escape") {
        e.stopPropagation();
        e.preventDefault();
        closeRef.current();
      } else if (e.key === "ArrowLeft" || e.key === "ArrowRight") {
        e.stopPropagation();
      } else if (e.key === "Tab") {
        const nodes = [...(dialogRef.current?.querySelectorAll("button:not(:disabled), a[href]") ?? [])];
        if (!nodes.length) return;
        const first = nodes[0];
        const last = nodes[nodes.length - 1];
        if (e.shiftKey && document.activeElement === first) {
          e.preventDefault();
          last.focus();
        } else if (!e.shiftKey && document.activeElement === last) {
          e.preventDefault();
          first.focus();
        }
      }
    };
    document.addEventListener("keydown", onKey, true);
    const overflow = document.body.style.overflow;
    document.body.style.overflow = "hidden";
    dialogRef.current?.querySelector("[data-autofocus]")?.focus();
    return () => {
      document.removeEventListener("keydown", onKey, true);
      document.body.style.overflow = overflow;
      opener?.focus?.();
    };
  }, []);

  // After the purchase, move focus to "Start Reading".
  useEffect(() => {
    if (done) dialogRef.current?.querySelector("[data-autofocus]")?.focus();
  }, [done]);

  // Phase 5 plugs the real gateway in here: create a pending order on the server for { itemType: mode, itemId: item.id, currency, gateway },
  // send the buyer to the processor, and let the webhook mark the order paid. Access is never granted from the browser.
  const startCheckout = () => setNotice(label(lang, "checkoutSoon"));
  // Phase 5: call this after the server confirms the order is paid (then router.refresh() so the library and paywalls update).
  const showPurchased = () => setDone(true);
  void showPurchased;

  const closeOnly = (e) => e.stopPropagation();

  return (
    <motion.div
      className="fixed inset-0 z-[100] flex items-end justify-center bg-[#3D2C2E]/50 p-4 backdrop-blur-sm sm:items-center"
      initial={{ opacity: 0 }}
      animate={{ opacity: 1 }}
      exit={{ opacity: 0 }}
      transition={{ duration: reduceMotion ? 0 : 0.2 }}
      onClick={(e) => {
        e.stopPropagation();
        onClose();
      }}
    >
      <motion.div
        ref={dialogRef}
        role="dialog"
        aria-modal="true"
        aria-labelledby="unlock-title"
        onClick={closeOnly}
        initial={{ opacity: 0, y: reduceMotion ? 0 : 24, scale: reduceMotion ? 1 : 0.97 }}
        animate={{ opacity: 1, y: 0, scale: 1 }}
        exit={{ opacity: 0, y: reduceMotion ? 0 : 24, scale: reduceMotion ? 1 : 0.97 }}
        transition={{ duration: reduceMotion ? 0 : 0.25, ease: "easeOut" }}
        className="relative max-h-[92vh] w-full max-w-md overflow-y-auto rounded-3xl border border-[#3D2C2E]/10 bg-[#FFF8F0] p-6 text-[#3D2C2E] shadow-2xl"
      >
        <button type="button" onClick={onClose} aria-label={label(lang, "close")} className="absolute right-4 top-4 z-10 flex h-9 w-9 items-center justify-center rounded-full border border-[#3D2C2E]/15 bg-white hover:bg-[#FFD166]/20">
          <X size={18} aria-hidden="true" />
        </button>

        {done ? (
          <div className="relative flex flex-col items-center gap-4 px-2 py-6 text-center">
            {!reduceMotion && <Confetti />}
            <motion.span
              initial={{ scale: reduceMotion ? 1 : 0.3, opacity: 0 }}
              animate={{ scale: 1, opacity: 1 }}
              transition={{ type: "spring", stiffness: 300, damping: 18 }}
              className="flex h-20 w-20 items-center justify-center rounded-full bg-[#06D6A0] text-white"
            >
              <Check size={44} strokeWidth={3} aria-hidden="true" />
            </motion.span>
            <h2 id="unlock-title" role="status" className="text-2xl font-extrabold">{label(lang, mode === "book" ? "purchaseDone" : "purchaseDoneBundle")}</h2>
            <p className="font-semibold">{itemTitle}</p>
            <div className="flex w-full flex-col gap-3 pt-2">
              <Link data-autofocus href={readHref} onClick={onClose} className="rounded-full bg-[#FF6B6B] px-6 py-3 font-bold leading-normal text-white transition-colors hover:bg-[#E05252]">
                {label(lang, "startReading")}
              </Link>
              <Link href="/library" onClick={onClose} className="rounded-full border-2 border-[#FFD166] bg-[#FFD166]/20 px-6 py-2.5 font-bold leading-normal transition-colors hover:bg-[#FFD166]/40">
                {label(lang, "goToLibrary")}
              </Link>
            </div>
          </div>
        ) : (
          <div className="space-y-5">
            <div className="pr-10">
              <h2 id="unlock-title" className="text-2xl font-extrabold leading-snug">{label(lang, mode === "book" ? "checkoutBook" : "checkoutBundle")}</h2>
              <p className="mt-1 font-semibold">{itemTitle}</p>
              {mode === "bundle" && <p className="text-sm text-[#3D2C2E]/70">{fmt(lang, "includesStories", { n: getBundleBooks(bundle).length })}</p>}
            </div>

            {canToggle && (
              <div role="group" aria-label={label(lang, "checkoutBook")} className="grid grid-cols-2 gap-1 rounded-full border border-[#3D2C2E]/15 bg-white p-1">
                {[["book", label(lang, "singleBook")], ["bundle", fmt(lang, "fullBundle", { pct: stats.savingsPercent })]].map(([value, text]) => (
                  <button
                    key={value}
                    type="button"
                    data-autofocus={value === mode ? "" : undefined}
                    aria-pressed={mode === value}
                    onClick={() => setMode(value)}
                    className={`rounded-full px-3 py-2 text-sm font-semibold leading-tight transition-colors ${mode === value ? "bg-[#FF6B6B] text-white" : "hover:bg-[#FFD166]/20"}`}
                  >
                    {text}
                  </button>
                ))}
              </div>
            )}

            <div>
              <p className="mb-2 text-sm font-bold">{label(lang, "currencyLabel")}</p>
              <div role="group" aria-label={label(lang, "currencyLabel")} className="flex gap-2">
                <Pill active={currency === "BDT"} onClick={() => pickCurrency("BDT")}>BDT (৳)</Pill>
                <Pill active={currency === "USD"} onClick={() => pickCurrency("USD")}>USD ($)</Pill>
              </div>
            </div>

            <div>
              <p className="mb-2 text-sm font-bold">{label(lang, "payWith")}</p>
              <div role="group" aria-label={label(lang, "payWith")} className="no-scrollbar flex gap-2 overflow-x-auto pb-1">
                {GATEWAYS[currency].map((g) => (
                  <Pill key={g} active={gateway === g} onClick={() => setGateway(g)}>{gatewayText(lang, g)}</Pill>
                ))}
              </div>
            </div>

            <p className="rounded-xl bg-[#FFD166]/25 px-3 py-2 text-sm font-semibold">{label(lang, "previewCheckoutNote")}</p>

            {notice && <p role="status" className="rounded-xl bg-[#FF6B6B]/10 px-3 py-2 text-sm font-semibold">{notice}</p>}
            <button type="button" onClick={startCheckout} className="w-full rounded-full bg-[#FF6B6B] px-6 py-3.5 text-base font-bold leading-normal text-white transition-colors hover:bg-[#E05252]">
              {fmt(lang, "simulatePurchase", { price: priceText })}
            </button>
          </div>
        )}
      </motion.div>
    </motion.div>
  );
}

/** Render once inside MonetizationProvider. Every "unlock" button calls openUnlock(...) and this shows the checkout preview. */
export function UnlockModalHost() {
  const { unlockRequest, closeUnlock, bundles } = useMonetization();
  // A request for a bundle that no longer exists is ignored.
  const valid = unlockRequest && (unlockRequest.book || bundles.some((b) => b.id === unlockRequest.bundleId));
  return <AnimatePresence>{valid && <UnlockDialog key="unlock" request={unlockRequest} onClose={closeUnlock} />}</AnimatePresence>;
}

export default UnlockModalHost;
__SN_EOF__
mkdir -p "app/(main)"
cat > "app/(main)/layout.jsx" <<'__SN_EOF__'
export const dynamic = "force-dynamic";

import Header from "@/components/Header";
import Footer from "@/components/Footer";
import { FavoritesProvider } from "@/context/FavoritesContext";
import { LanguageProvider } from "@/context/LanguageContext";
import UnlockModalHost from "@/components/monetization/UnlockModal";
import { MonetizationProvider } from "@/context/MonetizationContext";
import { isAdminUser } from "@/lib/admin";
import { getMonetizationData } from "@/lib/bundles";

export default async function MainLayout({ children }) {
  const { user, access, bundles } = await getMonetizationData();

  return (
    <LanguageProvider>
      <MonetizationProvider bundles={bundles} access={access}>
        <FavoritesProvider>
          <div className="flex min-h-screen flex-col">
            <Header signedIn={Boolean(user)} isAdmin={isAdminUser(user)} />
            <main className="flex-1">{children}</main>
            <Footer />
          </div>
        </FavoritesProvider>
        <UnlockModalHost />
      </MonetizationProvider>
    </LanguageProvider>
  );
}
__SN_EOF__
mkdir -p "app/(main)/bundles"
cat > "app/(main)/bundles/page.jsx" <<'__SN_EOF__'
import BundlesDirectory from "@/components/monetization/BundlesDirectory";

export const metadata = {
  title: "Story Bundles",
  description: "Try 2 stories free, unlock the rest together and save with StoryNest story bundles.",
  alternates: { canonical: "/bundles" },
};

// The bundles themselves come from the (main) layout, which loads the live published rows and what the visitor owns.
export default function BundlesPage() {
  return <BundlesDirectory />;
}
__SN_EOF__
mkdir -p "app/(main)/bundles/[slug]"
cat > "app/(main)/bundles/[slug]/page.jsx" <<'__SN_EOF__'
import { notFound } from "next/navigation";
import BundleDetail from "@/components/monetization/BundleDetail";
import { getBundleBySlug } from "@/lib/bundles";
import { getBundleBooks } from "@/lib/mock-store";

export async function generateMetadata({ params }) {
  const { slug } = await params;
  const bundle = await getBundleBySlug(slug);
  if (!bundle) return { title: "Story Bundle", robots: { index: false, follow: true } };
  return { title: `${bundle.title} Bundle`, description: bundle.description || undefined, alternates: { canonical: `/bundles/${bundle.slug}` } };
}

export default async function BundlePage({ params }) {
  const { slug } = await params;
  const bundle = await getBundleBySlug(slug);
  if (!bundle) notFound();
  // Which books the visitor owns comes from the layout's access data (useMonetization), not from the browser.
  return <BundleDetail bundle={bundle} books={getBundleBooks(bundle)} />;
}
__SN_EOF__
mkdir -p "app/(main)/library"
cat > "app/(main)/library/page.jsx" <<'__SN_EOF__'
import LibraryView from "@/components/monetization/LibraryView";
import { getLibrary } from "@/lib/bundles";
import { isSupabaseConfigured } from "@/lib/supabase/config";
import { createClient } from "@/lib/supabase/server";

export const metadata = { title: "My Library", robots: { index: false, follow: false } };

export default async function LibraryPage() {
  let user = null;
  let supabase = null;
  if (isSupabaseConfigured) {
    supabase = await createClient();
    user = (await supabase.auth.getUser()).data.user;
  }
  const { signedIn, bundles, books } = await getLibrary(supabase, user);
  return <LibraryView signedIn={signedIn} bundles={bundles} books={books} />;
}
__SN_EOF__
mkdir -p "app/(reader)"
cat > "app/(reader)/layout.jsx" <<'__SN_EOF__'
import { LanguageProvider } from "@/context/LanguageContext";
import UnlockModalHost from "@/components/monetization/UnlockModal";
import { MonetizationProvider } from "@/context/MonetizationContext";
import { getMonetizationData } from "@/lib/bundles";

export const dynamic = "force-dynamic";

// The reader sits outside (main), so it needs its own copies of the shared providers.
export default async function ReaderLayout({ children }) {
  const { access, bundles } = await getMonetizationData();
  return (
    <LanguageProvider>
      <MonetizationProvider bundles={bundles} access={access}>
        {children}
        <UnlockModalHost />
      </MonetizationProvider>
    </LanguageProvider>
  );
}
__SN_EOF__
mkdir -p "app/(reader)/books/[id]/read"
cat > "app/(reader)/books/[id]/read/page.jsx" <<'__SN_EOF__'
import { notFound } from "next/navigation";
import Reader from "@/components/Reader";
import { getReaderBook, getReaderTitle } from "@/lib/reader-data";
import { isSupabaseConfigured } from "@/lib/supabase/config";
import { createClient } from "@/lib/supabase/server";

export async function generateMetadata({ params }) {
  const { id } = await params;
  return {
    title: `Reading ${(await getReaderTitle(id)) ?? "a story"}`,
    robots: { index: false, follow: true },
  };
}

export default async function ReadPage({ params }) {
  const { id } = await params;
  const result = await getReaderBook(id);
  if (!result) notFound();

  // Signed-out readers get a "Sign In to Restore Purchase" link on the paywall.
  let signedIn = false;
  if (isSupabaseConfigured) {
    const supabase = await createClient();
    signedIn = Boolean((await supabase.auth.getUser()).data.user);
  }

  return <Reader key={result.book.id} book={result.book} hasAccess={result.hasAccess} signedIn={signedIn} />;
}
__SN_EOF__
mkdir -p "app/admin"
cat > "app/admin/layout.jsx" <<'__SN_EOF__'
import { redirect } from "next/navigation";
import AdminShell from "@/components/admin/AdminShell";
import { MonetizationProvider } from "@/context/MonetizationContext";
import { isAdminUser } from "@/lib/admin";
import { getMonetizationData } from "@/lib/bundles";
import { isSupabaseConfigured } from "@/lib/supabase/config";
import { createClient } from "@/lib/supabase/server";

export const dynamic = "force-dynamic";
export const metadata = { title: { default: "Admin", template: "%s | StoryNest Admin" }, robots: { index: false, follow: false } };

export default async function AdminLayout({ children }) {
  // The proxy already blocks non-admins; checking again here keeps /admin safe even if the proxy is misconfigured.
  let user = null;
  if (isSupabaseConfigured) {
    const supabase = await createClient();
    user = (await supabase.auth.getUser()).data.user;
  }
  if (!isAdminUser(user)) redirect("/sign-in?next=/admin");
  const email = user.email;
  const { access, bundles } = await getMonetizationData({ includeDrafts: true }); // the admin sees draft bundles too

  return (
    <MonetizationProvider bundles={bundles} access={access}>
      <AdminShell user={{ email, initial: email.charAt(0) || "A" }}>{children}</AdminShell>
    </MonetizationProvider>
  );
}
__SN_EOF__
mkdir -p "app/admin/bundles"
cat > "app/admin/bundles/page.jsx" <<'__SN_EOF__'
import BundlesAdminList from "@/components/admin/BundlesAdminList";
import { getBundles } from "@/lib/bundles";

export const metadata = { title: "Bundles" };

export default async function AdminBundlesPage() {
  return <BundlesAdminList bundles={await getBundles({ includeDrafts: true })} />;
}
__SN_EOF__
mkdir -p "app/admin/bundles/new"
cat > "app/admin/bundles/new/page.jsx" <<'__SN_EOF__'
import BundleBuilder from "@/components/admin/BundleBuilder";
import { getPickerBooks } from "@/lib/books";

export const metadata = { title: "New bundle" };

export default async function NewBundlePage() {
  return <BundleBuilder books={await getPickerBooks()} />;
}
__SN_EOF__
mkdir -p "app/admin/bundles/[id]/edit"
cat > "app/admin/bundles/[id]/edit/page.jsx" <<'__SN_EOF__'
import Link from "next/link";
import BundleBuilder from "@/components/admin/BundleBuilder";
import { getAdminBundle } from "@/lib/bundles";
import { getPickerBooks } from "@/lib/books";

export const metadata = { title: "Edit bundle" };

export default async function EditBundlePage({ params }) {
  const { id } = await params;
  const bundle = await getAdminBundle(decodeURIComponent(id));
  if (!bundle) {
    return (
      <p className="rounded-2xl bg-white p-10 text-center shadow">
        That bundle wasn&apos;t found. <Link href="/admin/bundles" className="font-semibold text-[#E05252] hover:underline">Back to bundles</Link>
      </p>
    );
  }
  return <BundleBuilder initial={bundle} books={await getPickerBooks()} />;
}
__SN_EOF__
rm -f components/monetization/BundleDetailLoader.jsx app/dev/monetization/page.jsx
rmdir app/dev/monetization app/dev 2>/dev/null || true
echo "Phase 4 applied"
