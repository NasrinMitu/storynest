"use client";

import { useState } from "react";
import Link from "next/link";
import { Heart, Share2 } from "lucide-react";
import { useFavorites } from "@/context/FavoritesContext";

export default function BookActions({ id, title }) {
  const { isFavorite, toggleFavorite, ready } = useFavorites();
  const [status, setStatus] = useState("");
  const liked = isFavorite(id);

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

  return (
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
        <Link href={`/books/${id}/read`} className="rounded-full bg-primary-accent px-7 py-2.5 font-semibold text-white hover:bg-primary-accent-hover">
          Read Now
        </Link>
      </div>
      <p role="status" className="text-sm text-text-dark/70">{status}</p>
    </div>
  );
}
