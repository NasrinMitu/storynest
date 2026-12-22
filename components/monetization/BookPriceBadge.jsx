"use client";

import PriceBadge from "@/components/monetization/PriceBadge";
import { useLanguage } from "@/context/LanguageContext";
import { useMonetization } from "@/context/MonetizationContext";
import { getBookMonetization } from "@/lib/mock-store";

/** Price (or "Unlocked") pill for a paid book's detail page. Free books show nothing. */
export default function BookPriceBadge({ book }) {
  const { lang } = useLanguage();
  const { isBookUnlocked } = useMonetization();
  const m = getBookMonetization(book);
  if (m.isFree) return null;
  return <PriceBadge unlocked={isBookUnlocked(book)} priceUsd={m.priceUsd} priceBdt={m.priceBdt} lang={lang} />;
}
