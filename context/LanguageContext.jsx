"use client";

import { createContext, useContext, useEffect, useMemo, useState } from "react";

const STORAGE_KEY = "storynest-lang";
const LANGS = ["en", "bn"];
const LanguageContext = createContext({ lang: "en", setLang: () => {} });

/** Site language ("en" or "bn"), shared by the header's language pill and every localized component. */
export function LanguageProvider({ children }) {
  const [lang, setLangState] = useState("en");

  // Read after mount so server and client render the same HTML.
  useEffect(() => {
    try {
      const saved = window.localStorage.getItem(STORAGE_KEY);
      if (LANGS.includes(saved)) setLangState(saved);
    } catch {
      // Storage can be blocked; the choice then lasts for this visit only.
    }
  }, []);

  useEffect(() => {
    document.documentElement.lang = lang;
  }, [lang]);

  const value = useMemo(
    () => ({
      lang,
      setLang: (next) => {
        if (!LANGS.includes(next)) return;
        setLangState(next);
        try {
          window.localStorage.setItem(STORAGE_KEY, next);
        } catch {}
      },
    }),
    [lang],
  );

  return <LanguageContext.Provider value={value}>{children}</LanguageContext.Provider>;
}

/** Falls back to English outside the provider (for example in /admin). */
export const useLanguage = () => useContext(LanguageContext);
