"use client";

import Link from "next/link";
import { Heart } from "lucide-react";
import BookCard from "./BookCard";
import { useFavorites } from "@/context/FavoritesContext";
import { books } from "@/data/booksData";

export default function FavoritesList() {
  const { favorites, toggleFavorite, ready } = useFavorites();
  if (!ready) return <p role="status" className="py-16 text-center">Loading your favorites…</p>;

  const liked = books.filter((b) => favorites.includes(b.id));

  if (liked.length === 0) {
    return (
      <div className="space-y-4 py-16 text-center">
        <Heart className="mx-auto text-primary-accent" size={48} />
        <p className="text-lg">Your nest is empty. Tap the heart on a story to keep it here.</p>
        <Link href="/books" className="inline-block rounded-full bg-primary-accent px-6 py-2.5 font-semibold text-white hover:bg-primary-accent-hover">
          Browse Books
        </Link>
      </div>
    );
  }

  return (
    <ul className="grid gap-6 sm:grid-cols-2 md:grid-cols-3 lg:grid-cols-4">
      {liked.map((book) => (
        <li key={book.id} className="relative">
          <BookCard book={book} />
          <button
            type="button"
            onClick={() => toggleFavorite(book.id)}
            aria-label={`Remove ${book.title} from favorites`}
            className="absolute right-3 top-3 rounded-full bg-white p-2 shadow"
          >
            <Heart size={18} className="fill-primary-accent text-primary-accent" />
          </button>
        </li>
      ))}
    </ul>
  );
}
