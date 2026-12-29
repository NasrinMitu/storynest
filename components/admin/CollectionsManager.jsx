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
