"use client";

import Link from "next/link";
import { useLanguage } from "@/context/LanguageContext";
import { useMonetization } from "@/context/MonetizationContext";
import { formatPrice, getBundleForBook, getBookMonetization, getBundleStats } from "@/lib/mock-store";
import { fmt, label, localizeNumber } from "@/lib/monetization-labels";

/** "Part of the … Bundle" card with a single-book vs bundle price comparison. Renders nothing if the book isn't in a bundle. */
export default function BundleUpsell({ bookId }) {
  const { lang } = useLanguage();
  const { publishedBundles } = useMonetization();
  const bundle = getBundleForBook(bookId, publishedBundles);
  if (!bundle) return null;

  const stats = getBundleStats(bundle);
  const { priceUsd, priceBdt } = getBookMonetization({ id: bookId });
  const n = (v) => localizeNumber(v, lang);
  const pct = n(stats.savingsPercent);

  return (
    <Link
      href={`/bundles/${bundle.slug}`}
      className="block rounded-2xl border-2 border-[#FFD166] bg-[#FFF8F0] p-4 text-[#3D2C2E] transition-colors hover:bg-[#FFD166]/15 sm:p-5"
    >
      <p className="leading-relaxed">
        {lang === "bn" ? (
          <>
            <strong>{bundle.titleBn}</strong> বান্ডেলের অংশ ({n(stats.freeCount)}টি ফ্রি + {n(stats.paidCount)}টি পেইড) — {n(stats.paidCount)}টিই আনলক করে {pct}% সাশ্রয় করুন
          </>
        ) : (
          <>
            Part of the <strong>{bundle.title}</strong> Bundle ({stats.freeCount} free + {stats.paidCount} paid) — unlock all {stats.paidCount} and save {pct}%
          </>
        )}
      </p>
      <dl className="mt-3 grid grid-cols-2 gap-3 text-sm">
        <div className="rounded-xl bg-white p-3">
          <dt className="text-[#3D2C2E]/70">{label(lang, "thisBookAlone")}</dt>
          <dd className="mt-0.5 text-lg font-extrabold">{formatPrice(priceUsd, priceBdt, lang)}</dd>
        </div>
        <div className="rounded-xl bg-white p-3">
          <dt className="text-[#3D2C2E]/70">{fmt(lang, "allPaidInBundle", { n: stats.paidCount })}</dt>
          <dd className="mt-0.5 text-lg font-extrabold text-[#06A67A]">
            {formatPrice(bundle.priceUsd, bundle.priceBdt, lang)}{" "}
            <s className="text-sm font-medium text-[#3D2C2E]/60">{formatPrice(stats.separatePriceUsd, stats.separatePriceBdt, lang)}</s>
          </dd>
        </div>
      </dl>
      <p className="mt-3 text-sm font-bold text-[#FF6B6B]">{label(lang, "viewBundle")} →</p>
    </Link>
  );
}
