"use client";

import { useState } from "react";
import Link from "next/link";
import { Heart, Share2 } from "lucide-react";
import BundleUpsell from "@/components/monetization/BundleUpsell";
import { useFavorites } from "@/context/FavoritesContext";
import { useLanguage } from "@/context/LanguageContext";
import { useMonetization } from "@/context/MonetizationContext";
import { formatPrice, getBookMonetization } from "@/lib/mock-store";
import { fmt, label } from "@/lib/monetization-labels";

export default function BookActions({ id, title, monetization }) {
  const { isFavorite, toggleFavorite, ready } = useFavorites();
  const { lang } = useLanguage();
  const { isBookUnlocked, openUnlock } = useMonetization();
  const [status, setStatus] = useState("");
  const liked = isFavorite(id);

  // Books without monetization fields are free.
  const m = getBookMonetization({ id, ...monetization });
  const locked = !isBookUnlocked({ id, ...m });

  const share = async () => {
    const url = window.location.href;
    try {
      if (navigator.share) {
        await navigator.share({ title, url });
      } else {
        await navigator.clipboard.writeText(url);
        setStatus("Link copied!");
      }
    } catch (error) {
      if (error?.name !== "AbortError") setStatus("Couldn't share. Copy the address from your browser.");
    }
  };

  const round = "rounded-full border border-muted-gray/50 bg-white p-2.5 hover:border-primary-accent";
  const primary = "rounded-full bg-primary-accent px-7 py-2.5 font-semibold text-white hover:bg-primary-accent-hover";

  return (
    <div className="space-y-4">
      <div className="space-y-2">
        <div className="flex flex-wrap items-center gap-3">
          <button
            type="button"
            disabled={!ready}
            onClick={() => toggleFavorite(id)}
            aria-pressed={liked}
            aria-label={liked ? "Remove from favorites" : "Add to favorites"}
            className={round}
          >
            <Heart className={liked ? "fill-primary-accent text-primary-accent" : ""} />
          </button>
          <button type="button" onClick={share} aria-label="Share this book" className={round}>
            <Share2 />
          </button>
          {locked ? (
            <>
              {m.previewPages > 0 && (
                <Link href={`/books/${id}/read`} className={primary}>
                  {fmt(lang, m.previewPages === 1 ? "readFreePreviewOne" : "readFreePreview", { n: m.previewPages })}
                </Link>
              )}
              <button
                type="button"
                onClick={() => openUnlock({ book: { id, title, priceUsd: m.priceUsd, priceBdt: m.priceBdt } })}
                className="rounded-full border-2 border-[#FFD166] bg-[#FFD166]/20 px-6 py-2 font-semibold text-[#3D2C2E] transition-colors hover:bg-[#FFD166]/40"
              >
                {fmt(lang, "buyBook", { price: formatPrice(m.priceUsd, m.priceBdt, lang) })}
              </button>
            </>
          ) : (
            <Link href={`/books/${id}/read`} className={primary}>
              {lang === "bn" ? label(lang, "readNow") : "Read Now"}
            </Link>
          )}
        </div>
        <p role="status" className="text-sm text-text-dark/70">{status}</p>
      </div>
      {locked && <BundleUpsell bookId={id} priceUsd={m.priceUsd} priceBdt={m.priceBdt} />}
    </div>
  );
}
