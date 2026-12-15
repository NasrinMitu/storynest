"use client";

import { useEffect, useRef, useState } from "react";
import Link from "next/link";
import { useRouter } from "next/navigation";
import { ArrowDown, ArrowUp, ImagePlus, Trash2 } from "lucide-react";
import { createClient } from "@/lib/supabase/client";
import { MEDIA_BUCKET } from "@/lib/supabase/config";
import { mediaPathFromUrl } from "@/lib/media";
import { splitStory } from "@/lib/splitStory";
import { AGE_LEVELS, CATEGORIES } from "@/lib/constants";

const MAX_BYTES = 10 * 1024 * 1024; // matches the bucket limit in schema.sql
const input = "mt-1 w-full rounded-xl border border-muted-gray/50 bg-white px-3 py-2 font-normal";
const smallButton = "inline-flex items-center gap-1 rounded-full border border-muted-gray/50 bg-white px-3 py-1.5 text-sm font-semibold hover:border-primary-accent disabled:pointer-events-none disabled:opacity-40";

let seq = 0;
const newKey = () => `page-${++seq}`;
const byName = (a, b) => a.name.localeCompare(b.name, undefined, { numeric: true });

export default function BookBuilder({ initial }) {
  const router = useRouter();
  const editing = Boolean(initial);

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
    (initial?.pages ?? []).map((p) => ({ key: newKey(), text: p.text, file: null, url: p.illustration, preview: p.illustration })),
  );
  const [splitOpen, setSplitOpen] = useState(false);
  const [story, setStory] = useState("");
  const [mode, setMode] = useState("blank");
  const [splitMessage, setSplitMessage] = useState("");
  const [error, setError] = useState("");
  const [status, setStatus] = useState("");
  const [saving, setSaving] = useState(false);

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

  const setField = (k) => (e) => setMeta((m) => ({ ...m, [k]: e.target.type === "checkbox" ? e.target.checked : e.target.value }));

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
    setPages((prev) => [...prev, ...files.map((file) => ({ key: newKey(), text: "", file, url: null, preview: preview(file) }))]);
  };

  const replaceImage = (key, fileList) => {
    const [file] = pickImages(fileList);
    if (!file) return;
    setPages((prev) =>
      prev.map((p) => {
        if (p.key !== key) return p;
        release(p.preview);
        return { ...p, file, preview: preview(file) };
      }),
    );
  };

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
      release(prev.find((p) => p.key === key)?.preview);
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
        else next.push({ key: newKey(), text, file: null, url: null, preview: null });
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
      if (!p.file && !p.url) return setError(`Page ${i + 1} needs an image.`);
      if (!p.text.trim()) return setError(`Page ${i + 1} needs some story text.`);
    }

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
      const newCount = pages.filter((p) => p.file).length + (cover.file ? 1 : 0);
      setStatus(newCount ? `Uploading ${newCount} image${newCount === 1 ? "" : "s"}…` : "Saving…");

      // All uploads run in parallel; allSettled lets us clean up the ones that did succeed if another fails.
      const results = await Promise.allSettled([
        cover.file ? upload(cover.file, "covers") : Promise.resolve(cover.url),
        ...pages.map((p) => (p.file ? upload(p.file, "pages") : Promise.resolve(p.url))),
      ]);
      const failed = results.find((r) => r.status === "rejected");
      if (failed) throw failed.reason;
      const [coverUrl, ...pageUrls] = results.map((r) => r.value);

      setStatus("Saving…");
      const { error: err } = await supabase.rpc("save_book", {
        p_book: {
          id: initial?.id ?? null,
          title,
          author,
          category,
          age_level: Number(meta.ageLevel),
          description: meta.description.trim() || null,
          cover_url: coverUrl || null,
          featured: meta.featured,
        },
        p_pages: pages.map((p, i) => ({ text: p.text.trim(), illustration_url: pageUrls[i] })),
      });
      if (err) throw new Error(err.message);

      // Saved. Delete images this edit no longer uses (best effort).
      if (editing) {
        const keep = new Set([coverUrl, ...pageUrls]);
        const stale = [initial.coverUrl, ...initial.pages.map((p) => p.illustration)]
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

  return (
    <form onSubmit={save} className="space-y-8">
      <div className="flex flex-wrap items-center justify-between gap-3">
        <h1 className="text-3xl font-bold">{editing ? "Edit book" : "New book"}</h1>
        <Link href="/admin" className="text-sm font-semibold text-primary-accent hover:underline">← Back to dashboard</Link>
      </div>

      <fieldset disabled={saving} className="grid gap-6 rounded-2xl bg-white p-6 shadow md:grid-cols-[1fr_240px]">
        <legend className="sr-only">Book details</legend>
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

      <section className="space-y-4" aria-labelledby="pages-heading">
        <div className="flex flex-wrap items-end justify-between gap-3">
          <h2 id="pages-heading" className="text-2xl font-bold">Pages <span className="text-base font-normal text-text-dark/60">({pages.length})</span></h2>
          <button type="button" onClick={() => setSplitOpen((v) => !v)} aria-expanded={splitOpen} className={smallButton}>
            {splitOpen ? "Hide" : "Paste Full Story"}
          </button>
        </div>

        {splitOpen && (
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
          <span className="font-semibold">Drop all page illustrations here, or click to choose</span>
          <span className="text-sm text-text-dark/60">New files are sorted by name (2.png before 10.png) and added at the end.</span>
          <input type="file" accept="image/*" multiple className="sr-only" onChange={(e) => { addPages(Array.from(e.target.files)); e.target.value = ""; }} />
        </label>

        <ol className="space-y-4">
          {pages.map((p, i) => (
            <li key={p.key} className="grid gap-4 rounded-2xl bg-white p-4 shadow md:grid-cols-[220px_1fr]">
              <div className="space-y-2">
                <p className="text-sm font-bold uppercase tracking-wide text-primary-accent">Page {i + 1}</p>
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
                <div className="flex flex-wrap gap-2">
                  <button type="button" className={smallButton} disabled={i === 0} onClick={() => move(i, -1)}><ArrowUp size={16} aria-hidden="true" /> Move up</button>
                  <button type="button" className={smallButton} disabled={i === pages.length - 1} onClick={() => move(i, 1)}><ArrowDown size={16} aria-hidden="true" /> Move down</button>
                  <button type="button" className={`${smallButton} text-red-600`} onClick={() => removePage(p.key)}><Trash2 size={16} aria-hidden="true" /> Remove</button>
                </div>
              </div>
            </li>
          ))}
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
