"use client";

import { useState } from "react";
import Image from "next/image";
import Link from "next/link";
import { useRouter } from "next/navigation";
import { ArrowDown, ArrowUp, ImagePlus, Plus, Trash2 } from "lucide-react";
import { useMonetization } from "@/context/MonetizationContext";
import { AGE_LEVELS } from "@/lib/constants";
import { DEFAULT_BUNDLE_COVER, formatAmount, savingsPercent, slugify } from "@/lib/mock-store";

const input = "mt-1 w-full rounded-xl border border-muted-gray/50 bg-white px-3 py-2 font-normal";
const smallButton = "inline-flex items-center gap-1 rounded-full border border-muted-gray/50 bg-white px-3 py-1.5 text-sm font-semibold hover:border-primary-accent disabled:pointer-events-none disabled:opacity-40";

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

function BundleForm({ initial, books }) {
  const router = useRouter();
  const { bundles, saveBundle } = useMonetization();
  const editing = Boolean(initial);

  const [f, setF] = useState({
    title: initial?.title ?? "",
    titleBn: initial?.titleBn ?? "",
    description: initial?.description ?? "",
    descriptionBn: initial?.descriptionBn ?? "",
    ageLevel: initial?.ageLevel ?? 2,
    status: initial?.status ?? "published",
    priceUsd: initial ? String(initial.priceUsd) : "",
    priceBdt: initial ? String(initial.priceBdt) : "",
  });
  const [cover, setCover] = useState(initial?.coverUrl ?? null);
  const [ids, setIds] = useState(initial?.bookIds ?? []);
  const [error, setError] = useState("");

  const set = (k) => (e) => setF((v) => ({ ...v, [k]: e.target.value }));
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

  const toggle = (id) => setIds((l) => (l.includes(id) ? l.filter((x) => x !== id) : [...l, id]));
  const move = (i, step) =>
    setIds((l) => {
      const j = i + step;
      if (j < 0 || j >= l.length) return l;
      const next = [...l];
      [next[i], next[j]] = [next[j], next[i]];
      return next;
    });

  const pickCover = async (e) => {
    const file = e.target.files?.[0];
    e.target.value = "";
    if (!file) return;
    try {
      setCover(await shrinkImage(file));
      setError("");
    } catch (err) {
      setError(err.message);
    }
  };

  const save = (e) => {
    e.preventDefault();
    const title = f.title.trim();
    if (!title) return setError("The English title is required.");
    if (!selected.length) return setError("Add at least one book to the bundle.");
    if (paidCount > 0 && !(usd > 0 && bdt > 0)) return setError("Enter the bundle price in both USD and BDT.");
    if (paidCount === 0 && (usd < 0 || bdt < 0)) return setError("Prices can't be negative.");

    let slug = initial?.slug;
    if (!slug) {
      const base = slugify(title);
      const taken = new Set(bundles.map((b) => b.slug));
      slug = base;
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
      status: f.status,
      bookIds: ids,
      bookSnapshots: Object.fromEntries(selected.map((b) => [b.id, b])),
    });
    router.push("/admin/bundles");
  };

  const pill = (pct) => pct > 0 && <span className="rounded-full bg-[#FF6B6B] px-2.5 py-1 text-xs font-bold text-white">{pct}% saved</span>;
  const overpriced = (price, total) => total > 0 && price > total;

  return (
    <form onSubmit={save} className="space-y-8">
      <div className="flex flex-wrap items-center justify-between gap-3">
        <h1 className="text-3xl font-bold">{editing ? "Edit bundle" : "New bundle"}</h1>
        <Link href="/admin/bundles" className="text-sm font-semibold text-primary-accent hover:underline">← Back to bundles</Link>
      </div>

      <section className="grid grid-cols-1 gap-6 rounded-2xl bg-white p-6 shadow md:grid-cols-[1fr_240px]" aria-label="Bundle details">
        <div className="grid grid-cols-1 gap-4 sm:grid-cols-2">
          <label className="text-sm font-semibold">Title (English)
            <input className={input} value={f.title} onChange={set("title")} required />
          </label>
          <label className="text-sm font-semibold">Title (বাংলা)
            <input className={input} value={f.titleBn} onChange={set("titleBn")} />
          </label>
          <label className="text-sm font-semibold">Description (English)
            <textarea className={input} rows={4} value={f.description} onChange={set("description")} />
          </label>
          <label className="text-sm font-semibold">Description (বাংলা)
            <textarea className={input} rows={4} value={f.descriptionBn} onChange={set("descriptionBn")} />
          </label>
          <label className="text-sm font-semibold">Age level
            <select className={input} value={f.ageLevel} onChange={set("ageLevel")}>
              {Object.entries(AGE_LEVELS).map(([n, l]) => <option key={n} value={n}>{n} · {l.name} (ages {l.ages})</option>)}
            </select>
          </label>
          <label className="text-sm font-semibold">Status
            <select className={input} value={f.status} onChange={set("status")}>
              <option value="published">Published</option>
              <option value="draft">Draft</option>
            </select>
          </label>
        </div>

        <div>
          <p className="text-sm font-semibold">Cover image</p>
          <label className="mt-1 flex aspect-[4/5] cursor-pointer flex-col items-center justify-center gap-2 overflow-hidden rounded-xl border-2 border-dashed border-muted-gray bg-primary-bg text-center text-sm hover:border-primary-accent">
            {cover ? (
              <Image src={cover} alt="Cover preview" width={240} height={300} unoptimized className="h-full w-full object-cover" />
            ) : (
              <>
                <ImagePlus aria-hidden="true" />
                <span className="px-3">Click to choose a cover</span>
              </>
            )}
            <input type="file" accept="image/*" className="sr-only" onChange={pickCover} />
          </label>
          {cover && <button type="button" className={`${smallButton} mt-2`} onClick={() => setCover(null)}>Use the default cover</button>}
        </div>
      </section>

      <section className="space-y-4 rounded-2xl bg-white p-6 shadow" aria-labelledby="picker-heading">
        <h2 id="picker-heading" className="text-2xl font-bold">Books</h2>
        <div className="grid grid-cols-1 gap-6 md:grid-cols-2">
          <div>
            <h3 className="mb-2 text-sm font-bold uppercase tracking-wide text-text-dark/60">Available</h3>
            <ul className="max-h-96 space-y-2 overflow-y-auto pr-1">
              {books.map((b) => {
                const on = ids.includes(b.id);
                return (
                  <li key={b.id} className="flex items-center gap-3 rounded-xl border border-muted-gray/30 p-2">
                    <div className="relative h-14 w-10 shrink-0 overflow-hidden rounded bg-secondary-accent/20">
                      <Image src={b.image} alt="" fill unoptimized={b.image.endsWith(".svg")} sizes="40px" className="object-cover" />
                    </div>
                    <div className="min-w-0 flex-1">
                      <p className="truncate font-semibold">{b.title}</p>
                      <p className="text-xs text-text-dark/60">{b.isFree ? "Free" : `${formatAmount(b.priceUsd, "USD")} / ${formatAmount(b.priceBdt, "BDT")}`}</p>
                    </div>
                    <button type="button" aria-pressed={on} aria-label={`${on ? "Remove" : "Add"} ${b.title}`} onClick={() => toggle(b.id)} className={`${smallButton} shrink-0 ${on ? "border-[#06D6A0] text-[#04785A]" : ""}`}>
                      {on ? "Added" : <><Plus size={14} aria-hidden="true" /> Add</>}
                    </button>
                  </li>
                );
              })}
              {books.length === 0 && <li className="text-sm text-text-dark/70">No books yet. Create a book first.</li>}
            </ul>
          </div>

          <div>
            <h3 className="mb-2 text-sm font-bold uppercase tracking-wide text-text-dark/60">In this bundle ({selected.length})</h3>
            <ol aria-label="Books in this bundle" className="space-y-2">
              {selected.map((b, i) => (
                <li key={b.id} className="flex flex-wrap items-center gap-2 rounded-xl bg-primary-bg p-2">
                  <span className="w-6 text-center text-sm font-bold text-primary-accent">{i + 1}</span>
                  <span className="min-w-0 flex-1 truncate font-semibold">{b.title}</span>
                  <button type="button" className={smallButton} disabled={i === 0} onClick={() => move(i, -1)} aria-label={`Move ${b.title} up`}><ArrowUp size={14} aria-hidden="true" /></button>
                  <button type="button" className={smallButton} disabled={i === selected.length - 1} onClick={() => move(i, 1)} aria-label={`Move ${b.title} down`}><ArrowDown size={14} aria-hidden="true" /></button>
                  <button type="button" className={`${smallButton} text-red-600`} onClick={() => toggle(b.id)} aria-label={`Remove ${b.title} from the bundle`}><Trash2 size={14} aria-hidden="true" /></button>
                </li>
              ))}
              {selected.length === 0 && <li className="text-sm text-text-dark/70">Nothing added yet.</li>}
            </ol>
          </div>
        </div>

        <p role="status" data-testid="bundle-summary" className="inline-block rounded-full bg-[#FFD166]/40 px-4 py-2 text-sm font-bold">
          {freeCount} Free • {paidCount} Paid • Sum of paid books: {formatAmount(sumUsd, "USD")} / {formatAmount(sumBdt, "BDT")}
        </p>
      </section>

      <section className="space-y-4 rounded-2xl bg-white p-6 shadow" aria-labelledby="price-heading">
        <h2 id="price-heading" className="text-2xl font-bold">Bundle price</h2>
        <div className="grid grid-cols-1 gap-6 sm:grid-cols-2">
          <div>
            <label className="text-sm font-semibold">Price (USD)
              <input className={input} type="number" min="0" step="0.01" inputMode="decimal" placeholder="9.72" value={f.priceUsd} onChange={set("priceUsd")} />
            </label>
            <p className="mt-2 flex min-h-7 flex-wrap items-center gap-2 text-sm" aria-live="polite">
              {pill(pctUsd)}
              {overpriced(usd, sumUsd) && <span className="font-semibold text-amber-700">Higher than buying the paid books separately ({formatAmount(sumUsd, "USD")}).</span>}
            </p>
          </div>
          <div>
            <label className="text-sm font-semibold">Price (BDT)
              <input className={input} type="number" min="0" step="1" inputMode="numeric" placeholder="634" value={f.priceBdt} onChange={set("priceBdt")} />
            </label>
            <p className="mt-2 flex min-h-7 flex-wrap items-center gap-2 text-sm" aria-live="polite">
              {pill(pctBdt)}
              {overpriced(bdt, sumBdt) && <span className="font-semibold text-amber-700">Higher than buying the paid books separately ({formatAmount(sumBdt, "BDT")}).</span>}
            </p>
          </div>
        </div>
      </section>

      {error && <p role="alert" className="rounded-xl bg-red-50 p-4 font-semibold text-red-700">{error}</p>}

      <div className="flex flex-wrap items-center gap-4">
        <button type="submit" className="rounded-full bg-primary-accent px-8 py-3 font-semibold text-white hover:bg-primary-accent-hover">
          {editing ? "Save changes" : "Create bundle"}
        </button>
        <Link href="/admin/bundles" className="font-semibold hover:underline">Cancel</Link>
      </div>
    </form>
  );
}

/** Create (no bundleId) or edit (bundleId) a bundle. */
export default function BundleBuilder({ bundleId, books }) {
  const { ready, bundles } = useMonetization();
  const existing = bundleId ? bundles.find((b) => b.id === bundleId) : null;

  if (bundleId && !existing) {
    return ready ? (
      <p className="rounded-2xl bg-white p-10 text-center shadow">
        That bundle wasn&apos;t found. <Link href="/admin/bundles" className="font-semibold text-primary-accent hover:underline">Back to bundles</Link>
      </p>
    ) : (
      <div aria-busy="true" className="min-h-60" />
    );
  }
  return <BundleForm key={existing?.id ?? "new"} initial={existing} books={books} />;
}
