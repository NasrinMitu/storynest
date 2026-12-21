"use client";

import { useState } from "react";
import Image from "next/image";
import BundleCard from "@/components/monetization/BundleCard";
import BundleSummaryPill from "@/components/monetization/BundleSummaryPill";
import PriceBadge from "@/components/monetization/PriceBadge";
import { useMonetization } from "@/context/MonetizationContext";
import { formatPrice, getBundleStats, mockBooks, mockBundles } from "@/lib/mock-store";
import { label } from "@/lib/monetization-labels";

const bundle = mockBundles[0];
const btn = "rounded-full border border-[#3D2C2E]/20 bg-white px-4 py-2 text-sm font-semibold hover:bg-[#FFD166]/20";

function Cover({ src, children }) {
  return (
    <div className="relative aspect-[3/4] w-32 shrink-0 overflow-hidden rounded-xl bg-[#FFF8F0] shadow">
      <Image src={src} alt="" fill unoptimized sizes="128px" className="object-cover" />
      {children}
    </div>
  );
}

export default function MonetizationDemoPage() {
  const [lang, setLang] = useState("en");
  const m = useMonetization();
  const stats = getBundleStats(bundle);
  const paid = mockBooks.find((b) => !b.isFree);

  return (
    <div className="min-h-screen bg-[#FFF8F0] px-4 py-8 text-[#3D2C2E]">
      <div className="mx-auto max-w-4xl space-y-10">
        <header className="flex flex-wrap items-center justify-between gap-3">
          <h1 className="text-2xl font-extrabold">Monetization atoms (dev only)</h1>
          <div role="group" aria-label="Language" className="inline-flex rounded-full border border-[#3D2C2E]/15 bg-white p-1 text-sm font-semibold">
            {[["en", "English"], ["bn", "বাংলা"]].map(([code, name]) => (
              <button key={code} type="button" aria-pressed={lang === code} onClick={() => setLang(code)}
                className={`rounded-full px-4 py-1 ${lang === code ? "bg-[#FF6B6B] text-white" : "hover:bg-[#FFD166]/20"}`}>
                {name}
              </button>
            ))}
          </div>
        </header>

        <section className="space-y-4">
          <h2 className="text-lg font-bold">PriceBadge</h2>
          <div className="flex flex-wrap gap-4">
            <Cover src={paid.image}><PriceBadge overlay isFree lang={lang} /></Cover>
            <Cover src={paid.image}><PriceBadge overlay unlocked priceUsd={paid.priceUsd} priceBdt={paid.priceBdt} lang={lang} /></Cover>
            <Cover src={paid.image}><PriceBadge overlay priceUsd={paid.priceUsd} priceBdt={paid.priceBdt} lang={lang} /></Cover>
            <div className="flex flex-col items-start justify-center gap-2" data-testid="inline-badges">
              <PriceBadge isFree lang={lang} />
              <PriceBadge unlocked priceUsd={paid.priceUsd} priceBdt={paid.priceBdt} lang={lang} />
              <PriceBadge priceUsd={paid.priceUsd} priceBdt={paid.priceBdt} lang={lang} />
              <PriceBadge priceUsd={1234.5} priceBdt={1299} lang={lang} />
            </div>
          </div>
        </section>

        <section className="space-y-3">
          <h2 className="text-lg font-bold">BundleSummaryPill</h2>
          <BundleSummaryPill freeCount={stats.freeCount} paidCount={stats.paidCount} savingsPercent={stats.savingsPercent} lang="en" />
          <BundleSummaryPill freeCount={stats.freeCount} paidCount={stats.paidCount} savingsPercent={stats.savingsPercent} lang="bn" />
          <p className="text-sm text-[#3D2C2E]/70">
            Paid books separately {formatPrice(stats.separatePriceUsd, stats.separatePriceBdt, lang)} vs bundle {formatPrice(bundle.priceUsd, bundle.priceBdt, lang)} = {stats.savingsPercent}% saved.
          </p>
        </section>

        <section className="space-y-4">
          <h2 className="text-lg font-bold">BundleCard</h2>
          <div className="flex flex-wrap items-start gap-6">
            <BundleCard bundle={bundle} lang={lang} unlocked={m.isBundleUnlocked(bundle.id)} onUnlock={() => m.unlockBundle(bundle.id)} />
            <div className="space-y-3">
              <div className="flex flex-wrap gap-2">
                <button type="button" className={btn} onClick={() => (m.isBundleUnlocked(bundle.id) ? m.lockBundle(bundle.id) : m.unlockBundle(bundle.id))}>Toggle bundle unlock</button>
                <button type="button" className={btn} onClick={m.resetMockPurchases}>Reset mock purchases</button>
              </div>
              <ul className="space-y-1.5 text-sm" aria-label="Books in bundle">
                {mockBooks.map((b) => (
                  <li key={b.id} className="flex items-center gap-2">
                    <PriceBadge isFree={b.isFree} unlocked={m.isBookUnlocked(b.id)} priceUsd={b.priceUsd} priceBdt={b.priceBdt} lang={lang} />
                    <span>{b.title}</span>
                    {!b.isFree && (
                      <button type="button" className="text-xs font-semibold text-[#FF6B6B] underline" onClick={() => m.toggleBookUnlock(b.id)}>toggle</button>
                    )}
                  </li>
                ))}
              </ul>
              <p className="text-xs text-[#3D2C2E]/70">Direct unlocks: [{m.unlockedBookIds.join(", ")}] · Bundles: [{m.unlockedBundleIds.join(", ")}] · {label(lang, "preview")}: {paid.previewPages}</p>
            </div>
          </div>
        </section>
      </div>
    </div>
  );
}
