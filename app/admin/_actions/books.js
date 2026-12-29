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
