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
