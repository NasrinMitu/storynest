#!/usr/bin/env bash
# StoryNest Phase 5: run from the repo root. Writes whole files.
set -euo pipefail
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
import { createClient } from "@/lib/supabase/client";
import { isSupabaseConfigured } from "@/lib/supabase/config";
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
  const { publishedBundles, bundles, unlockBook, unlockBundle, addOrder } = useMonetization();
  const dialogRef = useRef(null);
  const closeRef = useRef(onClose);
  closeRef.current = onClose;
  const [done, setDone] = useState(false);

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

  const simulate = async () => {
    // Who bought it: the signed-in email when there is one.
    let userEmail = "guest";
    if (isSupabaseConfigured) {
      try {
        userEmail = (await createClient().auth.getUser()).data.user?.email ?? "guest";
      } catch {
        // Not signed in; keep "guest".
      }
    }
    if (mode === "book") unlockBook(book.id);
    else unlockBundle(bundle.id);
    addOrder({
      userEmail,
      itemType: mode,
      itemId: String(item.id),
      itemTitle,
      gateway,
      currency,
      amount,
      status: "paid",
    });
    setDone(true);
  };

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

            <button type="button" onClick={simulate} className="w-full rounded-full bg-[#FF6B6B] px-6 py-3.5 text-base font-bold leading-normal text-white transition-colors hover:bg-[#E05252]">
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
mkdir -p "components/monetization"
cat > "components/monetization/BundleDetailLoader.jsx" <<'__SN_EOF__'
"use client";

import { notFound } from "next/navigation";
import BundleDetail from "@/components/monetization/BundleDetail";
import { useMonetization } from "@/context/MonetizationContext";
import { getBundleBooks, getBundleBySlug } from "@/lib/mock-store";

/**
 * Finds the bundle for the URL. Bundles built in /admin live in this browser's localStorage, so the lookup
 * runs on the client. Seeded bundles are found immediately; others after the saved data has loaded.
 */
export default function BundleDetailLoader({ slug }) {
  const { ready, publishedBundles } = useMonetization();
  const bundle = getBundleBySlug(slug, publishedBundles);

  if (!bundle) {
    if (ready) notFound();
    return <div className="mx-auto min-h-[60vh] max-w-5xl px-4 py-16" aria-busy="true" />;
  }
  return <BundleDetail bundle={bundle} books={getBundleBooks(bundle)} />;
}
__SN_EOF__
mkdir -p "components/admin"
cat > "components/admin/BundlesAdminList.jsx" <<'__SN_EOF__'
"use client";

import Image from "next/image";
import Link from "next/link";
import { useMonetization } from "@/context/MonetizationContext";
import { formatAmount, getBundleStats } from "@/lib/mock-store";

/** Bundles table for /admin/bundles. Bundles are stored in this browser (see MonetizationContext). */
export default function BundlesAdminList() {
  const { bundles, deleteBundle } = useMonetization();

  return (
    <>
      <div className="mb-2 flex flex-wrap items-center justify-between gap-3">
        <h1 className="text-3xl font-bold">Bundles</h1>
        <Link href="/admin/bundles/new" className="rounded-full bg-primary-accent px-5 py-2.5 font-semibold text-white hover:bg-primary-accent-hover">
          + New Bundle
        </Link>
      </div>
      <p className="mb-6 text-sm text-text-dark/70">Preview data. Bundles are saved in this browser only and show on the public site right away.</p>

      {bundles.length === 0 ? (
        <p className="rounded-2xl bg-white p-10 text-center shadow">No bundles yet. Click “+ New Bundle” to create one.</p>
      ) : (
        <div className="overflow-x-auto rounded-2xl bg-white shadow">
          <table className="w-full min-w-[48rem] text-left text-sm">
            <thead className="bg-secondary-accent/30 text-xs uppercase tracking-wide">
              <tr>
                {["Cover", "Title", "Books", "Bundle price", "Status", "Actions"].map((h) => <th key={h} scope="col" className="px-4 py-3">{h}</th>)}
              </tr>
            </thead>
            <tbody className="divide-y divide-secondary-accent/30">
              {bundles.map((b) => {
                const st = getBundleStats(b);
                const published = b.status !== "draft";
                return (
                  <tr key={b.id}>
                    <td className="px-4 py-3">
                      <div className="relative h-16 w-12 overflow-hidden rounded bg-secondary-accent/20">
                        <Image src={b.coverUrl} alt="" fill unoptimized sizes="48px" className="object-cover" />
                      </div>
                    </td>
                    <td className="px-4 py-3">
                      <p className="font-semibold">{b.title}</p>
                      <p className="text-text-dark/70">{b.titleBn}</p>
                    </td>
                    <td className="whitespace-nowrap px-4 py-3">{st.freeCount} Free • {st.paidCount} Paid</td>
                    <td className="whitespace-nowrap px-4 py-3">{formatAmount(b.priceUsd, "USD")} / {formatAmount(b.priceBdt, "BDT")}</td>
                    <td className="px-4 py-3">
                      <span className={`rounded-full px-2.5 py-1 text-xs font-bold ${published ? "bg-[#06D6A0]/20 text-[#04785A]" : "bg-[#FFD166]/50 text-[#3D2C2E]"}`}>
                        {published ? "Published" : "Draft"}
                      </span>
                    </td>
                    <td className="px-4 py-3">
                      <span className="flex items-start gap-4">
                        <Link href={`/admin/bundles/${encodeURIComponent(b.id)}/edit`} className="font-semibold text-primary-accent hover:underline">Edit</Link>
                        <button
                          type="button"
                          onClick={() => window.confirm(`Delete the bundle “${b.title}”? The books inside are not deleted.`) && deleteBundle(b.id)}
                          className="font-semibold text-red-600 hover:underline"
                        >
                          Delete
                        </button>
                      </span>
                    </td>
                  </tr>
                );
              })}
            </tbody>
          </table>
        </div>
      )}
    </>
  );
}
__SN_EOF__
mkdir -p "components/admin"
cat > "components/admin/BundleBuilder.jsx" <<'__SN_EOF__'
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
__SN_EOF__
mkdir -p "components/admin"
cat > "components/admin/OrdersTable.jsx" <<'__SN_EOF__'
"use client";

import { useMonetization } from "@/context/MonetizationContext";
import { GATEWAY_LABELS, formatAmount } from "@/lib/mock-store";

