import Image from "next/image";
import Link from "next/link";
import { Check } from "lucide-react";
import BundleSummaryPill from "@/components/monetization/BundleSummaryPill";
import { AGE_LEVELS } from "@/lib/constants";
import { formatPrice, getBundleStats, toBengaliDigits } from "@/lib/mock-store";
import { label } from "@/lib/monetization-labels";

/**
 * 4:5 cover card for a bundle, with age tag, localized title, summary pills and a price button.
 * The button calls `onUnlock`; once `unlocked` it turns into a green, disabled "Unlocked" state.
 *
 * Pass `href` to make the cover and title link to the bundle page.
 *
 * @param {{ bundle: import("@/lib/mock-store").Bundle, lang?: "en" | "bn", unlocked?: boolean, onUnlock?: () => void, href?: string, className?: string }} props
 */
export default function BundleCard({ bundle, lang = "en", unlocked = false, onUnlock, href, className = "" }) {
  const stats = getBundleStats(bundle);
  const ages = AGE_LEVELS[bundle.ageLevel]?.ages.replace("-", "–");
  const title = lang === "bn" ? bundle.titleBn : bundle.title;

  return (
    <article className={`flex w-full max-w-xs flex-col overflow-hidden rounded-2xl border border-[#3D2C2E]/10 bg-white text-[#3D2C2E] shadow-md ${className}`}>
      <div className="relative aspect-[4/5] w-full bg-[#FFF8F0]">
        {/* The mock cover is an SVG, which next/image can't optimize. */}
        <Image src={bundle.coverUrl} alt="" fill unoptimized sizes="320px" className="object-cover" />
        {href && <Link href={href} aria-hidden="true" tabIndex={-1} className="absolute inset-0" />}
      </div>
      <div className="flex flex-1 flex-col gap-3 bg-[#FFF8F0] p-4">
        {ages && (
          <span className="w-fit shrink-0 whitespace-nowrap rounded-full bg-[#FFD166]/40 px-2.5 py-1 text-xs font-bold leading-normal">
            {lang === "bn" ? "বয়স" : "Ages"} {lang === "bn" ? toBengaliDigits(ages) : ages}
          </span>
        )}
        <h3 className="text-lg font-bold leading-snug">
          {href ? <Link href={href} className="hover:text-[#FF6B6B]">{title}</Link> : title}
        </h3>
        <BundleSummaryPill freeCount={stats.freeCount} paidCount={stats.paidCount} savingsPercent={stats.savingsPercent} lang={lang} />
        {unlocked ? (
          <button type="button" disabled className="mt-auto inline-flex w-full items-center justify-center gap-1.5 whitespace-nowrap rounded-full bg-[#06D6A0] px-4 py-2.5 text-sm font-bold leading-normal text-white">
            <Check size={16} strokeWidth={3} aria-hidden="true" />
            {label(lang, "unlocked")}
          </button>
        ) : (
          <button
            type="button"
            onClick={onUnlock}
            className="mt-auto inline-flex w-full items-center justify-center whitespace-nowrap rounded-full bg-[#FF6B6B] px-4 py-2.5 text-sm font-bold leading-normal text-white transition-colors hover:bg-[#E05252]"
          >
            {label(lang, "unlockBundle")} · {formatPrice(bundle.priceUsd, bundle.priceBdt, lang)}
          </button>
        )}
      </div>
    </article>
  );
}
