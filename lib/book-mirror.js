// Browser-only fallback for book fields the database can't hold yet (before the SQL migrations are run).
// Pricing: supabase/migrations/add_book_pricing.sql. Status, Bengali text, collections: add_book_crud_fields.sql.
// Everything here is keyed by book id and only used when the matching columns are missing.

const PRICING_KEY = "storynest-mock-pricing";
const EXTRAS_KEY = "storynest-book-extras";

function readAll(key) {
  try {
    const v = JSON.parse(window.localStorage.getItem(key));
    return v && typeof v === "object" ? v : {};
  } catch {
    return {};
  }
}
function writeAll(key, value) {
  try {
    window.localStorage.setItem(key, JSON.stringify(value));
  } catch {
    // Storage unavailable; the values just aren't remembered locally.
  }
}

export const readAllPricing = () => readAll(PRICING_KEY);
export const readAllExtras = () => readAll(EXTRAS_KEY);
export const writePricing = (id, value) => writeAll(PRICING_KEY, { ...readAll(PRICING_KEY), [id]: value });
export const writeExtras = (id, patch) => {
  const all = readAll(EXTRAS_KEY);
  writeAll(EXTRAS_KEY, { ...all, [id]: { ...all[id], ...patch } });
};
export function clearMirror(ids) {
  for (const key of [PRICING_KEY, EXTRAS_KEY]) {
    const all = readAll(key);
    let changed = false;
    for (const id of ids) if (id in all) (delete all[id], (changed = true));
    if (changed) writeAll(key, all);
  }
}

/** Overlays the browser-only values on a book for whichever column groups are missing. Returns the same object when nothing applies. */
export function applyMirror(book, support, pricingAll, extrasAll) {
  let out = book;
  const extras = !support.crud ? extrasAll?.[book.id] : null;
  if (extras) {
    out = {
      ...out,
      ...(extras.status ? { status: extras.status } : {}),
      ...(typeof extras.titleBn === "string" ? { titleBn: extras.titleBn } : {}),
      ...(typeof extras.descriptionBn === "string" ? { descriptionBn: extras.descriptionBn } : {}),
      ...(Array.isArray(extras.collections) ? { collections: extras.collections } : {}),
    };
  }
  const price = !support.pricing ? pricingAll?.[book.id] : null;
  if (price) {
    out = { ...out, isFree: price.isFree, priceUsd: Number(price.priceUsd) || 0, priceBdt: Number(price.priceBdt) || 0, previewPages: price.previewPages ?? 2 };
  }
  return out;
}