const STATUS = {
  paid: { text: "Paid", cls: "bg-[#06D6A0]/20 text-[#04785A]" },
  pending: { text: "Pending", cls: "bg-[#FFD166]/50 text-[#3D2C2E]" },
  refunded: { text: "Refunded", cls: "bg-[#9CA3AF]/25 text-[#4B5563]" },
};

const date = (iso) => new Date(iso).toLocaleString("en-GB", { day: "2-digit", month: "short", year: "numeric", hour: "2-digit", minute: "2-digit" });

/** Read-only orders list. Rows come from the mock store; the shape maps onto a future Supabase `orders` table. */
export default function OrdersTable() {
  const { orders } = useMonetization();

  return (
    <>
      <div className="mb-2 flex flex-wrap items-center justify-between gap-3">
        <h1 className="text-3xl font-bold">Orders</h1>
      </div>
      <p className="mb-6 text-sm text-text-dark/70">Preview data. Orders created with “Simulate Purchase” are saved in this browser only; no real payments are taken.</p>

      {orders.length === 0 ? (
        <p className="rounded-2xl bg-white p-10 text-center shadow">No orders yet.</p>
      ) : (
        <div className="overflow-x-auto rounded-2xl bg-white shadow">
          <table className="w-full min-w-[46rem] text-left text-sm">
            <thead className="bg-secondary-accent/30 text-xs uppercase tracking-wide">
              <tr>
                {["Date", "User", "Item", "Gateway", "Amount", "Status"].map((h) => <th key={h} scope="col" className="px-4 py-3">{h}</th>)}
              </tr>
            </thead>
            <tbody className="divide-y divide-secondary-accent/30">
              {orders.map((o) => {
                const s = STATUS[o.status] ?? STATUS.pending;
                return (
                  <tr key={o.id}>
                    <td className="whitespace-nowrap px-4 py-3">{date(o.createdAt)}</td>
                    <td className="px-4 py-3">{o.userEmail}</td>
                    <td className="px-4 py-3">
                      <span className="font-semibold">{o.itemTitle}</span>
                      <span className="ml-2 text-xs uppercase tracking-wide text-text-dark/60">{o.itemType}</span>
                    </td>
                    <td className="px-4 py-3">{GATEWAY_LABELS[o.gateway] ?? o.gateway}</td>
                    <td className="whitespace-nowrap px-4 py-3 font-semibold">{formatAmount(o.amount, o.currency)}</td>
                    <td className="px-4 py-3"><span className={`rounded-full px-2.5 py-1 text-xs font-bold ${s.cls}`}>{s.text}</span></td>
                  </tr>
                );
              })}
            </tbody>
          </table>
        </div>
      )}
    </>
  );
}
__SN_EOF__
mkdir -p "app/admin/bundles"
cat > "app/admin/bundles/page.jsx" <<'__SN_EOF__'
import BundlesAdminList from "@/components/admin/BundlesAdminList";

export const metadata = { title: "Bundles" };

export default function AdminBundlesPage() {
  return <BundlesAdminList />;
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
import BundleBuilder from "@/components/admin/BundleBuilder";
import { getPickerBooks } from "@/lib/books";

export const metadata = { title: "Edit bundle" };

export default async function EditBundlePage({ params }) {
  const { id } = await params;
  return <BundleBuilder bundleId={decodeURIComponent(id)} books={await getPickerBooks()} />;
}
__SN_EOF__
mkdir -p "app/admin/orders"
cat > "app/admin/orders/page.jsx" <<'__SN_EOF__'
import OrdersTable from "@/components/admin/OrdersTable";

export const metadata = { title: "Orders" };

export default function AdminOrdersPage() {
  return <OrdersTable />;
}
__SN_EOF__
mkdir -p "supabase/migrations"
cat > "supabase/migrations/add_book_pricing.sql" <<'__SN_EOF__'
-- StoryNest: optional pricing columns for books. Run once in the Supabase SQL editor.
-- Until this is run the app still works: every book is free, and prices typed in /admin are only remembered in the admin's browser.

alter table public.books
  add column if not exists is_free       boolean       not null default true,
  add column if not exists price_usd     numeric(8, 2) not null default 0 check (price_usd >= 0),
  add column if not exists price_bdt     integer       not null default 0 check (price_bdt >= 0),
  add column if not exists preview_pages integer       not null default 2 check (preview_pages >= 0);

-- save_book now also stores the pricing fields (replaces the version from add_book_templates.sql).
create or replace function public.save_book(p_book jsonb, p_pages jsonb)
returns bigint
language plpgsql
security invoker
set search_path = public
as $$
declare
  v_id       bigint;
  v_template text    := coalesce(nullif(p_book ->> 'template', ''), 'split');
  v_free     boolean := coalesce((p_book ->> 'is_free')::boolean, true);
  v_usd      numeric := coalesce((p_book ->> 'price_usd')::numeric, 0);
  v_bdt      integer := coalesce((p_book ->> 'price_bdt')::numeric, 0)::integer;
  v_preview  integer := greatest(coalesce((p_book ->> 'preview_pages')::int, 2), 0);
begin
  if nullif(p_book ->> 'id', '') is not null then
    update public.books set
      title         = p_book ->> 'title',
      author        = p_book ->> 'author',
      category      = p_book ->> 'category',
      age_level     = coalesce((p_book ->> 'age_level')::int, 3),
      description   = p_book ->> 'description',
      cover_url     = p_book ->> 'cover_url',
      featured      = coalesce((p_book ->> 'featured')::boolean, false),
      template      = v_template,
      is_free       = v_free,
      price_usd     = v_usd,
      price_bdt     = v_bdt,
      preview_pages = v_preview
    where id = (p_book ->> 'id')::bigint
    returning id into v_id;
    if v_id is null then
      raise exception 'Book not found, or you are not allowed to edit it';
    end if;
  else
    insert into public.books (title, author, category, age_level, description, cover_url, featured, template, is_free, price_usd, price_bdt, preview_pages)
    values (
      p_book ->> 'title', p_book ->> 'author', p_book ->> 'category',
      coalesce((p_book ->> 'age_level')::int, 3), p_book ->> 'description',
      p_book ->> 'cover_url', coalesce((p_book ->> 'featured')::boolean, false), v_template,
      v_free, v_usd, v_bdt, v_preview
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
  },
];

