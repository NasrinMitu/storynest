// Mock monetization data and helpers (Phase 1). Pure module: safe to import from server and client code.
// The React context that stores "purchases" lives in context/MonetizationContext.jsx.

/**
 * @typedef {Object} Monetization
 * @property {boolean} isFree
 * @property {number} priceUsd
 * @property {number} priceBdt
 * @property {number} previewPages  Pages readable before the paywall.
 */

/**
 * A book as used by the UI (see lib/books.js toBook) plus the monetization fields.
 * @typedef {Object} Book
 * @property {number} id  books.id is a bigint in Supabase.
 * @property {string} title
 * @property {string} author
 * @property {string} category
 * @property {number} ageLevel
 * @property {string} description
 * @property {string} image
 * @property {boolean} isFree
 * @property {number} priceUsd
 * @property {number} priceBdt
 * @property {number} previewPages
 */

/**
 * @typedef {Object} Bundle
 * @property {string} id
 * @property {string} slug
 * @property {string} title
 * @property {string} titleBn
 * @property {string} description
 * @property {string} descriptionBn
 * @property {string} coverUrl
 * @property {number} ageLevel  1 to 5
 * @property {number} priceUsd
 * @property {number} priceBdt
 * @property {number[]} bookIds
 * @property {"published" | "draft"} status  Drafts are hidden from the public site.
 * @property {boolean} [featured]  Shown in the Home page "Story Bundles" strip. Bundles saved before this field existed count as featured.
 * @property {Record<number, Book>} [bookSnapshots]  Summaries of books picked in /admin that aren't in the mock catalog.
 */

/**
 * A mock order, shaped to map onto a future Supabase `orders` table.
 * @typedef {Object} Order
 * @property {string} id
 * @property {string} createdAt  ISO date.
 * @property {string} userEmail
 * @property {"book" | "bundle"} itemType
 * @property {string} itemId
 * @property {string} itemTitle
 * @property {"bkash" | "nagad" | "card"} gateway
 * @property {"USD" | "BDT"} currency
 * @property {number} amount
 * @property {"paid" | "pending" | "refunded"} status
 */

/** @typedef {"en" | "bn"} Lang */

export const DEFAULT_PREVIEW_PAGES = 2;

/** @type {Monetization} What an existing Supabase book gets when it has no monetization fields. */
export const DEFAULT_MONETIZATION = { isFree: true, priceUsd: 0, priceBdt: 0, previewPages: DEFAULT_PREVIEW_PAGES };

const COVER = "/images/mock/animal-stories.svg";
// Raster version for the reader, which can't optimize SVGs.
const PAGE_ART = "/images/mock/animal-stories.png";
const mockPages = (title) =>
  [
    `Once upon a time, in a quiet green meadow, ${title} began.`,
    "The sun rose slowly and the animals woke up one by one.",
    "Together they found something wonderful hiding behind the hill.",
    "And they all went home happy, just in time for bedtime. The end.",
  ].map((text) => ({ text, illustration: PAGE_ART, secondary: null }));

const mock = (id, title, author, isFree, priceUsd, priceBdt) => ({
  id,
  title,
  author,
  category: "Animals",
  ageLevel: 2,
  description: `${title}: a gentle animal tale for bedtime.`,
  image: COVER,
  isFree,
  priceUsd,
  priceBdt,
  previewPages: DEFAULT_PREVIEW_PAGES,
  coverUrl: COVER,
  rating: null,
  featured: false,
  template: "split",
  pages: mockPages(title),
});

// Ids start at 9001 so they can't collide with real rows in the books table.
/** @type {Book[]} 2 free + 4 paid */
export const mockBooks = [
  mock(9001, "Fox and the Moon", "Mira Hale", true, 0, 0),
  mock(9002, "The Sleepy Bear", "Mira Hale", true, 0, 0),
  mock(9003, "Bunny's Big Garden", "Tom Reyes", false, 2.99, 199),
  mock(9004, "Owl Learns to Share", "Tom Reyes", false, 3.49, 229),
  mock(9005, "The Brave Little Otter", "Anika Rahman", false, 3.99, 249),
  mock(9006, "Hedgehog's Winter Party", "Anika Rahman", false, 4.49, 299),
];

