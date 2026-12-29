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
