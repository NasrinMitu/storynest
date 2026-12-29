#!/usr/bin/env bash
# StoryNest Backend Phase 3 files. Run from the repo root: bash apply-backend-phase3.sh (after Backend Phases 1 and 2)
set -e
[ -f package.json ] || { echo "Run this from the repo root"; exit 1; }
mkdir -p "app/admin/_actions"
cat > "app/admin/_actions/books.js" <<'__SN_EOF__'
"use server";

import { revalidatePath } from "next/cache";
import { requireAdmin } from "@/lib/auth/admin";
import { copyBook, persistBook, removeBook } from "@/lib/admin-books";
import { toDbStatus } from "@/lib/book-model";

// Book mutations for the admin screens. Each one checks the admin session first (requireAdmin redirects anyone else to sign-in),
// runs with that session's Supabase client so row-level security still applies, and then refreshes every page that shows books.
// They return { id } / { ok: true } on success or { error } so the screen can show the message.

function refresh(id) {
  for (const p of ["/", "/books", "/admin", "/admin/books", "/admin/collections", "/sitemap.xml"]) revalidatePath(p);
  if (id) {
    revalidatePath(`/books/${id}`);
    revalidatePath(`/admin/books/${id}/edit`);
  }
}

const cleanIds = (ids) => [...new Set((Array.isArray(ids) ? ids : []).map(Number).filter((n) => Number.isInteger(n) && n > 0))];

/** input: { title, titleBn, author, category, ageLevel, description, descriptionBn, coverUrl, featured, template, status, isFree, priceUsdCents, priceBdt, previewPages, collectionIds, pages: [{ text, illustration, secondary }] } */
export async function createBook(input) {
  const { supabase } = await requireAdmin();
  const res = await persistBook(supabase, { ...input, id: null });
  if (res.id) refresh(res.id);
  return res;
}

export async function updateBook(id, input) {
  const { supabase } = await requireAdmin();
  if (!Number.isInteger(Number(id))) return { error: "Invalid book id." };
  const res = await persistBook(supabase, { ...input, id: Number(id) });
  if (res.id) refresh(res.id);
  return res;
}

/** status: "active" | "draft" | "archived" ("published" is accepted as "active"). */
export async function bulkUpdateBookStatus(ids, status) {
  const { supabase } = await requireAdmin();
  const list = cleanIds(ids);
  if (!list.length) return { error: "Choose at least one book." };
  if (!["active", "published", "draft", "archived"].includes(status)) return { error: "Unknown status." };
  const { data, error } = await supabase.from("books").update({ status: toDbStatus(status) }).in("id", list).select("id");
  if (error || data?.length !== list.length) return { error: error?.message || "Not updated. Are you signed in as the admin?" };
  refresh();
  list.forEach((id) => revalidatePath(`/books/${id}`));
  return { ok: true };
}

export async function setBookFeatured(ids, featured) {
  const { supabase } = await requireAdmin();
  const list = cleanIds(ids);
  if (!list.length) return { error: "Choose at least one book." };
  const { data, error } = await supabase.from("books").update({ featured: Boolean(featured) }).in("id", list).select("id");
  if (error || data?.length !== list.length) return { error: error?.message || "Not updated. Are you signed in as the admin?" };
  refresh();
  return { ok: true };
}

export async function duplicateBook(id) {
  const { supabase } = await requireAdmin();
  if (!Number.isInteger(Number(id))) return { error: "Invalid book id." };
  const res = await copyBook(supabase, Number(id));
  if (res.id) refresh(res.id);
  return res;
}

/** Deletes the books and every image they own in storynest-media and storynest-paid-media. Books with orders can't be deleted. */
export async function deleteBook(ids) {
  const { supabase } = await requireAdmin();
  const list = cleanIds(Array.isArray(ids) ? ids : [ids]);
  if (!list.length) return { error: "Choose at least one book." };
  const res = await removeBook(supabase, list);
  if (res.ok) {
    refresh();
    list.forEach((id) => revalidatePath(`/books/${id}`));
  }
  return res;
}
__SN_EOF__
mkdir -p "app/admin/_actions"
cat > "app/admin/_actions/collections.js" <<'__SN_EOF__'
"use server";

import { revalidatePath } from "next/cache";
import { requireAdmin } from "@/lib/auth/admin";
import { MEDIA_BUCKET } from "@/lib/supabase/config";
import { parseRef } from "@/lib/media-refs";
import { cleanSlug, slugify } from "@/lib/slug";

function refresh() {
  for (const p of ["/", "/books", "/admin", "/admin/collections", "/admin/books"]) revalidatePath(p);
}

const ids = (list) => [...new Set((Array.isArray(list) ? list : []).map(Number).filter((n) => Number.isInteger(n) && n > 0))];

function clean(input) {
  const s = (v, max) => (typeof v === "string" ? v.trim().slice(0, max) : "");
  return {
    title: s(input?.title, 120),
    title_bn: s(input?.titleBn, 120) || null,
    description: s(input?.description, 1000) || null,
    description_bn: s(input?.descriptionBn, 1000) || null,
    cover_url: typeof input?.coverUrl === "string" && input.coverUrl ? input.coverUrl : null,
    is_active: input?.isActive !== false,
  };
}

// Replaces the books of a collection with exactly `bookIds`, in that order (sort_order = position).
async function syncBooks(supabase, collectionId, bookIds) {
  const { data: have, error } = await supabase.from("collection_books").select("book_id").eq("collection_id", collectionId);
  if (error) return error.message;
  const drop = (have ?? []).map((l) => l.book_id).filter((b) => !bookIds.includes(b));
  if (drop.length) {
    const { error: e } = await supabase.from("collection_books").delete().eq("collection_id", collectionId).in("book_id", drop);
    if (e) return e.message;
  }
  if (bookIds.length) {
    const { error: e } = await supabase.from("collection_books").upsert(bookIds.map((book_id, i) => ({ collection_id: collectionId, book_id, sort_order: i })), { onConflict: "collection_id,book_id" });
    if (e) return e.message;
  }
  return null;
}

async function removeCover(supabase, url) {
  const r = parseRef(url);
  if (r?.bucket === MEDIA_BUCKET) await supabase.storage.from(MEDIA_BUCKET).remove([r.path]); // best effort
}

/** input: { title, titleBn, description, descriptionBn, coverUrl, isActive, slug?, bookIds: [] } */
export async function createCollection(input) {
  const { supabase } = await requireAdmin();
  const row = clean(input);
  if (!row.title) return { error: "A title is required." };
  const base = cleanSlug(input?.slug) || slugify(row.title, "collection");
  for (let attempt = 0; attempt < 5; attempt++) {
    const slug = attempt === 0 ? base : `${base}-${attempt + 1}`;
    const { data, error } = await supabase.from("collections").insert({ ...row, slug }).select("id").single();
    if (error?.code === "23505") {
      if (cleanSlug(input?.slug)) return { error: "That web address (slug) is already used by another collection." };
      continue;
    }
    if (error) return { error: error.message };
    const syncError = await syncBooks(supabase, data.id, ids(input?.bookIds));
    if (syncError) {
      await supabase.from("collections").delete().eq("id", data.id);
      return { error: syncError };
    }
    refresh();
    return { id: data.id };
  }
  return { error: "Couldn't find a free slug. Try a different title." };
}

export async function updateCollection(id, input) {
  const { supabase } = await requireAdmin();
  if (!Number.isInteger(Number(id))) return { error: "Invalid collection id." };
  const row = clean(input);
  if (!row.title) return { error: "A title is required." };
  const slug = cleanSlug(input?.slug);
  const { data: old } = await supabase.from("collections").select("cover_url").eq("id", id).maybeSingle();
  if (!old) return { error: "Collection not found." };
  const { error } = await supabase.from("collections").update({ ...row, ...(slug ? { slug } : {}) }).eq("id", id);
  if (error) return { error: error.code === "23505" ? "That web address (slug) is already used by another collection." : error.message };
  const syncError = await syncBooks(supabase, Number(id), ids(input?.bookIds));
  if (syncError) return { error: syncError };
  if (old.cover_url && old.cover_url !== row.cover_url) await removeCover(supabase, old.cover_url);
  refresh();
  return { id: Number(id) };
}

export async function deleteCollection(id) {
  const { supabase } = await requireAdmin();
  if (!Number.isInteger(Number(id))) return { error: "Invalid collection id." };
  const { data: old } = await supabase.from("collections").select("cover_url").eq("id", id).maybeSingle();
  const { data, error } = await supabase.from("collections").delete().eq("id", id).select("id"); // collection_books rows cascade
  if (error) return { error: error.message };
  if (!data?.length) return { error: "Not deleted. Are you signed in as the admin?" };
  if (old?.cover_url) await removeCover(supabase, old.cover_url);
  refresh();
  return { ok: true };
}
__SN_EOF__
mkdir -p "app/admin/_actions"
cat > "app/admin/_actions/categories.js" <<'__SN_EOF__'
"use server";

import { revalidatePath } from "next/cache";
import { requireAdmin } from "@/lib/auth/admin";
import { cleanSlug, slugify } from "@/lib/slug";

function refresh() {
  for (const p of ["/", "/books", "/admin", "/admin/categories", "/admin/books"]) revalidatePath(p);
}

const HEX = /^#[0-9a-fA-F]{6}$/;

function clean(input) {
  const s = (v, max) => (typeof v === "string" ? v.trim().slice(0, max) : "");
  const sort = Math.floor(Number(input?.sortOrder));
  return {
    name: s(input?.name, 60),
    name_bn: s(input?.nameBn, 60) || null,
    color: HEX.test(input?.color ?? "") ? input.color : "#FFD166",
    sort_order: Number.isFinite(sort) ? Math.min(Math.max(sort, 0), 100000) : 0,
  };
}

const dupMessage = "A category with that name or slug already exists.";

/** input: { name, nameBn, slug?, color: "#RRGGBB", sortOrder } */
export async function createCategory(input) {
  const { supabase } = await requireAdmin();
  const row = clean(input);
  if (!row.name) return { error: "A name is required." };
  const slug = cleanSlug(input?.slug) || slugify(row.name, "category");
  const { data, error } = await supabase.from("categories").insert({ ...row, slug }).select("id").single();
  if (error) return { error: error.code === "23505" ? dupMessage : error.message };
  refresh();
  return { id: data.id };
}

