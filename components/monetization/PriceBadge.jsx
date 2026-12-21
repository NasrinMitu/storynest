import { Check, Lock } from "lucide-react";
import { label } from "@/lib/monetization-labels";
import { formatPrice } from "@/lib/mock-store";

const base = "inline-flex shrink-0 items-center gap-1 whitespace-nowrap rounded-full px-2.5 py-1 text-xs font-bold leading-normal";

/**
 * Price pill for book covers and cards.
 * Free books show "Free"; paid books show "Unlocked" once owned, otherwise a lock and the price.
 * Pass `overlay` to pin it to the top-left of a `relative` cover.
 *
 * @param {{ isFree?: boolean, unlocked?: boolean, priceUsd?: number, priceBdt?: number, lang?: "en" | "bn", overlay?: boolean, className?: string }} props
 */
export default function PriceBadge({ isFree = false, unlocked = false, priceUsd = 0, priceBdt = 0, lang = "en", overlay = false, className = "" }) {
  const position = overlay ? "absolute left-3 top-3 z-10 shadow-sm" : "";
  const cls = `${base} ${position} ${className}`;

  if (isFree) return <span className={`${cls} bg-[#06D6A0] text-white`}>{label(lang, "free")}</span>;

  if (unlocked) {
    return (
      <span className={`${cls} border border-[#06D6A0] bg-[#FFF8F0] text-[#06A67A]`}>
        <Check size={12} strokeWidth={3} aria-hidden="true" />
        {label(lang, "unlocked")}
      </span>
    );
  }

  return (
    <span className={`${cls} bg-[#FFD166] text-[#3D2C2E]`}>
      <Lock size={12} strokeWidth={2.5} aria-hidden="true" />
      {formatPrice(priceUsd, priceBdt, lang)}
    </span>
  );
}
