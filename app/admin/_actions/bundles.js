"use server";

import { revalidatePath } from "next/cache";
import { requireAdmin } from "@/lib/auth/admin";
import { MEDIA_BUCKET } from "@/lib/supabase/config";
import { parseRef } from "@/lib/media-refs";
import { cleanSlug, slugify } from "@/lib/slug";

function refresh(slug) {
  for (const p of ["/", "/books", "/bundles", "/library", "/admin", "/admin/bundles", "/admin/books"]) revalidatePath(p);
  if (slug) revalidatePath(`/bundles/${slug}`);
}

const ids = (list) => [...new Set((Array.isArray(list) ? list : []).map(Number).filter((n) => Number.isInteger(n) && n > 0))];
const whole = (v) => {
  const n = Number(v);
  return Number.isFinite(n) && n >= 0 ? Math.round(n) : null;
};

function clean(input) {
  const s = (v, max) => (typeof v === "string" ? v.trim().slice(0, max) : "");
  const cents = whole(Number(input?.priceUsd) * 100);
  const bdt = whole(input?.priceBdt);
  const age = Number(input?.ageLevel);
  return {
    row: {
      title: s(input?.title, 120),
      title_bn: s(input?.titleBn, 120) || null,
      description: s(input?.description, 1000) || null,
      description_bn: s(input?.descriptionBn, 1000) || null,
      cover_url: typeof input?.coverUrl === "string" && input.coverUrl ? input.coverUrl : null,
      age_level: Number.isInteger(age) && age >= 1 && age <= 5 ? age : 3,
      price_usd_cents: cents ?? 0,
      price_bdt: bdt ?? 0,
      featured: input?.featured !== false,
      is_published: input?.published !== false,
    },
    badPrice: cents === null || bdt === null,
  };
}

// Replaces the books of a bundle with exactly `bookIds`, in that order (sort_order = position).
async function syncBooks(supabase, bundleId, bookIds) {
  const { data: have, error } = await supabase.from("bundle_books").select("book_id").eq("bundle_id", bundleId);
  if (error) return error.message;
  const drop = (have ?? []).map((l) => l.book_id).filter((b) => !bookIds.includes(b));
  if (drop.length) {
    const { error: e } = await supabase.from("bundle_books").delete().eq("bundle_id", bundleId).in("book_id", drop);
    if (e) return e.message;
  }
  if (bookIds.length) {
    const { error: e } = await supabase.from("bundle_books").upsert(bookIds.map((book_id, i) => ({ bundle_id: bundleId, book_id, sort_order: i })), { onConflict: "bundle_id,book_id" });
    if (e) return e.message;
  }
  return null;
}

// A cover is a public URL in storynest-media (uploaded from the browser with the admin session) or an external / starter image.
function coverProblem(url) {
  if (!url) return null;
  const r = parseRef(url);
  return r?.bucket && r.bucket !== MEDIA_BUCKET ? "Bundle covers must be public images." : null;
}

async function removeCover(supabase, url) {
  const r = parseRef(url);
  if (r?.bucket === MEDIA_BUCKET) await supabase.storage.from(MEDIA_BUCKET).remove([r.path]); // best effort
}

function validate(input, { row, badPrice }, bookIds) {
  if (!row.title) return "A title is required.";
  if (!bookIds.length) return "Add at least one book to the bundle.";
  if (badPrice) return "Prices must be zero or more.";
  return coverProblem(row.cover_url);
}

/** input: { title, titleBn, description, descriptionBn, coverUrl, ageLevel, priceUsd (dollars), priceBdt, featured, published, slug?, bookIds: [] } */
export async function createBundle(input) {
  const { supabase } = await requireAdmin();
  const parsed = clean(input);
  const bookIds = ids(input?.bookIds);
  const problem = validate(input, parsed, bookIds);
  if (problem) return { error: problem };

  const custom = cleanSlug(input?.slug);
  const base = custom || slugify(parsed.row.title, "bundle");
  for (let attempt = 0; attempt < 5; attempt++) {
    const slug = attempt === 0 ? base : `${base}-${attempt + 1}`;
    const { data, error } = await supabase.from("bundles").insert({ ...parsed.row, slug }).select("id, slug").single();
    if (error?.code === "23505") {
      if (custom) return { error: "That web address (slug) is already used by another bundle." };
      continue;
    }
    if (error) return { error: error.message };
    const syncError = await syncBooks(supabase, data.id, bookIds);
    if (syncError) {
      await supabase.from("bundles").delete().eq("id", data.id);
      return { error: syncError };
    }
    refresh(data.slug);
    return { id: data.id, slug: data.slug };
  }
  return { error: "Couldn't find a free slug. Try a different title." };
}

