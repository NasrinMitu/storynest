#!/usr/bin/env bash
# StoryNest Phase B (books CRUD): run from the repo root. Writes whole files.
set -euo pipefail
mkdir -p "lib"
cat > "lib/book-model.js" <<'__SN_EOF__'
import { PLACEHOLDER_COVER, normalizeTemplate } from "@/lib/constants";

// books.status values. Run supabase/migrations/add_book_crud_fields.sql to store them; without it every book is "published".
export const BOOK_STATUSES = ["published", "draft", "archived"];
export const STATUS_LABELS = { published: "Active", draft: "Draft", archived: "Archived" };
export const normalizeStatus = (s) => (BOOK_STATUSES.includes(s) ? s : "published");

// Turns a database row into the shape the UI components use. Safe on the server and in the browser.
export function toBook(row) {
  const pages = [...(row.book_pages ?? [])]
    .sort((a, b) => (a.page_number ?? 0) - (b.page_number ?? 0))
    .map((p) => ({ text: p.text ?? "", illustration: p.illustration_url, secondary: p.secondary_illustration_url ?? null }));
  return {
    id: row.id,
    title: row.title,
    titleBn: row.title_bn ?? "",
    author: row.author,
    category: row.category,
    ageLevel: row.age_level,
    description: row.description ?? "",
    descriptionBn: row.description_bn ?? "",
    image: row.cover_url || PLACEHOLDER_COVER,
    coverUrl: row.cover_url,
    rating: row.rating,
    featured: row.featured,
    template: normalizeTemplate(row.template),
    status: normalizeStatus(row.status),
    collections: Array.isArray(row.collections) ? row.collections.filter((c) => typeof c === "string" && c.trim()) : [],
    createdAt: row.created_at ?? null,
    // Pricing columns come from supabase/migrations/add_book_pricing.sql. Without them every book is free.
    isFree: row.is_free ?? true,
    priceUsd: Number(row.price_usd ?? 0),
    priceBdt: Number(row.price_bdt ?? 0),
    previewPages: row.preview_pages ?? 2,
    pageCount: (row.book_pages ?? []).length,
    pages,
  };
}
__SN_EOF__
mkdir -p "lib"
cat > "lib/book-mirror.js" <<'__SN_EOF__'
// Browser-only fallback for book fields the database can't hold yet (before the SQL migrations are run).
// Pricing: supabase/migrations/add_book_pricing.sql. Status, Bengali text, collections: add_book_crud_fields.sql.
// Everything here is keyed by book id and only used when the matching columns are missing.

const PRICING_KEY = "storynest-mock-pricing";
const EXTRAS_KEY = "storynest-book-extras";

function readAll(key) {
  try {
    const v = JSON.parse(window.localStorage.getItem(key));
    return v && typeof v === "object" ? v : {};
  } catch {
    return {};
  }
}
function writeAll(key, value) {
  try {
    window.localStorage.setItem(key, JSON.stringify(value));
  } catch {
    // Storage unavailable; the values just aren't remembered locally.
  }
}

export const readAllPricing = () => readAll(PRICING_KEY);
export const readAllExtras = () => readAll(EXTRAS_KEY);
export const writePricing = (id, value) => writeAll(PRICING_KEY, { ...readAll(PRICING_KEY), [id]: value });
export const writeExtras = (id, patch) => {
  const all = readAll(EXTRAS_KEY);
  writeAll(EXTRAS_KEY, { ...all, [id]: { ...all[id], ...patch } });
};
export function clearMirror(ids) {
  for (const key of [PRICING_KEY, EXTRAS_KEY]) {
    const all = readAll(key);
    let changed = false;
    for (const id of ids) if (id in all) (delete all[id], (changed = true));
    if (changed) writeAll(key, all);
  }
}

/** Overlays the browser-only values on a book for whichever column groups are missing. Returns the same object when nothing applies. */
export function applyMirror(book, support, pricingAll, extrasAll) {
  let out = book;
  const extras = !support.crud ? extrasAll?.[book.id] : null;
  if (extras) {
    out = {
      ...out,
      ...(extras.status ? { status: extras.status } : {}),
      ...(typeof extras.titleBn === "string" ? { titleBn: extras.titleBn } : {}),
      ...(typeof extras.descriptionBn === "string" ? { descriptionBn: extras.descriptionBn } : {}),
      ...(Array.isArray(extras.collections) ? { collections: extras.collections } : {}),
    };
  }
  const price = !support.pricing ? pricingAll?.[book.id] : null;
  if (price) {
    out = { ...out, isFree: price.isFree, priceUsd: Number(price.priceUsd) || 0, priceBdt: Number(price.priceBdt) || 0, previewPages: price.previewPages ?? 2 };
  }
  return out;
}
__SN_EOF__
mkdir -p "lib"
cat > "lib/book-actions.js" <<'__SN_EOF__'
// Browser-side book operations shared by /admin/books and the book editor.
import { MEDIA_BUCKET } from "@/lib/supabase/config";
import { mediaPathFromUrl } from "@/lib/media";
import { toBook } from "@/lib/book-model";
import { clearMirror, writeExtras, writePricing } from "@/lib/book-mirror";

