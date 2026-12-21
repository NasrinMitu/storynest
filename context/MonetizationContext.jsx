"use client";

import { createContext, useCallback, useContext, useEffect, useMemo, useState } from "react";
import { getBookMonetization, mockBundles } from "@/lib/mock-store";

const STORAGE_KEY = "storynest-mock-purchases";
const MonetizationContext = createContext(null);

function readStorage() {
  try {
    const saved = JSON.parse(window.localStorage.getItem(STORAGE_KEY));
    return {
      books: Array.isArray(saved?.books) ? saved.books : [],
      bundles: Array.isArray(saved?.bundles) ? saved.bundles : [],
    };
  } catch {
    return { books: [], bundles: [] };
  }
}

const add = (list, id) => (list.includes(id) ? list : [...list, id]);
const remove = (list, id) => list.filter((x) => x !== id);

/** Mock purchases kept in localStorage. Nothing is charged; this is for building and testing the paywall UI. */
export function MonetizationProvider({ children, bundles = mockBundles }) {
  const [unlockedBookIds, setBooks] = useState([]);
  const [unlockedBundleIds, setBundles] = useState([]);
  const [ready, setReady] = useState(false);

  // Read after mount so server and client render the same HTML.
  useEffect(() => {
    const saved = readStorage();
    setBooks(saved.books);
    setBundles(saved.bundles);
    setReady(true);
    const sync = (e) => {
      if (e.key !== STORAGE_KEY) return;
      const next = readStorage();
      setBooks(next.books);
      setBundles(next.bundles);
    };
    window.addEventListener("storage", sync);
    return () => window.removeEventListener("storage", sync);
  }, []);

  // Save only after the first read, so the empty initial state never overwrites saved purchases.
  useEffect(() => {
    if (!ready) return;
    try {
      window.localStorage.setItem(STORAGE_KEY, JSON.stringify({ books: unlockedBookIds, bundles: unlockedBundleIds }));
    } catch {
      // Storage can be blocked; purchases then last for this visit only.
    }
  }, [ready, unlockedBookIds, unlockedBundleIds]);

  // Free, unlocked on its own, or part of an unlocked bundle. Accepts a book id, or a book object that has monetization fields.
  const isBookUnlocked = useCallback(
    (bookOrId) => {
      const id = typeof bookOrId === "object" && bookOrId !== null ? bookOrId.id : bookOrId;
      if (getBookMonetization(bookOrId).isFree) return true;
      if (unlockedBookIds.includes(id)) return true;
      return bundles.some((b) => unlockedBundleIds.includes(b.id) && b.bookIds.includes(id));
    },
    [unlockedBookIds, unlockedBundleIds, bundles],
  );

  const value = useMemo(
    () => ({
      unlockedBookIds,
      unlockedBundleIds,
      ready,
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
    }),
    [unlockedBookIds, unlockedBundleIds, ready, isBookUnlocked],
  );

  return <MonetizationContext.Provider value={value}>{children}</MonetizationContext.Provider>;
}

export function useMonetization() {
  const context = useContext(MonetizationContext);
  if (!context) throw new Error("useMonetization must be used inside MonetizationProvider");
  return context;
}
