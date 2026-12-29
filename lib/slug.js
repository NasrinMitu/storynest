/** "Bedtime Favorites!" -> "bedtime-favorites". Names with no Latin letters or digits get a short random slug. */
export function slugify(text, fallbackPrefix = "item") {
  const s = String(text ?? "").toLowerCase().normalize("NFKD").replace(/[\u0300-\u036f]/g, "").replace(/[^a-z0-9]+/g, "-").replace(/^-+|-+$/g, "").slice(0, 60).replace(/-+$/, "");
  return s || `${fallbackPrefix}-${Math.random().toString(36).slice(2, 8)}`;
}

/** Normalises a hand-typed slug; returns "" when nothing usable is left. */
export function cleanSlug(text) {
  return String(text ?? "").toLowerCase().replace(/[^a-z0-9-]+/g, "-").replace(/-{2,}/g, "-").replace(/^-+|-+$/g, "").slice(0, 60);
}