// Paid books: $14.96 / ৳976. Bundle at 65% of that = $9.72 / ৳634, i.e. 35% off.
/** @type {Bundle[]} */
export const mockBundles = [
  {
    id: "bundle-animal-stories",
    slug: "animal-stories",
    title: "Animal Stories",
    titleBn: "পশুপাখির গল্প",
    description: "Six cozy tales about foxes, bears, bunnies and friends. Two to start with, four to unlock.",
    descriptionBn: "শিয়াল, ভালুক, খরগোশ আর বন্ধুদের নিয়ে ছয়টি আরামদায়ক গল্প।",
    coverUrl: COVER,
    ageLevel: 2,
    priceUsd: 9.72,
    priceBdt: 634,
    bookIds: mockBooks.map((b) => b.id),
    status: "published",
    featured: true,
  },
];

export const DEFAULT_BUNDLE_COVER = COVER;

/** Bundles saved before the Featured switch existed (no value) stay featured. */
export const isBundleFeatured = (bundle) => bundle.featured !== false;

/** @type {Order[]} Sample orders for /admin/orders. */
export const mockOrders = [
  { id: "ord-1004", createdAt: "2026-12-20T14:12:00+06:00", userEmail: "nusrat@example.com", itemType: "bundle", itemId: "bundle-animal-stories", itemTitle: "Animal Stories", gateway: "bkash", currency: "BDT", amount: 634, status: "paid" },
  { id: "ord-1003", createdAt: "2026-12-19T09:40:00+06:00", userEmail: "daniel@example.com", itemType: "book", itemId: "9003", itemTitle: "Bunny's Big Garden", gateway: "card", currency: "USD", amount: 2.99, status: "paid" },
  { id: "ord-1002", createdAt: "2026-12-18T21:05:00+06:00", userEmail: "tania@example.com", itemType: "book", itemId: "9004", itemTitle: "Owl Learns to Share", gateway: "nagad", currency: "BDT", amount: 229, status: "pending" },
  { id: "ord-1001", createdAt: "2026-12-16T11:30:00+06:00", userEmail: "omar@example.com", itemType: "book", itemId: "9005", itemTitle: "The Brave Little Otter", gateway: "card", currency: "USD", amount: 3.99, status: "refunded" },
];

export const GATEWAY_LABELS = { bkash: "bKash", nagad: "Nagad", card: "Card" };

/** "$2.99" or "৳199", always with Western digits (used in admin tables). */
export const formatAmount = (amount, currency) => (currency === "BDT" ? `৳${Math.round(amount).toLocaleString("en-US")}` : `$${Number(amount).toFixed(2)}`);

const mockBooksById = new Map(mockBooks.map((b) => [b.id, b]));

/** Monetization fields for a book. Uses the book's own fields, then the mock catalog, then the free default. */
export function getBookMonetization(bookOrId) {
  const book = typeof bookOrId === "object" && bookOrId !== null ? bookOrId : { id: bookOrId };
  const source = typeof book.isFree === "boolean" ? book : (mockBooksById.get(book.id) ?? DEFAULT_MONETIZATION);
  return {
    isFree: source.isFree,
    priceUsd: source.priceUsd ?? 0,
    priceBdt: source.priceBdt ?? 0,
    previewPages: source.previewPages ?? DEFAULT_PREVIEW_PAGES,
  };
}

/** Returns the book with monetization fields filled in (existing Supabase books become free). */
export function withMonetization(book) {
  return { ...book, ...getBookMonetization(book) };
}

