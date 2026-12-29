"use client";

import { createContext, useCallback, useContext, useMemo, useState } from "react";
import { getBookMonetization } from "@/lib/mock-store";

const MonetizationContext = createContext(null);

const NO_ACCESS = { signedIn: false, bookIds: [], bundleIds: [] };

/**
 * `bundles` (live Supabase rows, drafts only for the admin) and `access` (what the signed-in user has paid for) come from
 * the server layouts via lib/bundles.js getMonetizationData(), so unlock state is never read from the browser.
 */
export function MonetizationProvider({ children, bundles = [], access = NO_ACCESS }) {
  const [unlockRequest, setUnlockRequest] = useState(null);
  const openUnlock = useCallback((request) => setUnlockRequest(request), []);
  const closeUnlock = useCallback(() => setUnlockRequest(null), []);

  const publishedBundles = useMemo(() => bundles.filter((b) => b.status !== "draft"), [bundles]);
  const unlockedBooks = useMemo(() => new Set(access.bookIds), [access.bookIds]);
  const unlockedBundles = useMemo(() => new Set(access.bundleIds), [access.bundleIds]);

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

      // The checkout dialog. openUnlock({ book: { id, title, priceUsd, priceBdt } }) or openUnlock({ bundleId }).
      unlockRequest,
      openUnlock,
      closeUnlock,
    }),
    [access.signedIn, isBookUnlocked, unlockedBundles, bundles, publishedBundles, unlockRequest, openUnlock, closeUnlock],
  );

  return <MonetizationContext.Provider value={value}>{children}</MonetizationContext.Provider>;
}

export function useMonetization() {
  const context = useContext(MonetizationContext);
  if (!context) throw new Error("useMonetization must be used inside MonetizationProvider");
  return context;
}
