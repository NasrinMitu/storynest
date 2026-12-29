import { DEFAULT_BUNDLE_COVER } from "@/lib/mock-store";
import { toBook } from "@/lib/book-model";

// Turns a bundles row (joined with bundle_books -> books) into the shape the bundle components use.
// Safe on the server and in the browser.

const percentSaved = (price, separate) => (separate > 0 && price < separate ? Math.round((1 - price / separate) * 100) : 0);

/** Counts and savings for a bundle, computed from its books. Prices are integer cents (USD) and whole taka (BDT). */
export function bundleStats(books, priceUsdCents) {
  const paid = books.filter((b) => !b.isFree);
  const paidSumUsdCents = paid.reduce((s, b) => s + b.priceUsdCents, 0);
  const paidSumBdt = paid.reduce((s, b) => s + b.priceBdt, 0);
  return {
    freeCount: books.length - paid.length,
    paidCount: paid.length,
    paidSumUsdCents,
    paidSumBdt,
    separatePriceUsd: paidSumUsdCents / 100,
    separatePriceBdt: paidSumBdt,
    savingsPercent: percentSaved(priceUsdCents, paidSumUsdCents),
  };
}

export function toBundle(row) {
  const books = [...(row.bundle_books ?? [])]
    .sort((a, b) => (a.sort_order ?? 0) - (b.sort_order ?? 0))
    .map((l) => l.books)
    .filter(Boolean) // a book the visitor may not see (draft / archived) simply isn't listed
    .map((r) => toBook(r));
  const priceUsdCents = row.price_usd_cents ?? 0;
  return {
    id: row.id,
    slug: row.slug,
    title: row.title,
    // The public site falls back to English when there is no Bengali text; the admin form uses the *Raw fields.
    titleBn: row.title_bn || row.title,
    descriptionBn: row.description_bn || row.description || "",
    titleBnRaw: row.title_bn ?? "",
    descriptionBnRaw: row.description_bn ?? "",
    description: row.description ?? "",
    coverUrl: row.cover_url || DEFAULT_BUNDLE_COVER,
    hasCover: Boolean(row.cover_url),
    ageLevel: row.age_level ?? 3,
    priceUsdCents,
    priceUsd: priceUsdCents / 100,
    priceBdt: Number(row.price_bdt ?? 0),
    status: row.is_published ? "published" : "draft",
    featured: Boolean(row.featured),
    createdAt: row.created_at ?? null,
    bookIds: books.map((b) => b.id),
    // getBundleBooks() in lib/mock-store.js reads these, so every existing bundle component works with real rows.
    bookSnapshots: Object.fromEntries(books.map((b) => [b.id, b])),
    stats: bundleStats(books, priceUsdCents),
    // Filled in by lib/bundles.js decorate(): what the signed-in user owns.
    isUnlocked: false,
    unlockedBookIds: [],
  };
}
