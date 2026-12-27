import { PLACEHOLDER_COVER, normalizeTemplate } from "@/lib/constants";

// books.status values. Run supabase/migrations/add_book_crud_fields.sql to store them; without it every book is "published".
export const BOOK_STATUSES = ["published", "draft", "archived"];
export const STATUS_LABELS = { published: "Active", draft: "Draft", archived: "Archived" };
// The database may store "active" (phase1_backend_schema.sql); the UI calls the same state "published".
export const normalizeStatus = (s) => (s === "active" ? "published" : BOOK_STATUSES.includes(s) ? s : "published");

// Turns a database row into the shape the UI components use. Safe on the server and in the browser.
export function toBook(row) {
  const pages = [...(row.book_pages ?? [])]
    .sort((a, b) => (a.page_number ?? 0) - (b.page_number ?? 0))
    .map((p) => ({ text: p.text ?? "", illustration: p.illustration_url, secondary: p.secondary_illustration_url ?? null }));
  return {
    id: row.id,
    title: row.title,
    titleBn: row.title_bn ?? "",
    author: row.author,
    category: row.category,
    ageLevel: row.age_level,
    description: row.description ?? "",
    descriptionBn: row.description_bn ?? "",
    image: row.cover_url || PLACEHOLDER_COVER,
    coverUrl: row.cover_url,
    rating: row.rating,
    featured: row.featured,
    template: normalizeTemplate(row.template),
    status: normalizeStatus(row.status),
    collections: Array.isArray(row.collections) ? row.collections.filter((c) => typeof c === "string" && c.trim()) : [],
    createdAt: row.created_at ?? null,
    // Pricing columns come from supabase/migrations/add_book_pricing.sql. Without them every book is free.
    isFree: row.is_free ?? true,
    priceUsd: Number(row.price_usd ?? 0),
    priceBdt: Number(row.price_bdt ?? 0),
    previewPages: row.preview_pages ?? 2,
    pageCount: (row.book_pages ?? []).length,
    pages,
  };
}
