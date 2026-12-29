import { createClient } from "@/lib/supabase/server";
import { PAID_MEDIA_BUCKET, isSupabaseConfigured } from "@/lib/supabase/config";
import { isAdminUser } from "@/lib/admin";
import { normalizeStatus, toBook } from "@/lib/book-model";
import { parseRef } from "@/lib/media-refs";
import { getMockBook } from "@/lib/mock-store";

const empty = { books: [], error: isSupabaseConfigured ? null : "Supabase isn't configured yet. Add your keys to .env.local." };
const COLLECTION_JOIN = "collection_books(sort_order, collections(id, slug, title, title_bn, is_active))";

// Only active collections are shown to visitors; the admin sees all of them (RLS also enforces this).
const withActiveCollections = (b) => ({ ...b, collections: b.collectionLinks.filter((c) => c.isActive).map((c) => c.title), collectionLinks: b.collectionLinks.filter((c) => c.isActive) });

/** Live, active books for the public site. Filters: q (text), category (name), age (1-5), collection (slug). */
export async function getBooks({ q = "", category = "", age = "", collection = "" } = {}) {
  if (!isSupabaseConfigured) return empty;
  const supabase = await createClient();
  // !inner keeps only books that belong to the chosen collection.
  const join = collection ? COLLECTION_JOIN.replace("collection_books(", "collection_books!inner(").replace("collections(", "collections!inner(") : COLLECTION_JOIN;
  let query = supabase.from("books").select(`*, ${join}`).eq("status", "active").order("created_at", { ascending: false });

  if (category) query = query.eq("category", category);
  if (collection) query = query.eq("collection_books.collections.slug", collection).eq("collection_books.collections.is_active", true);
  const ageNum = Number(age);
  if (Number.isInteger(ageNum) && ageNum >= 1 && ageNum <= 5) query = query.eq("age_level", ageNum);
  // Strip characters that have meaning inside a PostgREST filter, then match several columns.
  const term = q.replace(/[,()%*\\]/g, " ").trim();
  if (term) {
    query = query.or(["title", "author", "category", "description"].map((c) => `${c}.ilike.%${term}%`).join(","));
  }

  const { data, error } = await query;
  if (error) return { books: [], error: error.message };
  return { books: data.map((r) => withActiveCollections(toBook(r))), error: null };
}

export async function getFeaturedBooks() {
  if (!isSupabaseConfigured) return empty;
  const supabase = await createClient();
  const { data, error } = await supabase
    .from("books")
    .select(`*, ${COLLECTION_JOIN}`)
    .eq("status", "active")
    .eq("featured", true)
    .order("created_at", { ascending: false });
  if (error) return { books: [], error: error.message };
  return { books: data.map((r) => withActiveCollections(toBook(r))), error: null };
}

// Turns "paid/..." storage paths into short-lived signed URLs. Only a session that may read the paid bucket (the admin) gets them;
// for everyone else the paths are left alone and the image simply doesn't load. Returns the same pages with `illustrationRef` / `secondaryRef` kept.
async function signPaidPages(supabase, book) {
  const paths = [...new Set(book.pages.flatMap((p) => [p.illustration, p.secondary]).filter((r) => parseRef(r)?.bucket === PAID_MEDIA_BUCKET && !parseRef(r).pending))];
  const signed = new Map();
  if (paths.length) {
    const { data } = await supabase.storage.from(PAID_MEDIA_BUCKET).createSignedUrls(paths, 60 * 60);
    for (const row of data ?? []) if (row.signedUrl) signed.set(row.path, row.signedUrl);
  }
  const sign = (r) => (r && signed.has(r) ? signed.get(r) : r);
  return { ...book, pages: book.pages.map((p) => ({ ...p, illustrationRef: p.illustration, secondaryRef: p.secondary, illustration: sign(p.illustration), secondary: sign(p.secondary) })) };
}

