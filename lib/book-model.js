import { PLACEHOLDER_COVER, normalizeTemplate } from "@/lib/constants";

// The UI says "published"; the database column (phase1_backend_schema.sql) stores the same state as "active".
export const BOOK_STATUSES = ["published", "draft", "archived"];
export const STATUS_LABELS = { published: "Active", draft: "Draft", archived: "Archived" };
// The database may store "active" (phase1_backend_schema.sql); the UI calls the same state "published".
export const toDbStatus = (s) => (s === "published" || s === "active" ? "active" : s === "draft" || s === "archived" ? s : "active");
export const normalizeStatus = (s) => (s === "active" ? "published" : BOOK_STATUSES.includes(s) ? s : "published");

// Turns a database row into the shape the UI components use. Safe on the server and in the browser.
export function toBook(row) {
  const pages = [...(row.book_pages ?? [])]
    .sort((a, b) => (a.page_number ?? 0) - (b.page_number ?? 0))
    .map((p) => ({ text: p.text ?? "", illustration: p.illustration_url, secondary: p.secondary_illustration_url ?? null }));
  // (Paid pages past the preview store a private storage path such as "paid/12/page-3-ab12cd.jpg" instead of a URL.)
  const collectionLinks = [...(row.collection_books ?? [])]
    .sort((a, b) => (a.sort_order ?? 0) - (b.sort_order ?? 0))
    .map((l) => l.collections)
    .filter(Boolean)
    .map((c) => ({ id: c.id, slug: c.slug, title: c.title, titleBn: c.title_bn ?? "", isActive: c.is_active !== false }));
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
    // Real collections come from the collection_books join; the old text[] column is only read when the join wasn't selected.
    collectionLinks,
    collectionIds: collectionLinks.map((c) => c.id),
    collections: row.collection_books
      ? collectionLinks.map((c) => c.title)
      : Array.isArray(row.collections) ? row.collections.filter((c) => typeof c === "string" && c.trim()) : [],
    createdAt: row.created_at ?? null,
    // Prices are stored as integer cents (price_usd_cents) and whole taka (price_bdt). priceUsd is in dollars for display.
    isFree: row.is_free ?? true,
    priceUsdCents: row.price_usd_cents ?? Math.round(Number(row.price_usd ?? 0) * 100),
    priceUsd: (row.price_usd_cents ?? Math.round(Number(row.price_usd ?? 0) * 100)) / 100,
    priceBdt: Number(row.price_bdt ?? 0),
    previewPages: row.preview_pages ?? 2,
    pageCount: (row.book_pages ?? []).length,
    pages,
  };
}
