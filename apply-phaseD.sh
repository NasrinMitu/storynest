#!/usr/bin/env bash
# StoryNest Phase D: Orders manager. Run from the repo root: bash apply-phaseD.sh
set -e
[ -f package.json ] || { echo "Run this from the repo root"; exit 1; }
mkdir -p "lib"
cat > "lib/mock-store.js" <<'__SN_EOF__'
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
 * @property {string} id  Order number, for example "SN-1042".
 * @property {string} customerEmail
 * @property {"book" | "bundle"} itemType
 * @property {string} itemId
 * @property {string} itemTitle
 * @property {{ id: number | string, title: string }[]} unlockedItems  The book(s) this order unlocks (every book in a bundle).
 * @property {"bKash / SSLCommerz" | "Moneybag" | "Paddle" | "Creem"} gateway
 * @property {string} transactionId  For example "TXN-8F92A1C4".
 * @property {"BDT" | "USD"} currency
 * @property {number} amount
 * @property {"paid" | "pending" | "failed" | "refunded"} status
 * @property {boolean} accessGranted  Whether the customer can currently read what they bought.
 * @property {string} createdAt  ISO timestamp.
 * @property {"bkash" | "nagad" | "card"} [paymentMethod]  What the buyer picked in the checkout preview.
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

export const ORDER_GATEWAYS = ["bKash / SSLCommerz", "Moneybag", "Paddle", "Creem"];
export const ORDER_STATUSES = ["pending", "paid", "failed", "refunded"];

/** The payment processor an order goes through, from what the buyer picks in the checkout preview. */
export const gatewayFor = (method, currency) => (method === "bkash" ? "bKash / SSLCommerz" : currency === "USD" ? "Paddle" : "Moneybag");

const unlocked = (...books) => books.map((b) => ({ id: b.id, title: b.title }));
const seedBook = (id) => mockBooks.find((b) => b.id === id);

/** @type {Order[]} Sample orders for /admin/orders: every status and every gateway. */
export const mockOrders = [
  { id: "SN-1048", customerEmail: "nusrat@example.com", itemType: "bundle", itemId: "bundle-animal-stories", itemTitle: "Animal Stories", unlockedItems: unlocked(...mockBooks), gateway: "bKash / SSLCommerz", transactionId: "TXN-8F92A1C4", currency: "BDT", amount: 634, status: "paid", accessGranted: true, createdAt: "2026-12-23T18:20:00+06:00" },
  { id: "SN-1047", customerEmail: "daniel@example.com", itemType: "book", itemId: "9003", itemTitle: "Bunny's Big Garden", unlockedItems: unlocked(seedBook(9003)), gateway: "Paddle", transactionId: "TXN-27D0B5E1", currency: "USD", amount: 2.99, status: "paid", accessGranted: true, createdAt: "2026-12-22T09:40:00+06:00" },
  { id: "SN-1046", customerEmail: "tania@example.com", itemType: "book", itemId: "9004", itemTitle: "Owl Learns to Share", unlockedItems: unlocked(seedBook(9004)), gateway: "Moneybag", transactionId: "TXN-C41E7A90", currency: "BDT", amount: 229, status: "pending", accessGranted: false, createdAt: "2026-12-22T21:05:00+06:00" },
  { id: "SN-1045", customerEmail: "omar@example.com", itemType: "book", itemId: "9005", itemTitle: "The Brave Little Otter", unlockedItems: unlocked(seedBook(9005)), gateway: "Creem", transactionId: "TXN-5B3D9F02", currency: "USD", amount: 3.99, status: "refunded", accessGranted: false, createdAt: "2026-12-20T11:30:00+06:00" },
  { id: "SN-1044", customerEmail: "farhana@example.com", itemType: "book", itemId: "9006", itemTitle: "Hedgehog's Winter Party", unlockedItems: unlocked(seedBook(9006)), gateway: "bKash / SSLCommerz", transactionId: "TXN-9A60E3D7", currency: "BDT", amount: 299, status: "failed", accessGranted: false, createdAt: "2026-12-19T15:52:00+06:00" },
  { id: "SN-1043", customerEmail: "liam@example.com", itemType: "bundle", itemId: "bundle-animal-stories", itemTitle: "Animal Stories", unlockedItems: unlocked(...mockBooks), gateway: "Paddle", transactionId: "TXN-D1F84B36", currency: "USD", amount: 9.72, status: "paid", accessGranted: true, createdAt: "2026-12-18T07:15:00+06:00" },
  { id: "SN-1042", customerEmail: "sadia@example.com", itemType: "book", itemId: "9005", itemTitle: "The Brave Little Otter", unlockedItems: unlocked(seedBook(9005)), gateway: "Moneybag", transactionId: "TXN-70AC2E85", currency: "BDT", amount: 249, status: "paid", accessGranted: true, createdAt: "2026-12-15T20:48:00+06:00" },
  { id: "SN-1041", customerEmail: "noah@example.com", itemType: "book", itemId: "9006", itemTitle: "Hedgehog's Winter Party", unlockedItems: unlocked(seedBook(9006)), gateway: "Creem", transactionId: "TXN-E2B71C58", currency: "USD", amount: 4.49, status: "pending", accessGranted: false, createdAt: "2026-12-12T13:05:00+06:00" },
];

/** Brings an order saved by an earlier version (userEmail, "bkash"/"nagad"/"card", ord-... ids) up to the current shape. */
export function normalizeOrder(o) {
  if (o.customerEmail && o.transactionId && o.unlockedItems) return o;
  const method = ["bkash", "nagad", "card"].includes(o.gateway) ? o.gateway : o.paymentMethod;
  const legacyGateway = ORDER_GATEWAYS.includes(o.gateway) ? o.gateway : gatewayFor(method, o.currency);
  const number = String(o.id ?? "").replace(/\D/g, "").slice(-8).padStart(8, "0");
  return {
    ...o,
    customerEmail: o.customerEmail ?? o.userEmail ?? "guest",
    gateway: legacyGateway,
    paymentMethod: method,
    transactionId: o.transactionId ?? `TXN-${number}`,
    unlockedItems: o.unlockedItems ?? (o.itemType === "book" ? [{ id: Number(o.itemId), title: o.itemTitle }] : []),
    accessGranted: o.accessGranted ?? o.status === "paid",
  };
}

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
__SN_EOF__
mkdir -p "lib"
cat > "lib/orders-csv.js" <<'__SN_EOF__'
// CSV export for /admin/orders. Pure functions, so they work in the browser and in tests.

