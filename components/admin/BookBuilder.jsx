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