export async function updateCategory(id, input) {
  const { supabase } = await requireAdmin();
  if (!Number.isInteger(Number(id))) return { error: "Invalid category id." };
  const row = clean(input);
  if (!row.name) return { error: "A name is required." };
  const slug = cleanSlug(input?.slug);
  const { data: old } = await supabase.from("categories").select("name").eq("id", id).maybeSingle();
  if (!old) return { error: "Category not found." };
  const { error } = await supabase.from("categories").update({ ...row, ...(slug ? { slug } : {}) }).eq("id", id);
  if (error) return { error: error.code === "23505" ? dupMessage : error.message };
  // Books store the category by name, so a rename carries over to them.
  if (old.name !== row.name) {
    const { error: e } = await supabase.from("books").update({ category: row.name }).eq("category", old.name);
    if (e) return { error: `Renamed, but couldn't update the books: ${e.message}` };
  }
  refresh();
  return { id: Number(id) };
}

/** Deletes the category. Books that use it keep their category text and still show up under it on /books. */
export async function deleteCategory(id) {
  const { supabase } = await requireAdmin();
  if (!Number.isInteger(Number(id))) return { error: "Invalid category id." };
  const { data, error } = await supabase.from("categories").delete().eq("id", id).select("id");
  if (error) return { error: error.message };
  if (!data?.length) return { error: "Not deleted. Are you signed in as the admin?" };
  refresh();
  return { ok: true };
}
__SN_EOF__
mkdir -p "components/admin"
cat > "components/admin/SlideOver.jsx" <<'__SN_EOF__'
"use client";

import { useEffect, useRef } from "react";
import { AnimatePresence, motion } from "framer-motion";
import { X } from "lucide-react";

/** Right-hand slide-over for admin forms. Closes on Escape, backdrop click or ×; keeps focus inside; locks page scroll. */
export default function SlideOver({ open, title, onClose, children, footer, busy = false }) {
  const panel = useRef(null);
  const opener = useRef(null);
  const closeFn = useRef(onClose);
  closeFn.current = onClose;
  const busyRef = useRef(busy);
  busyRef.current = busy;

  useEffect(() => {
    if (!open) return;
    opener.current = document.activeElement;
    const prev = document.body.style.overflow;
    document.body.style.overflow = "hidden";
    panel.current?.querySelector("[data-autofocus]")?.focus();
    const onKey = (e) => {
      if (e.key === "Escape") {
        e.stopPropagation();
        if (!busyRef.current) closeFn.current();
      } else if (e.key === "Tab" && panel.current) {
        const items = [...panel.current.querySelectorAll("a[href],button:not([disabled]),input:not([disabled]),select:not([disabled]),textarea:not([disabled]),[tabindex]:not([tabindex='-1'])")].filter((el) => el.offsetParent !== null || el === document.activeElement);
        if (!items.length) return;
        const first = items[0];
        const last = items[items.length - 1];
        if (e.shiftKey && document.activeElement === first) (e.preventDefault(), last.focus());
        else if (!e.shiftKey && document.activeElement === last) (e.preventDefault(), first.focus());
      }
    };
    document.addEventListener("keydown", onKey, true);
    return () => {
      document.removeEventListener("keydown", onKey, true);
      document.body.style.overflow = prev;
      opener.current?.focus?.();
    };
  }, [open]);

  return (
    <AnimatePresence>
      {open && (
        <>
          <motion.div key="backdrop" className="fixed inset-0 z-[59] bg-[#3D2C2E]/40" initial={{ opacity: 0 }} animate={{ opacity: 1 }} exit={{ opacity: 0 }} onClick={() => !busy && onClose()} aria-hidden="true" />
          <motion.aside
            key="panel"
            ref={panel}
            role="dialog"
            aria-modal="true"
            aria-label={title}
            className="fixed inset-y-0 right-0 z-[60] flex w-full max-w-xl flex-col bg-[#FFF8F0] shadow-2xl"
            initial={{ x: "100%" }}
            animate={{ x: 0 }}
            exit={{ x: "100%" }}
            transition={{ type: "tween", duration: 0.22 }}
          >
            <header className="flex items-center justify-between gap-3 border-b border-[#3D2C2E]/10 bg-white px-5 py-4">
              <h2 className="text-xl font-bold">{title}</h2>
              <button type="button" onClick={onClose} disabled={busy} aria-label={`Close ${title}`} className="flex h-9 w-9 items-center justify-center rounded-full hover:bg-[#3D2C2E]/8 disabled:opacity-40">
                <X size={20} aria-hidden="true" />
              </button>
            </header>
            <div className="flex-1 overflow-y-auto px-5 py-5">{children}</div>
            {footer && <footer className="border-t border-[#3D2C2E]/10 bg-white px-5 py-4">{footer}</footer>}
          </motion.aside>
        </>
      )}
    </AnimatePresence>
  );
}
__SN_EOF__
mkdir -p "components/admin"
cat > "components/admin/CategoriesManager.jsx" <<'__SN_EOF__'
"use client";

import { useState } from "react";
import { useRouter } from "next/navigation";
import { Pencil, Plus, Tags, Trash2 } from "lucide-react";
import { createCategory, deleteCategory, updateCategory } from "@/app/admin/_actions/categories";
import { slugify } from "@/lib/slug";
import ConfirmDialog from "./ConfirmDialog";
import SlideOver from "./SlideOver";

const input = "mt-1 w-full rounded-xl border border-[#3D2C2E]/15 bg-white px-3 py-2 font-normal focus:border-[#FF6B6B] focus:outline-none focus:ring-2 focus:ring-[#FF6B6B]/20";
const SWATCHES = ["#FF6B6B", "#E05252", "#FFD166", "#06D6A0", "#3D2C2E", "#9CA3AF"];
const blank = (nextOrder) => ({ id: null, name: "", nameBn: "", slug: "", slugTouched: false, color: "#FFD166", sortOrder: String(nextOrder) });