export async function updateBundle(id, input) {
  const { supabase } = await requireAdmin();
  if (!Number.isInteger(Number(id))) return { error: "Invalid bundle id." };
  const parsed = clean(input);
  const bookIds = ids(input?.bookIds);
  const problem = validate(input, parsed, bookIds);
  if (problem) return { error: problem };

  const { data: old } = await supabase.from("bundles").select("slug, cover_url").eq("id", id).maybeSingle();
  if (!old) return { error: "Bundle not found." };
  const slug = cleanSlug(input?.slug) || old.slug;
  const { error } = await supabase.from("bundles").update({ ...parsed.row, slug }).eq("id", id);
  if (error) return { error: error.code === "23505" ? "That web address (slug) is already used by another bundle." : error.message };
  const syncError = await syncBooks(supabase, Number(id), bookIds);
  if (syncError) return { error: syncError };
  if (old.cover_url && old.cover_url !== parsed.row.cover_url) await removeCover(supabase, old.cover_url);
  refresh(old.slug);
  refresh(slug);
  return { id: Number(id), slug };
}

/** Publishes or unpublishes (back to draft) one bundle. */
export async function toggleBundlePublished(id, published) {
  const { supabase } = await requireAdmin();
  if (!Number.isInteger(Number(id))) return { error: "Invalid bundle id." };
  const { data, error } = await supabase.from("bundles").update({ is_published: Boolean(published) }).eq("id", id).select("slug");
  if (error) return { error: error.message };
  if (!data?.length) return { error: "Not updated. Are you signed in as the admin?" };
  refresh(data[0].slug);
  return { ok: true };
}

export async function deleteBundle(id) {
  const { supabase } = await requireAdmin();
  if (!Number.isInteger(Number(id))) return { error: "Invalid bundle id." };
  const { data: old } = await supabase.from("bundles").select("slug, cover_url").eq("id", id).maybeSingle();
  const { data, error } = await supabase.from("bundles").delete().eq("id", id).select("id"); // bundle_books rows cascade
  if (error) return { error: error.code === "23503" ? "This bundle has orders, so it can't be deleted. Unpublish it instead." : error.message };
  if (!data?.length) return { error: "Not deleted. Are you signed in as the admin?" };
  if (old?.cover_url) await removeCover(supabase, old.cover_url);
  refresh(old?.slug);
  return { ok: true };
}

/** Used by the book editor: makes `bundleIds` exactly the set of bundles that list this book (appended at the end of each bundle). */
export async function setBookBundles(bookId, bundleIds) {
  const { supabase } = await requireAdmin();
  if (!Number.isInteger(Number(bookId))) return { error: "Invalid book id." };
  const want = ids(bundleIds);
  const { data: have, error } = await supabase.from("bundle_books").select("bundle_id").eq("book_id", bookId);
  if (error) return { error: error.message };
  const had = (have ?? []).map((r) => r.bundle_id);
  const drop = had.filter((b) => !want.includes(b));
  if (drop.length) {
    const { error: e } = await supabase.from("bundle_books").delete().eq("book_id", bookId).in("bundle_id", drop);
    if (e) return { error: e.message };
  }
  for (const bundleId of want.filter((b) => !had.includes(b))) {
    const { data: last } = await supabase.from("bundle_books").select("sort_order").eq("bundle_id", bundleId).order("sort_order", { ascending: false }).limit(1);
    const { error: e } = await supabase.from("bundle_books").insert({ bundle_id: bundleId, book_id: bookId, sort_order: (last?.[0]?.sort_order ?? -1) + 1 });
    if (e) return { error: e.message };
  }
  refresh();
  return { ok: true };
}
