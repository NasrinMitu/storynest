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
