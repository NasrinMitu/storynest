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