// `support` = { pricing, crud }: which optional column groups the database has. Missing groups are kept in this browser instead.

/** Sets books.featured for the given ids. Returns an error message or null. */
export async function setFeatured(supabase, ids, featured) {
  const { data, error } = await supabase.from("books").update({ featured }).in("id", ids).select("id");
  if (error || data?.length !== ids.length) return error?.message || "Not updated. Are you signed in as the admin?";
  return null;
}

/** Sets the status ("published" | "draft" | "archived") of the given books. Returns an error message or null. */
export async function setStatus(supabase, ids, status, support) {
  if (!support.crud) {
    ids.forEach((id) => writeExtras(id, { status }));
    return null;
  }
  const { data, error } = await supabase.from("books").update({ status }).in("id", ids).select("id");
  if (error || data?.length !== ids.length) return error?.message || "Not updated. Are you signed in as the admin?";
  return null;
}

/** Deletes books (their pages go with them) and, best effort, their uploaded images. Returns an error message or null. */
export async function deleteBooks(supabase, ids) {
  const { data: rows } = await supabase.from("books").select("id, cover_url, book_pages(illustration_url, secondary_illustration_url)").in("id", ids);
  const urls = (rows ?? []).flatMap((b) => [b.cover_url, ...(b.book_pages ?? []).flatMap((p) => [p.illustration_url, p.secondary_illustration_url])]);
  // .select() returns the deleted rows, so a silently blocked delete shows up as a short list.
  const { data, error } = await supabase.from("books").delete().in("id", ids).select("id");
  if (error || data?.length !== ids.length) return error?.message || "Not deleted. Are you signed in as the admin?";
  const paths = [...new Set(urls.map(mediaPathFromUrl).filter(Boolean))];
  if (paths.length) await supabase.storage.from(MEDIA_BUCKET).remove(paths); // best effort
  clearMirror(ids);
  return null;
}

/** Copies a book (including its images) as a Draft. Resolves to { id } or { error }. */
export async function duplicateBook(supabase, id, support) {
  const { data: row, error: loadError } = await supabase.from("books").select("*, book_pages(*)").eq("id", id).single();
  if (loadError || !row) return { error: loadError?.message || "Book not found." };
  const book = toBook(row);

  // Each uploaded image is copied to its own file so deleting one book never breaks the other.
  const copied = [];
  const copyImage = async (url) => {
    const from = mediaPathFromUrl(url);
    if (!from) return url || null; // starter images in /public are shared on purpose
    const ext = from.split(".").pop()?.toLowerCase().replace(/[^a-z0-9]/g, "") || "png";
    const to = `${from.split("/")[0]}/${crypto.randomUUID()}.${ext}`;
    const { error } = await supabase.storage.from(MEDIA_BUCKET).copy(from, to);
    if (error) throw new Error(`Couldn't copy an image: ${error.message}`);
    copied.push(to);
    return supabase.storage.from(MEDIA_BUCKET).getPublicUrl(to).data.publicUrl;
  };

  try {
    const coverUrl = await copyImage(book.coverUrl);
    const pages = [];
    for (const p of book.pages) {
      pages.push({ text: p.text, illustration_url: await copyImage(p.illustration), secondary_illustration_url: p.secondary ? await copyImage(p.secondary) : null });
    }
    const { data: newId, error } = await supabase.rpc("save_book", {
      p_book: {
        id: null,
        title: `${book.title} (Copy)`,
        title_bn: book.titleBn ? `${book.titleBn} (Copy)` : null,
        author: book.author,
        category: book.category,
        age_level: book.ageLevel,
        description: book.description || null,
        description_bn: book.descriptionBn || null,
        cover_url: coverUrl,
        featured: false,
        template: book.template,
        status: "draft",
        collections: book.collections,
        is_free: book.isFree,
        price_usd: book.priceUsd,
        price_bdt: book.priceBdt,
        preview_pages: book.previewPages,
      },
      p_pages: pages,
    });
    if (error) throw new Error(error.message);
    if (!support.crud) writeExtras(newId, { status: "draft", titleBn: book.titleBn ? `${book.titleBn} (Copy)` : "", descriptionBn: book.descriptionBn, collections: book.collections });
    if (!support.pricing) writePricing(newId, { isFree: book.isFree, priceUsd: book.priceUsd, priceBdt: book.priceBdt, previewPages: book.previewPages });
    return { id: newId };
  } catch (err) {
    if (copied.length) await supabase.storage.from(MEDIA_BUCKET).remove(copied);
    return { error: err.message || "Couldn't duplicate the book." };
  }
}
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
    return { id: m.id, title: m.title, image: m.image, category: m.category, isFree: m.isFree, priceUsd: m.priceUsd, priceBdt: m.priceBdt, previewPages: m.previewPages, description: "" };
  });
}
__SN_EOF__
mkdir -p "app"
cat > "app/sitemap.js" <<'__SN_EOF__'
import { createClient } from "@supabase/supabase-js";
import { SITE_URL } from "@/lib/site";
import { supabaseKey, supabaseUrl } from "@/lib/supabase/config";