export const DEFAULT_BUNDLE_COVER = COVER;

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
    // Checkout preview
    checkoutBook: "Unlock this story",
    checkoutBundle: "Unlock the full bundle",
    singleBook: "Single Book",
    fullBundle: "Full Bundle (Save {pct}%)",
    currencyLabel: "Currency",
    payWith: "Pay with",
    card: "Card",
    previewCheckoutNote: "Preview checkout: no real payment is charged.",
    simulatePurchase: "Simulate Purchase — {price}",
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
    checkoutBook: "এই গল্পটি আনলক করুন",
    checkoutBundle: "পুরো বান্ডেল আনলক করুন",
    singleBook: "একটি বই",
    fullBundle: "পুরো বান্ডেল (সাশ্রয় {pct}%)",
    currencyLabel: "মুদ্রা",
    payWith: "পেমেন্ট মাধ্যম",
    card: "কার্ড",
    previewCheckoutNote: "এটি প্রিভিউ চেকআউট: আসল কোনো টাকা কাটা হবে না।",
    simulatePurchase: "কেনা সিমুলেট করুন — {price}",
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
import { SHOW_MOCK_CATALOG, getBookMonetization, mockBundles, mockOrders } from "@/lib/mock-store";

const PURCHASES_KEY = "storynest-mock-purchases";
const BUNDLES_KEY = "storynest-mock-bundles";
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
const add = (l, id) => (l.includes(id) ? l : [...l, id]);
const remove = (l, id) => l.filter((x) => x !== id);

/**
 * Mock purchases, bundles built in /admin, and orders. All of it lives in localStorage, so nothing is charged
 * and nothing leaves this browser. Swap the reads and writes for Supabase calls when payments are real.
 */
export function MonetizationProvider({ children }) {
  const [unlockedBookIds, setBooks] = useState([]);
  const [unlockedBundleIds, setBundles] = useState([]);
  const [customBundles, setCustomBundles] = useState([]);
  const [deletedBundleIds, setDeletedBundleIds] = useState([]);
  const [newOrders, setNewOrders] = useState([]);
  const [ready, setReady] = useState(false);
  const [unlockRequest, setUnlockRequest] = useState(null);
  const openUnlock = useCallback((request) => setUnlockRequest(request), []);
  const closeUnlock = useCallback(() => setUnlockRequest(null), []);

  // Read after mount so server and client render the same HTML.
  useEffect(() => {
    const load = () => {
      const p = read(PURCHASES_KEY, {});
      setBooks(list(p.books));
      setBundles(list(p.bundles));
      const b = read(BUNDLES_KEY, {});
      setCustomBundles(list(b.custom));
      setDeletedBundleIds(list(b.deleted));
      setNewOrders(list(read(ORDERS_KEY, {}).orders));
    };
    load();
    setReady(true);
    const sync = (e) => {
      if ([PURCHASES_KEY, BUNDLES_KEY, ORDERS_KEY].includes(e.key)) load();
    };
    window.addEventListener("storage", sync);
    return () => window.removeEventListener("storage", sync);
  }, []);

  // Save only after the first read, so the empty initial state never overwrites saved data.
  useEffect(() => {
    if (ready) write(PURCHASES_KEY, { books: unlockedBookIds, bundles: unlockedBundleIds });
  }, [ready, unlockedBookIds, unlockedBundleIds]);
  useEffect(() => {
    if (ready) write(BUNDLES_KEY, { custom: customBundles, deleted: deletedBundleIds });
  }, [ready, customBundles, deletedBundleIds]);
  useEffect(() => {
    if (ready) write(ORDERS_KEY, { orders: newOrders });
  }, [ready, newOrders]);

  // Seed bundles (when the mock catalog is visible) with admin edits and deletions applied, then bundles created in /admin.
  const bundles = useMemo(() => {
    const seed = SHOW_MOCK_CATALOG ? mockBundles : [];
    const edited = new Map(customBundles.map((b) => [b.id, b]));
    const seedIds = new Set(seed.map((b) => b.id));
    return [
      ...seed.filter((b) => !deletedBundleIds.includes(b.id)).map((b) => edited.get(b.id) ?? b),
      ...customBundles.filter((b) => !seedIds.has(b.id)),
    ];
  }, [customBundles, deletedBundleIds]);
  const publishedBundles = useMemo(() => bundles.filter((b) => b.status !== "draft"), [bundles]);

  const orders = useMemo(
    () => [...(SHOW_MOCK_CATALOG ? mockOrders : []), ...newOrders].sort((a, b) => new Date(b.createdAt) - new Date(a.createdAt)),
    [newOrders],
  );

  // Free, unlocked on its own, or part of an unlocked bundle. Accepts a book id, or a book object that has monetization fields.
  const isBookUnlocked = useCallback(
    (bookOrId) => {
      const id = typeof bookOrId === "object" && bookOrId !== null ? bookOrId.id : bookOrId;
      if (getBookMonetization(bookOrId).isFree) return true;
      if (unlockedBookIds.includes(id)) return true;
      return bundles.some((b) => unlockedBundleIds.includes(b.id) && b.bookIds.includes(Number(id)));
    },
    [unlockedBookIds, unlockedBundleIds, bundles],
  );

  const value = useMemo(
    () => ({
      ready,
      unlockedBookIds,
      unlockedBundleIds,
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

      // Bundles: `bundles` includes drafts (for /admin), `publishedBundles` is what the public site shows.
      bundles,
      publishedBundles,
      saveBundle: (bundle) => {
        setCustomBundles((l) => [...l.filter((b) => b.id !== bundle.id), bundle]);
        setDeletedBundleIds((l) => remove(l, bundle.id));
      },
      deleteBundle: (id) => {
        setCustomBundles((l) => l.filter((b) => b.id !== id));
        setDeletedBundleIds((l) => add(l, id));
      },

      // Orders (newest first).
      orders,
      addOrder: (order) => {
        const created = { id: `ord-${Date.now()}`, createdAt: new Date().toISOString(), status: "paid", ...order };
        setNewOrders((l) => [...l, created]);
        return created;
      },

      // The checkout preview. openUnlock({ book: { id, title, priceUsd, priceBdt } }) or openUnlock({ bundleId }).
      unlockRequest,
      openUnlock,
      closeUnlock,
    }),
    [ready, unlockedBookIds, unlockedBundleIds, isBookUnlocked, bundles, publishedBundles, orders, unlockRequest, openUnlock, closeUnlock],
  );

  return <MonetizationContext.Provider value={value}>{children}</MonetizationContext.Provider>;
}

export function useMonetization() {
  const context = useContext(MonetizationContext);
  if (!context) throw new Error("useMonetization must be used inside MonetizationProvider");
  return context;
}
__SN_EOF__
mkdir -p "components/monetization"
cat > "components/monetization/StoryBundlesSection.jsx" <<'__SN_EOF__'
"use client";

