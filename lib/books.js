import { createClient } from "@/lib/supabase/server";
import { isSupabaseConfigured } from "@/lib/supabase/config";
import { isAdminUser } from "@/lib/admin";
import { normalizeStatus, toBook } from "@/lib/book-model";
import { SHOW_MOCK_CATALOG, getMockBook, mockBooks, withMonetization } from "@/lib/mock-store";

// Drafts and archived books stay off the public site. Rows from before the status column count as published.
const isPublished = (row) => normalizeStatus(row.status) === "published";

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
  return { books: data.filter(isPublished).map(toBook), error: null };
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
  return { books: data.filter(isPublished).map(toBook), error: null };
}

// Returns the book with its pages, or null when the id is invalid or missing.
// Drafts and archived books are only returned to the signed-in admin (for previews and the editor).
export async function getBookWithPages(id) {
  const mockBook = getMockBook(id);
  if (mockBook) return mockBook;
  if (!isSupabaseConfigured || !/^\d+$/.test(String(id))) return null;
  const supabase = await createClient();
  const { data } = await supabase.from("books").select("*, book_pages(*)").eq("id", id).maybeSingle();
  if (!data) return null;
  if (!isPublished(data) && !isAdminUser((await supabase.auth.getUser()).data.user)) return null;
  return toBook(data);
}

// Every book for /admin/books, whatever its status. Pages are only counted here; the editor loads them.
export async function getAdminBooks() {
  if (!isSupabaseConfigured) return empty;
  const supabase = await createClient();
  const { data, error } = await supabase.from("books").select("*, book_pages(id)").order("created_at", { ascending: false });
  if (error) return { books: [], error: error.message };
  return { books: data.map(toBook), error: null };
}

// Which optional column groups exist yet, plus the collection names already in use (for the form's suggestions).
export async function getBookSchemaSupport() {
  const pricing = await hasPricingColumns();
  if (!isSupabaseConfigured) return { pricing, crud: false, collections: [] };
  const supabase = await createClient();
  const { data, error } = await supabase.from("books").select("status, title_bn, description_bn, collections");
  if (error) return { pricing, crud: false, collections: [] };
  const collections = [...new Set(data.flatMap((r) => (Array.isArray(r.collections) ? r.collections : [])))].sort((a, b) => a.localeCompare(b));
  return { pricing, crud: true, collections };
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
    return { id: m.id, title: m.title, author: m.author ?? "", image: m.image, category: m.category, isFree: m.isFree, priceUsd: m.priceUsd, priceBdt: m.priceBdt, previewPages: m.previewPages, description: "" };
  });
}
