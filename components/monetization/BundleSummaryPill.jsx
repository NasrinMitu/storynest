import { label, localizeNumber } from "@/lib/monetization-labels";

/**
 * "2 Free • 4 Paid" chip with a coral "Save 35%" pill next to it.
 *
 * @param {{ freeCount: number, paidCount: number, savingsPercent?: number, lang?: "en" | "bn", className?: string }} props
 */
export default function BundleSummaryPill({ freeCount, paidCount, savingsPercent = 0, lang = "en", className = "" }) {
  const n = (v) => localizeNumber(v, lang);
  return (
    <div className={`flex flex-wrap items-center gap-1.5 ${className}`}>
      <span className="inline-flex shrink-0 items-center whitespace-nowrap rounded-full border border-[#3D2C2E]/15 bg-white px-2.5 py-1 text-xs font-semibold leading-normal text-[#3D2C2E]">
        {n(freeCount)} {label(lang, "free")} • {n(paidCount)} {label(lang, "paid")}
      </span>
      {savingsPercent > 0 && (
        <span className="inline-flex shrink-0 items-center whitespace-nowrap rounded-full bg-[#FF6B6B] px-2.5 py-1 text-xs font-bold leading-normal text-white">
          {label(lang, "save")} {n(savingsPercent)}%
        </span>
      )}
    </div>
  );
}