// Returns the book with its pages, or null when the id is invalid or missing.
// Drafts and archived books are only returned to the signed-in admin (for previews and the editor).
// Row-level security already limits which pages come back to the visitor (free pages, previews, purchased books).
export async function getBookWithPages(id) {
  const mockBook = getMockBook(id);
  if (mockBook) return mockBook;
  if (!isSupabaseConfigured || !/^\d+$/.test(String(id))) return null;
  const supabase = await createClient();
  const { data } = await supabase.from("books").select(`*, book_pages(*), ${COLLECTION_JOIN}`).eq("id", id).maybeSingle();
  if (!data) return null;
  const admin = isAdminUser((await supabase.auth.getUser()).data.user);
  if (normalizeStatus(data.status) !== "published" && !admin) return null;
  let book = toBook(data);
  if (!admin) book = withActiveCollections(book);
  return admin ? signPaidPages(supabase, book) : book;
}

// Every book for /admin/books, whatever its status. Pages are only counted here; the editor loads them.
export async function getAdminBooks() {
  if (!isSupabaseConfigured) return empty;
  const supabase = await createClient();
  const { data, error } = await supabase.from("books").select(`*, book_pages(id), ${COLLECTION_JOIN}`).order("created_at", { ascending: false });
  if (error) return { books: [], error: error.message };
  return { books: data.map(toBook), error: null };
}

/** Categories for filters and the editor, in the admin's order. Falls back to [] when the table is empty or unreachable. */
export async function getCategories() {
  if (!isSupabaseConfigured) return [];
  const supabase = await createClient();
  const { data } = await supabase.from("categories").select("id, slug, name, name_bn, color, sort_order").order("sort_order").order("name");
  return (data ?? []).map((c) => ({ id: c.id, slug: c.slug, name: c.name, nameBn: c.name_bn ?? "", color: c.color, sortOrder: c.sort_order }));
}

/** Collections (all of them for the admin, active ones for visitors, by RLS), with the ids of their books in order. */
export async function getCollections() {
  if (!isSupabaseConfigured) return [];
  const supabase = await createClient();
  const { data } = await supabase
    .from("collections")
    .select("id, slug, title, title_bn, description, description_bn, cover_url, is_active, created_at, collection_books(book_id, sort_order)")
    .order("created_at", { ascending: false });
  return (data ?? []).map((c) => ({
    id: c.id,
    slug: c.slug,
    title: c.title,
    titleBn: c.title_bn ?? "",
    description: c.description ?? "",
    descriptionBn: c.description_bn ?? "",
    coverUrl: c.cover_url,
    isActive: c.is_active,
    bookIds: [...(c.collection_books ?? [])].sort((a, b) => a.sort_order - b.sort_order).map((l) => l.book_id),
  }));
}

// Books an admin can add to a bundle: every real book that isn't archived (drafts can be bundled before they go live).
export async function getPickerBooks() {
  if (!isSupabaseConfigured) return [];
  const supabase = await createClient();
  const { data } = await supabase.from("books").select("*").neq("status", "archived").order("title");
  return (data ?? []).map((r) => {
    const b = toBook(r);
    return { id: b.id, title: b.title, author: b.author ?? "", image: b.image, category: b.category, isFree: b.isFree, priceUsd: b.priceUsd, priceUsdCents: b.priceUsdCents, priceBdt: b.priceBdt, previewPages: b.previewPages, status: b.status, description: "" };
  });
}

/** Real books (any status) for the collection book picker. Light fields only. */
export async function getBookOptions() {
  if (!isSupabaseConfigured) return [];
  const supabase = await createClient();
  const { data } = await supabase.from("books").select("id, title, author, cover_url, status").order("title");
  return (data ?? []).map((b) => ({ id: b.id, title: b.title, author: b.author, image: b.cover_url, status: normalizeStatus(b.status) }));
}

/** { [categoryName]: number of books } across every status, for the categories screen. */
export async function getCategoryCounts() {
  if (!isSupabaseConfigured) return {};
  const supabase = await createClient();
  const { data } = await supabase.from("books").select("category");
  const counts = {};
  for (const r of data ?? []) if (r.category) counts[r.category] = (counts[r.category] ?? 0) + 1;
  return counts;
}
