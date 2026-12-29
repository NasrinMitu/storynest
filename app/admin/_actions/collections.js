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