// Regenerate at most once an hour.
export const revalidate = 3600;

const staticPaths = ["/", "/books", "/about", "/donate"];

export default async function sitemap() {
  const entries = staticPaths.map((path) => ({
    url: `${SITE_URL}${path}`,
    changeFrequency: path === "/" || path === "/books" ? "daily" : "monthly",
    priority: path === "/" ? 1 : path === "/books" ? 0.9 : 0.5,
  }));

  if (!supabaseUrl || !supabaseKey) return entries;

  // A plain anon client (no cookies) so this route can be cached. The books table is publicly readable.
  const supabase = createClient(supabaseUrl, supabaseKey, { auth: { persistSession: false, autoRefreshToken: false } });
  // Draft and archived books stay out of the sitemap. Before the status column exists, fall back to listing every book.
  let { data, error } = await supabase.from("books").select("id, created_at, status").order("created_at", { ascending: false });
  if (error) ({ data, error } = await supabase.from("books").select("id, created_at").order("created_at", { ascending: false }));
  if (error) {
    console.error("sitemap: could not load books:", error.message);
    return entries;
  }

  return [
    ...entries,
    ...data.filter((b) => !b.status || b.status === "published").map((b) => ({
      url: `${SITE_URL}/books/${b.id}`,
      lastModified: b.created_at ? new Date(b.created_at) : undefined,
      changeFrequency: "weekly",
      priority: 0.8,
    })),
  ];
}
__SN_EOF__
mkdir -p "components/admin"
cat > "components/admin/ConfirmDialog.jsx" <<'__SN_EOF__'
"use client";

import { useEffect, useId, useRef } from "react";
import { AnimatePresence, motion } from "framer-motion";

