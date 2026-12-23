"use client";

import { useEffect, useRef, useState } from "react";
import Image from "next/image";
import Link from "next/link";
import { Check } from "lucide-react";
import BundleSummaryPill from "@/components/monetization/BundleSummaryPill";
import PriceBadge from "@/components/monetization/PriceBadge";
import { useLanguage } from "@/context/LanguageContext";
import { useMonetization } from "@/context/MonetizationContext";
import { AGE_LEVELS } from "@/lib/constants";
import { formatPrice, getBundleStats, toBengaliDigits } from "@/lib/mock-store";
import { fmt, label, localizeNumber } from "@/lib/monetization-labels";

const coral = "bg-[#FF6B6B] text-white transition-colors hover:bg-[#E05252]";

/** Core conversion page: hero, unlock progress, one-click bundle unlock, the stories, and a sticky mobile bar. */
export default function BundleDetail({ bundle, books }) {
  const { lang } = useLanguage();
  const { isBookUnlocked, openUnlock } = useMonetization();
  const heroRef = useRef(null);
  const [pastHero, setPastHero] = useState(false);

  const stats = getBundleStats(bundle);
  const unlockedCount = books.filter((b) => isBookUnlocked(b)).length;
  const remaining = books.length - unlockedCount;
  const price = formatPrice(bundle.priceUsd, bundle.priceBdt, lang);
  const ages = AGE_LEVELS[bundle.ageLevel]?.ages.replace("-", "–");
  const title = lang === "bn" ? bundle.titleBn : bundle.title;
  const n = (v) => localizeNumber(v, lang);

  // The sticky bar only appears once the hero has scrolled out of view above the viewport.
  useEffect(() => {
    const el = heroRef.current;
    if (!el || typeof IntersectionObserver === "undefined") return;
    const io = new IntersectionObserver(([entry]) => setPastHero(!entry.isIntersecting && entry.boundingClientRect.top < 0));
    io.observe(el);
    return () => io.disconnect();
  }, []);

  const showBar = pastHero && remaining > 0;
  const ctaText = fmt(lang, remaining === 1 ? "unlockRemainingOne" : "unlockRemaining", { n: remaining, price });

  return (
    <div className="bg-[#FFF8F0]">
      <section ref={heroRef} className="mx-auto grid max-w-5xl grid-cols-1 gap-8 px-4 py-10 md:grid-cols-2 md:py-14 lg:gap-12">
        <div className="relative mx-auto aspect-[4/5] w-full max-w-sm overflow-hidden rounded-3xl bg-white shadow-md md:max-w-none">
          <Image src={bundle.coverUrl} alt={title} fill priority unoptimized sizes="(min-width: 768px) 50vw, 100vw" className="object-cover" />
        </div>

        <div className="flex flex-col justify-center gap-5 text-[#3D2C2E]">
          <div className="flex flex-wrap items-center gap-2">
            {ages && (
              <span className="shrink-0 whitespace-nowrap rounded-full bg-[#FFD166]/40 px-2.5 py-1 text-xs font-bold leading-normal">
                {label(lang, "agesLabel")} {lang === "bn" ? toBengaliDigits(ages) : ages}
              </span>
            )}
            <BundleSummaryPill freeCount={stats.freeCount} paidCount={stats.paidCount} savingsPercent={stats.savingsPercent} lang={lang} />
          </div>

          <h1 className="text-3xl font-extrabold leading-tight md:text-4xl">{title}</h1>
          <p className="text-lg leading-relaxed text-[#3D2C2E]/80">{lang === "bn" ? bundle.descriptionBn : bundle.description}</p>

          <div>
            <p className="mb-2 text-sm font-semibold" aria-live="polite">{fmt(lang, "storiesUnlocked", { n: unlockedCount, total: books.length })}</p>
            <div
              role="progressbar"
              aria-valuemin={0}
              aria-valuemax={books.length}
              aria-valuenow={unlockedCount}
              aria-label={fmt(lang, "storiesUnlocked", { n: unlockedCount, total: books.length })}
              className="h-3 w-full overflow-hidden rounded-full bg-[#3D2C2E]/10"
            >
              <div className="h-full rounded-full bg-[#06D6A0] transition-[width] duration-500 ease-out" style={{ width: `${(unlockedCount / books.length) * 100}%` }} />
            </div>
          </div>

          {remaining > 0 ? (
            <div className="space-y-2">
              <button type="button" onClick={() => openUnlock({ bundleId: bundle.id })} className={`w-full rounded-full px-6 py-3.5 text-base font-bold leading-normal sm:w-auto ${coral}`}>
                {ctaText}
              </button>
              <p className="text-sm text-[#3D2C2E]/70">
                <s>{fmt(lang, "separately", { price: formatPrice(stats.separatePriceUsd, stats.separatePriceBdt, lang) })}</s>
              </p>
            </div>
          ) : (
            <div className="inline-flex w-full items-center justify-center gap-2 rounded-full bg-[#06D6A0] px-6 py-3.5 text-base font-bold leading-normal text-white sm:w-auto sm:self-start">
              <Check size={20} strokeWidth={3} aria-hidden="true" />
              {label(lang, "allStoriesUnlocked")}
            </div>
          )}
        </div>
      </section>

      <section className="mx-auto max-w-5xl px-4 pb-16" aria-labelledby="bundle-books-heading">
        <h2 id="bundle-books-heading" className="mb-6 text-2xl font-bold text-[#3D2C2E]">{label(lang, "storiesInBundle")}</h2>
        <ul className="grid grid-cols-1 gap-6 sm:grid-cols-2 lg:grid-cols-3">
          {books.map((book) => {
            const unlocked = isBookUnlocked(book);
            const readHref = `/books/${book.id}/read`;
            const action = book.isFree ? label(lang, "readFree") : unlocked ? label(lang, "readNow") : label(lang, "preview");
            return (
              <li key={book.id}>
                <article className="flex h-full flex-col overflow-hidden rounded-2xl bg-white shadow-md">
                  <Link href={`/books/${book.id}`} className="relative block aspect-[3/4] bg-[#FFF8F0]">
                    <Image src={book.image} alt={`Cover of ${book.title}`} fill unoptimized={book.image.endsWith(".svg")} sizes="(min-width: 1024px) 320px, (min-width: 640px) 45vw, 100vw" className="object-cover" />
                    <PriceBadge overlay isFree={book.isFree} unlocked={unlocked} priceUsd={book.priceUsd} priceBdt={book.priceBdt} lang={lang} />
                  </Link>
                  <div className="flex flex-1 flex-col gap-3 p-4">
                    <h3 className="font-bold leading-snug">
                      <Link href={`/books/${book.id}`} className="hover:text-[#FF6B6B]">{book.title}</Link>
                    </h3>
                    <Link
                      href={readHref}
                      className={`mt-auto self-start whitespace-nowrap rounded-full px-4 py-1.5 text-sm font-semibold leading-normal transition-colors ${
                        book.isFree || unlocked ? coral : "border-2 border-[#FFD166] bg-[#FFD166]/20 text-[#3D2C2E] hover:bg-[#FFD166]/40"
                      }`}
                    >
                      {action}
                    </Link>
                  </div>
                </article>
              </li>
            );
          })}
        </ul>
      </section>

      {/* Sticky mobile bar: slides in after the hero, hides once everything is unlocked. */}
      <div
        aria-hidden={!showBar}
        inert={!showBar}
        className={`fixed inset-x-0 bottom-0 z-40 border-t border-[#3D2C2E]/10 bg-[#FFF8F0]/95 shadow-lg backdrop-blur-md transition-transform duration-300 md:hidden ${showBar ? "translate-y-0" : "translate-y-full"}`}
      >
        <div className="flex items-center justify-between gap-3 px-4 py-3">
          <div className="min-w-0">
            <p className="whitespace-nowrap text-base font-extrabold leading-tight text-[#3D2C2E]">{price}</p>
            <p className="whitespace-nowrap text-xs text-[#3D2C2E]/70">{fmt(lang, "remainingLeft", { n: remaining })}</p>
          </div>
          <button type="button" onClick={() => openUnlock({ bundleId: bundle.id })} className={`shrink-0 whitespace-nowrap rounded-full px-5 py-2.5 text-sm font-bold leading-normal ${coral}`}>
            {label(lang, "unlockAll")}
          </button>
        </div>
      </div>
    </div>
  );
}