/** /admin/categories: list, add, edit and delete categories (names in English and Bangla, slug, colour, order). */
export default function CategoriesManager({ categories, counts }) {
  const router = useRouter();
  const [form, setForm] = useState(null); // category being edited, or blank for a new one
  const [confirm, setConfirm] = useState(null); // category pending deletion
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  const [notice, setNotice] = useState("");

  const nextOrder = (categories.reduce((m, c) => Math.max(m, c.sortOrder), 0) || 0) + 10;
  const set = (k) => (e) => setForm((f) => ({ ...f, [k]: e.target.value }));
  const open = (c) => {
    setError("");
    setForm(c ? { id: c.id, name: c.name, nameBn: c.nameBn, slug: c.slug, slugTouched: true, color: c.color, sortOrder: String(c.sortOrder) } : blank(nextOrder));
  };

  const save = async (e) => {
    e.preventDefault();
    if (!form.name.trim()) return setError("A name is required.");
    setBusy(true);
    setError("");
    const payload = { name: form.name, nameBn: form.nameBn, slug: form.slug, color: form.color, sortOrder: form.sortOrder };
    const res = form.id ? await updateCategory(form.id, payload) : await createCategory(payload);
    setBusy(false);
    if (res.error) return setError(res.error);
    setNotice(form.id ? "Category saved." : "Category added.");
    setForm(null);
    router.refresh();
  };

  const remove = async () => {
    setBusy(true);
    setError("");
    const res = await deleteCategory(confirm.id);
    setBusy(false);
    if (res.error) return setError(res.error);
    setNotice(`Deleted “${confirm.name}”.`);
    setConfirm(null);
    router.refresh();
  };

  return (
    <>
      <div className="mb-6 flex flex-wrap items-start justify-between gap-3">
        <div>
          <h1 className="text-3xl font-bold">Categories</h1>
          <p className="mt-1 text-[#3D2C2E]/70">The groups readers filter by on the Books page.</p>
        </div>
        <button type="button" onClick={() => open(null)} className="inline-flex items-center gap-1.5 rounded-full bg-[#FF6B6B] px-5 py-2.5 font-semibold text-white hover:bg-[#E05252]">
          <Plus size={18} aria-hidden="true" /> New Category
        </button>
      </div>

      {notice && <p role="status" className="mb-4 rounded-xl bg-[#06D6A0]/15 p-3 text-sm font-semibold">{notice}</p>}

      {categories.length === 0 ? (
        <div className="flex flex-col items-center gap-3 rounded-2xl border border-[#3D2C2E]/10 bg-white p-10 text-center">
          <span className="flex h-14 w-14 items-center justify-center rounded-full bg-[#FFD166]/30"><Tags size={26} aria-hidden="true" /></span>
          <p className="font-semibold">No categories yet</p>
          <p className="text-sm text-[#3D2C2E]/70">Add one, or run <code>phase1_backend_schema.sql</code> to load the starter set.</p>
        </div>
      ) : (
        <div className="relative overflow-x-auto rounded-2xl border border-[#3D2C2E]/10 bg-white">
          <table className="w-full min-w-[40rem] text-left text-sm">
            <thead className="bg-[#FFF8F0] text-xs uppercase tracking-wide text-[#3D2C2E]/70">
              <tr>
                <th scope="col" className="px-4 py-3">Order</th>
                <th scope="col" className="px-4 py-3">Category</th>
                <th scope="col" className="px-4 py-3">Slug</th>
                <th scope="col" className="px-4 py-3">Books</th>
                <th scope="col" className="px-4 py-3 text-right">Actions</th>
              </tr>
            </thead>
            <tbody className="divide-y divide-[#3D2C2E]/8">
              {categories.map((c) => (
                <tr key={c.id} className="hover:bg-[#FFD166]/10">
                  <td className="px-4 py-3 tabular-nums text-[#3D2C2E]/70">{c.sortOrder}</td>
                  <td className="px-4 py-3">
                    <span className="flex items-center gap-3">
                      <span className="h-4 w-4 shrink-0 rounded-full border border-[#3D2C2E]/15" style={{ backgroundColor: c.color }} aria-hidden="true" />
                      <span><span className="block font-semibold">{c.name}</span>{c.nameBn && <span lang="bn" className="block text-xs text-[#3D2C2E]/65">{c.nameBn}</span>}</span>
                    </span>
                  </td>
                  <td className="px-4 py-3 font-mono text-xs">{c.slug}</td>
                  <td className="px-4 py-3 tabular-nums">{counts[c.name] ?? 0}</td>
                  <td className="px-4 py-3">
                    <span className="flex justify-end gap-1">
                      <button type="button" aria-label={`Edit ${c.name}`} onClick={() => open(c)} className="flex h-9 w-9 items-center justify-center rounded-full border border-[#3D2C2E]/15 hover:border-[#FF6B6B]"><Pencil size={16} aria-hidden="true" /></button>
                      <button type="button" aria-label={`Delete ${c.name}`} onClick={() => (setError(""), setConfirm(c))} className="flex h-9 w-9 items-center justify-center rounded-full border border-[#3D2C2E]/15 text-[#E05252] hover:border-[#E05252]"><Trash2 size={16} aria-hidden="true" /></button>
                    </span>
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      )}

      <SlideOver
        open={Boolean(form)}
        title={form?.id ? "Edit category" : "New category"}
        onClose={() => setForm(null)}
        busy={busy}
        footer={
          <div className="flex justify-end gap-3">
            <button type="button" onClick={() => setForm(null)} disabled={busy} className="rounded-full border border-[#3D2C2E]/15 px-5 py-2.5 font-semibold hover:border-[#3D2C2E]/40">Cancel</button>
            <button type="submit" form="category-form" disabled={busy} className="rounded-full bg-[#FF6B6B] px-6 py-2.5 font-semibold text-white hover:bg-[#E05252] disabled:opacity-60">{busy ? "Saving…" : "Save category"}</button>
          </div>
        }
      >
        {form && (
          <form id="category-form" onSubmit={save} className="space-y-4">
            <label className="block text-sm font-semibold">Name (English)
              <input data-autofocus className={input} value={form.name} maxLength={60} onChange={(e) => setForm((f) => ({ ...f, name: e.target.value, slug: f.slugTouched ? f.slug : slugify(e.target.value, "category") }))} aria-required="true" />
            </label>
            <label className="block text-sm font-semibold">Name (বাংলা)
              <input lang="bn" className={input} value={form.nameBn} maxLength={60} onChange={set("nameBn")} />
            </label>
            <label className="block text-sm font-semibold">Slug
              <input className={`${input} font-mono`} value={form.slug} maxLength={60} onChange={(e) => setForm((f) => ({ ...f, slug: e.target.value, slugTouched: true }))} />
              <span className="mt-1 block text-xs font-normal text-[#3D2C2E]/60">Letters, numbers and dashes. Left empty, it is made from the name.</span>
            </label>
            <div>
              <p className="text-sm font-semibold">Colour</p>
              <div className="mt-1 flex flex-wrap items-center gap-2">
                {SWATCHES.map((c) => (
                  <button key={c} type="button" aria-label={`Use colour ${c}`} aria-pressed={form.color.toLowerCase() === c.toLowerCase()} onClick={() => setForm((f) => ({ ...f, color: c }))} className={`h-8 w-8 rounded-full border-2 ${form.color.toLowerCase() === c.toLowerCase() ? "border-[#3D2C2E]" : "border-white shadow"}`} style={{ backgroundColor: c }} />
                ))}
                <input type="color" aria-label="Custom colour" value={form.color} onChange={set("color")} className="h-8 w-10 cursor-pointer rounded border border-[#3D2C2E]/15 bg-white" />
                <code className="text-xs">{form.color}</code>
              </div>
            </div>
            <label className="block text-sm font-semibold">Sort order
              <input type="number" min="0" step="1" inputMode="numeric" className={input} value={form.sortOrder} onChange={set("sortOrder")} />
              <span className="mt-1 block text-xs font-normal text-[#3D2C2E]/60">Smaller numbers come first.</span>
            </label>
            {error && <p role="alert" className="rounded-xl bg-red-50 p-3 text-sm font-semibold text-red-700">{error}</p>}
          </form>
        )}
      </SlideOver>

      <ConfirmDialog open={Boolean(confirm)} title={`Delete “${confirm?.name}”?`} confirmLabel="Delete category" danger busy={busy} error={confirm ? error : ""} onConfirm={remove} onCancel={() => setConfirm(null)}>
        {(counts[confirm?.name] ?? 0) > 0
          ? `${counts[confirm.name]} book(s) use this category. They keep it as plain text and still appear under it on the Books page, but it will no longer have a colour or position here.`
          : "No books use this category."}
      </ConfirmDialog>
    </>
  );
}
__SN_EOF__
mkdir -p "components/admin"
cat > "components/admin/CollectionsManager.jsx" <<'__SN_EOF__'
"use client";

import { useEffect, useMemo, useRef, useState } from "react";
import { useRouter } from "next/navigation";
import { ArrowDown, ArrowUp, FolderHeart, ImagePlus, Pencil, Plus, Search, Trash2, X } from "lucide-react";
import { createCollection, deleteCollection, updateCollection } from "@/app/admin/_actions/collections";
import { createClient } from "@/lib/supabase/client";
import { MEDIA_BUCKET } from "@/lib/supabase/config";
import { extOf } from "@/lib/media-refs";
import { slugify } from "@/lib/slug";
import { STATUS_LABELS } from "@/lib/book-model";
import ConfirmDialog from "./ConfirmDialog";
import SlideOver from "./SlideOver";

const MAX_BYTES = 10 * 1024 * 1024; // matches the bucket limit
const input = "mt-1 w-full rounded-xl border border-[#3D2C2E]/15 bg-white px-3 py-2 font-normal focus:border-[#FF6B6B] focus:outline-none focus:ring-2 focus:ring-[#FF6B6B]/20";
const small = "inline-flex items-center gap-1 rounded-full border border-[#3D2C2E]/15 bg-white px-3 py-1.5 text-sm font-semibold hover:border-[#FF6B6B] disabled:pointer-events-none disabled:opacity-40";

const blank = () => ({ id: null, title: "", titleBn: "", slug: "", slugTouched: false, description: "", descriptionBn: "", isActive: true, coverUrl: null, coverFile: null, coverPreview: null, bookIds: [] });

/** /admin/collections: create, edit and delete collections, upload a cover, and pick and order their books. */
export default function CollectionsManager({ collections, books }) {
  const router = useRouter();
  const [form, setForm] = useState(null);
  const [confirm, setConfirm] = useState(null);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  const [notice, setNotice] = useState("");
  const [find, setFind] = useState("");
  const blobRef = useRef(null);

  const bookById = useMemo(() => new Map(books.map((b) => [b.id, b])), [books]);
  useEffect(() => () => blobRef.current && URL.revokeObjectURL(blobRef.current), []);

  const open = (c) => {
    setError("");
    setFind("");
    setForm(c ? { ...blank(), id: c.id, title: c.title, titleBn: c.titleBn, slug: c.slug, slugTouched: true, description: c.description, descriptionBn: c.descriptionBn, isActive: c.isActive, coverUrl: c.coverUrl, coverPreview: c.coverUrl, bookIds: c.bookIds } : blank());
  };
  const set = (k) => (e) => setForm((f) => ({ ...f, [k]: e.target.type === "checkbox" ? e.target.checked : e.target.value }));

  const pickCover = (file) => {
    if (!file) return;
    if (!file.type.startsWith("image/")) return setError("That file isn't an image.");
    if (file.size > MAX_BYTES) return setError("Images must be 10 MB or smaller.");
    setError("");
    if (blobRef.current) URL.revokeObjectURL(blobRef.current);
    blobRef.current = URL.createObjectURL(file);
    setForm((f) => ({ ...f, coverFile: file, coverPreview: blobRef.current }));
  };

  const move = (i, d) =>
    setForm((f) => {
      const next = [...f.bookIds];
      const j = i + d;
      if (j < 0 || j >= next.length) return f;
      [next[i], next[j]] = [next[j], next[i]];
      return { ...f, bookIds: next };
    });
  const toggleBook = (id) => setForm((f) => ({ ...f, bookIds: f.bookIds.includes(id) ? f.bookIds.filter((x) => x !== id) : [...f.bookIds, id] }));

  const save = async (e) => {
    e.preventDefault();
    if (!form.title.trim()) return setError("A title is required.");
    setBusy(true);
    setError("");
    let uploaded = null;
    const supabase = createClient();
    try {
      let coverUrl = form.coverUrl;
      if (form.coverFile) {
        const path = `covers/${crypto.randomUUID()}.${extOf(form.coverFile.name)}`;
        const { error: upErr } = await supabase.storage.from(MEDIA_BUCKET).upload(path, form.coverFile, { contentType: form.coverFile.type, cacheControl: "31536000" });
        if (upErr) throw new Error(`Couldn't upload the cover: ${upErr.message}`);
        uploaded = path;
        coverUrl = supabase.storage.from(MEDIA_BUCKET).getPublicUrl(path).data.publicUrl;
      }
      const payload = { title: form.title, titleBn: form.titleBn, slug: form.slug, description: form.description, descriptionBn: form.descriptionBn, coverUrl, isActive: form.isActive, bookIds: form.bookIds };
      const res = form.id ? await updateCollection(form.id, payload) : await createCollection(payload);
      if (res.error) throw new Error(res.error);
      setNotice(form.id ? "Collection saved." : "Collection created.");
      setForm(null);
      router.refresh();
    } catch (err) {
      if (uploaded) await supabase.storage.from(MEDIA_BUCKET).remove([uploaded]); // best effort
      setError(err.message || "Something went wrong. Nothing was saved.");
    }
    setBusy(false);
  };

  const toggleActive = async (c) => {
    setNotice("");
    const res = await updateCollection(c.id, { ...c, isActive: !c.isActive, bookIds: c.bookIds });
    if (res.error) return setNotice(res.error);
    router.refresh();
  };

  const remove = async () => {
    setBusy(true);
    setError("");
    const res = await deleteCollection(confirm.id);
    setBusy(false);
    if (res.error) return setError(res.error);
    setNotice(`Deleted “${confirm.title}”.`);
    setConfirm(null);
    router.refresh();
  };

  const term = find.trim().toLowerCase();
  const candidates = form ? books.filter((b) => !form.bookIds.includes(b.id) && (!term || `${b.title} ${b.author}`.toLowerCase().includes(term))) : [];

  return (
    <>
      <div className="mb-6 flex flex-wrap items-start justify-between gap-3">
        <div>
          <h1 className="text-3xl font-bold">Collections</h1>
          <p className="mt-1 text-[#3D2C2E]/70">Hand-picked shelves like “Bedtime Favorites” or “Summer Reads”.</p>
        </div>
        <button type="button" onClick={() => open(null)} className="inline-flex items-center gap-1.5 rounded-full bg-[#FF6B6B] px-5 py-2.5 font-semibold text-white hover:bg-[#E05252]">
          <Plus size={18} aria-hidden="true" /> New Collection
        </button>
      </div>

      {notice && <p role="status" className="mb-4 rounded-xl bg-[#06D6A0]/15 p-3 text-sm font-semibold">{notice}</p>}

      {collections.length === 0 ? (
        <div className="flex flex-col items-center gap-3 rounded-2xl border border-[#3D2C2E]/10 bg-white p-10 text-center">
          <span className="flex h-14 w-14 items-center justify-center rounded-full bg-[#FFD166]/30"><FolderHeart size={26} aria-hidden="true" /></span>
          <p className="font-semibold">No collections yet</p>
          <p className="max-w-md text-sm text-[#3D2C2E]/70">Create one, then add books to it here or from a book&apos;s edit page.</p>
        </div>
      ) : (
        <div className="relative overflow-x-auto rounded-2xl border border-[#3D2C2E]/10 bg-white">
          <table className="w-full min-w-[40rem] text-left text-sm">
            <thead className="bg-[#FFF8F0] text-xs uppercase tracking-wide text-[#3D2C2E]/70">
              <tr>
                <th scope="col" className="px-4 py-3">Collection</th>
                <th scope="col" className="px-4 py-3">Slug</th>
                <th scope="col" className="px-4 py-3">Books</th>
                <th scope="col" className="px-4 py-3">Status</th>
                <th scope="col" className="px-4 py-3 text-right">Actions</th>
              </tr>
            </thead>
            <tbody className="divide-y divide-[#3D2C2E]/8">
              {collections.map((c) => (
                <tr key={c.id} className="hover:bg-[#FFD166]/10">
                  <td className="px-4 py-3">
                    <span className="flex items-center gap-3">
                      <span className="flex aspect-[4/3] w-14 shrink-0 items-center justify-center overflow-hidden rounded-lg bg-[#FFD166]/25">
                        {c.coverUrl ? (
                          // eslint-disable-next-line @next/next/no-img-element
                          <img src={c.coverUrl} alt="" className="h-full w-full object-cover" />
                        ) : (
                          <FolderHeart size={18} aria-hidden="true" />
                        )}
                      </span>
                      <span className="min-w-0"><span className="block truncate font-semibold">{c.title}</span>{c.titleBn && <span lang="bn" className="block truncate text-xs text-[#3D2C2E]/65">{c.titleBn}</span>}</span>
                    </span>
                  </td>
                  <td className="px-4 py-3 font-mono text-xs">{c.slug}</td>
                  <td className="px-4 py-3 tabular-nums">{c.bookIds.length}</td>
                  <td className="px-4 py-3">
                    <button type="button" role="switch" aria-checked={c.isActive} aria-label={`${c.title} is ${c.isActive ? "active" : "hidden"}. Toggle`} onClick={() => toggleActive(c)} className={`relative h-6 w-11 rounded-full transition-colors ${c.isActive ? "bg-[#06D6A0]" : "bg-[#9CA3AF]"}`}>
                      <span className={`absolute top-0.5 h-5 w-5 rounded-full bg-white shadow transition-all ${c.isActive ? "left-[1.375rem]" : "left-0.5"}`} />
                    </button>
                    <span className="ml-2 text-xs font-semibold">{c.isActive ? "Active" : "Hidden"}</span>
                  </td>
                  <td className="px-4 py-3">
                    <span className="flex justify-end gap-1">
                      <button type="button" aria-label={`Edit ${c.title}`} onClick={() => open(c)} className="flex h-9 w-9 items-center justify-center rounded-full border border-[#3D2C2E]/15 hover:border-[#FF6B6B]"><Pencil size={16} aria-hidden="true" /></button>
                      <button type="button" aria-label={`Delete ${c.title}`} onClick={() => (setError(""), setConfirm(c))} className="flex h-9 w-9 items-center justify-center rounded-full border border-[#3D2C2E]/15 text-[#E05252] hover:border-[#E05252]"><Trash2 size={16} aria-hidden="true" /></button>
                    </span>
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      )}

      <SlideOver
        open={Boolean(form)}
        title={form?.id ? "Edit collection" : "New collection"}
        onClose={() => setForm(null)}
        busy={busy}
        footer={
          <div className="flex justify-end gap-3">
            <button type="button" onClick={() => setForm(null)} disabled={busy} className="rounded-full border border-[#3D2C2E]/15 px-5 py-2.5 font-semibold hover:border-[#3D2C2E]/40">Cancel</button>
            <button type="submit" form="collection-form" disabled={busy} className="rounded-full bg-[#FF6B6B] px-6 py-2.5 font-semibold text-white hover:bg-[#E05252] disabled:opacity-60">{busy ? "Saving…" : "Save collection"}</button>
          </div>
        }
      >
        {form && (
          <form id="collection-form" onSubmit={save} className="space-y-4">
            <label className="block text-sm font-semibold">Title (English)
              <input data-autofocus className={input} value={form.title} maxLength={120} onChange={(e) => setForm((f) => ({ ...f, title: e.target.value, slug: f.slugTouched ? f.slug : slugify(e.target.value, "collection") }))} aria-required="true" />
            </label>
            <label className="block text-sm font-semibold">Title (বাংলা)
              <input lang="bn" className={input} value={form.titleBn} maxLength={120} onChange={set("titleBn")} />
            </label>
            <label className="block text-sm font-semibold">Slug
              <input className={`${input} font-mono`} value={form.slug} maxLength={60} onChange={(e) => setForm((f) => ({ ...f, slug: e.target.value, slugTouched: true }))} />
            </label>
            <label className="block text-sm font-semibold">Description (English)
              <textarea className={input} rows={3} maxLength={1000} value={form.description} onChange={set("description")} />
            </label>
            <label className="block text-sm font-semibold">Description (বাংলা)
              <textarea lang="bn" className={input} rows={3} maxLength={1000} value={form.descriptionBn} onChange={set("descriptionBn")} />
            </label>

            <div>
              <p className="text-sm font-semibold">Cover image</p>
              <div className="mt-1 flex items-center gap-3">
                <span className="flex aspect-[4/3] w-28 items-center justify-center overflow-hidden rounded-xl bg-[#FFD166]/25 text-xs text-[#3D2C2E]/60">
                  {form.coverPreview ? (
                    // eslint-disable-next-line @next/next/no-img-element
                    <img src={form.coverPreview} alt="Collection cover preview" className="h-full w-full object-cover" />
                  ) : "No cover"}
                </span>
                <span className="flex flex-wrap gap-2">
                  <label className={`${small} cursor-pointer`}>
                    <ImagePlus size={14} aria-hidden="true" /> {form.coverPreview ? "Replace" : "Upload"}
                    <input type="file" accept="image/*" className="sr-only" onChange={(e) => { pickCover(e.target.files?.[0]); e.target.value = ""; }} />
                  </label>
                  {form.coverPreview && <button type="button" className={`${small} text-[#E05252]`} onClick={() => setForm((f) => ({ ...f, coverUrl: null, coverFile: null, coverPreview: null }))}>Remove</button>}
                </span>
              </div>
            </div>

            <label className="flex items-center gap-2 text-sm font-semibold">
              <input type="checkbox" checked={form.isActive} onChange={set("isActive")} className="h-4 w-4 accent-[#FF6B6B]" />
              Active (visible on the site)
            </label>

            <fieldset className="space-y-3 rounded-2xl border border-[#3D2C2E]/10 bg-white p-4">
              <legend className="px-1 text-sm font-semibold">Books in this collection ({form.bookIds.length})</legend>
              {form.bookIds.length === 0 ? (
                <p className="text-sm text-[#3D2C2E]/60">No books yet. Pick some below.</p>
              ) : (
                <ol className="space-y-1.5" aria-label="Books in this collection, in order">
                  {form.bookIds.map((id, i) => {
                    const b = bookById.get(id);
                    return (
                      <li key={id} className="flex items-center gap-2 rounded-xl bg-[#FFF8F0] p-2">
                        <span className="w-5 text-center text-xs font-bold text-[#3D2C2E]/60">{i + 1}</span>
                        <span className="min-w-0 flex-1"><span className="block truncate text-sm font-semibold">{b?.title ?? `Book ${id}`}</span>{b && b.status !== "published" && <span className="text-xs text-[#3D2C2E]/60">{STATUS_LABELS[b.status]}</span>}</span>
                        <button type="button" aria-label={`Move ${b?.title ?? id} up`} disabled={i === 0} onClick={() => move(i, -1)} className="flex h-7 w-7 items-center justify-center rounded-full hover:bg-[#3D2C2E]/8 disabled:opacity-30"><ArrowUp size={14} aria-hidden="true" /></button>
                        <button type="button" aria-label={`Move ${b?.title ?? id} down`} disabled={i === form.bookIds.length - 1} onClick={() => move(i, 1)} className="flex h-7 w-7 items-center justify-center rounded-full hover:bg-[#3D2C2E]/8 disabled:opacity-30"><ArrowDown size={14} aria-hidden="true" /></button>
                        <button type="button" aria-label={`Remove ${b?.title ?? id} from collection`} onClick={() => toggleBook(id)} className="flex h-7 w-7 items-center justify-center rounded-full text-[#E05252] hover:bg-[#E05252]/10"><X size={14} aria-hidden="true" /></button>
                      </li>
                    );
                  })}
                </ol>
              )}
              <div>
                <label className="relative block">
                  <span className="sr-only">Search books to add</span>
                  <Search size={16} aria-hidden="true" className="pointer-events-none absolute left-3 top-1/2 -translate-y-1/2 text-[#3D2C2E]/50" />
                  <input type="search" value={find} onChange={(e) => setFind(e.target.value)} placeholder="Search books to add…" className="w-full rounded-full border border-[#3D2C2E]/15 bg-white py-2 pl-9 pr-3 text-sm" />
                </label>
                <ul className="mt-2 max-h-52 space-y-1 overflow-y-auto" aria-label="Books you can add">
                  {candidates.length === 0 && <li className="p-2 text-sm text-[#3D2C2E]/60">{books.length === 0 ? "There are no books yet." : "No more books match."}</li>}
                  {candidates.map((b) => (
                    <li key={b.id}>
                      <button type="button" aria-label={`Add ${b.title}`} onClick={() => toggleBook(b.id)} className="flex w-full items-center gap-2 rounded-xl p-2 text-left text-sm hover:bg-[#FFD166]/20">
                        <Plus size={14} aria-hidden="true" className="shrink-0 text-[#06D6A0]" />
                        <span className="min-w-0 flex-1 truncate font-semibold">{b.title}</span>
                        <span className="shrink-0 text-xs text-[#3D2C2E]/60">{b.author}</span>
                      </button>
                    </li>
                  ))}
                </ul>
              </div>
            </fieldset>

            {error && <p role="alert" className="rounded-xl bg-red-50 p-3 text-sm font-semibold text-red-700">{error}</p>}
          </form>
        )}
      </SlideOver>

      <ConfirmDialog open={Boolean(confirm)} title={`Delete “${confirm?.title}”?`} confirmLabel="Delete collection" danger busy={busy} error={confirm ? error : ""} onConfirm={remove} onCancel={() => setConfirm(null)}>
        The collection and its cover are removed. The {confirm?.bookIds.length ?? 0} book(s) in it are not deleted.
      </ConfirmDialog>
    </>
  );
}
__SN_EOF__
mkdir -p "lib"
cat > "lib/admin-books.js" <<'__SN_EOF__'
import "server-only";
import { MEDIA_BUCKET, PAID_MEDIA_BUCKET } from "@/lib/supabase/config";
import { normalizeTemplate } from "@/lib/constants";
import { toDbStatus } from "@/lib/book-model";
import { extOf, pageBucket, parseRef } from "@/lib/media-refs";

// Server-side book writes shared by the admin server actions. Every function takes the admin's own Supabase client
// (from requireAdmin()), so Postgres row-level security and the storage policies still apply to each call.

const key = (r) => `${r.bucket}:${r.path}`;
const uid = () => crypto.randomUUID();
const publicUrl = (supabase, path) => supabase.storage.from(MEDIA_BUCKET).getPublicUrl(path).data.publicUrl;
const err = (e, fallback) => (typeof e === "string" ? e : e?.message || fallback);

/** Cleans and checks what the editor sent. Returns { book } or { error }. */
export function validateBook(input) {
  const str = (v, max) => (typeof v === "string" ? v.trim().slice(0, max) : "");
  const status = toDbStatus(input.status);
  const isFree = Boolean(input.isFree);
  const book = {
    id: input.id ? Number(input.id) : null,
    title: str(input.title, 200),
    titleBn: str(input.titleBn, 200),
    author: str(input.author, 120),
    category: str(input.category, 80),
    ageLevel: Number(input.ageLevel),
    description: str(input.description, 5000),
    descriptionBn: str(input.descriptionBn, 5000),
    coverUrl: typeof input.coverUrl === "string" && input.coverUrl ? input.coverUrl : null,
    featured: Boolean(input.featured),
    template: normalizeTemplate(input.template),
    status,
    isFree,
    priceUsdCents: isFree ? 0 : Math.round(Number(input.priceUsdCents)),
    priceBdt: isFree ? 0 : Math.round(Number(input.priceBdt)),
    previewPages: Math.max(0, Math.floor(Number(input.previewPages)) || 0),
    collectionIds: [...new Set((Array.isArray(input.collectionIds) ? input.collectionIds : []).map(Number).filter((n) => Number.isInteger(n) && n > 0))].slice(0, 50),
    pages: (Array.isArray(input.pages) ? input.pages : []).slice(0, 300).map((p) => ({
      text: str(p?.text, 6000),
      illustration: typeof p?.illustration === "string" ? p.illustration : "",
      secondary: typeof p?.secondary === "string" && p.secondary ? p.secondary : null,
    })),
  };
  if (book.id !== null && !Number.isInteger(book.id)) return { error: "Invalid book id." };
  if (!book.title) return { error: "A title is required." };
  if (!Number.isInteger(book.ageLevel) || book.ageLevel < 1 || book.ageLevel > 5) return { error: "Choose an age level from 1 to 5." };
  if (status === "active") {
    if (!book.author || !book.category) return { error: "Title, author and category are required to publish. Save as Draft to finish later." };
    if (book.pages.length === 0) return { error: "Add at least one page before publishing. Save as Draft to finish later." };
  }
  if (book.pages.some((p) => !p.illustration)) return { error: "Every page needs an image." };
  if (!isFree && !(book.priceUsdCents > 0 && book.priceBdt > 0)) return { error: "A paid book needs a price in both USD and BDT." };
  if (book.coverUrl && parseRef(book.coverUrl)?.bucket === PAID_MEDIA_BUCKET) return { error: "The cover must be a public image." };
  return { book };
}

async function copyAcross(supabase, from, to) {
  const { data, error } = await supabase.storage.from(from.bucket).download(from.path);
  if (error || !data) throw new Error(`Couldn't read an image to move it: ${err(error, "not found")}`);
  const { error: upErr } = await supabase.storage.from(to.bucket).upload(to.path, data, { contentType: data.type || undefined, cacheControl: "31536000", upsert: false });
  if (upErr) throw new Error(`Couldn't move an image: ${upErr.message}`);
}

/**
 * Puts one image where its page belongs: public pages in storynest-media (as a public URL), pages past the preview of a
 * paid book in storynest-paid-media (as a "paid/<bookId>/…" path). Moves the file when it is in the wrong place.
 * `track.created` lists new objects (removed again if the save fails); `track.stale` lists old copies to delete after saving.
 */
async function place(supabase, ref, { bookId, pageNumber, second, wantBucket }, track) {
  const r = parseRef(ref);
  if (!r || r.external) return ref;
  if (wantBucket === PAID_MEDIA_BUCKET) {
    if (r.bucket === PAID_MEDIA_BUCKET && !r.pending) return ref;
    const to = { bucket: PAID_MEDIA_BUCKET, path: `paid/${bookId}/page-${pageNumber}${second ? "-b" : ""}-${uid().slice(0, 8)}.${extOf(r.path)}` };
    if (r.bucket === PAID_MEDIA_BUCKET) {
      const { error } = await supabase.storage.from(PAID_MEDIA_BUCKET).move(r.path, to.path);
      if (error) throw new Error(`Couldn't file a private image: ${error.message}`);
    } else {
      await copyAcross(supabase, r, to);
      track.stale.push(r);
    }
    track.created.push(to);
    return to.path;
  }
  if (r.bucket === MEDIA_BUCKET) return ref;
  const to = { bucket: MEDIA_BUCKET, path: `pages/${uid()}.${extOf(r.path)}` };
  await copyAcross(supabase, r, to);
  track.created.push(to);
  track.stale.push(r);
  return publicUrl(supabase, to.path);
}

async function removeObjects(supabase, refs) {
  const byBucket = new Map();
  for (const r of refs) if (r && !r.external && r.bucket) byBucket.set(r.bucket, [...(byBucket.get(r.bucket) ?? []), r.path]);
  for (const [bucket, paths] of byBucket) await supabase.storage.from(bucket).remove([...new Set(paths)]); // best effort
}

const refsOfRow = (row) => [row?.cover_url, ...(row?.book_pages ?? []).flatMap((p) => [p.illustration_url, p.secondary_illustration_url])].map(parseRef).filter((r) => r && !r.external);

async function callSave(supabase, b, id, cover, pages) {
  const { data, error } = await supabase.rpc("save_book", {
    p_book: {
      id,
      title: b.title,
      title_bn: b.titleBn || null,
      author: b.author,
      category: b.category,
      age_level: b.ageLevel,
      description: b.description || null,
      description_bn: b.descriptionBn || null,
      cover_url: cover,
      featured: b.featured,
      template: b.template,
      status: b.status,
      collections: [],
      is_free: b.isFree,
      price_usd: b.priceUsdCents / 100,
      price_bdt: b.priceBdt,
      preview_pages: b.previewPages,
    },
    p_pages: pages.map((p) => ({ text: p.text, illustration_url: p.illustration, secondary_illustration_url: p.secondary })),
  });
  if (error) throw new Error(error.message);
  return data;
}

async function syncCollections(supabase, bookId, wanted) {
  const { data: current, error } = await supabase.from("collection_books").select("collection_id").eq("book_id", bookId);
  if (error) throw new Error(error.message);
  const have = new Set((current ?? []).map((l) => l.collection_id));
  const add = wanted.filter((c) => !have.has(c));
  const drop = [...have].filter((c) => !wanted.includes(c));
  if (drop.length) {
    const { error: e } = await supabase.from("collection_books").delete().eq("book_id", bookId).in("collection_id", drop);
    if (e) throw new Error(e.message);
  }
  if (add.length) {
    // New books go to the end of each collection.
    const { data: last } = await supabase.from("collection_books").select("collection_id, sort_order").in("collection_id", add);
    const max = new Map();
    for (const l of last ?? []) max.set(l.collection_id, Math.max(max.get(l.collection_id) ?? -1, l.sort_order));
    const { error: e } = await supabase.from("collection_books").insert(add.map((c) => ({ collection_id: c, book_id: bookId, sort_order: (max.get(c) ?? -1) + 1 })));
    if (e) throw new Error(e.message);
  }
}

/**
 * Creates or updates a book: files go to the right bucket, then the book, its pages and its collection links are saved.
 * Resolves to { id } or { error }. A failed create leaves nothing behind; a failed update leaves the book as it was.
 */
export async function persistBook(supabase, input) {
  const checked = validateBook(input);
  if (checked.error) return { error: checked.error };
  const b = checked.book;
  const track = { created: [], stale: [] };
  let id = b.id;
  const created = id === null;
  let before = null;

  try {
    if (!created) {
      const { data } = await supabase.from("books").select("id, cover_url, book_pages(illustration_url, secondary_illustration_url)").eq("id", id).maybeSingle();
      if (!data) return { error: "Book not found." };
      before = data;
    } else {
      // The new book needs its id before private images can be filed under paid/<id>/, so save once with the raw references first.
      id = await callSave(supabase, b, null, b.coverUrl, b.pages);
    }

    const resolvedPages = [];
    for (const [i, p] of b.pages.entries()) {
      const n = i + 1;
      const wantBucket = pageBucket(b, n);
      resolvedPages.push({
        text: p.text,
        illustration: await place(supabase, p.illustration, { bookId: id, pageNumber: n, second: false, wantBucket }, track),
        secondary: p.secondary ? await place(supabase, p.secondary, { bookId: id, pageNumber: n, second: true, wantBucket }, track) : null,
      });
    }

    const changed = resolvedPages.some((p, i) => p.illustration !== b.pages[i].illustration || p.secondary !== b.pages[i].secondary);
    if (!created || changed) await callSave(supabase, b, id, b.coverUrl, resolvedPages);
    await syncCollections(supabase, id, b.collectionIds);

    // Saved. Delete files this save no longer uses, in either bucket (best effort).
    const keep = new Set([b.coverUrl, ...resolvedPages.flatMap((p) => [p.illustration, p.secondary])].map(parseRef).filter((r) => r && !r.external).map(key));
    const old = before ? refsOfRow(before) : [];
    await removeObjects(supabase, [...old, ...track.stale].filter((r) => !keep.has(key(r))));
    return { id };
  } catch (e) {
    await removeObjects(supabase, track.created);
    if (created && id) await supabase.from("books").delete().eq("id", id);
    return { error: err(e, "Something went wrong. Nothing was saved.") };
  }
}

/** Deletes a book row, then every image it owned in both buckets. Resolves to { ok } or { error }. */
export async function removeBook(supabase, ids) {
  const { data: rows } = await supabase.from("books").select("id, cover_url, book_pages(illustration_url, secondary_illustration_url)").in("id", ids);
  const refs = (rows ?? []).flatMap(refsOfRow);
  // .select() returns the deleted rows, so a delete that row-level security silently blocked shows up as a short list.
  const { data, error } = await supabase.from("books").delete().in("id", ids).select("id");
  if (error) {
    return { error: error.code === "23503" ? "This book has orders, so it can't be deleted. Archive it instead." : error.message };
  }
  if (data?.length !== ids.length) return { error: "Not deleted. Are you signed in as the admin?" };
  // Anything still filed under paid/<id>/ (for example images from an interrupted save).
  for (const id of ids) {
    const { data: files } = await supabase.storage.from(PAID_MEDIA_BUCKET).list(`paid/${id}`, { limit: 1000 });
    for (const f of files ?? []) refs.push({ bucket: PAID_MEDIA_BUCKET, path: `paid/${id}/${f.name}` });
  }
  await removeObjects(supabase, refs);
  return { ok: true };
}

/** Copies a book as a draft titled "… (Copy)", with its own copy of every image and the same collections. */
export async function copyBook(supabase, id) {
  const { data: row, error } = await supabase.from("books").select("*, book_pages(*), collection_books(collection_id)").eq("id", id).maybeSingle();
  if (error || !row) return { error: error?.message || "Book not found." };
  const created = [];
  const copy = async (ref, folder) => {
    const r = parseRef(ref);
    if (!r || r.external) return ref || null;
    const ext = extOf(r.path);
    const to = r.bucket === PAID_MEDIA_BUCKET ? `paid/pending/${uid()}.${ext}` : `${folder}/${uid()}.${ext}`;
    const { error: e } = await supabase.storage.from(r.bucket).copy(r.path, to);
    if (e) throw new Error(`Couldn't copy an image: ${e.message}`);
    created.push({ bucket: r.bucket, path: to });
    return r.bucket === PAID_MEDIA_BUCKET ? to : publicUrl(supabase, to);
  };
  try {
    const pages = [];
    for (const p of [...row.book_pages].sort((a, b) => a.page_number - b.page_number)) {
      pages.push({ text: p.text ?? "", illustration: await copy(p.illustration_url, "pages"), secondary: p.secondary_illustration_url ? await copy(p.secondary_illustration_url, "pages") : null });
    }
    const res = await persistBook(supabase, {
      id: null,
      title: `${row.title} (Copy)`,
      titleBn: row.title_bn ? `${row.title_bn} (Copy)` : "",
      author: row.author,
      category: row.category,
      ageLevel: row.age_level,
      description: row.description ?? "",
      descriptionBn: row.description_bn ?? "",
      coverUrl: await copy(row.cover_url, "covers"),
      featured: false,
      template: row.template,
      status: "draft",
      isFree: row.is_free,
      priceUsdCents: row.price_usd_cents,
      priceBdt: row.price_bdt,
      previewPages: row.preview_pages,
      collectionIds: (row.collection_books ?? []).map((l) => l.collection_id),
      pages,
    });
    if (res.error) await removeObjects(supabase, created);
    return res;
  } catch (e) {
    await removeObjects(supabase, created);
    return { error: err(e, "Couldn't duplicate the book.") };
  }
}
__SN_EOF__
mkdir -p "lib"
cat > "lib/media-refs.js" <<'__SN_EOF__'
import { MEDIA_BUCKET, PAID_MEDIA_BUCKET } from "@/lib/supabase/config";
import { mediaPathFromUrl } from "@/lib/media";

// A stored image reference is one of:
//   a public URL in storynest-media       -> { bucket: MEDIA_BUCKET, path }
//   a path starting "paid/" (private)     -> { bucket: PAID_MEDIA_BUCKET, path }
//   anything else (starter images in /public, external URLs) -> { external: true }
// Safe on the server and in the browser.
export const PAID_PREFIX = "paid/";
export const PENDING_PREFIX = "paid/pending/"; // uploaded by the editor before the book has an id; the server moves it to paid/<bookId>/

export function parseRef(ref) {
  if (!ref || typeof ref !== "string") return null;
  if (ref.startsWith(PAID_PREFIX)) return { bucket: PAID_MEDIA_BUCKET, path: ref, pending: ref.startsWith(PENDING_PREFIX) };
  const path = mediaPathFromUrl(ref);
  if (path) return { bucket: MEDIA_BUCKET, path };
  return { external: true };
}

export const extOf = (name) => name.split(".").pop()?.toLowerCase().replace(/[^a-z0-9]/g, "") || "png";

/** Which bucket page `pageNumber` (1-based) belongs in: free books and the preview pages are public, the rest private. */
export const pageBucket = ({ isFree, previewPages }, pageNumber) => (isFree || pageNumber <= previewPages ? MEDIA_BUCKET : PAID_MEDIA_BUCKET);
__SN_EOF__
mkdir -p "lib"
cat > "lib/slug.js" <<'__SN_EOF__'
/** "Bedtime Favorites!" -> "bedtime-favorites". Names with no Latin letters or digits get a short random slug. */
export function slugify(text, fallbackPrefix = "item") {
  const s = String(text ?? "").toLowerCase().normalize("NFKD").replace(/[\u0300-\u036f]/g, "").replace(/[^a-z0-9]+/g, "-").replace(/^-+|-+$/g, "").slice(0, 60).replace(/-+$/, "");
  return s || `${fallbackPrefix}-${Math.random().toString(36).slice(2, 8)}`;
}

/** Normalises a hand-typed slug; returns "" when nothing usable is left. */
export function cleanSlug(text) {
  return String(text ?? "").toLowerCase().replace(/[^a-z0-9-]+/g, "-").replace(/-{2,}/g, "-").replace(/^-+|-+$/g, "").slice(0, 60);
}
__SN_EOF__
mkdir -p "lib"
cat > "lib/books.js" <<'__SN_EOF__'
import { createClient } from "@/lib/supabase/server";
import { PAID_MEDIA_BUCKET, isSupabaseConfigured } from "@/lib/supabase/config";
import { isAdminUser } from "@/lib/admin";
import { normalizeStatus, toBook } from "@/lib/book-model";
import { parseRef } from "@/lib/media-refs";
import { SHOW_MOCK_CATALOG, getMockBook, mockBooks, withMonetization } from "@/lib/mock-store";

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

// Books an admin can add to a bundle: every database book, plus the mock catalog while it is visible.
export async function getPickerBooks() {
  const { books } = await getAdminBooksForPicker();
  return [...books, ...(SHOW_MOCK_CATALOG ? mockBooks : [])].map((b) => {
    const m = withMonetization(b);
    return { id: m.id, title: m.title, author: m.author ?? "", image: m.image, category: m.category, isFree: m.isFree, priceUsd: m.priceUsd, priceBdt: m.priceBdt, previewPages: m.previewPages, description: "" };
  });
}

async function getAdminBooksForPicker() {
  return getBooks();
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
cat > "lib/book-model.js" <<'__SN_EOF__'
import { PLACEHOLDER_COVER, normalizeTemplate } from "@/lib/constants";

// The UI says "published"; the database column (phase1_backend_schema.sql) stores the same state as "active".
export const BOOK_STATUSES = ["published", "draft", "archived"];
export const STATUS_LABELS = { published: "Active", draft: "Draft", archived: "Archived" };
// The database may store "active" (phase1_backend_schema.sql); the UI calls the same state "published".
export const toDbStatus = (s) => (s === "published" || s === "active" ? "active" : s === "draft" || s === "archived" ? s : "active");
export const normalizeStatus = (s) => (s === "active" ? "published" : BOOK_STATUSES.includes(s) ? s : "published");

// Turns a database row into the shape the UI components use. Safe on the server and in the browser.
export function toBook(row) {
  const pages = [...(row.book_pages ?? [])]
    .sort((a, b) => (a.page_number ?? 0) - (b.page_number ?? 0))
    .map((p) => ({ text: p.text ?? "", illustration: p.illustration_url, secondary: p.secondary_illustration_url ?? null }));
  // (Paid pages past the preview store a private storage path such as "paid/12/page-3-ab12cd.jpg" instead of a URL.)
  const collectionLinks = [...(row.collection_books ?? [])]
    .sort((a, b) => (a.sort_order ?? 0) - (b.sort_order ?? 0))
    .map((l) => l.collections)
    .filter(Boolean)
    .map((c) => ({ id: c.id, slug: c.slug, title: c.title, titleBn: c.title_bn ?? "", isActive: c.is_active !== false }));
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
    // Real collections come from the collection_books join; the old text[] column is only read when the join wasn't selected.
    collectionLinks,
    collectionIds: collectionLinks.map((c) => c.id),
    collections: row.collection_books
      ? collectionLinks.map((c) => c.title)
      : Array.isArray(row.collections) ? row.collections.filter((c) => typeof c === "string" && c.trim()) : [],
    createdAt: row.created_at ?? null,
    // Prices are stored as integer cents (price_usd_cents) and whole taka (price_bdt). priceUsd is in dollars for display.
    isFree: row.is_free ?? true,
    priceUsdCents: row.price_usd_cents ?? Math.round(Number(row.price_usd ?? 0) * 100),
    priceUsd: (row.price_usd_cents ?? Math.round(Number(row.price_usd ?? 0) * 100)) / 100,
    priceBdt: Number(row.price_bdt ?? 0),
    previewPages: row.preview_pages ?? 2,
    pageCount: (row.book_pages ?? []).length,
    pages,
  };
}
__SN_EOF__
mkdir -p "lib/supabase"
cat > "lib/supabase/config.js" <<'__SN_EOF__'
export const supabaseUrl = process.env.NEXT_PUBLIC_SUPABASE_URL;
export const supabaseKey = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY;
export const isSupabaseConfigured = Boolean(supabaseUrl && supabaseKey);
export const MEDIA_BUCKET = "storynest-media";
export const PAID_MEDIA_BUCKET = "storynest-paid-media"; // private: paid pages past the free preview, served only by signed URLs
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
  const { bundles, ready: bundlesReady, saveBundle } = useMonetization();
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
  const [bundleIds, setBundleIds] = useState(() => new Set());
  const bundlesLoaded = useRef(false);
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

      // Bundle membership (bundles are kept in browser storage until the bundles backend phase).
      if (savedId) {
        const summary = { id: savedId, title, image: coverUrl || PLACEHOLDER_COVER, category, isFree: priceFields.isFree, priceUsd: priceFields.priceUsdCents / 100, priceBdt: priceFields.priceBdt, previewPages: priceFields.previewPages, description: "" };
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
  const { bundles, saveBundle } = useMonetization();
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
    // Take the deleted books out of any bundle that listed them.
    for (const bundle of bundles) {
      if (bundle.bookIds.some((id) => ids.includes(id))) saveBundle({ ...bundle, bookIds: bundle.bookIds.filter((id) => !ids.includes(id)) });
    }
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
mkdir -p "components/admin"
cat > "components/admin/AdminOverview.jsx" <<'__SN_EOF__'
"use client";

import { useMemo } from "react";
import Image from "next/image";
import Link from "next/link";
import { useRouter } from "next/navigation";
import { BookOpen, FolderOpen, Layers, Plus, Receipt } from "lucide-react";
import { useMonetization } from "@/context/MonetizationContext";
import { SHOW_MOCK_CATALOG, formatAmount, getBundleStats, isBundleFeatured, mockBooks } from "@/lib/mock-store";
import { StatusPill } from "./order-ui";

const DAY = 24 * 60 * 60 * 1000;
const card = "rounded-2xl border border-[#3D2C2E]/10 bg-white shadow-xs";
const today = () => new Date().toLocaleDateString("en-US", { timeZone: "Asia/Dhaka", weekday: "long", month: "long", day: "numeric", year: "numeric" });
const sum = (orders, currency) => orders.filter((o) => o.currency === currency).reduce((s, o) => s + Number(o.amount || 0), 0);

function Kpi({ label, icon: Icon, tint, href, children, sub }) {
  const body = (
    <>
      <span className="flex items-start justify-between gap-3">
        <span className="text-xs font-semibold uppercase tracking-wide text-[#3D2C2E]/60">{label}</span>
        <span className="flex h-9 w-9 shrink-0 items-center justify-center rounded-full" style={{ backgroundColor: `${tint}33` }}>
          <Icon size={18} aria-hidden="true" className="text-[#3D2C2E]" />
        </span>
      </span>
      <span className="mt-2 block">{children}</span>
      {sub && <span className="mt-1 block text-xs text-[#3D2C2E]/60">{sub}</span>}
    </>
  );
  const cls = `${card} block p-5 transition-colors hover:border-[#FFD166]/70`;
  return href ? <Link href={href} className={cls}>{body}</Link> : <div className={cls}>{body}</div>;
}

/** Control-center summary for /admin. Orders and bundles come from the browser-side mock store, books from the database. */
export default function AdminOverview({ books }) {
  const router = useRouter();
  const { orders, bundles } = useMonetization();
  const stats = useMemo(() => {
    const all = [...books, ...(SHOW_MOCK_CATALOG ? mockBooks.map((b) => ({ ...b, status: b.status ?? "published" })) : [])];
    const published = all.filter((b) => b.status === "published");
    const cutoff = Date.now() - 30 * DAY;
    const paid = orders.filter((o) => o.status === "paid");
    const recent = paid.filter((o) => new Date(o.createdAt).getTime() >= cutoff);
    return {
      published: published.length,
      free: published.filter((b) => b.isFree).length,
      revenueBdt: sum(recent, "BDT"),
      revenueUsd: sum(recent, "USD"),
      paid: paid.length,
      pending: orders.filter((o) => o.status === "pending").length,
    };
  }, [books, orders]);

  const liveBundles = bundles.filter((b) => b.status !== "draft");
  const orderCount = useMemo(() => {
    const m = new Map();
    for (const o of orders) if (o.itemType === "bundle") m.set(o.itemId, (m.get(o.itemId) ?? 0) + 1);
    return m;
  }, [orders]);
  const topBundles = useMemo(
    () => [...liveBundles].sort((a, b) => Number(isBundleFeatured(b)) - Number(isBundleFeatured(a)) || (orderCount.get(b.id) ?? 0) - (orderCount.get(a.id) ?? 0)).slice(0, 3),
    [liveBundles, orderCount],
  );
  const recentOrders = orders.slice(0, 5); // already newest first

  return (
    <>
      <div className="mb-6 flex flex-wrap items-start justify-between gap-3">
        <div>
          <h1 className="text-3xl font-bold">Overview</h1>
          <p className="mt-1 text-[#3D2C2E]/70">Here&apos;s what&apos;s happening in StoryNest today.</p>
        </div>
        <div className="flex items-center gap-4">
          <span suppressHydrationWarning className="hidden text-sm font-medium text-[#3D2C2E]/60 md:block">{today()}</span>
          <Link href="/admin/books/new" className="inline-flex items-center gap-1.5 rounded-full bg-[#FF6B6B] px-5 py-2.5 font-semibold text-white hover:bg-[#E05252]">
            <Plus size={18} aria-hidden="true" /> New Book
          </Link>
        </div>
      </div>

      <section aria-label="Key numbers" className="mb-6 grid grid-cols-1 gap-4 sm:grid-cols-2 xl:grid-cols-4">
        <Kpi label="Revenue (30d)" icon={Receipt} tint="#06D6A0" sub="Paid orders only">
          <span className="flex flex-wrap items-baseline gap-x-3 gap-y-0 text-2xl font-bold">
            <span data-kpi="revenue-bdt">{formatAmount(stats.revenueBdt, "BDT")}</span>
            <span data-kpi="revenue-usd">{formatAmount(stats.revenueUsd, "USD")}</span>
          </span>
        </Kpi>
        <Kpi label="Paid Orders" icon={Receipt} tint="#FF6B6B" href="/admin/orders" sub={stats.pending > 0 ? `${stats.pending} pending` : null}>
          <span data-kpi="paid-orders" className="text-3xl font-bold">{stats.paid}</span>
        </Kpi>
        <Kpi label="Published Books" icon={BookOpen} tint="#FFD166" href="/admin/books" sub={`${stats.free} Free • ${stats.published - stats.free} Paid`}>
          <span data-kpi="published-books" className="text-3xl font-bold">{stats.published}</span>
        </Kpi>
        <Kpi label="Active Bundles" icon={Layers} tint="#06D6A0" href="/admin/bundles" sub={bundles.length > liveBundles.length ? `${bundles.length - liveBundles.length} draft` : null}>
          <span data-kpi="active-bundles" className="text-3xl font-bold">{liveBundles.length}</span>
        </Kpi>
      </section>

      <div className="grid grid-cols-1 gap-6 lg:grid-cols-3">
        <section aria-labelledby="recent-orders" className={`${card} p-5 lg:col-span-2`}>
          <div className="mb-3 flex items-center justify-between gap-3">
            <h2 id="recent-orders" className="text-xl font-bold">Recent Orders</h2>
            <Link href="/admin/orders" className="text-sm font-semibold text-[#E05252] hover:underline">View all orders →</Link>
          </div>
          {recentOrders.length === 0 ? (
            <p className="rounded-xl bg-[#FFF8F0] p-8 text-center text-sm text-[#3D2C2E]/70">No orders yet. Purchases will show up here.</p>
          ) : (
            <ul className="divide-y divide-[#3D2C2E]/8">
              {recentOrders.map((o) => (
                <li key={o.id}>
                  <button
                    type="button"
                    aria-label={`Open order ${o.id}`}
                    onClick={() => router.push(`/admin/orders?order=${encodeURIComponent(o.id)}`)}
                    className="grid w-full grid-cols-[1fr_auto] items-center gap-x-3 gap-y-1 rounded-xl px-2 py-3 text-left hover:bg-[#FFD166]/15 focus-visible:bg-[#FFD166]/15 focus-visible:outline-none sm:grid-cols-[5.5rem_minmax(0,1fr)_minmax(0,1.2fr)_auto_4.5rem]"
                  >
                    <span className="font-mono text-sm font-semibold">{o.id}</span>
                    <span className="order-3 col-span-2 min-w-0 truncate text-sm text-[#3D2C2E]/75 sm:order-none sm:col-span-1">{o.customerEmail}</span>
                    <span className="order-4 col-span-2 flex min-w-0 items-center gap-2 text-sm sm:order-none sm:col-span-1">
                      <span className="truncate font-medium">{o.itemTitle}</span>
                      <span className="shrink-0 rounded-full bg-[#3D2C2E]/8 px-2 py-0.5 text-[11px] font-bold">{o.itemType === "bundle" ? "Bundle" : "Book"}</span>
                    </span>
                    <span className="justify-self-end sm:justify-self-start"><StatusPill status={o.status} /></span>
                    <span className="order-2 text-right text-sm font-bold sm:order-none">{formatAmount(o.amount, o.currency)}</span>
                  </button>
                </li>
              ))}
            </ul>
          )}
        </section>

        <div className="space-y-6">
          <section aria-labelledby="quick-actions" className={`${card} p-5`}>
            <h2 id="quick-actions" className="mb-3 text-xl font-bold">Quick Actions</h2>
            <div className="space-y-2.5">
              <Link href="/admin/books/new" className="flex items-center gap-2 rounded-full bg-[#FF6B6B] px-5 py-3 font-semibold text-white hover:bg-[#E05252]"><Plus size={18} aria-hidden="true" /> New Book</Link>
              <Link href="/admin/bundles/new" className="flex items-center gap-2 rounded-full bg-[#FFD166]/25 px-5 py-3 font-semibold hover:bg-[#FFD166]/45"><Plus size={18} aria-hidden="true" /> New Bundle</Link>
              <Link href="/admin/collections" className="flex items-center gap-2 rounded-full border border-[#3D2C2E]/15 bg-[#FFF8F0] px-5 py-3 font-semibold hover:bg-[#FFD166]/20"><FolderOpen size={18} aria-hidden="true" /> Manage Collections</Link>
            </div>
          </section>

          <section aria-labelledby="top-bundles" className={`${card} p-5`}>
            <div className="mb-3 flex items-center justify-between gap-3">
              <h2 id="top-bundles" className="text-xl font-bold">Top Bundles</h2>
              <Link href="/admin/bundles" className="text-sm font-semibold text-[#E05252] hover:underline">All →</Link>
            </div>
            {topBundles.length === 0 ? (
              <p className="rounded-xl bg-[#FFF8F0] p-6 text-center text-sm text-[#3D2C2E]/70">No published bundles yet. <Link href="/admin/bundles/new" className="font-semibold text-[#E05252] hover:underline">Create one</Link></p>
            ) : (
              <ul className="space-y-1">
                {topBundles.map((b) => {
                  const st = getBundleStats(b);
                  const n = orderCount.get(b.id) ?? 0;
                  return (
                    <li key={b.id}>
                      <Link href={`/admin/bundles/${encodeURIComponent(b.id)}/edit`} className="flex items-center gap-3 rounded-xl p-2 hover:bg-[#FFD166]/15">
                        <span className="relative aspect-[4/5] w-11 shrink-0 overflow-hidden rounded-lg bg-[#FFD166]/20">
                          <Image src={b.coverUrl} alt="" fill unoptimized sizes="44px" className="object-cover" />
                        </span>
                        <span className="min-w-0 flex-1">
                          <span className="block truncate font-semibold">{b.title}</span>
                          <span className="block truncate text-xs text-[#3D2C2E]/65">{st.freeCount} Free • {st.paidCount} Paid</span>
                          <span className="block truncate text-xs text-[#3D2C2E]/65">{formatAmount(b.priceUsd, "USD")} / {formatAmount(b.priceBdt, "BDT")} · {n} {n === 1 ? "order" : "orders"}</span>
                        </span>
                      </Link>
                    </li>
                  );
                })}
              </ul>
            )}
          </section>
        </div>
      </div>
    </>
  );
}
__SN_EOF__
mkdir -p "components"
cat > "components/BookCard.jsx" <<'__SN_EOF__'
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
        {book.collections?.length > 0 && (
          <ul aria-label="Collections" className="flex flex-wrap gap-1.5">
            {book.collections.slice(0, 2).map((name) => <li key={name} className="rounded-full bg-secondary-accent/40 px-2.5 py-0.5 text-xs font-semibold">{name}</li>)}
          </ul>
        )}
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
__SN_EOF__
mkdir -p "app/admin"
cat > "app/admin/page.jsx" <<'__SN_EOF__'
import AdminOverview from "@/components/admin/AdminOverview";
import { getAdminBooks } from "@/lib/books";

export const metadata = { title: "Overview" };

export default async function AdminHomePage() {
  const { books } = await getAdminBooks();
  // Only what the overview needs goes to the browser.
  const slim = books.map((b) => ({ id: b.id, status: b.status, isFree: b.isFree, priceUsd: b.priceUsd, priceBdt: b.priceBdt }));
  return <AdminOverview books={slim} />;
}
__SN_EOF__
mkdir -p "app/admin/books"
cat > "app/admin/books/page.jsx" <<'__SN_EOF__'
import BooksManager from "@/components/admin/BooksManager";
import { getAdminBooks, getCategories, getCollections } from "@/lib/books";

export const metadata = { title: "Books" };

export default async function AdminBooksPage({ searchParams }) {
  const { q } = await searchParams;
  const initialQuery = (Array.isArray(q) ? q[0] : q)?.trim().slice(0, 80) ?? "";
  const [{ books, error }, categories, collections] = await Promise.all([getAdminBooks(), getCategories(), getCollections()]);
  // key: a new search from the top bar remounts the table with that search applied.
  return (
    <BooksManager
      key={initialQuery}
      books={books}
      categoryOptions={categories.map((c) => ({ name: c.name }))}
      collectionOptions={collections.map((c) => ({ id: c.id, title: c.title }))}
      initialQuery={initialQuery}
      loadError={error}
    />
  );
}
__SN_EOF__
mkdir -p "app/admin/books/new"
cat > "app/admin/books/new/page.jsx" <<'__SN_EOF__'
import BookBuilder from "@/components/admin/BookBuilder";
import { getCategories, getCollections } from "@/lib/books";
import { normalizeTemplate } from "@/lib/constants";

export const metadata = { title: "New book" };

export default async function NewBookPage({ searchParams }) {
  const { template } = await searchParams;
  const value = normalizeTemplate(Array.isArray(template) ? template[0] : template);
  const [categories, collections] = await Promise.all([getCategories(), getCollections()]);
  return (
    <BookBuilder
      key={value}
      initialTemplate={value}
      categoryOptions={categories.map((c) => ({ name: c.name }))}
      collectionOptions={collections.map((c) => ({ id: c.id, title: c.title }))}
    />
  );
}
__SN_EOF__
mkdir -p "app/admin/books/[id]/edit"
cat > "app/admin/books/[id]/edit/page.jsx" <<'__SN_EOF__'
import { notFound } from "next/navigation";
import BookBuilder from "@/components/admin/BookBuilder";
import { getBookWithPages, getCategories, getCollections } from "@/lib/books";

export const metadata = { title: "Edit book" };

export default async function EditBookPage({ params }) {
  const { id } = await params;
  // getBookWithPages signs private page images for the admin so thumbnails of paid pages still show.
  const [book, categories, collections] = await Promise.all([getBookWithPages(id), getCategories(), getCollections()]);
  if (!book) notFound();
  return (
    <BookBuilder
      key={book.id}
      initial={book}
      categoryOptions={categories.map((c) => ({ name: c.name }))}
      collectionOptions={collections.map((c) => ({ id: c.id, title: c.title }))}
    />
  );
}
__SN_EOF__
mkdir -p "app/admin/categories"
cat > "app/admin/categories/page.jsx" <<'__SN_EOF__'
import CategoriesManager from "@/components/admin/CategoriesManager";
import { getCategories, getCategoryCounts } from "@/lib/books";

export const metadata = { title: "Categories" };

export default async function AdminCategoriesPage() {
  const [categories, counts] = await Promise.all([getCategories(), getCategoryCounts()]);
  return <CategoriesManager categories={categories} counts={counts} />;
}
__SN_EOF__
mkdir -p "app/admin/collections"
cat > "app/admin/collections/page.jsx" <<'__SN_EOF__'
import CollectionsManager from "@/components/admin/CollectionsManager";
import { getBookOptions, getCollections } from "@/lib/books";

export const metadata = { title: "Collections" };

export default async function AdminCollectionsPage() {
  const [collections, books] = await Promise.all([getCollections(), getBookOptions()]);
  return <CollectionsManager collections={collections} books={books} />;
}
__SN_EOF__
mkdir -p "app/(main)/books"
cat > "app/(main)/books/page.jsx" <<'__SN_EOF__'
import Link from "next/link";
import BooksResults from "@/components/BooksResults";
import Notice from "@/components/Notice";
import AccessPills from "@/components/monetization/AccessPills";
import { getBooks, getCategories, getCollections } from "@/lib/books";
import { AGE_LEVELS } from "@/lib/constants";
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
  const collection = first(sp.collection);
  const filtered = Boolean(q || category || age || collection);

  const [{ books: dbBooks, error }, categoryRows, collectionRows] = await Promise.all([getBooks({ q, category, age, collection }), getCategories(), getCollections()]);
  const { books: all } = filtered ? await getBooks() : { books: dbBooks };
  // Categories from the admin's list (in its order), plus any a book still uses that isn't in the list.
  const categories = [...new Set([...categoryRows.map((c) => c.name), ...all.map((b) => b.category)])];
  // Only active collections that currently hold at least one live book are worth filtering by.
  const usedCollections = new Set(all.flatMap((b) => b.collectionLinks.map((c) => c.slug)));
  const collections = collectionRows.filter((c) => c.isActive && usedCollections.has(c.slug));
  // The mock catalog only shows in development (see lib/mock-store.js) and has no collections.
  const books = [...dbBooks, ...(SHOW_MOCK_CATALOG && !collection ? filterMockBooks({ q, category, age }) : [])].map(withMonetization);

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
        {collections.length > 0 && (
          <select name="collection" defaultValue={collection} aria-label="Collection" className={field}>
            <option value="">All collections</option>
            {collections.map((c) => <option key={c.slug} value={c.slug}>{c.title}</option>)}
          </select>
        )}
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
__SN_EOF__
mkdir -p "app/(main)/books/[id]"
cat > "app/(main)/books/[id]/page.jsx" <<'__SN_EOF__'
import Image from "next/image";
import { notFound } from "next/navigation";
import BookActions from "@/components/BookActions";
import BookPriceBadge from "@/components/monetization/BookPriceBadge";
import Link from "next/link";
import { Star } from "lucide-react";
import { getBookWithPages } from "@/lib/books";
import { AGE_LEVELS } from "@/lib/constants";

export async function generateMetadata({ params }) {
  const { id } = await params;
  return { title: (await getBookWithPages(id))?.title };
}

export default async function BookDetailsPage({ params }) {
  const { id } = await params;
  const book = await getBookWithPages(id);
  if (!book) notFound();

  return (
    <div className="mx-auto grid max-w-5xl gap-10 px-4 py-12 md:grid-cols-2">
      <div className="relative mx-auto aspect-[3/4] w-full max-w-sm overflow-hidden rounded-2xl bg-secondary-accent/20 shadow-lg">
        <Image src={book.image} alt={`Cover of ${book.title}`} fill priority unoptimized={book.image.endsWith(".svg")} sizes="(min-width: 768px) 384px, 100vw" className="object-cover" />
      </div>
      <div className="space-y-5">
        <div>
          <div className="mb-2 flex flex-wrap items-center gap-2">
            <p className="text-sm font-bold uppercase tracking-wide text-primary-accent">{book.category}</p>
            <BookPriceBadge book={book} />
          </div>
          <h1 className="text-3xl font-extrabold md:text-4xl">{book.title}</h1>
          <p className="mt-1 text-text-dark/70">by {book.author}</p>
          <p className="mt-2 flex flex-wrap items-center gap-x-4 gap-y-1 text-sm font-semibold">
            {AGE_LEVELS[book.ageLevel] && <span>Ages {AGE_LEVELS[book.ageLevel].ages}</span>}
            {book.rating != null && (
              <span className="flex items-center gap-1"><Star size={16} className="fill-secondary-accent text-secondary-accent" aria-hidden="true" />{Number(book.rating).toFixed(1)}</span>
            )}
          </p>
        </div>
        <BookActions
          key={book.id}
          id={book.id}
          title={book.title}
          monetization={{ isFree: book.isFree, priceUsd: book.priceUsd, priceBdt: book.priceBdt, previewPages: book.previewPages }}
        />
        <p className="text-lg leading-relaxed">{book.description}</p>
        {book.collectionLinks?.length > 0 && (
          <ul aria-label="Collections" className="flex flex-wrap gap-2">
            {book.collectionLinks.map((c) => (
              <li key={c.id}>
                <Link href={`/books?collection=${encodeURIComponent(c.slug)}`} className="rounded-full bg-secondary-accent/40 px-3 py-1 text-sm font-semibold hover:bg-secondary-accent/70">{c.title}</Link>
              </li>
            ))}
          </ul>
        )}
      </div>
    </div>
  );
}
__SN_EOF__
rm -f lib/book-mirror.js lib/book-actions.js components/admin/AdminPlaceholder.jsx
echo "Phase 3 applied"
