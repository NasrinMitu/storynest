"use client";

import { createContext, useCallback, useContext, useEffect, useMemo, useState } from "react";
import { SHOW_MOCK_CATALOG, getBookMonetization, mockBundles, mockOrders } from "@/lib/mock-store";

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
      setNewOrders(list(read(ORDERS_KEY, {}).orders));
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
    if (ready) write(ORDERS_KEY, { orders: newOrders });
  }, [ready, newOrders]);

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
    () => [...(SHOW_MOCK_CATALOG ? mockOrders : []), ...newOrders].sort((a, b) => new Date(b.createdAt) - new Date(a.createdAt)),
    [newOrders],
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

      // Orders (newest first).
      orders,
      addOrder: (order) => {
        const created = { id: `ord-${Date.now()}`, createdAt: new Date().toISOString(), status: "paid", ...order };
        setNewOrders((l) => [...l, created]);
        return created;
      },

      // The checkout preview. openUnlock({ book: { id, title, priceUsd, priceBdt } }) or openUnlock({ bundleId }).
      unlockRequest,
      openUnlock,
      closeUnlock,
    }),
    [ready, unlockedBookIds, unlockedBundleIds, isBookUnlocked, bundles, publishedBundles, orders, unlockRequest, openUnlock, closeUnlock],
  );

  return <MonetizationContext.Provider value={value}>{children}</MonetizationContext.Provider>;
}

export function useMonetization() {
  const context = useContext(MonetizationContext);
  if (!context) throw new Error("useMonetization must be used inside MonetizationProvider");
  return context;
}