/** Styled confirmation modal. Closes on Escape, backdrop click or Cancel; focus is kept inside while it is open. */
export default function ConfirmDialog({ open, title, children, confirmLabel = "Confirm", danger = false, busy = false, error = "", onConfirm, onCancel }) {
  const id = useId();
  const cardRef = useRef(null);
  const cancelRef = useRef(null);
  const cancelFn = useRef(onCancel);
  cancelFn.current = onCancel;
  const busyRef = useRef(busy);
  busyRef.current = busy;

  useEffect(() => {
    if (!open) return;
    const before = document.activeElement;
    cancelRef.current?.focus();
    const onKey = (e) => {
      if (e.key === "Escape") {
        e.stopPropagation();
        if (!busyRef.current) cancelFn.current();
      } else if (e.key === "Tab") {
        const f = Array.from(cardRef.current?.querySelectorAll("button:not([disabled])") ?? []);
        if (!f.length) return;
        const first = f[0];
        const last = f[f.length - 1];
        if (e.shiftKey && document.activeElement === first) (e.preventDefault(), last.focus());
        else if (!e.shiftKey && document.activeElement === last) (e.preventDefault(), first.focus());
      }
    };
    document.addEventListener("keydown", onKey, true);
    const prev = document.body.style.overflow;
    document.body.style.overflow = "hidden";
    return () => {
      document.removeEventListener("keydown", onKey, true);
      document.body.style.overflow = prev;
      if (before instanceof HTMLElement && document.contains(before)) before.focus();
    };
  }, [open]);

  return (
    <AnimatePresence>
      {open && (
        <motion.div
          className="fixed inset-0 z-[60] flex items-center justify-center bg-[#3D2C2E]/45 p-4"
          initial={{ opacity: 0 }}
          animate={{ opacity: 1 }}
          exit={{ opacity: 0 }}
          transition={{ duration: 0.15 }}
          onMouseDown={(e) => e.target === e.currentTarget && !busy && onCancel()}
        >
          <motion.div
            ref={cardRef}
            role="alertdialog"
            aria-modal="true"
            aria-labelledby={`${id}-t`}
            aria-describedby={`${id}-d`}
            initial={{ opacity: 0, scale: 0.96, y: 8 }}
            animate={{ opacity: 1, scale: 1, y: 0 }}
            exit={{ opacity: 0, scale: 0.97 }}
            transition={{ duration: 0.18 }}
            className="w-full max-w-md rounded-3xl border border-[#3D2C2E]/10 bg-[#FFF8F0] p-6 shadow-xl"
          >
            <h2 id={`${id}-t`} className="text-xl font-bold">{title}</h2>
            <div id={`${id}-d`} className="mt-2 text-sm text-[#3D2C2E]/80">{children}</div>
            {error && <p role="alert" className="mt-3 rounded-xl bg-red-50 p-3 text-sm font-semibold text-red-700">{error}</p>}
            <div className="mt-6 flex flex-wrap justify-end gap-3">
              <button ref={cancelRef} type="button" onClick={onCancel} disabled={busy} className="rounded-full border border-[#3D2C2E]/20 bg-white px-5 py-2 text-sm font-semibold hover:bg-[#FFD166]/20 disabled:opacity-50">
                Cancel
              </button>
              <button
                type="button"
                onClick={onConfirm}
                disabled={busy}
                className={`rounded-full px-5 py-2 text-sm font-semibold text-white disabled:opacity-60 ${danger ? "bg-[#E05252] hover:bg-[#c94545]" : "bg-[#FF6B6B] hover:bg-[#E05252]"}`}
              >
                {busy ? "Working…" : confirmLabel}
              </button>
            </div>
          </motion.div>
        </motion.div>
      )}
    </AnimatePresence>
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
import { applyMirror, readAllExtras, readAllPricing } from "@/lib/book-mirror";
import { deleteBooks, duplicateBook, setFeatured, setStatus } from "@/lib/book-actions";
import { AGE_LEVELS, CATEGORIES, PLACEHOLDER_COVER, TEMPLATES } from "@/lib/constants";
import { createClient } from "@/lib/supabase/client";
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

export default function BooksManager({ books, support, initialQuery = "", loadError = null }) {
  const router = useRouter();
  const { bundles, saveBundle } = useMonetization();
  const [rows, setRows] = useState(books);
  const [mirrors, setMirrors] = useState({ extras: {}, pricing: {} });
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

  const reloadMirrors = useCallback(() => setMirrors({ extras: readAllExtras(), pricing: readAllPricing() }), []);
  useEffect(() => setRows(books), [books]);
  // Read after mount so the server and client render the same HTML.
  useEffect(reloadMirrors, [reloadMirrors, books]);

  const view = useMemo(() => rows.map((b) => applyMirror(b, support, mirrors.pricing, mirrors.extras)), [rows, support, mirrors]);

  const bundlesByBook = useMemo(() => {
    const map = new Map();
    for (const bundle of bundles) for (const id of bundle.bookIds) map.set(id, [...(map.get(id) ?? []), bundle]);
    return map;
  }, [bundles]);

  const categories = useMemo(() => [...new Set([...CATEGORIES, ...view.map((b) => b.category).filter(Boolean)])], [view]);
  const collectionNames = useMemo(() => [...new Set(view.flatMap((b) => b.collections))].sort((a, b) => a.localeCompare(b)), [view]);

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
  const supabase = () => createClient();
  const plural = (n) => `${n} book${n === 1 ? "" : "s"}`;

  const changeStatus = async (ids, status) => {
    setBusy(true);
    const err = await setStatus(supabase(), ids, status, support);
    setBusy(false);
    if (err) return say(err, "error");
    setRows((r) => r.map((b) => (ids.includes(b.id) ? { ...b, status } : b)));
    reloadMirrors();
    setSelected(new Set());
    say(`${plural(ids.length)} moved to ${STATUS_LABELS[status]}.`);
    router.refresh();
  };

  const toggleFeatured = async (book) => {
    const next = !book.featured;
    setRows((r) => r.map((b) => (b.id === book.id ? { ...b, featured: next } : b)));
    const err = await setFeatured(supabase(), [book.id], next);
    if (err) {
      setRows((r) => r.map((b) => (b.id === book.id ? { ...b, featured: !next } : b)));
      return say(err, "error");
    }
    router.refresh();
  };

  const duplicate = async (book) => {
    setBusy(true);
    say(`Duplicating “${book.title}”…`);
    const res = await duplicateBook(supabase(), book.id, support);
    setBusy(false);
    if (res.error) return say(res.error, "error");
    router.push(`/admin/books/${res.id}/edit`);
    router.refresh();
  };

  const confirmDelete = async () => {
    setBusy(true);
    setDialogError("");
    const ids = confirm.ids;
    const err = await deleteBooks(supabase(), ids);
    if (err) {
      setBusy(false);
      return setDialogError(err);
    }
    // Take the deleted books out of any bundle that listed them.
    for (const bundle of bundles) {
      if (bundle.bookIds.some((id) => ids.includes(id))) saveBundle({ ...bundle, bookIds: bundle.bookIds.filter((id) => !ids.includes(id)) });
    }
    setBusy(false);
    setConfirm(null);
    setRows((r) => r.filter((b) => !ids.includes(b.id)));
    setSelected(new Set());
    reloadMirrors();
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

      {!support.crud && (
        <p role="note" className="mb-4 rounded-xl bg-[#FFD166]/30 p-3 text-sm font-semibold">
          Status, Bengali text and collections aren&apos;t in the database yet, so they&apos;re only remembered in this browser and drafts are still visible on the public site.
          Run <code>supabase/migrations/add_book_crud_fields.sql</code> to make them live.
        </p>
      )}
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
import { mediaPathFromUrl } from "@/lib/media";
import { applyMirror, readAllExtras, readAllPricing, writeExtras, writePricing } from "@/lib/book-mirror";
import { deleteBooks, duplicateBook, setStatus } from "@/lib/book-actions";
import { STATUS_LABELS } from "@/lib/book-model";
import { splitStory } from "@/lib/splitStory";
import { AGE_LEVELS, CATEGORIES, DEFAULT_TEMPLATE, PLACEHOLDER_COVER, TEMPLATES } from "@/lib/constants";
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

export default function BookBuilder({ initial, initialTemplate, pricingEnabled = false, crudEnabled = false, collectionOptions = [] }) {
  const router = useRouter();
  const { bundles, ready: bundlesReady, saveBundle } = useMonetization();
  const editing = Boolean(initial);
  const support = { pricing: pricingEnabled, crud: crudEnabled };

  const [template, setTemplate] = useState(initial?.template ?? initialTemplate ?? DEFAULT_TEMPLATE);
  const [meta, setMeta] = useState({
    title: initial?.title ?? "",
    titleBn: initial?.titleBn ?? "",
    author: initial?.author ?? "",
    category: initial?.category ?? CATEGORIES[0],
    ageLevel: initial?.ageLevel ?? 3,
    description: initial?.description ?? "",
    descriptionBn: initial?.descriptionBn ?? "",
    featured: initial?.featured ?? false,
  });
  const [cover, setCover] = useState({ file: null, url: initial?.coverUrl ?? null, preview: initial?.coverUrl ?? null });
  const [pages, setPages] = useState(() =>
    (initial?.pages ?? []).map((p) =>
      blankPage({ text: p.text, url: p.illustration, preview: p.illustration, url2: p.secondary, preview2: p.secondary }),
    ),
  );
  const [pricing, setPricing] = useState({
    isFree: initial?.isFree ?? true,
    priceUsd: initial && !initial.isFree ? String(initial.priceUsd) : "",
    priceBdt: initial && !initial.isFree ? String(initial.priceBdt) : "",
    previewPages: String(initial?.previewPages ?? 2),
  });
  const [collections, setCollections] = useState(initial?.collections ?? []);
  const [collectionInput, setCollectionInput] = useState("");
  const [bundleIds, setBundleIds] = useState(() => new Set());
  const bundlesLoaded = useRef(false);
  const [localCollections, setLocalCollections] = useState([]);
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
  // Without the optional columns the database can't hold a price, status, Bengali text or collections,
  // so an edit shows what this browser last saved.
  useEffect(() => {
    if (!initial || (pricingEnabled && crudEnabled)) return;
    const merged = applyMirror(initial, support, readAllPricing(), readAllExtras());
    if (merged === initial) return;
    if (!pricingEnabled) {
      setPricing({ isFree: merged.isFree, priceUsd: merged.isFree ? "" : String(merged.priceUsd), priceBdt: merged.isFree ? "" : String(merged.priceBdt), previewPages: String(merged.previewPages) });
    }
    if (!crudEnabled) {
      setMeta((m) => ({ ...m, titleBn: merged.titleBn, descriptionBn: merged.descriptionBn }));
      setCollections(merged.collections);
      setBookStatus(merged.status);
    }
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [pricingEnabled, crudEnabled, initial]);

  // Collection names used by books whose collections only exist in this browser (unmigrated databases).
  useEffect(() => {
    setLocalCollections(Object.values(readAllExtras()).flatMap((x) => (Array.isArray(x?.collections) ? x.collections : [])));
  }, []);

  // Which bundles already list this book (bundles live in browser storage, so they load after mount).
  useEffect(() => {
    if (!initial || !bundlesReady || bundlesLoaded.current) return;
    bundlesLoaded.current = true;
    setBundleIds(new Set(bundles.filter((b) => b.bookIds.includes(initial.id)).map((b) => b.id)));
  }, [initial, bundles, bundlesReady]);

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

  const addCollection = (raw) => {
    const name = raw.trim().replace(/\s+/g, " ").slice(0, 40);
    if (!name) return;
    setCollections((c) => (c.length >= 12 || c.some((x) => x.toLowerCase() === name.toLowerCase()) ? c : [...c, name]));
    setCollectionInput("");
  };
  const toggleBundle = (id) =>
    setBundleIds((s) => {
      const next = new Set(s);
      next.has(id) ? next.delete(id) : next.add(id);
      return next;
    });
  const collectionSuggestions = [...new Set([...collectionOptions, ...localCollections])];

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
    const category = meta.category.trim() || CATEGORIES[0];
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
      ? { is_free: true, price_usd: 0, price_bdt: 0, preview_pages: previewCount }
      : { is_free: false, price_usd: priceUsd, price_bdt: Math.round(priceBdt), preview_pages: previewCount };

    setSaving(true);
    setSavingAs(target);
    const supabase = createClient();
    const uploaded = [];

    const upload = async (file, folder) => {
      const ext = file.name.split(".").pop()?.toLowerCase().replace(/[^a-z0-9]/g, "") || "png";
      const path = `${folder}/${crypto.randomUUID()}.${ext}`;
      const { error: err } = await supabase.storage.from(MEDIA_BUCKET).upload(path, file, { contentType: file.type, cacheControl: "31536000" });
      if (err) throw new Error(`Couldn't upload ${file.name}: ${err.message}`);
      uploaded.push(path);
      return supabase.storage.from(MEDIA_BUCKET).getPublicUrl(path).data.publicUrl;
    };

    try {
      const newCount =
        pages.filter((p) => p.file).length + (isSpread ? pages.filter((p) => p.file2).length : 0) + (cover.file ? 1 : 0);
      setProgress(newCount ? `Uploading ${newCount} image${newCount === 1 ? "" : "s"}…` : "Saving…");

      // Cover, page images and right-hand images all upload in parallel; allSettled lets us
      // clean up the ones that did succeed if another fails.
      const results = await Promise.allSettled([
        cover.file ? upload(cover.file, "covers") : Promise.resolve(cover.url),
        ...pages.map((p) => (p.file ? upload(p.file, "pages") : Promise.resolve(p.url))),
        ...(isSpread ? pages.map((p) => (p.file2 ? upload(p.file2, "pages") : Promise.resolve(p.preview2 ? p.url2 : null))) : []),
      ]);
      const failed = results.find((r) => r.status === "rejected");
      if (failed) throw failed.reason;
      const urls = results.map((r) => r.value);
      const coverUrl = urls[0];
      const pageUrls = urls.slice(1, 1 + pages.length);
      const secondUrls = isSpread ? urls.slice(1 + pages.length) : [];

      setProgress("Saving…");
      const { data: savedId, error: err } = await supabase.rpc("save_book", {
        p_book: {
          id: initial?.id ?? null,
          title,
          author,
          category,
          age_level: Number(meta.ageLevel),
          description: meta.description.trim() || null,
          cover_url: coverUrl || null,
          featured: meta.featured,
          template,
          // Extra keys are ignored until the migrations in supabase/migrations have been run.
          title_bn: meta.titleBn.trim() || null,
          description_bn: meta.descriptionBn.trim() || null,
          status: nextStatus,
          collections,
          ...priceFields,
        },
        p_pages: pages.map((p, i) => ({
          text: p.text.trim(),
          illustration_url: pageUrls[i],
          secondary_illustration_url: isSpread ? secondUrls[i] || null : null,
        })),
      });
      if (err) throw new Error(err.message);
      if (!pricingEnabled && savedId) {
        writePricing(savedId, { isFree: priceFields.is_free, priceUsd: priceFields.price_usd, priceBdt: priceFields.price_bdt, previewPages: priceFields.preview_pages });
      }
      if (!crudEnabled && savedId) {
        writeExtras(savedId, { status: nextStatus, titleBn: meta.titleBn.trim(), descriptionBn: meta.descriptionBn.trim(), collections });
      }

      // Bundle membership (bundles are kept in browser storage for now).
      if (savedId) {
        const summary = { id: savedId, title, image: coverUrl || PLACEHOLDER_COVER, category, isFree: priceFields.is_free, priceUsd: priceFields.price_usd, priceBdt: priceFields.price_bdt, previewPages: priceFields.preview_pages, description: "" };
        for (const b of bundles) {
          const has = b.bookIds.includes(savedId);
          const want = bundleIds.has(b.id);
          if (!has && !want) continue;
          saveBundle({
            ...b,
            bookIds: want ? (has ? b.bookIds : [...b.bookIds, savedId]) : b.bookIds.filter((x) => x !== savedId),
            bookSnapshots: { ...b.bookSnapshots, [savedId]: summary },
          });
        }
      }

      // Saved. Delete images this edit no longer uses (best effort).
      if (editing) {
        const keep = new Set([coverUrl, ...pageUrls, ...secondUrls]);
        const stale = [initial.coverUrl, ...initial.pages.flatMap((p) => [p.illustration, p.secondary])]
          .filter((u) => u && !keep.has(u))
          .map(mediaPathFromUrl)
          .filter(Boolean);
        if (stale.length) await supabase.storage.from(MEDIA_BUCKET).remove(stale);
      }

      router.push("/admin/books");
      router.refresh();
    } catch (err) {
      if (uploaded.length) await supabase.storage.from(MEDIA_BUCKET).remove(uploaded);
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
      const res = await duplicateBook(createClient(), initial.id, support);
      if (res.error) return setActionError(res.error);
      router.push(`/admin/books/${res.id}/edit`);
      router.refresh();
    });
  const onToggleArchive = () =>
    runAction(async () => {
      const next = status === "archived" ? "published" : "archived";
      const err = await setStatus(createClient(), [initial.id], next, support);
      if (err) return setActionError(err);
      setBookStatus(next);
      router.refresh();
    });
  const onDelete = async () => {
    setActionBusy(true);
    setActionError("");
    const err = await deleteBooks(createClient(), [initial.id]);
    if (err) {
      setActionBusy(false);
      return setActionError(err);
    }
    for (const b of bundles) if (b.bookIds.includes(initial.id)) saveBundle({ ...b, bookIds: b.bookIds.filter((x) => x !== initial.id) });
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

      {!crudEnabled && (
        <p role="note" className="rounded-xl bg-[#FFD166]/30 p-3 text-sm font-semibold">
          Status, Bengali text and collections aren&apos;t in the database yet, so they&apos;re only remembered in this browser (drafts stay visible on the public site). Run <code>supabase/migrations/add_book_crud_fields.sql</code> to make them live.
        </p>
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
            <datalist id="categories">{CATEGORIES.map((c) => <option key={c} value={c} />)}</datalist>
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
            <label htmlFor="collection-input" className="text-sm font-semibold">Collections</label>
            <div className="mt-1 flex flex-wrap items-center gap-2 rounded-xl border border-muted-gray/50 bg-white px-2 py-2">
              {collections.map((c) => (
                <span key={c} className="inline-flex items-center gap-1 rounded-full bg-[#FFD166]/40 py-0.5 pl-3 pr-1 text-sm font-semibold">
                  {c}
                  <button type="button" aria-label={`Remove collection ${c}`} onClick={() => setCollections((l) => l.filter((x) => x !== c))} className="flex h-5 w-5 items-center justify-center rounded-full hover:bg-[#3D2C2E]/10">
                    <X size={12} aria-hidden="true" />
                  </button>
                </span>
              ))}
              <input
                id="collection-input"
                list="collection-suggestions"
                value={collectionInput}
                placeholder={collections.length ? "Add another…" : "Type a name, press Enter (e.g. Bedtime Favorites)"}
                onChange={(e) => (e.target.value.endsWith(",") ? addCollection(e.target.value.slice(0, -1)) : setCollectionInput(e.target.value))}
                onKeyDown={(e) => {
                  if (e.key === "Enter") (e.preventDefault(), addCollection(collectionInput));
                  else if (e.key === "Backspace" && !collectionInput && collections.length) setCollections((l) => l.slice(0, -1));
                }}
                onBlur={() => addCollection(collectionInput)}
                className="min-w-[10rem] flex-1 bg-transparent px-1 py-1 text-sm font-normal focus:outline-none"
              />
              <datalist id="collection-suggestions">{collectionSuggestions.filter((c) => !collections.includes(c)).map((c) => <option key={c} value={c} />)}</datalist>
            </div>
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
        {!pricing.isFree && !pricingEnabled && (
          <p role="note" className="rounded-xl bg-[#FFD166]/30 p-3 text-sm font-semibold">
            The database doesn&apos;t have pricing columns yet, so this price is only remembered in this browser. Run <code>supabase/migrations/add_book_pricing.sql</code> to make it live.
          </p>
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
mkdir -p "app/admin/books"
cat > "app/admin/books/page.jsx" <<'__SN_EOF__'
import BooksManager from "@/components/admin/BooksManager";
import { getAdminBooks, getBookSchemaSupport } from "@/lib/books";

export const metadata = { title: "Books" };

export default async function AdminBooksPage({ searchParams }) {
  const { q } = await searchParams;
  const initialQuery = (Array.isArray(q) ? q[0] : q)?.trim().slice(0, 80) ?? "";
  const [{ books, error }, schema] = await Promise.all([getAdminBooks(), getBookSchemaSupport()]);
  // key: a new search from the top bar remounts the table with that search applied.
  return <BooksManager key={initialQuery} books={books} support={{ pricing: schema.pricing, crud: schema.crud }} initialQuery={initialQuery} loadError={error} />;
}
__SN_EOF__
mkdir -p "app/admin/books/new"
cat > "app/admin/books/new/page.jsx" <<'__SN_EOF__'
import BookBuilder from "@/components/admin/BookBuilder";
import { getBookSchemaSupport } from "@/lib/books";
import { normalizeTemplate } from "@/lib/constants";

export const metadata = { title: "New book" };

export default async function NewBookPage({ searchParams }) {
  const { template } = await searchParams;
  const value = normalizeTemplate(Array.isArray(template) ? template[0] : template);
  const schema = await getBookSchemaSupport();
  return <BookBuilder key={value} initialTemplate={value} pricingEnabled={schema.pricing} crudEnabled={schema.crud} collectionOptions={schema.collections} />;
}
__SN_EOF__
mkdir -p "app/admin/books/[id]/edit"
cat > "app/admin/books/[id]/edit/page.jsx" <<'__SN_EOF__'
import { notFound } from "next/navigation";
import BookBuilder from "@/components/admin/BookBuilder";
import { getBookSchemaSupport, getBookWithPages } from "@/lib/books";

export const metadata = { title: "Edit book" };

export default async function EditBookPage({ params }) {
  const { id } = await params;
  const [book, schema] = await Promise.all([getBookWithPages(id), getBookSchemaSupport()]);
  if (!book) notFound();
  return <BookBuilder key={book.id} initial={book} pricingEnabled={schema.pricing} crudEnabled={schema.crud} collectionOptions={schema.collections} />;
}
__SN_EOF__
mkdir -p "supabase/migrations"
cat > "supabase/migrations/add_book_crud_fields.sql" <<'__SN_EOF__'
-- StoryNest: optional columns for /admin/books (status, Bengali text, collections, pricing).
-- Run once in the Supabase SQL editor. It is safe to run again, and it includes everything in add_book_pricing.sql.
-- Until it is run the app still works: every book counts as "published", and status, Bengali text, collections and
-- prices typed in /admin are only remembered in the admin's own browser (drafts are NOT hidden from the public site).

alter table public.books
  add column if not exists status         text          not null default 'published',
  add column if not exists title_bn       text,
  add column if not exists description_bn text,
  add column if not exists collections    text[]        not null default '{}',
  add column if not exists is_free        boolean       not null default true,
  add column if not exists price_usd      numeric(8, 2) not null default 0 check (price_usd >= 0),
  add column if not exists price_bdt      integer       not null default 0 check (price_bdt >= 0),
  add column if not exists preview_pages  integer       not null default 2 check (preview_pages >= 0);

alter table public.books drop constraint if exists books_status_check;
alter table public.books
  add constraint books_status_check check (status in ('published', 'draft', 'archived'));

create index if not exists books_status_idx on public.books (status);

-- save_book now also stores status, Bengali text, collections and pricing
-- (replaces the versions from add_book_templates.sql and add_book_pricing.sql).
create or replace function public.save_book(p_book jsonb, p_pages jsonb)
returns bigint
language plpgsql
security invoker
set search_path = public
as $$
declare
  v_id          bigint;
  v_template    text    := coalesce(nullif(p_book ->> 'template', ''), 'split');
  v_status      text    := case when p_book ->> 'status' in ('published', 'draft', 'archived') then p_book ->> 'status' else 'published' end;
  v_collections text[]  := coalesce(array(select jsonb_array_elements_text(coalesce(p_book -> 'collections', '[]'::jsonb))), '{}');
  v_free        boolean := coalesce((p_book ->> 'is_free')::boolean, true);
  v_usd         numeric := coalesce((p_book ->> 'price_usd')::numeric, 0);
  v_bdt         integer := coalesce((p_book ->> 'price_bdt')::numeric, 0)::integer;
  v_preview     integer := greatest(coalesce((p_book ->> 'preview_pages')::int, 2), 0);
begin
  if nullif(p_book ->> 'id', '') is not null then
    update public.books set
      title          = p_book ->> 'title',
      title_bn       = nullif(p_book ->> 'title_bn', ''),
      author         = p_book ->> 'author',
      category       = p_book ->> 'category',
      age_level      = coalesce((p_book ->> 'age_level')::int, 3),
      description    = p_book ->> 'description',
      description_bn = nullif(p_book ->> 'description_bn', ''),
      cover_url      = p_book ->> 'cover_url',
      featured       = coalesce((p_book ->> 'featured')::boolean, false),
      template       = v_template,
      status         = v_status,
      collections    = v_collections,
      is_free        = v_free,
      price_usd      = v_usd,
      price_bdt      = v_bdt,
      preview_pages  = v_preview
    where id = (p_book ->> 'id')::bigint
    returning id into v_id;
    if v_id is null then
      raise exception 'Book not found, or you are not allowed to edit it';
    end if;
  else
    insert into public.books (title, title_bn, author, category, age_level, description, description_bn, cover_url, featured, template, status, collections, is_free, price_usd, price_bdt, preview_pages)
    values (
      p_book ->> 'title', nullif(p_book ->> 'title_bn', ''), p_book ->> 'author', p_book ->> 'category',
      coalesce((p_book ->> 'age_level')::int, 3), p_book ->> 'description', nullif(p_book ->> 'description_bn', ''),
      p_book ->> 'cover_url', coalesce((p_book ->> 'featured')::boolean, false), v_template,
      v_status, v_collections, v_free, v_usd, v_bdt, v_preview
    )
    returning id into v_id;
  end if;

  delete from public.book_pages where book_id = v_id;

  insert into public.book_pages (book_id, page_number, text, illustration_url, secondary_illustration_url)
  select v_id, (t.ord)::int, nullif(t.elem ->> 'text', ''), t.elem ->> 'illustration_url',
         nullif(t.elem ->> 'secondary_illustration_url', '')
  from jsonb_array_elements(coalesce(p_pages, '[]'::jsonb)) with ordinality as t(elem, ord);

  return v_id;
end;
$$;

revoke all on function public.save_book(jsonb, jsonb) from public, anon;
grant execute on function public.save_book(jsonb, jsonb) to authenticated;

-- OPTIONAL hardening (commented out so nothing changes unless you want it):
-- the app already hides drafts and archived books from the public site, but the table is still readable through the
-- API by anyone. To hide them there too, replace the public read policies with these. Requires public.is_admin()
-- from schema.sql.
--
-- drop policy if exists "books public read" on public.books;
-- create policy "books public read" on public.books for select using (status = 'published' or public.is_admin());
-- drop policy if exists "pages public read" on public.book_pages;
-- create policy "pages public read" on public.book_pages for select using (
--   exists (select 1 from public.books b where b.id = book_id and (b.status = 'published' or public.is_admin()))
-- );
__SN_EOF__
rm -f components/admin/DeleteBookButton.jsx
echo "Phase B applied: 12 files written, DeleteBookButton.jsx removed."
