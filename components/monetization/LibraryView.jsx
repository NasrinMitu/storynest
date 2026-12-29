"use client";

import { useState } from "react";
import Link from "next/link";
import { AnimatePresence, MotionConfig, motion } from "framer-motion";
import { Sparkles } from "lucide-react";
import BookCard from "@/components/BookCard";
import BundleCard from "@/components/monetization/BundleCard";
import { useLanguage } from "@/context/LanguageContext";
import { useMonetization } from "@/context/MonetizationContext";
import { label, localizeNumber } from "@/lib/monetization-labels";

/** Everything the signed-in reader has paid for: bundles, and every book (bought alone or inside a bundle). Loaded from orders on the server. */
export default function LibraryView({ signedIn, bundles, books, checkout = null }) {
  const { lang } = useLanguage();
  const { openUnlock } = useMonetization();
  const [tab, setTab] = useState("bundles");

  const tabs = [
    { id: "bundles", text: label(lang, "myBundles"), count: bundles.length },
    { id: "books", text: label(lang, "unlockedBooks"), count: books.length },
  ];
  const items = tab === "bundles" ? bundles : books;
  const emptyKey = bundles.length + books.length === 0 ? "libraryEmpty" : tab === "bundles" ? "libraryEmptyBundles" : "libraryEmptyBooks";

  return (
    <MotionConfig reducedMotion="user">
      <section className="mx-auto max-w-6xl px-4 py-10 md:px-8 md:py-14">
        <div className="mb-8 text-center">
          <h1 className="text-3xl font-extrabold text-[#3D2C2E] md:text-5xl">{label(lang, "myLibrary")}</h1>
          <p className="mx-auto mt-3 max-w-xl text-lg text-[#3D2C2E]/80">{label(lang, "libraryIntro")}</p>
        </div>

        <div role="tablist" hidden={!signedIn} aria-label={label(lang, "myLibrary")} className="no-scrollbar mb-8 flex justify-start gap-2 overflow-x-auto pb-1 sm:justify-center">
          {tabs.map((t) => {
            const active = tab === t.id;
            return (
              <button
                key={t.id}
                type="button"
                role="tab"
                id={`library-tab-${t.id}`}
                aria-selected={active}
                aria-controls="library-panel"
                onClick={() => setTab(t.id)}
                className={`relative shrink-0 whitespace-nowrap rounded-full border px-5 py-2 text-sm font-semibold leading-normal transition-colors ${
                  active ? "border-transparent text-white" : "border-[#3D2C2E]/15 bg-white text-[#3D2C2E] hover:bg-[#FFD166]/20"
                }`}
              >
                {active && <motion.span layoutId="library-tab-pill" className="absolute inset-0 rounded-full bg-[#FF6B6B]" transition={{ type: "spring", stiffness: 500, damping: 40 }} />}
                <span className="relative">{t.text} ({localizeNumber(t.count, lang)})</span>
              </button>
            );
          })}
        </div>

        {checkout && (
          <p role="status" className={`mb-6 rounded-2xl px-4 py-3 text-sm font-semibold ${checkout === "success" ? "bg-[#06D6A0]/20" : "bg-[#FFD166]/30"}`}>{label(lang, checkout === "success" ? "checkoutReturnSuccess" : "checkoutReturnFailed")}</p>
        )}

        <div id="library-panel" role="tabpanel" aria-labelledby={`library-tab-${tab}`} className="min-h-48">
          {!signedIn ? (
            <div className="mx-auto flex max-w-md flex-col items-center gap-5 rounded-3xl border border-[#3D2C2E]/10 bg-white p-10 text-center">
              <span className="flex h-16 w-16 items-center justify-center rounded-full bg-[#FFD166]/40 text-[#3D2C2E]">
                <Sparkles size={30} aria-hidden="true" />
              </span>
              <p className="text-lg leading-relaxed text-[#3D2C2E]/80">{label(lang, "librarySignedOut")}</p>
              <Link href="/sign-in?next=/library" className="rounded-full bg-[#FF6B6B] px-7 py-3 font-bold leading-normal text-white transition-colors hover:bg-[#E05252]">{label(lang, "signInToLibrary")}</Link>
              <Link href="/bundles" className="text-sm font-semibold underline underline-offset-4">{label(lang, "exploreBundles")}</Link>
            </div>
          ) : (
            <AnimatePresence mode="wait" initial={false}>
              <motion.div key={tab} initial={{ opacity: 0, y: 8 }} animate={{ opacity: 1, y: 0 }} exit={{ opacity: 0, y: -8 }} transition={{ duration: 0.2 }}>
                {items.length === 0 ? (
                  <div className="mx-auto flex max-w-md flex-col items-center gap-5 rounded-3xl border border-[#3D2C2E]/10 bg-white p-10 text-center">
                    <span className="flex h-16 w-16 items-center justify-center rounded-full bg-[#FFD166]/40 text-[#3D2C2E]">
                      <Sparkles size={30} aria-hidden="true" />
                    </span>
                    <p className="text-lg leading-relaxed text-[#3D2C2E]/80">{label(lang, emptyKey)}</p>
                    <Link href="/bundles" className="rounded-full bg-[#FF6B6B] px-7 py-3 font-bold leading-normal text-white transition-colors hover:bg-[#E05252]">
                      {label(lang, "exploreBundles")}
                    </Link>
                  </div>
                ) : tab === "bundles" ? (
                  <ul className="grid grid-cols-1 justify-items-center gap-6 sm:grid-cols-2 lg:grid-cols-3">
                    {bundles.map((bundle) => (
                      <li key={bundle.id} className="flex w-full justify-center">
                        <BundleCard bundle={bundle} lang={lang} unlocked onUnlock={() => openUnlock({ bundleId: bundle.id })} href={`/bundles/${bundle.slug}`} />
                      </li>
                    ))}
                  </ul>
                ) : (
                  <ul className="grid grid-cols-1 gap-6 sm:grid-cols-2 md:grid-cols-3 lg:grid-cols-4">
                    {books.map((book) => (
                      <li key={book.id}>
                        <BookCard book={book} />
                      </li>
                    ))}
                  </ul>
                )}
              </motion.div>
            </AnimatePresence>
          )}
        </div>
      </section>
    </MotionConfig>
  );
}