import Link from "next/link";
import BundleGrid from "@/components/monetization/BundleGrid";
import { useLanguage } from "@/context/LanguageContext";
import { useMonetization } from "@/context/MonetizationContext";
import { label } from "@/lib/monetization-labels";

/** Home page strip under Featured Books (up to 3 published bundles). Renders nothing when there are none. */
export default function StoryBundlesSection() {
  const { lang } = useLanguage();
  const bundles = useMonetization().publishedBundles.slice(0, 3);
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
mkdir -p "components/monetization"
cat > "components/monetization/BundleGrid.jsx" <<'__SN_EOF__'
"use client";

import BundleCard from "@/components/monetization/BundleCard";
import { useLanguage } from "@/context/LanguageContext";
import { useMonetization } from "@/context/MonetizationContext";

/** Responsive grid of bundle cards. One or two bundles are centred instead of stretched. */
export default function BundleGrid({ bundles }) {
  const { lang } = useLanguage();
  const { isBundleUnlocked, openUnlock } = useMonetization();
  // Column count follows the number of bundles so one or two cards stay full size and centred.
  const layout =
    bundles.length === 1 ? "max-w-xs grid-cols-1" : bundles.length === 2 ? "max-w-2xl grid-cols-1 sm:grid-cols-2" : "grid-cols-1 sm:grid-cols-2 lg:grid-cols-3";

  return (
    <ul className={`mx-auto grid justify-items-center gap-6 ${layout}`}>
      {bundles.map((bundle) => (
        <li key={bundle.id} className="flex w-full justify-center">
          <BundleCard bundle={bundle} lang={lang} unlocked={isBundleUnlocked(bundle.id)} onUnlock={() => openUnlock({ bundleId: bundle.id })} href={`/bundles/${bundle.slug}`} />
        </li>
      ))}
    </ul>
  );
}
__SN_EOF__
mkdir -p "components/monetization"
cat > "components/monetization/BundlesDirectory.jsx" <<'__SN_EOF__'
"use client";

import { useState } from "react";
import { AnimatePresence, MotionConfig, motion } from "framer-motion";
import BundleCard from "@/components/monetization/BundleCard";
import { useLanguage } from "@/context/LanguageContext";
import { useMonetization } from "@/context/MonetizationContext";
import { AGE_LEVELS } from "@/lib/constants";
import { toBengaliDigits } from "@/lib/mock-store";
import { label } from "@/lib/monetization-labels";

/** Hero banner, age-level strip and animated grid for /bundles. */
export default function BundlesDirectory() {
  const { lang } = useLanguage();
  const { publishedBundles: bundles, isBundleUnlocked, openUnlock } = useMonetization();
  const [level, setLevel] = useState("all");
  const visible = bundles.filter((b) => level === "all" || b.ageLevel === level);

  const options = [
    { value: "all", text: label(lang, "allAges") },
    ...Object.entries(AGE_LEVELS).map(([n, l]) => {
      const text = l.ages.replace("-", "–");
      return { value: Number(n), text: lang === "bn" ? toBengaliDigits(text) : text };
    }),
  ];

  return (
    <MotionConfig reducedMotion="user">
      <section className="bg-[#FFF8F0] px-4 py-12 text-center md:px-12 md:py-16 lg:px-24">
        <h1 className="text-3xl font-extrabold md:text-5xl">{label(lang, "bundles")}</h1>
        <p className="mx-auto mt-3 max-w-xl text-lg text-[#3D2C2E]/80">{label(lang, "bundlesSubtitle")}</p>
      </section>

      <div className="px-4 pb-12 md:px-12 lg:px-24">
        <div role="group" aria-label={label(lang, "ageFilter")} className="no-scrollbar mb-8 flex gap-2 overflow-x-auto pb-1 md:justify-center">
          {options.map(({ value, text }) => {
            const active = level === value;
            return (
              <button
                key={value}
                type="button"
                aria-pressed={active}
                onClick={() => setLevel(value)}
                className={`shrink-0 whitespace-nowrap rounded-full border px-4 py-1.5 text-sm font-semibold leading-normal transition-colors ${
                  active ? "border-[#FF6B6B] bg-[#FF6B6B] text-white" : "border-[#3D2C2E]/15 bg-white text-[#3D2C2E] hover:bg-[#FFD166]/20"
                }`}
              >
                {text}
              </button>
            );
          })}
        </div>

        {visible.length === 0 ? (
          <p className="py-12 text-center text-lg">{label(lang, "noBundlesForAge")}</p>
        ) : (
          <motion.ul layout className="mx-auto grid max-w-5xl grid-cols-1 justify-items-center gap-6 sm:grid-cols-2 lg:grid-cols-3">
            <AnimatePresence mode="popLayout" initial={false}>
              {visible.map((bundle) => (
                <motion.li
                  key={bundle.id}
                  layout
                  initial={{ opacity: 0, scale: 0.95 }}
                  animate={{ opacity: 1, scale: 1 }}
                  exit={{ opacity: 0, scale: 0.95 }}
                  transition={{ duration: 0.25 }}
                  className="flex w-full justify-center"
                >
                  <BundleCard bundle={bundle} lang={lang} unlocked={isBundleUnlocked(bundle.id)} onUnlock={() => openUnlock({ bundleId: bundle.id })} href={`/bundles/${bundle.slug}`} />
                </motion.li>
              ))}
            </AnimatePresence>
          </motion.ul>
        )}
      </div>
    </MotionConfig>
  );
}
__SN_EOF__
mkdir -p "components/monetization"
cat > "components/monetization/BundleDetail.jsx" <<'__SN_EOF__'
"use client";

import { useEffect, useRef, useState } from "react";
import Image from "next/image";
import Link from "next/link";
import { Check } from "lucide-react";
import BundleSummaryPill from "@/components/monetization/BundleSummaryPill";
import PriceBadge from "@/components/monetization/PriceBadge";
import { useLanguage } from "@/context/LanguageContext";
import { useMonetization } from "@/context/MonetizationContext";
import { AGE_LEVELS } from "@/lib/constants";
import { formatPrice, getBundleStats, toBengaliDigits } from "@/lib/mock-store";
import { fmt, label, localizeNumber } from "@/lib/monetization-labels";

const coral = "bg-[#FF6B6B] text-white transition-colors hover:bg-[#E05252]";

/** Core conversion page: hero, unlock progress, one-click bundle unlock, the stories, and a sticky mobile bar. */
export default function BundleDetail({ bundle, books }) {
  const { lang } = useLanguage();
  const { isBookUnlocked, openUnlock } = useMonetization();
  const heroRef = useRef(null);
  const [pastHero, setPastHero] = useState(false);

  const stats = getBundleStats(bundle);
  const unlockedCount = books.filter((b) => isBookUnlocked(b)).length;
  const remaining = books.length - unlockedCount;
  const price = formatPrice(bundle.priceUsd, bundle.priceBdt, lang);
  const ages = AGE_LEVELS[bundle.ageLevel]?.ages.replace("-", "–");
  const title = lang === "bn" ? bundle.titleBn : bundle.title;
  const n = (v) => localizeNumber(v, lang);

  // The sticky bar only appears once the hero has scrolled out of view above the viewport.
  useEffect(() => {
    const el = heroRef.current;
    if (!el || typeof IntersectionObserver === "undefined") return;
    const io = new IntersectionObserver(([entry]) => setPastHero(!entry.isIntersecting && entry.boundingClientRect.top < 0));
    io.observe(el);
    return () => io.disconnect();
  }, []);

  const showBar = pastHero && remaining > 0;
  const ctaText = fmt(lang, remaining === 1 ? "unlockRemainingOne" : "unlockRemaining", { n: remaining, price });

  return (
    <div className="bg-[#FFF8F0]">
      <section ref={heroRef} className="mx-auto grid max-w-5xl grid-cols-1 gap-8 px-4 py-10 md:grid-cols-2 md:py-14 lg:gap-12">
        <div className="relative mx-auto aspect-[4/5] w-full max-w-sm overflow-hidden rounded-3xl bg-white shadow-md md:max-w-none">
          <Image src={bundle.coverUrl} alt={title} fill priority unoptimized sizes="(min-width: 768px) 50vw, 100vw" className="object-cover" />
        </div>

        <div className="flex flex-col justify-center gap-5 text-[#3D2C2E]">
          <div className="flex flex-wrap items-center gap-2">
            {ages && (
              <span className="shrink-0 whitespace-nowrap rounded-full bg-[#FFD166]/40 px-2.5 py-1 text-xs font-bold leading-normal">
                {label(lang, "agesLabel")} {lang === "bn" ? toBengaliDigits(ages) : ages}
              </span>
            )}
            <BundleSummaryPill freeCount={stats.freeCount} paidCount={stats.paidCount} savingsPercent={stats.savingsPercent} lang={lang} />
          </div>

          <h1 className="text-3xl font-extrabold leading-tight md:text-4xl">{title}</h1>
          <p className="text-lg leading-relaxed text-[#3D2C2E]/80">{lang === "bn" ? bundle.descriptionBn : bundle.description}</p>

          <div>
            <p className="mb-2 text-sm font-semibold" aria-live="polite">{fmt(lang, "storiesUnlocked", { n: unlockedCount, total: books.length })}</p>
            <div
              role="progressbar"
              aria-valuemin={0}
              aria-valuemax={books.length}
              aria-valuenow={unlockedCount}
              aria-label={fmt(lang, "storiesUnlocked", { n: unlockedCount, total: books.length })}
              className="h-3 w-full overflow-hidden rounded-full bg-[#3D2C2E]/10"
            >
              <div className="h-full rounded-full bg-[#06D6A0] transition-[width] duration-500 ease-out" style={{ width: `${(unlockedCount / books.length) * 100}%` }} />
            </div>
          </div>

          {remaining > 0 ? (
            <div className="space-y-2">
              <button type="button" onClick={() => openUnlock({ bundleId: bundle.id })} className={`w-full rounded-full px-6 py-3.5 text-base font-bold leading-normal sm:w-auto ${coral}`}>
                {ctaText}
              </button>
              <p className="text-sm text-[#3D2C2E]/70">
                <s>{fmt(lang, "separately", { price: formatPrice(stats.separatePriceUsd, stats.separatePriceBdt, lang) })}</s>
              </p>
            </div>
          ) : (
            <div className="inline-flex w-full items-center justify-center gap-2 rounded-full bg-[#06D6A0] px-6 py-3.5 text-base font-bold leading-normal text-white sm:w-auto sm:self-start">
              <Check size={20} strokeWidth={3} aria-hidden="true" />
              {label(lang, "allStoriesUnlocked")}
            </div>
          )}
        </div>
      </section>

      <section className="mx-auto max-w-5xl px-4 pb-16" aria-labelledby="bundle-books-heading">
        <h2 id="bundle-books-heading" className="mb-6 text-2xl font-bold text-[#3D2C2E]">{label(lang, "storiesInBundle")}</h2>
        <ul className="grid grid-cols-1 gap-6 sm:grid-cols-2 lg:grid-cols-3">
          {books.map((book) => {
            const unlocked = isBookUnlocked(book);
            const readHref = `/books/${book.id}/read`;
            const action = book.isFree ? label(lang, "readFree") : unlocked ? label(lang, "readNow") : label(lang, "preview");
            return (
              <li key={book.id}>
                <article className="flex h-full flex-col overflow-hidden rounded-2xl bg-white shadow-md">
                  <Link href={`/books/${book.id}`} className="relative block aspect-[3/4] bg-[#FFF8F0]">
                    <Image src={book.image} alt={`Cover of ${book.title}`} fill unoptimized={book.image.endsWith(".svg")} sizes="(min-width: 1024px) 320px, (min-width: 640px) 45vw, 100vw" className="object-cover" />
                    <PriceBadge overlay isFree={book.isFree} unlocked={unlocked} priceUsd={book.priceUsd} priceBdt={book.priceBdt} lang={lang} />
                  </Link>
                  <div className="flex flex-1 flex-col gap-3 p-4">
                    <h3 className="font-bold leading-snug">
                      <Link href={`/books/${book.id}`} className="hover:text-[#FF6B6B]">{book.title}</Link>
                    </h3>
                    <Link
                      href={readHref}
                      className={`mt-auto self-start whitespace-nowrap rounded-full px-4 py-1.5 text-sm font-semibold leading-normal transition-colors ${
                        book.isFree || unlocked ? coral : "border-2 border-[#FFD166] bg-[#FFD166]/20 text-[#3D2C2E] hover:bg-[#FFD166]/40"
                      }`}
                    >
                      {action}
                    </Link>
                  </div>
                </article>
              </li>
            );
          })}
        </ul>
      </section>

      {/* Sticky mobile bar: slides in after the hero, hides once everything is unlocked. */}
      <div
        aria-hidden={!showBar}
        inert={!showBar}
        className={`fixed inset-x-0 bottom-0 z-40 border-t border-[#3D2C2E]/10 bg-[#FFF8F0]/95 shadow-lg backdrop-blur-md transition-transform duration-300 md:hidden ${showBar ? "translate-y-0" : "translate-y-full"}`}
      >
        <div className="flex items-center justify-between gap-3 px-4 py-3">
          <div className="min-w-0">
            <p className="whitespace-nowrap text-base font-extrabold leading-tight text-[#3D2C2E]">{price}</p>
            <p className="whitespace-nowrap text-xs text-[#3D2C2E]/70">{fmt(lang, "remainingLeft", { n: remaining })}</p>
          </div>
          <button type="button" onClick={() => openUnlock({ bundleId: bundle.id })} className={`shrink-0 whitespace-nowrap rounded-full px-5 py-2.5 text-sm font-bold leading-normal ${coral}`}>
            {label(lang, "unlockAll")}
          </button>
        </div>
      </div>
    </div>
  );
}
__SN_EOF__
mkdir -p "components/monetization"
cat > "components/monetization/BundleUpsell.jsx" <<'__SN_EOF__'
"use client";

import Link from "next/link";
import { useLanguage } from "@/context/LanguageContext";
import { useMonetization } from "@/context/MonetizationContext";
import { formatPrice, getBundleForBook, getBookMonetization, getBundleStats } from "@/lib/mock-store";
import { fmt, label, localizeNumber } from "@/lib/monetization-labels";

/** "Part of the … Bundle" card with a single-book vs bundle price comparison. Renders nothing if the book isn't in a bundle. */
export default function BundleUpsell({ bookId }) {
  const { lang } = useLanguage();
  const { publishedBundles } = useMonetization();
  const bundle = getBundleForBook(bookId, publishedBundles);
  if (!bundle) return null;

  const stats = getBundleStats(bundle);
  const { priceUsd, priceBdt } = getBookMonetization({ id: bookId });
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
      {locked && <BundleUpsell bookId={id} />}
    </div>
  );
}
__SN_EOF__
mkdir -p "components"
cat > "components/BooksResults.jsx" <<'__SN_EOF__'
"use client";