/** The bundle's books in order: from the mock catalog, or from the snapshot saved when the bundle was built in /admin. */
export const getBundleBooks = (bundle) => bundle.bookIds.map((id) => mockBooksById.get(id) ?? bundle.bookSnapshots?.[id]).filter(Boolean);

const BN_DIGITS = "০১২৩৪৫৬৭৮৯";
export const toBengaliDigits = (value) => String(value).replace(/\d/g, (d) => BN_DIGITS[d]);

/** English: "$2.99". Bengali: "৳১৯৯" (Bengali digits). */
export function formatPrice(priceUsd, priceBdt, lang = "en") {
  if (lang === "bn") return `৳${toBengaliDigits(Math.round(priceBdt).toLocaleString("en-US"))}`;
  return `$${Number(priceUsd).toFixed(2)}`;
}

/** Whole-number percent saved by paying `bundlePrice` instead of `separatePrice`. */
export function savingsPercent(bundlePrice, separatePrice) {
  if (!(separatePrice > 0) || bundlePrice >= separatePrice) return 0;
  return Math.round((1 - bundlePrice / separatePrice) * 100);
}

/** Counts and the dynamic saving for a bundle: bundle price vs buying its paid books one by one. */
export function getBundleStats(bundle) {
  const books = getBundleBooks(bundle);
  const paid = books.filter((b) => !b.isFree);
  return {
    freeCount: books.length - paid.length,
    paidCount: paid.length,
    separatePriceUsd: paid.reduce((s, b) => s + b.priceUsd, 0),
    separatePriceBdt: paid.reduce((s, b) => s + b.priceBdt, 0),
    savingsPercent: savingsPercent(bundle.priceUsd, paid.reduce((s, b) => s + b.priceUsd, 0)),
  };
}

/**
 * The mock catalog (ids 9001+) is shown next to real books in development.
 * In production it stays hidden unless NEXT_PUBLIC_SHOW_MOCK_CATALOG=true.
 */
export const SHOW_MOCK_CATALOG = process.env.NODE_ENV !== "production" || process.env.NEXT_PUBLIC_SHOW_MOCK_CATALOG === "true";

export const ACCESS_FILTERS = ["all", "free", "paid", "bundle"];

export const isBookInBundle = (bookId, bundles = mockBundles) => bundles.some((b) => b.bookIds.includes(Number(bookId)));

/** Does the book pass the access filter ("all" | "free" | "paid" | "bundle")? */
export function matchesAccess(book, access, bundles = mockBundles) {
  if (access === "free") return getBookMonetization(book).isFree;
  if (access === "paid") return !getBookMonetization(book).isFree;
  if (access === "bundle") return isBookInBundle(book.id, bundles);
  return true;
}

/** Mock books that match the same ?q= / category / age filters as the database query. */
export function filterMockBooks({ q = "", category = "", age = "" } = {}) {
  const term = q.trim().toLowerCase();
  return mockBooks.filter(
    (b) =>
      (!category || b.category === category) &&
      (!age || String(b.ageLevel) === String(age)) &&
      (!term || [b.title, b.author, b.category, b.description].some((v) => v.toLowerCase().includes(term))),
  );
}

/** A mock book with its pages, or null. Only used while the mock catalog is visible. */
export const getMockBook = (id) => (SHOW_MOCK_CATALOG ? (mockBooksById.get(Number(id)) ?? null) : null);

export const getBundleBySlug = (slug, bundles = mockBundles) => bundles.find((b) => b.slug === slug) ?? null;

/** The first bundle that contains the book, or null. Pass the published bundles from useMonetization(). */
export const getBundleForBook = (bookId, bundles = mockBundles) => bundles.find((b) => b.bookIds.includes(Number(bookId))) ?? null;

/** Lower-case, dash-separated slug for a bundle title. */
export const slugify = (text) => text.toLowerCase().trim().replace(/[^a-z0-9]+/g, "-").replace(/^-+|-+$/g, "") || "bundle";
