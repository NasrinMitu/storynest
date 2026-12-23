"use client";

import { useState } from "react";
import { AnimatePresence, MotionConfig, motion } from "framer-motion";
import BundleCard from "@/components/monetization/BundleCard";
import { useLanguage } from "@/context/LanguageContext";
import { useMonetization } from "@/context/MonetizationContext";
import { AGE_LEVELS } from "@/lib/constants";
import { toBengaliDigits } from "@/lib/mock-store";
import { label } from "@/lib/monetization-labels";

/** Hero banner, age-level strip and animated grid for /bundles. */
export default function BundlesDirectory() {
  const { lang } = useLanguage();
  const { publishedBundles: bundles, isBundleUnlocked, openUnlock } = useMonetization();
  const [level, setLevel] = useState("all");
  const visible = bundles.filter((b) => level === "all" || b.ageLevel === level);

  const options = [
    { value: "all", text: label(lang, "allAges") },
    ...Object.entries(AGE_LEVELS).map(([n, l]) => {
      const text = l.ages.replace("-", "–");
      return { value: Number(n), text: lang === "bn" ? toBengaliDigits(text) : text };
    }),
  ];

  return (
    <MotionConfig reducedMotion="user">
      <section className="bg-[#FFF8F0] px-4 py-12 text-center md:px-12 md:py-16 lg:px-24">
        <h1 className="text-3xl font-extrabold md:text-5xl">{label(lang, "bundles")}</h1>
        <p className="mx-auto mt-3 max-w-xl text-lg text-[#3D2C2E]/80">{label(lang, "bundlesSubtitle")}</p>
      </section>

      <div className="px-4 pb-12 md:px-12 lg:px-24">
        <div role="group" aria-label={label(lang, "ageFilter")} className="no-scrollbar mb-8 flex gap-2 overflow-x-auto pb-1 md:justify-center">
          {options.map(({ value, text }) => {
            const active = level === value;
            return (
              <button
                key={value}
                type="button"
                aria-pressed={active}
                onClick={() => setLevel(value)}
                className={`shrink-0 whitespace-nowrap rounded-full border px-4 py-1.5 text-sm font-semibold leading-normal transition-colors ${
                  active ? "border-[#FF6B6B] bg-[#FF6B6B] text-white" : "border-[#3D2C2E]/15 bg-white text-[#3D2C2E] hover:bg-[#FFD166]/20"
                }`}
              >
                {text}
              </button>
            );
          })}
        </div>

        {visible.length === 0 ? (
          <p className="py-12 text-center text-lg">{label(lang, "noBundlesForAge")}</p>
        ) : (
          <motion.ul layout className="mx-auto grid max-w-5xl grid-cols-1 justify-items-center gap-6 sm:grid-cols-2 lg:grid-cols-3">
            <AnimatePresence mode="popLayout" initial={false}>
              {visible.map((bundle) => (
                <motion.li
                  key={bundle.id}
                  layout
                  initial={{ opacity: 0, scale: 0.95 }}
                  animate={{ opacity: 1, scale: 1 }}
                  exit={{ opacity: 0, scale: 0.95 }}
                  transition={{ duration: 0.25 }}
                  className="flex w-full justify-center"
                >
                  <BundleCard bundle={bundle} lang={lang} unlocked={isBundleUnlocked(bundle.id)} onUnlock={() => openUnlock({ bundleId: bundle.id })} href={`/bundles/${bundle.slug}`} />
                </motion.li>
              ))}
            </AnimatePresence>
          </motion.ul>
        )}
      </div>
    </MotionConfig>
  );
}