import { AnimatePresence, MotionConfig, motion } from "framer-motion";
import BookCard from "@/components/BookCard";
import BooksCarousel from "@/components/BooksCarousel";
import { useAccessFilter } from "@/components/monetization/AccessPills";
import { useMonetization } from "@/context/MonetizationContext";
import { matchesAccess } from "@/lib/mock-store";

/**
 * Results area of /books. With no filters it shows the carousels; with a search, category, age or
 * access filter it shows an animated grid that re-flows smoothly when the access pill changes.
 */
export default function BooksResults({ books, filtered }) {
  const access = useAccessFilter();
  const { publishedBundles } = useMonetization();
  const visible = books.filter((b) => matchesAccess(b, access, publishedBundles));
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
import { getBundleBooks, mockBooks } from "@/lib/mock-store";
import { label, localizeNumber } from "@/lib/monetization-labels";

/** Everything the reader has unlocked: bundles, and paid books (bought one by one or through a bundle). */
export default function LibraryView() {
  const { lang } = useLanguage();
  const { ready, isBookUnlocked, isBundleUnlocked, publishedBundles, openUnlock } = useMonetization();
  const [tab, setTab] = useState("bundles");

  const bundles = publishedBundles.filter((b) => isBundleUnlocked(b.id));
  // Every paid book we know about: the mock catalog plus books inside bundles built in /admin.
  const known = new Map(mockBooks.map((b) => [b.id, b]));
  publishedBundles.forEach((b) => getBundleBooks(b).forEach((book) => known.has(book.id) || known.set(book.id, book)));
  const books = [...known.values()].filter((b) => !b.isFree && isBookUnlocked(b));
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

        <div role="tablist" aria-label={label(lang, "myLibrary")} className="no-scrollbar mb-8 flex justify-start gap-2 overflow-x-auto pb-1 sm:justify-center">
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
          {ready && (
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

export default function Reader({ book, signedIn = false }) {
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
  const locked = !isBookUnlocked(book) && total > previewPages;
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
      ? fmt(lang, "previewProgress", { n: idx + 1, total: steps.length })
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
mkdir -p "app/(main)/bundles"
cat > "app/(main)/bundles/page.jsx" <<'__SN_EOF__'
import BundlesDirectory from "@/components/monetization/BundlesDirectory";
import { SHOW_MOCK_CATALOG } from "@/lib/mock-store";

export const metadata = {
  title: "Story Bundles",
  description: "Try 2 stories free, unlock the rest together and save with StoryNest story bundles.",
  alternates: { canonical: "/bundles" },
  // Nothing to index while the mock catalog is hidden.
  ...(!SHOW_MOCK_CATALOG && { robots: { index: false, follow: true } }),
};

export default function BundlesPage() {
  return <BundlesDirectory />;
}
__SN_EOF__
mkdir -p "app/(main)"
cat > "app/(main)/page.jsx" <<'__SN_EOF__'
import HeroSection from "@/components/HeroSection";
import ExploreAgeLevels from "@/components/ExploreAgeLevels";
import BooksCarousel from "@/components/BooksCarousel";
import WhyStorynest from "@/components/WhyStorynest";
import Notice from "@/components/Notice";
import StoryBundlesSection from "@/components/monetization/StoryBundlesSection";
import { getFeaturedBooks } from "@/lib/books";

export default async function HomePage() {
  const { books, error } = await getFeaturedBooks();
  return (
    <>
      <HeroSection />
      <ExploreAgeLevels />
      {error && <Notice>Couldn&apos;t load books: {error}</Notice>}
      {books.length > 0 && <BooksCarousel title="Featured Books" books={books} />}
      <StoryBundlesSection />
      <WhyStorynest />
    </>
  );
}
__SN_EOF__
mkdir -p "app/(main)/bundles/[slug]"
cat > "app/(main)/bundles/[slug]/page.jsx" <<'__SN_EOF__'
import BundleDetailLoader from "@/components/monetization/BundleDetailLoader";
import { SHOW_MOCK_CATALOG, getBundleBySlug } from "@/lib/mock-store";

export async function generateMetadata({ params }) {
  const { slug } = await params;
  const bundle = SHOW_MOCK_CATALOG ? getBundleBySlug(slug) : null;
  if (!bundle) return { title: "Story Bundle", robots: { index: false, follow: true } };
  return { title: `${bundle.title} Bundle`, description: bundle.description, alternates: { canonical: `/bundles/${bundle.slug}` } };
}

export default async function BundlePage({ params }) {
  const { slug } = await params;
  return <BundleDetailLoader slug={slug} />;
}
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
        <UnlockModalHost />
      </MonetizationProvider>
    </LanguageProvider>
  );
}
__SN_EOF__
mkdir -p "app/(reader)"
cat > "app/(reader)/layout.jsx" <<'__SN_EOF__'
import { LanguageProvider } from "@/context/LanguageContext";
import UnlockModalHost from "@/components/monetization/UnlockModal";
import { MonetizationProvider } from "@/context/MonetizationContext";

// The reader sits outside (main), so it needs its own copies of the shared providers.
export default function ReaderLayout({ children }) {
  return (
    <LanguageProvider>
      <MonetizationProvider>
        {children}
        <UnlockModalHost />
      </MonetizationProvider>
    </LanguageProvider>
  );
}
__SN_EOF__
mkdir -p "app/admin"
cat > "app/admin/layout.jsx" <<'__SN_EOF__'
import { redirect } from "next/navigation";
import AdminNav from "@/components/admin/AdminNav";
import { MonetizationProvider } from "@/context/MonetizationContext";
import { isAdminUser } from "@/lib/admin";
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

  return (
    <MonetizationProvider>
      <div className="min-h-screen bg-primary-bg">
        <AdminNav />
        <div className="mx-auto max-w-6xl px-4 py-8">{children}</div>
      </div>
    </MonetizationProvider>
  );
}
__SN_EOF__
mkdir -p "components/admin"
cat > "components/admin/AdminNav.jsx" <<'__SN_EOF__'
"use client";

import Image from "next/image";
import Link from "next/link";
import { usePathname } from "next/navigation";
import AccountMenu from "@/components/AccountMenu";

const sections = [
  { href: "/admin", label: "Books", match: (p) => p === "/admin" || p.startsWith("/admin/books") },
  { href: "/admin/bundles", label: "Bundles", match: (p) => p.startsWith("/admin/bundles") },
  { href: "/admin/orders", label: "Orders", match: (p) => p.startsWith("/admin/orders") },
];

export default function AdminNav() {
  const pathname = usePathname();
  return (
    <header className="flex flex-wrap items-center justify-between gap-3 border-b border-secondary-accent/40 bg-[#FFF8F0] px-4 py-3 md:px-12">
      <div className="flex items-center gap-4">
        <Link href="/admin" aria-label="Admin dashboard">
          <Image src="/images/StoryNestLogo.png" alt="StoryNest" width={140} height={42} className="h-10 w-auto" />
        </Link>
        <span className="rounded-full bg-support-green/20 px-3 py-1 text-xs font-bold uppercase tracking-wide">Admin</span>
      </div>
      <nav aria-label="Admin" className="flex flex-wrap items-center gap-2 text-sm font-semibold sm:gap-4">
        {sections.map((s) => {
          const active = s.match(pathname);
          return (
            <Link
              key={s.href}
              href={s.href}
              aria-current={active ? "page" : undefined}
              className={`rounded-full px-3 py-1 ${active ? "bg-[#FF6B6B] text-white" : "hover:text-primary-accent"}`}
            >
              {s.label}
            </Link>
          );
        })}
        <Link href="/" className="hover:text-primary-accent">View site</Link>
        {/* The admin layout only renders for the signed-in admin. */}
        <AccountMenu signedIn isAdmin />
      </nav>
    </header>
  );
}
__SN_EOF__
mkdir -p "components/admin"
cat > "components/admin/BookBuilder.jsx" <<'__SN_EOF__'
"use client";

import { useEffect, useRef, useState } from "react";
import Link from "next/link";
import { useRouter } from "next/navigation";
import { ArrowDown, ArrowLeftRight, ArrowUp, ImagePlus, Lock, Trash2 } from "lucide-react";
import { createClient } from "@/lib/supabase/client";
import { MEDIA_BUCKET } from "@/lib/supabase/config";
import { mediaPathFromUrl } from "@/lib/media";
import { splitStory } from "@/lib/splitStory";
import { AGE_LEVELS, CATEGORIES, DEFAULT_TEMPLATE, TEMPLATES } from "@/lib/constants";
import TemplateCard from "./TemplateCard";

// Browsers that saved pricing before the database migration keep it here (see supabase/migrations/add_book_pricing.sql).
const PRICING_MIRROR_KEY = "storynest-mock-pricing";
const readMirror = (id) => {
  try {
    return JSON.parse(window.localStorage.getItem(PRICING_MIRROR_KEY))?.[id] ?? null;
  } catch {
    return null;
  }
};
const writeMirror = (id, value) => {
  try {
    const all = JSON.parse(window.localStorage.getItem(PRICING_MIRROR_KEY)) || {};
    window.localStorage.setItem(PRICING_MIRROR_KEY, JSON.stringify({ ...all, [id]: value }));
  } catch {
    // Storage unavailable; the price just isn't remembered locally.
  }
};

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

export default function BookBuilder({ initial, initialTemplate, pricingEnabled = false }) {
  const router = useRouter();
  const editing = Boolean(initial);

  const [template, setTemplate] = useState(initial?.template ?? initialTemplate ?? DEFAULT_TEMPLATE);
  const [meta, setMeta] = useState({
    title: initial?.title ?? "",
    author: initial?.author ?? "",
    category: initial?.category ?? CATEGORIES[0],
    ageLevel: initial?.ageLevel ?? 3,
    description: initial?.description ?? "",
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
  const [splitOpen, setSplitOpen] = useState(false);
  const [story, setStory] = useState("");
  const [mode, setMode] = useState("blank");
  const [splitMessage, setSplitMessage] = useState("");
  const [error, setError] = useState("");
  const [status, setStatus] = useState("");
  const [saving, setSaving] = useState(false);

  const isSplit = template === "split";
  const isSpread = template === "double_image";
  const unit = isSpread ? "Spread" : "Page";

  // Remember every blob: preview URL so they can be released when the page closes.
  const blobs = useRef(new Set());
  useEffect(() => {
    const set = blobs.current;
    return () => set.forEach((u) => URL.revokeObjectURL(u));
  }, []);
  // Without the pricing columns the database can't hold a price, so an edit shows what this browser last saved.
  useEffect(() => {
    if (pricingEnabled || !initial) return;
    const saved = readMirror(initial.id);
    if (saved) setPricing({ isFree: saved.isFree, priceUsd: saved.isFree ? "" : String(saved.priceUsd), priceBdt: saved.isFree ? "" : String(saved.priceBdt), previewPages: String(saved.previewPages) });
  }, [pricingEnabled, initial]);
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

  const save = async (e) => {
    e.preventDefault();
    setError("");

    const title = meta.title.trim();
    const author = meta.author.trim();
    const category = meta.category.trim();
    if (!title || !author || !category) return setError("Title, author and category are required.");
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
      setStatus(newCount ? `Uploading ${newCount} image${newCount === 1 ? "" : "s"}…` : "Saving…");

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

      setStatus("Saving…");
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
          // Extra keys are ignored until the pricing migration has been run.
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
        writeMirror(savedId, { isFree: priceFields.is_free, priceUsd: priceFields.price_usd, priceBdt: priceFields.price_bdt, previewPages: priceFields.preview_pages });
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

      router.push("/admin");
      router.refresh();
    } catch (err) {
      if (uploaded.length) await supabase.storage.from(MEDIA_BUCKET).remove(uploaded);
      setError(err.message || "Something went wrong. Nothing was saved.");
      setSaving(false);
      setStatus("");
    }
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
    <form onSubmit={save} className="space-y-8">
      <div className="flex flex-wrap items-center justify-between gap-3">
        <h1 className="text-3xl font-bold">{editing ? "Edit book" : "New book"}</h1>
        <Link href="/admin" className="text-sm font-semibold text-primary-accent hover:underline">← Back to dashboard</Link>
      </div>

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
          <label className="text-sm font-semibold sm:col-span-2">Title
            <input className={input} value={meta.title} onChange={setField("title")} required />
          </label>
          <label className="text-sm font-semibold">Author
            <input className={input} value={meta.author} onChange={setField("author")} required />
          </label>
          <label className="text-sm font-semibold">Category
            <input className={input} list="categories" value={meta.category} onChange={setField("category")} required />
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
          <label className="text-sm font-semibold sm:col-span-2">Description
            <textarea className={input} rows={4} value={meta.description} onChange={setField("description")} />
          </label>
        </div>

        <div>
          <p className="text-sm font-semibold">Cover image</p>
          <label {...dropHandlers(chooseCover)} className="mt-1 flex aspect-[3/4] cursor-pointer flex-col items-center justify-center gap-2 overflow-hidden rounded-xl border-2 border-dashed border-muted-gray bg-primary-bg text-center text-sm hover:border-primary-accent">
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

      {error && <p role="alert" className="rounded-xl bg-red-50 p-4 font-semibold text-red-700">{error}</p>}

      <div className="flex flex-wrap items-center gap-4">
        <button type="submit" disabled={saving} className="rounded-full bg-primary-accent px-8 py-3 font-semibold text-white hover:bg-primary-accent-hover disabled:opacity-60">
          {saving ? status || "Saving…" : editing ? "Save changes" : "Publish book"}
        </button>
        <Link href="/admin" className="font-semibold hover:underline">Cancel</Link>
      </div>
    </form>
  );
}
__SN_EOF__
mkdir -p "lib"
cat > "lib/books.js" <<'__SN_EOF__'
import { createClient } from "@/lib/supabase/server";
import { isSupabaseConfigured } from "@/lib/supabase/config";
import { PLACEHOLDER_COVER, normalizeTemplate } from "@/lib/constants";
import { SHOW_MOCK_CATALOG, getMockBook, mockBooks, withMonetization } from "@/lib/mock-store";

// Turns a database row into the shape the UI components use.
function toBook(row) {
  const pages = [...(row.book_pages ?? [])]
    .sort((a, b) => a.page_number - b.page_number)
    .map((p) => ({ text: p.text ?? "", illustration: p.illustration_url, secondary: p.secondary_illustration_url ?? null }));
  return {
    id: row.id,
    title: row.title,
    author: row.author,
    category: row.category,
    ageLevel: row.age_level,
    description: row.description ?? "",
    image: row.cover_url || PLACEHOLDER_COVER,
    coverUrl: row.cover_url,
    rating: row.rating,
    featured: row.featured,
    template: normalizeTemplate(row.template),
    // Pricing columns come from supabase/migrations/add_book_pricing.sql. Without them every book is free.
    isFree: row.is_free ?? true,
    priceUsd: Number(row.price_usd ?? 0),
    priceBdt: Number(row.price_bdt ?? 0),
    previewPages: row.preview_pages ?? 2,
    pages,
  };
}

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
  return { books: data.map(toBook), error: null };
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
  return { books: data.map(toBook), error: null };
}

// Returns the book with its pages, or null when the id is invalid or missing.
export async function getBookWithPages(id) {
  const mockBook = getMockBook(id);
  if (mockBook) return mockBook;
  if (!isSupabaseConfigured || !/^\d+$/.test(String(id))) return null;
  const supabase = await createClient();
  const { data } = await supabase.from("books").select("*, book_pages(*)").eq("id", id).maybeSingle();
  return data ? toBook(data) : null;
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
mkdir -p "app/admin/books/new"
cat > "app/admin/books/new/page.jsx" <<'__SN_EOF__'
import BookBuilder from "@/components/admin/BookBuilder";
import { hasPricingColumns } from "@/lib/books";
import { normalizeTemplate } from "@/lib/constants";

export const metadata = { title: "New book" };

export default async function NewBookPage({ searchParams }) {
  const { template } = await searchParams;
  const value = normalizeTemplate(Array.isArray(template) ? template[0] : template);
  return <BookBuilder key={value} initialTemplate={value} pricingEnabled={await hasPricingColumns()} />;
}
__SN_EOF__
mkdir -p "app/admin/books/[id]/edit"
cat > "app/admin/books/[id]/edit/page.jsx" <<'__SN_EOF__'
import { notFound } from "next/navigation";
import BookBuilder from "@/components/admin/BookBuilder";
import { getBookWithPages, hasPricingColumns } from "@/lib/books";

export const metadata = { title: "Edit book" };

export default async function EditBookPage({ params }) {
  const { id } = await params;
  const book = await getBookWithPages(id);
  if (!book) notFound();
  return <BookBuilder key={book.id} initial={book} pricingEnabled={await hasPricingColumns()} />;
}
__SN_EOF__
echo "Phase 5 applied: 33 files."