// A cell starting with = + - @ (or a tab/CR) can run as a formula when the file is opened in Excel or Sheets.
// Prefixing a quote keeps it plain text.
const FORMULA_START = /^[=+\-@\t\r]/;

/** Quotes a value when it holds a comma, quote or line break, and doubles any quotes inside it. */
export function csvCell(value) {
  let text = value == null ? "" : String(value);
  if (typeof value === "string" && FORMULA_START.test(text)) text = `'${text}`;
  return /[",\r\n]/.test(text) ? `"${text.replace(/"/g, '""')}"` : text;
}

export const ORDER_CSV_HEADERS = ["Order #", "Customer", "Item", "Type", "Date", "Gateway", "Transaction ID", "Currency", "Amount", "Status", "Access", "Unlocked items"];

/** Rows for the given orders (already filtered and sorted), with a header row. Lines end in CRLF. */
export function ordersToCsv(orders) {
  const rows = orders.map((o) => [
    o.id,
    o.customerEmail,
    o.itemTitle,
    o.itemType,
    Number.isNaN(Date.parse(o.createdAt)) ? o.createdAt : new Date(o.createdAt).toISOString(),
    o.gateway,
    o.transactionId,
    o.currency,
    o.amount,
    o.status,
    o.accessGranted ? "Active" : "Revoked",
    (o.unlockedItems ?? []).map((i) => i.title).join("; "),
  ]);
  return [ORDER_CSV_HEADERS, ...rows].map((r) => r.map(csvCell).join(",")).join("\r\n");
}

/** Downloads the CSV in the browser (UTF-8 with a BOM so Excel shows Bengali titles correctly). */
export function downloadCsv(filename, csv) {
  const url = URL.createObjectURL(new Blob(["\uFEFF", csv], { type: "text/csv;charset=utf-8" }));
  const a = document.createElement("a");
  a.href = url;
  a.download = filename;
  document.body.appendChild(a);
  a.click();
  a.remove();
  setTimeout(() => URL.revokeObjectURL(url), 1000);
}
__SN_EOF__
mkdir -p "context"
cat > "context/MonetizationContext.jsx" <<'__SN_EOF__'
"use client";

import { createContext, useCallback, useContext, useEffect, useMemo, useState } from "react";
import { SHOW_MOCK_CATALOG, getBookMonetization, mockBundles, mockOrders, normalizeOrder } from "@/lib/mock-store";

const PURCHASES_KEY = "storynest-mock-purchases";
const BUNDLES_KEY = "storynest-mock-bundles";
const ORDERS_KEY = "storynest-mock-orders";
const MonetizationContext = createContext(null);

function read(key, fallback) {
  try {
    const saved = JSON.parse(window.localStorage.getItem(key));
    return saved && typeof saved === "object" ? { ...fallback, ...saved } : fallback;
  } catch {
    return fallback;
  }
}

function write(key, value) {
  try {
    window.localStorage.setItem(key, JSON.stringify(value));
  } catch {
    // Storage can be blocked or full; changes then last for this visit only.
  }
}

const list = (v) => (Array.isArray(v) ? v : []);
const add = (l, id) => (l.includes(id) ? l : [...l, id]);
const remove = (l, id) => l.filter((x) => x !== id);

/**
 * Mock purchases, bundles built in /admin, and orders. All of it lives in localStorage, so nothing is charged
 * and nothing leaves this browser. Swap the reads and writes for Supabase calls when payments are real.
 */
export function MonetizationProvider({ children }) {
  const [unlockedBookIds, setBooks] = useState([]);
  const [unlockedBundleIds, setBundles] = useState([]);
  const [customBundles, setCustomBundles] = useState([]);
  const [deletedBundleIds, setDeletedBundleIds] = useState([]);
  const [newOrders, setNewOrders] = useState([]);
  const [orderPatches, setOrderPatches] = useState({}); // admin changes to an order: { [id]: { status, accessGranted } }
  const [ready, setReady] = useState(false);
  const [unlockRequest, setUnlockRequest] = useState(null);
  const openUnlock = useCallback((request) => setUnlockRequest(request), []);
  const closeUnlock = useCallback(() => setUnlockRequest(null), []);

  // Read after mount so server and client render the same HTML.
  useEffect(() => {
    const load = () => {
      const p = read(PURCHASES_KEY, {});
      setBooks(list(p.books));
      setBundles(list(p.bundles));
      const b = read(BUNDLES_KEY, {});
      setCustomBundles(list(b.custom));
      setDeletedBundleIds(list(b.deleted));
      const o = read(ORDERS_KEY, {});
      setNewOrders(list(o.orders).map(normalizeOrder));
      setOrderPatches(o.patches && typeof o.patches === "object" && !Array.isArray(o.patches) ? o.patches : {});
    };
    load();
    setReady(true);
    const sync = (e) => {
      if ([PURCHASES_KEY, BUNDLES_KEY, ORDERS_KEY].includes(e.key)) load();
    };
    window.addEventListener("storage", sync);
    return () => window.removeEventListener("storage", sync);
  }, []);

  // Save only after the first read, so the empty initial state never overwrites saved data.
  useEffect(() => {
    if (ready) write(PURCHASES_KEY, { books: unlockedBookIds, bundles: unlockedBundleIds });
  }, [ready, unlockedBookIds, unlockedBundleIds]);
  useEffect(() => {
    if (ready) write(BUNDLES_KEY, { custom: customBundles, deleted: deletedBundleIds });
  }, [ready, customBundles, deletedBundleIds]);
  useEffect(() => {
    if (ready) write(ORDERS_KEY, { orders: newOrders, patches: orderPatches });
  }, [ready, newOrders, orderPatches]);

  // Seed bundles (when the mock catalog is visible) with admin edits and deletions applied, then bundles created in /admin.
  const bundles = useMemo(() => {
    const seed = SHOW_MOCK_CATALOG ? mockBundles : [];
    const edited = new Map(customBundles.map((b) => [b.id, b]));
    const seedIds = new Set(seed.map((b) => b.id));
    return [
      ...seed.filter((b) => !deletedBundleIds.includes(b.id)).map((b) => edited.get(b.id) ?? b),
      ...customBundles.filter((b) => !seedIds.has(b.id)),
    ];
  }, [customBundles, deletedBundleIds]);
  const publishedBundles = useMemo(() => bundles.filter((b) => b.status !== "draft"), [bundles]);

  const orders = useMemo(
    () =>
      [...(SHOW_MOCK_CATALOG ? mockOrders : []), ...newOrders]
        .map((o) => ({ ...o, ...orderPatches[o.id] }))
        .sort((a, b) => new Date(b.createdAt) - new Date(a.createdAt)),
    [newOrders, orderPatches],
  );

  // Free, unlocked on its own, or part of an unlocked bundle. Accepts a book id, or a book object that has monetization fields.
  const isBookUnlocked = useCallback(
    (bookOrId) => {
      const id = typeof bookOrId === "object" && bookOrId !== null ? bookOrId.id : bookOrId;
      if (getBookMonetization(bookOrId).isFree) return true;
      if (unlockedBookIds.includes(id)) return true;
      return bundles.some((b) => unlockedBundleIds.includes(b.id) && b.bookIds.includes(Number(id)));
    },
    [unlockedBookIds, unlockedBundleIds, bundles],
  );

  // Unlocks or locks what an order bought: the book itself, or the whole bundle.
  const syncAccess = useCallback((order, granted) => {
    if (order.itemType === "bundle") setBundles((l) => (granted ? add(l, order.itemId) : remove(l, order.itemId)));
    else setBooks((l) => (granted ? add(l, Number(order.itemId)) : remove(l, Number(order.itemId))));
  }, []);

  const value = useMemo(
    () => ({
      ready,
      unlockedBookIds,
      unlockedBundleIds,
      isBookUnlocked,
      isBundleUnlocked: (bundleId) => unlockedBundleIds.includes(bundleId),
      unlockBook: (id) => setBooks((l) => add(l, id)),
      lockBook: (id) => setBooks((l) => remove(l, id)),
      toggleBookUnlock: (id) => setBooks((l) => (l.includes(id) ? remove(l, id) : add(l, id))),
      // Unlocking a bundle unlocks every book in it (see isBookUnlocked); locking it takes that access away again.
      unlockBundle: (id) => setBundles((l) => add(l, id)),
      lockBundle: (id) => setBundles((l) => remove(l, id)),
      resetMockPurchases: () => {
        setBooks([]);
        setBundles([]);
      },

      // Bundles: `bundles` includes drafts (for /admin), `publishedBundles` is what the public site shows.
      bundles,
      publishedBundles,
      saveBundle: (bundle) => {
        setCustomBundles((l) => [...l.filter((b) => b.id !== bundle.id), bundle]);
        setDeletedBundleIds((l) => remove(l, bundle.id));
      },
      deleteBundle: (id) => {
        setCustomBundles((l) => l.filter((b) => b.id !== id));
        setDeletedBundleIds((l) => add(l, id));
      },

      // Orders (newest first). New orders get the next SN-#### number and a transaction id.
      orders,
      addOrder: (order) => {
        const last = orders.reduce((n, o) => Math.max(n, Number(/(\d+)$/.exec(o.id)?.[1]) || 0), 1000);
        const txn = Array.from(crypto.getRandomValues(new Uint8Array(4)), (b) => b.toString(16).padStart(2, "0")).join("").toUpperCase();
        const created = { id: `SN-${last + 1}`, transactionId: `TXN-${txn}`, createdAt: new Date().toISOString(), status: "paid", accessGranted: true, unlockedItems: [], ...order };
        setNewOrders((l) => [...l, created]);
        return created;
      },
      // Admin actions. Access is the same unlock state readers see (this browser's mock purchases).
      setOrderAccess: (order, granted) => {
        setOrderPatches((p) => ({ ...p, [order.id]: { ...p[order.id], accessGranted: granted } }));
        syncAccess(order, granted);
      },
      refundOrder: (order) => {
        setOrderPatches((p) => ({ ...p, [order.id]: { ...p[order.id], status: "refunded", accessGranted: false } }));
        syncAccess(order, false);
      },

      // The checkout preview. openUnlock({ book: { id, title, priceUsd, priceBdt } }) or openUnlock({ bundleId }).
      unlockRequest,
      openUnlock,
      closeUnlock,
    }),
    [ready, unlockedBookIds, unlockedBundleIds, isBookUnlocked, bundles, publishedBundles, orders, syncAccess, unlockRequest, openUnlock, closeUnlock],
  );

  return <MonetizationContext.Provider value={value}>{children}</MonetizationContext.Provider>;
}

export function useMonetization() {
  const context = useContext(MonetizationContext);
  if (!context) throw new Error("useMonetization must be used inside MonetizationProvider");
  return context;
}
__SN_EOF__
mkdir -p "components/monetization"
cat > "components/monetization/UnlockModal.jsx" <<'__SN_EOF__'
"use client";

import { useEffect, useMemo, useRef, useState } from "react";
import Link from "next/link";
import { AnimatePresence, motion, useReducedMotion } from "framer-motion";
import { Check, X } from "lucide-react";
import { useLanguage } from "@/context/LanguageContext";
import { useMonetization } from "@/context/MonetizationContext";
import { gatewayFor, getBundleBooks, getBundleForBook, getBundleStats } from "@/lib/mock-store";
import { createClient } from "@/lib/supabase/client";
import { isSupabaseConfigured } from "@/lib/supabase/config";
import { fmt, label, localizeNumber } from "@/lib/monetization-labels";

const GATEWAYS = { BDT: ["bkash", "nagad", "card"], USD: ["card"] };
const gatewayText = (lang, g) => (g === "bkash" ? "bKash" : g === "nagad" ? "Nagad" : label(lang, "card"));
const CONFETTI = ["#FF6B6B", "#FFD166", "#06D6A0", "#FFF8F0", "#E05252"];

function Pill({ active, onClick, children }) {
  return (
    <button
      type="button"
      aria-pressed={active}
      onClick={onClick}
      className={`shrink-0 whitespace-nowrap rounded-full border px-4 py-1.5 text-sm font-semibold leading-normal transition-colors ${
        active ? "border-[#FF6B6B] bg-[#FF6B6B] text-white" : "border-[#3D2C2E]/15 bg-white text-[#3D2C2E] hover:bg-[#FFD166]/20"
      }`}
    >
      {children}
    </button>
  );
}

function Confetti() {
  const pieces = useMemo(() => Array.from({ length: 26 }, (_, i) => ({ i, x: (i * 37) % 100, delay: (i % 7) * 0.05, size: 6 + (i % 4) * 2, color: CONFETTI[i % CONFETTI.length], rot: (i * 53) % 360 })), []);
  return (
    <div aria-hidden="true" className="pointer-events-none absolute inset-0 overflow-hidden">
      {pieces.map((p) => (
        <motion.span
          key={p.i}
          className="absolute top-0 rounded-sm"
          style={{ left: `${p.x}%`, width: p.size, height: p.size * 1.6, background: p.color }}
          initial={{ y: -20, opacity: 1, rotate: 0 }}
          animate={{ y: 360, opacity: 0, rotate: p.rot + 360 }}
          transition={{ duration: 1.6, delay: p.delay, ease: "easeIn" }}
        />
      ))}
    </div>
  );
}

/** The dialog itself. Mounted only while a request is open, so state resets every time. */
function UnlockDialog({ request, onClose }) {
  const { lang } = useLanguage();
  const reduceMotion = useReducedMotion();
  const { publishedBundles, bundles, unlockBook, unlockBundle, addOrder } = useMonetization();
  const dialogRef = useRef(null);
  const closeRef = useRef(onClose);
  closeRef.current = onClose;
  const [done, setDone] = useState(false);

  const book = request.book ?? null;
  const bundle = request.bundleId ? bundles.find((b) => b.id === request.bundleId) : getBundleForBook(book.id, publishedBundles);
  const stats = bundle ? getBundleStats(bundle) : null;
  const canToggle = Boolean(book && bundle);
  const [mode, setMode] = useState(book ? "book" : "bundle");
  const [currency, setCurrency] = useState(lang === "bn" ? "BDT" : "USD");
  const [gateway, setGateway] = useState(lang === "bn" ? "bkash" : "card");

  const pickCurrency = (c) => {
    setCurrency(c);
    if (!GATEWAYS[c].includes(gateway)) setGateway(GATEWAYS[c][0]);
  };

  const item = mode === "book" ? book : bundle;
  const itemTitle = mode === "book" ? book?.title : bundle?.title;
  const amount = currency === "BDT" ? item.priceBdt : item.priceUsd;
  const priceText = currency === "BDT" ? `৳${localizeNumber(Math.round(amount), lang)}` : `$${Number(amount).toFixed(2)}`;
  const readHref = mode === "book" ? `/books/${book.id}/read` : (() => {
    const first = getBundleBooks(bundle).find((b) => !b.isFree) ?? getBundleBooks(bundle)[0];
    return first ? `/books/${first.id}/read` : "/library";
  })();

  // Escape closes. Arrow keys are swallowed so the reader underneath doesn't turn pages. Focus stays inside the dialog.
  useEffect(() => {
    const opener = document.activeElement;
    const onKey = (e) => {
      if (e.key === "Escape") {
        e.stopPropagation();
        e.preventDefault();
        closeRef.current();
      } else if (e.key === "ArrowLeft" || e.key === "ArrowRight") {
        e.stopPropagation();
      } else if (e.key === "Tab") {
        const nodes = [...(dialogRef.current?.querySelectorAll("button:not(:disabled), a[href]") ?? [])];
        if (!nodes.length) return;
        const first = nodes[0];
        const last = nodes[nodes.length - 1];
        if (e.shiftKey && document.activeElement === first) {
          e.preventDefault();
          last.focus();
        } else if (!e.shiftKey && document.activeElement === last) {
          e.preventDefault();
          first.focus();
        }
      }
    };
    document.addEventListener("keydown", onKey, true);
    const overflow = document.body.style.overflow;
    document.body.style.overflow = "hidden";
    dialogRef.current?.querySelector("[data-autofocus]")?.focus();
    return () => {
      document.removeEventListener("keydown", onKey, true);
      document.body.style.overflow = overflow;
      opener?.focus?.();
    };
  }, []);

  // After the purchase, move focus to "Start Reading".
  useEffect(() => {
    if (done) dialogRef.current?.querySelector("[data-autofocus]")?.focus();
  }, [done]);

  const simulate = async () => {
    // Who bought it: the signed-in email when there is one.
    let userEmail = "guest";
    if (isSupabaseConfigured) {
      try {
        userEmail = (await createClient().auth.getUser()).data.user?.email ?? "guest";
      } catch {
        // Not signed in; keep "guest".
      }
    }
    if (mode === "book") unlockBook(book.id);
    else unlockBundle(bundle.id);
    addOrder({
      customerEmail: userEmail,
      itemType: mode,
      itemId: String(item.id),
      itemTitle,
      unlockedItems: mode === "book" ? [{ id: book.id, title: book.title }] : getBundleBooks(bundle).map((b) => ({ id: b.id, title: b.title })),
      gateway: gatewayFor(gateway, currency), // the processor behind what the buyer picked
      paymentMethod: gateway,
      currency,
      amount,
      status: "paid",
      accessGranted: true,
    });
    setDone(true);
  };

  const closeOnly = (e) => e.stopPropagation();

  return (
    <motion.div
      className="fixed inset-0 z-[100] flex items-end justify-center bg-[#3D2C2E]/50 p-4 backdrop-blur-sm sm:items-center"
      initial={{ opacity: 0 }}
      animate={{ opacity: 1 }}
      exit={{ opacity: 0 }}
      transition={{ duration: reduceMotion ? 0 : 0.2 }}
      onClick={(e) => {
        e.stopPropagation();
        onClose();
      }}
    >
      <motion.div
        ref={dialogRef}
        role="dialog"
        aria-modal="true"
        aria-labelledby="unlock-title"
        onClick={closeOnly}
        initial={{ opacity: 0, y: reduceMotion ? 0 : 24, scale: reduceMotion ? 1 : 0.97 }}
        animate={{ opacity: 1, y: 0, scale: 1 }}
        exit={{ opacity: 0, y: reduceMotion ? 0 : 24, scale: reduceMotion ? 1 : 0.97 }}
        transition={{ duration: reduceMotion ? 0 : 0.25, ease: "easeOut" }}
        className="relative max-h-[92vh] w-full max-w-md overflow-y-auto rounded-3xl border border-[#3D2C2E]/10 bg-[#FFF8F0] p-6 text-[#3D2C2E] shadow-2xl"
      >
        <button type="button" onClick={onClose} aria-label={label(lang, "close")} className="absolute right-4 top-4 z-10 flex h-9 w-9 items-center justify-center rounded-full border border-[#3D2C2E]/15 bg-white hover:bg-[#FFD166]/20">
          <X size={18} aria-hidden="true" />
        </button>

        {done ? (
          <div className="relative flex flex-col items-center gap-4 px-2 py-6 text-center">
            {!reduceMotion && <Confetti />}
            <motion.span
              initial={{ scale: reduceMotion ? 1 : 0.3, opacity: 0 }}
              animate={{ scale: 1, opacity: 1 }}
              transition={{ type: "spring", stiffness: 300, damping: 18 }}
              className="flex h-20 w-20 items-center justify-center rounded-full bg-[#06D6A0] text-white"
            >
              <Check size={44} strokeWidth={3} aria-hidden="true" />
            </motion.span>
            <h2 id="unlock-title" role="status" className="text-2xl font-extrabold">{label(lang, mode === "book" ? "purchaseDone" : "purchaseDoneBundle")}</h2>
            <p className="font-semibold">{itemTitle}</p>
            <div className="flex w-full flex-col gap-3 pt-2">
              <Link data-autofocus href={readHref} onClick={onClose} className="rounded-full bg-[#FF6B6B] px-6 py-3 font-bold leading-normal text-white transition-colors hover:bg-[#E05252]">
                {label(lang, "startReading")}
              </Link>
              <Link href="/library" onClick={onClose} className="rounded-full border-2 border-[#FFD166] bg-[#FFD166]/20 px-6 py-2.5 font-bold leading-normal transition-colors hover:bg-[#FFD166]/40">
                {label(lang, "goToLibrary")}
              </Link>
            </div>
          </div>
        ) : (
          <div className="space-y-5">
            <div className="pr-10">
              <h2 id="unlock-title" className="text-2xl font-extrabold leading-snug">{label(lang, mode === "book" ? "checkoutBook" : "checkoutBundle")}</h2>
              <p className="mt-1 font-semibold">{itemTitle}</p>
              {mode === "bundle" && <p className="text-sm text-[#3D2C2E]/70">{fmt(lang, "includesStories", { n: getBundleBooks(bundle).length })}</p>}
            </div>

            {canToggle && (
              <div role="group" aria-label={label(lang, "checkoutBook")} className="grid grid-cols-2 gap-1 rounded-full border border-[#3D2C2E]/15 bg-white p-1">
                {[["book", label(lang, "singleBook")], ["bundle", fmt(lang, "fullBundle", { pct: stats.savingsPercent })]].map(([value, text]) => (
                  <button
                    key={value}
                    type="button"
                    data-autofocus={value === mode ? "" : undefined}
                    aria-pressed={mode === value}
                    onClick={() => setMode(value)}
                    className={`rounded-full px-3 py-2 text-sm font-semibold leading-tight transition-colors ${mode === value ? "bg-[#FF6B6B] text-white" : "hover:bg-[#FFD166]/20"}`}
                  >
                    {text}
                  </button>
                ))}
              </div>
            )}

            <div>
              <p className="mb-2 text-sm font-bold">{label(lang, "currencyLabel")}</p>
              <div role="group" aria-label={label(lang, "currencyLabel")} className="flex gap-2">
                <Pill active={currency === "BDT"} onClick={() => pickCurrency("BDT")}>BDT (৳)</Pill>
                <Pill active={currency === "USD"} onClick={() => pickCurrency("USD")}>USD ($)</Pill>
              </div>
            </div>

            <div>
              <p className="mb-2 text-sm font-bold">{label(lang, "payWith")}</p>
              <div role="group" aria-label={label(lang, "payWith")} className="no-scrollbar flex gap-2 overflow-x-auto pb-1">
                {GATEWAYS[currency].map((g) => (
                  <Pill key={g} active={gateway === g} onClick={() => setGateway(g)}>{gatewayText(lang, g)}</Pill>
                ))}
              </div>
            </div>

            <p className="rounded-xl bg-[#FFD166]/25 px-3 py-2 text-sm font-semibold">{label(lang, "previewCheckoutNote")}</p>

            <button type="button" onClick={simulate} className="w-full rounded-full bg-[#FF6B6B] px-6 py-3.5 text-base font-bold leading-normal text-white transition-colors hover:bg-[#E05252]">
              {fmt(lang, "simulatePurchase", { price: priceText })}
            </button>
          </div>
        )}
      </motion.div>
    </motion.div>
  );
}

/** Render once inside MonetizationProvider. Every "unlock" button calls openUnlock(...) and this shows the checkout preview. */
export function UnlockModalHost() {
  const { unlockRequest, closeUnlock, bundles } = useMonetization();
  // A request for a bundle that no longer exists is ignored.
  const valid = unlockRequest && (unlockRequest.book || bundles.some((b) => b.id === unlockRequest.bundleId));
  return <AnimatePresence>{valid && <UnlockDialog key="unlock" request={unlockRequest} onClose={closeUnlock} />}</AnimatePresence>;
}

export default UnlockModalHost;
__SN_EOF__
mkdir -p "components/admin"
cat > "components/admin/order-ui.jsx" <<'__SN_EOF__'
// Small shared pieces for the Orders manager and its detail drawer.

const TZ = "Asia/Dhaka"; // a fixed zone keeps server and browser output identical (no hydration mismatch)

export const shortDate = (iso) => new Date(iso).toLocaleDateString("en-US", { timeZone: TZ, month: "short", day: "numeric", year: "numeric" });
export const dateTime = (iso) =>
  new Date(iso).toLocaleString("en-US", { timeZone: TZ, month: "short", day: "numeric", year: "numeric", hour: "numeric", minute: "2-digit", timeZoneName: "short" });
/** YYYY-MM-DD in the store's time zone, for the From / To filters. */
export const dayKey = (iso) => new Intl.DateTimeFormat("en-CA", { timeZone: TZ }).format(new Date(iso));

export const STATUS = {
  paid: { text: "Paid", cls: "bg-[#06D6A0]/20 text-[#1f6b55]" },
  pending: { text: "Pending", cls: "bg-[#FFD166]/50 text-[#3D2C2E]" },
  failed: { text: "Failed", cls: "bg-[#FF6B6B]/15 text-[#E05252]" },
  refunded: { text: "Refunded", cls: "bg-[#9CA3AF]/25 text-[#4B5563]" },
};

export function StatusPill({ status }) {
  const s = STATUS[status] ?? STATUS.pending;
  return <span className={`inline-block whitespace-nowrap rounded-full px-2.5 py-1 text-xs font-bold ${s.cls}`}>{s.text}</span>;
}
__SN_EOF__
mkdir -p "components/admin"
cat > "components/admin/OrderDrawer.jsx" <<'__SN_EOF__'
"use client";

import { useEffect, useRef, useState } from "react";
import { AnimatePresence, motion, useReducedMotion } from "framer-motion";
import { Check, Copy, X } from "lucide-react";
import { useMonetization } from "@/context/MonetizationContext";
import { formatAmount } from "@/lib/mock-store";
import { StatusPill, dateTime } from "./order-ui";

const btn = "w-full rounded-full px-5 py-2.5 text-sm font-semibold transition-colors disabled:cursor-not-allowed disabled:opacity-45";

function Row({ label, children }) {
  return (
    <div className="flex flex-col gap-0.5 sm:flex-row sm:items-start sm:gap-4">
      <dt className="w-32 shrink-0 text-xs font-bold uppercase tracking-wide text-[#3D2C2E]/55 sm:pt-0.5">{label}</dt>
      <dd className="min-w-0 break-words text-sm font-medium">{children}</dd>
    </div>
  );
}

function Panel({ order, onClose }) {
  const { bundles, setOrderAccess, refundOrder } = useMonetization();
  const [copied, setCopied] = useState(false);
  const [confirmRefund, setConfirmRefund] = useState(false);
  const panelRef = useRef(null);
  const closeRef = useRef(onClose);
  closeRef.current = onClose;

  // Escape closes, the page behind stays put, and focus is kept inside and returned afterwards.
  useEffect(() => {
    const opener = document.activeElement;
    const onKey = (e) => {
      if (e.key === "Escape") {
        e.stopPropagation();
        closeRef.current();
      } else if (e.key === "Tab") {
        const f = Array.from(panelRef.current?.querySelectorAll("button:not([disabled]), a[href]") ?? []);
        if (!f.length) return;
        if (e.shiftKey && document.activeElement === f[0]) (e.preventDefault(), f[f.length - 1].focus());
        else if (!e.shiftKey && document.activeElement === f[f.length - 1]) (e.preventDefault(), f[0].focus());
      }
    };
    document.addEventListener("keydown", onKey, true);
    const prev = document.body.style.overflow;
    document.body.style.overflow = "hidden";
    panelRef.current?.querySelector("[data-autofocus]")?.focus();
    return () => {
      document.removeEventListener("keydown", onKey, true);
      document.body.style.overflow = prev;
      if (opener instanceof HTMLElement && document.contains(opener)) opener.focus();
    };
  }, []);

  useEffect(() => {
    if (!copied) return;
    const t = setTimeout(() => setCopied(false), 1600);
    return () => clearTimeout(t);
  }, [copied]);

  const copy = async () => {
    try {
      await navigator.clipboard.writeText(order.transactionId);
    } catch {
      // Clipboard blocked (for example on plain http): fall back to selecting a hidden field.
      const t = document.createElement("textarea");
      t.value = order.transactionId;
      document.body.appendChild(t);
      t.select();
      document.execCommand("copy");
      t.remove();
    }
    setCopied(true);
  };

  // What this order unlocks: the saved list, or (older orders) the bundle's current books.
  const items = order.unlockedItems?.length
    ? order.unlockedItems
    : order.itemType === "bundle"
      ? (bundles.find((b) => b.id === order.itemId)?.bookIds ?? []).map((id) => ({ id, title: `Book #${id}` }))
      : [{ id: order.itemId, title: order.itemTitle }];

  const refunded = order.status === "refunded";

  return (
    <motion.aside
      ref={panelRef}
      role="dialog"
      aria-modal="true"
      aria-labelledby="order-drawer-title"
      initial={{ x: "100%" }}
      animate={{ x: 0 }}
      exit={{ x: "100%" }}
      transition={{ type: "tween", duration: 0.22, ease: "easeOut" }}
      className="fixed inset-y-0 right-0 z-[60] flex w-full max-w-md flex-col bg-[#FFF8F0] shadow-2xl"
    >
      <header className="flex items-center justify-between gap-3 border-b border-[#3D2C2E]/10 px-6 py-4">
        <div className="flex min-w-0 flex-wrap items-center gap-3">
          <h2 id="order-drawer-title" className="font-mono text-xl font-bold">{order.id}</h2>
          <StatusPill status={order.status} />
        </div>
        <button type="button" data-autofocus aria-label="Close order details" onClick={onClose} className="flex h-9 w-9 shrink-0 items-center justify-center rounded-full hover:bg-[#FFD166]/25">
          <X size={20} aria-hidden="true" />
        </button>
      </header>

      <div className="flex-1 space-y-6 overflow-y-auto px-6 py-5">
        <dl className="space-y-4">
          <Row label="Customer">{order.customerEmail}</Row>
          <Row label="Item">
            {order.itemTitle} <span className="ml-1 rounded-full bg-[#3D2C2E]/8 px-2 py-0.5 text-xs font-bold">{order.itemType === "bundle" ? "Bundle" : "Book"}</span>
          </Row>
          <Row label="Gateway">{order.gateway}</Row>
          <Row label="Transaction ID">
            <span className="flex items-center gap-2">
              <code className="rounded bg-white px-2 py-1 font-mono text-xs">{order.transactionId}</code>
              <button type="button" onClick={copy} aria-label="Copy transaction ID" className="flex h-8 w-8 items-center justify-center rounded-full border border-[#3D2C2E]/15 bg-white hover:bg-[#FFD166]/25">
                {copied ? <Check size={15} aria-hidden="true" className="text-[#06A07A]" /> : <Copy size={15} aria-hidden="true" />}
              </button>
              <span role="status" className="text-xs font-bold text-[#1f6b55]">{copied ? "Copied" : ""}</span>
            </span>
          </Row>
          <Row label="Paid at">{dateTime(order.createdAt)}</Row>
          <Row label="Total">{formatAmount(order.amount, order.currency)} <span className="text-[#3D2C2E]/60">{order.currency}</span></Row>
          <Row label="Access">
            <span className={`inline-block rounded-full px-2.5 py-1 text-xs font-bold ${order.accessGranted ? "bg-[#06D6A0]/20 text-[#1f6b55]" : "bg-[#9CA3AF]/25 text-[#4B5563]"}`}>{order.accessGranted ? "Active" : "Revoked"}</span>
          </Row>
        </dl>

        <section aria-labelledby="unlocked-heading">
          <h3 id="unlocked-heading" className="mb-2 text-xs font-bold uppercase tracking-wide text-[#3D2C2E]/55">Unlocked item{items.length === 1 ? "" : "s"} ({items.length})</h3>
          <ul className="space-y-1.5">
            {items.map((i) => (
              <li key={i.id} className="rounded-xl border border-[#3D2C2E]/10 bg-white px-3 py-2 text-sm font-semibold">{i.title}</li>
            ))}
          </ul>
        </section>
      </div>

      <footer className="space-y-3 border-t border-[#3D2C2E]/10 bg-[#FFF8F0] px-6 py-4">
        {confirmRefund ? (
          <div role="alertdialog" aria-label="Confirm refund" className="space-y-3 rounded-2xl bg-white p-4 text-sm">
            <p className="font-semibold">Mark {order.id} as refunded?</p>
            <p className="text-[#3D2C2E]/70">The customer loses access to {items.length === 1 ? "this book" : `these ${items.length} books`} right away. This only updates the order here. Money isn&apos;t sent back by this preview.</p>
            <div className="flex gap-3">
              <button type="button" className={`${btn} border border-[#3D2C2E]/20 bg-white hover:bg-[#FFD166]/20`} onClick={() => setConfirmRefund(false)}>Cancel</button>
              <button type="button" className={`${btn} bg-[#E05252] text-white hover:bg-[#c94545]`} onClick={() => (refundOrder(order), setConfirmRefund(false))}>Confirm refund</button>
            </div>
          </div>
        ) : (
          <>
            <button
              type="button"
              disabled={refunded}
              onClick={() => setOrderAccess(order, !order.accessGranted)}
              className={`${btn} ${order.accessGranted ? "border border-[#3D2C2E]/25 bg-white hover:bg-[#9CA3AF]/20" : "bg-[#06D6A0] text-[#3D2C2E] hover:bg-[#05bd8e]"}`}
            >
              {order.accessGranted ? "Revoke Access" : "Grant Access"}
            </button>
            <button type="button" disabled={refunded} onClick={() => setConfirmRefund(true)} className={`${btn} border border-[#E05252]/40 bg-white text-[#E05252] hover:bg-[#FF6B6B]/10`}>
              {refunded ? "Refunded" : "Mark Refunded"}
            </button>
            {refunded && <p className="text-center text-xs text-[#3D2C2E]/60">Refunded orders can&apos;t be granted access again.</p>}
          </>
        )}
      </footer>
    </motion.aside>
  );
}

/** Right-hand slide-over with an order's details and admin actions. */
export default function OrderDrawer({ order, onClose }) {
  const reduce = useReducedMotion();
  return (
    <AnimatePresence>
      {order && (
        <>
          <motion.div
            key="backdrop"
            aria-hidden="true"
            className="fixed inset-0 z-[59] bg-[#3D2C2E]/40"
            initial={{ opacity: 0 }}
            animate={{ opacity: 1 }}
            exit={{ opacity: 0 }}
            transition={{ duration: reduce ? 0 : 0.2 }}
            onClick={onClose}
          />
          <Panel key="panel" order={order} onClose={onClose} />
        </>
      )}
    </AnimatePresence>
  );
}
__SN_EOF__
mkdir -p "components/admin"
cat > "components/admin/OrdersManager.jsx" <<'__SN_EOF__'
"use client";

import { useMemo, useState } from "react";
import { Download, Eye } from "lucide-react";
import { useMonetization } from "@/context/MonetizationContext";
import { ORDER_GATEWAYS, formatAmount } from "@/lib/mock-store";
import { downloadCsv, ordersToCsv } from "@/lib/orders-csv";
import OrderDrawer from "./OrderDrawer";
import { StatusPill, dayKey, shortDate } from "./order-ui";

const TABS = [
  ["all", "All"],
  ["pending", "Pending"],
  ["paid", "Paid"],
  ["failed", "Failed"],
  ["refunded", "Refunded"],
];
const SORTS = [
  ["newest", "Newest"],
  ["oldest", "Oldest"],
  ["high", "Amount: High to Low"],
  ["low", "Amount: Low to High"],
];
const BDT_PER_USD = 120; // only used to order mixed-currency amounts when sorting
const inUsd = (o) => (o.currency === "BDT" ? o.amount / BDT_PER_USD : o.amount);
const field = "h-10 rounded-full border border-[#3D2C2E]/15 bg-white px-3 text-sm focus:border-[#FF6B6B] focus:outline-none focus:ring-2 focus:ring-[#FF6B6B]/20";

/** Orders list for /admin/orders. Rows come from the mock store, which "Simulate Purchase" in the checkout preview adds to. */
export default function OrdersManager() {
  const { orders } = useMonetization();
  const [tab, setTab] = useState("all");
  const [q, setQ] = useState("");
  const [gateway, setGateway] = useState("");
  const [from, setFrom] = useState("");
  const [to, setTo] = useState("");
  const [sort, setSort] = useState("newest");
  const [openId, setOpenId] = useState(null);

  const counts = useMemo(() => Object.fromEntries(TABS.map(([k]) => [k, k === "all" ? orders.length : orders.filter((o) => o.status === k).length])), [orders]);

  const rows = useMemo(() => {
    const term = q.trim().toLowerCase();
    const list = orders.filter((o) => {
      if (tab !== "all" && o.status !== tab) return false;
      if (gateway && o.gateway !== gateway) return false;
      if (term && ![o.customerEmail, o.id, o.transactionId].some((v) => v?.toLowerCase().includes(term))) return false;
      const day = dayKey(o.createdAt);
      if (from && day < from) return false;
      if (to && day > to) return false;
      return true;
    });
    const by = {
      newest: (a, b) => new Date(b.createdAt) - new Date(a.createdAt),
      oldest: (a, b) => new Date(a.createdAt) - new Date(b.createdAt),
      high: (a, b) => inUsd(b) - inUsd(a),
      low: (a, b) => inUsd(a) - inUsd(b),
    }[sort];
    return list.sort(by);
  }, [orders, tab, q, gateway, from, to, sort]);

  const filtered = tab !== "all" || q || gateway || from || to;
  const clear = () => {
    setTab("all");
    setQ("");
    setGateway("");
    setFrom("");
    setTo("");
  };
  const open = orders.find((o) => o.id === openId) ?? null;

  return (
    <>
      <div className="mb-2 flex flex-wrap items-center justify-between gap-3">
        <h1 className="flex items-center gap-3 text-3xl font-bold">
          Orders
          <span aria-label={filtered ? `${rows.length} of ${orders.length} orders` : `${orders.length} orders`} className="rounded-full bg-[#FFD166]/50 px-3 py-0.5 text-base font-bold">
            {filtered ? `${rows.length} of ${orders.length}` : orders.length}
          </span>
        </h1>
        <button
          type="button"
          disabled={rows.length === 0}
          onClick={() => downloadCsv("storynest-orders.csv", ordersToCsv(rows))}
          className="inline-flex items-center gap-2 rounded-full border border-[#3D2C2E]/20 bg-white px-5 py-2.5 font-semibold hover:bg-[#FFD166]/20 disabled:cursor-not-allowed disabled:opacity-45"
        >
          <Download size={18} aria-hidden="true" /> Export CSV
        </button>
      </div>
      <p className="mb-6 text-sm text-[#3D2C2E]/70">Preview data. Orders from “Simulate Purchase” are saved in this browser only; no real payments are taken.</p>

      <div role="tablist" aria-label="Order status" className="no-scrollbar mb-4 flex gap-2 overflow-x-auto pb-1">
        {TABS.map(([key, text]) => (
          <button
            key={key}
            type="button"
            role="tab"
            aria-selected={tab === key}
            onClick={() => setTab(key)}
            className={`flex shrink-0 items-center gap-2 whitespace-nowrap rounded-full border px-4 py-2 text-sm font-semibold transition-colors duration-200 ${tab === key ? "border-[#FF6B6B] bg-[#FF6B6B] text-white" : "border-[#3D2C2E]/15 bg-white hover:bg-[#FFD166]/20"}`}
          >
            {text}
            <span className={`rounded-full px-2 py-0.5 text-xs font-bold ${tab === key ? "bg-white/25" : "bg-[#3D2C2E]/8"}`}>{counts[key]}</span>
          </button>
        ))}
      </div>

      <div className="mb-4 flex flex-wrap items-end gap-2">
        <input type="search" aria-label="Search orders" placeholder="Search email, order # or transaction ID…" value={q} onChange={(e) => setQ(e.target.value)} className={`${field} min-w-[14rem] flex-1`} />
        <select aria-label="Gateway" value={gateway} onChange={(e) => setGateway(e.target.value)} className={field}>
          <option value="">All gateways</option>
          {ORDER_GATEWAYS.map((g) => <option key={g} value={g}>{g}</option>)}
        </select>
        <label className="flex items-center gap-2 text-sm font-semibold">From
          <input type="date" value={from} max={to || undefined} onChange={(e) => setFrom(e.target.value)} className={field} />
        </label>
        <label className="flex items-center gap-2 text-sm font-semibold">To
          <input type="date" value={to} min={from || undefined} onChange={(e) => setTo(e.target.value)} className={field} />
        </label>
        <select aria-label="Sort by" value={sort} onChange={(e) => setSort(e.target.value)} className={field}>
          {SORTS.map(([k, text]) => <option key={k} value={k}>Sort: {text}</option>)}
        </select>
        {filtered && <button type="button" onClick={clear} className="px-2 text-sm font-semibold text-[#E05252] hover:underline">Clear filters</button>}
      </div>

      {rows.length === 0 ? (
        <p className="rounded-2xl bg-white p-10 text-center shadow">
          {orders.length === 0 ? "No orders yet." : <>No orders match these filters. <button type="button" onClick={clear} className="font-semibold text-[#E05252] hover:underline">Clear filters</button></>}
        </p>
      ) : (
        <div className="relative overflow-x-auto rounded-2xl bg-white shadow">
          <table className="w-full min-w-[56rem] text-left text-sm">
            <thead className="bg-[#FFD166]/25 text-xs uppercase tracking-wide">
              <tr>
                {["Order #", "Customer", "Item", "Date", "Gateway", "Status", "Total"].map((h) => <th key={h} scope="col" className="px-4 py-3">{h}</th>)}
                <th scope="col" className="px-4 py-3"><span className="sr-only">Actions</span></th>
              </tr>
            </thead>
            <tbody className="divide-y divide-[#FFD166]/30">
              {rows.map((o) => (
                <tr key={o.id} onClick={() => setOpenId(o.id)} className="cursor-pointer hover:bg-[#FFD166]/10">
                  <td className="whitespace-nowrap px-4 py-3 font-mono font-medium">{o.id}</td>
                  <td className="px-4 py-3">{o.customerEmail}</td>
                  <td className="px-4 py-3">
                    <span className="font-semibold">{o.itemTitle}</span>
                    <span className="ml-2 rounded-full bg-[#3D2C2E]/8 px-2 py-0.5 text-[11px] font-bold">{o.itemType === "bundle" ? "Bundle" : "Book"}</span>
                  </td>
                  <td className="whitespace-nowrap px-4 py-3">{shortDate(o.createdAt)}</td>
                  <td className="whitespace-nowrap px-4 py-3">{o.gateway}</td>
                  <td className="px-4 py-3"><StatusPill status={o.status} /></td>
                  <td className="whitespace-nowrap px-4 py-3 font-semibold">{formatAmount(o.amount, o.currency)}</td>
                  <td className="px-4 py-3">
                    <button
                      type="button"
                      aria-label={`View order ${o.id}`}
                      onClick={(e) => (e.stopPropagation(), setOpenId(o.id))}
                      className="flex h-9 w-9 items-center justify-center rounded-full border border-[#3D2C2E]/15 hover:bg-[#FFD166]/25"
                    >
                      <Eye size={17} aria-hidden="true" />
                    </button>
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      )}

      <OrderDrawer order={open} onClose={() => setOpenId(null)} />
    </>
  );
}
__SN_EOF__
mkdir -p "app/admin/orders"
cat > "app/admin/orders/page.jsx" <<'__SN_EOF__'
import OrdersManager from "@/components/admin/OrdersManager";

export const metadata = { title: "Orders" };

export default function AdminOrdersPage() {
  return <OrdersManager />;
}
__SN_EOF__
rm -f components/admin/OrdersTable.jsx
echo "Phase D applied: /admin/orders"
