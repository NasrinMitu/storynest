"use client";

import { createContext, useCallback, useContext, useEffect, useMemo, useState } from "react";
import { SHOW_MOCK_CATALOG, getBookMonetization, mockOrders, normalizeOrder } from "@/lib/mock-store";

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

const NO_ACCESS = { signedIn: false, bookIds: [], bundleIds: [] };

/**
 * `bundles` (live Supabase rows, drafts only for the admin) and `access` (what the signed-in user has paid for) come from
 * the server layouts via lib/bundles.js getMonetizationData(), so unlock state is never read from the browser.
 * Only the admin Orders screen still keeps mock orders in localStorage (replaced when real payments arrive in Phase 5).
 */
export function MonetizationProvider({ children, bundles = [], access = NO_ACCESS }) {
  const [newOrders, setNewOrders] = useState([]);
  const [orderPatches, setOrderPatches] = useState({}); // admin changes to an order: { [id]: { status, accessGranted } }
  const [ordersReady, setOrdersReady] = useState(false);
  const [unlockRequest, setUnlockRequest] = useState(null);
  const openUnlock = useCallback((request) => setUnlockRequest(request), []);
  const closeUnlock = useCallback(() => setUnlockRequest(null), []);

  // Read after mount so server and client render the same HTML.
  useEffect(() => {
    const load = () => {
      const o = read(ORDERS_KEY, {});
      setNewOrders(list(o.orders).map(normalizeOrder));
      setOrderPatches(o.patches && typeof o.patches === "object" && !Array.isArray(o.patches) ? o.patches : {});
    };
    load();
    setOrdersReady(true);
    const sync = (e) => {
      if (e.key === ORDERS_KEY) load();
    };
    window.addEventListener("storage", sync);
    return () => window.removeEventListener("storage", sync);
  }, []);

  // Save only after the first read, so the empty initial state never overwrites saved data.
  useEffect(() => {
    if (ordersReady) write(ORDERS_KEY, { orders: newOrders, patches: orderPatches });
  }, [ordersReady, newOrders, orderPatches]);

  const publishedBundles = useMemo(() => bundles.filter((b) => b.status !== "draft"), [bundles]);
  const unlockedBooks = useMemo(() => new Set(access.bookIds), [access.bookIds]);
  const unlockedBundles = useMemo(() => new Set(access.bundleIds), [access.bundleIds]);

  const orders = useMemo(
    () =>
      [...(SHOW_MOCK_CATALOG ? mockOrders : []), ...newOrders]
        .map((o) => ({ ...o, ...orderPatches[o.id] }))
        .sort((a, b) => new Date(b.createdAt) - new Date(a.createdAt)),
    [newOrders, orderPatches],
  );

  // Free, or covered by a paid order (the book itself or a bundle containing it). Accepts a book id or a book object.
  const isBookUnlocked = useCallback(
    (bookOrId) => {
      const id = typeof bookOrId === "object" && bookOrId !== null ? bookOrId.id : bookOrId;
      return getBookMonetization(bookOrId).isFree || unlockedBooks.has(Number(id));
    },
    [unlockedBooks],
  );

  const value = useMemo(
    () => ({
      ready: true,
      signedIn: access.signedIn,
      isBookUnlocked,
      isBundleUnlocked: (bundleId) => unlockedBundles.has(bundleId) || Boolean(bundles.find((b) => b.id === bundleId)?.isUnlocked),

      // Bundles: `bundles` includes drafts (admin layout only), `publishedBundles` is what the public site shows.
      bundles,
      publishedBundles,

      // Mock orders for /admin/orders (browser only until Phase 5). Changing one doesn't change real access.
      orders,
      addOrder: (order) => {
        const last = orders.reduce((n, o) => Math.max(n, Number(/(\d+)$/.exec(o.id)?.[1]) || 0), 1000);
        const txn = Array.from(crypto.getRandomValues(new Uint8Array(4)), (b) => b.toString(16).padStart(2, "0")).join("").toUpperCase();
        const created = { id: `SN-${last + 1}`, transactionId: `TXN-${txn}`, createdAt: new Date().toISOString(), status: "paid", accessGranted: true, unlockedItems: [], ...order };
        setNewOrders((l) => [...l, created]);
        return created;
      },
      setOrderAccess: (order, granted) => setOrderPatches((p) => ({ ...p, [order.id]: { ...p[order.id], accessGranted: granted } })),
      refundOrder: (order) => setOrderPatches((p) => ({ ...p, [order.id]: { ...p[order.id], status: "refunded", accessGranted: false } })),

      // The checkout dialog. openUnlock({ book: { id, title, priceUsd, priceBdt } }) or openUnlock({ bundleId }).
      unlockRequest,
      openUnlock,
      closeUnlock,
    }),
    [access.signedIn, isBookUnlocked, unlockedBundles, bundles, publishedBundles, orders, unlockRequest, openUnlock, closeUnlock],
  );

  return <MonetizationContext.Provider value={value}>{children}</MonetizationContext.Provider>;
}

export function useMonetization() {
  const context = useContext(MonetizationContext);
  if (!context) throw new Error("useMonetization must be used inside MonetizationProvider");
  return context;
}
