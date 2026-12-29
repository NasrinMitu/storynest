"use client";

import Image from "next/image";
import Link from "next/link";
import PriceBadge from "@/components/monetization/PriceBadge";
import { useLanguage } from "@/context/LanguageContext";
import { useMonetization } from "@/context/MonetizationContext";
import { getBookMonetization } from "@/lib/mock-store";

export default function BookCard({ book }) {
  const { lang } = useLanguage();
  const { isBookUnlocked } = useMonetization();
  const { isFree, priceUsd, priceBdt } = getBookMonetization(book);

  return (
    <article className="flex h-full flex-col overflow-hidden rounded-2xl bg-white shadow-md transition hover:-translate-y-1 hover:shadow-lg">
      <Link href={`/books/${book.id}`} className="relative block aspect-[3/4] bg-secondary-accent/20">
        <Image
          src={book.image}
          alt={`Cover of ${book.title}`}
          fill
          unoptimized={book.image.endsWith(".svg")}
          sizes="(min-width: 1024px) 25vw, (min-width: 768px) 33vw, (min-width: 640px) 50vw, 100vw"
          className="object-cover"
        />
        <PriceBadge overlay isFree={isFree} unlocked={isBookUnlocked(book)} priceUsd={priceUsd} priceBdt={priceBdt} lang={lang} />
      </Link>
      <div className="flex flex-1 flex-col gap-2 p-4">
        <h3 className="font-bold">
          <Link href={`/books/${book.id}`} className="hover:text-primary-accent">{book.title}</Link>
        </h3>
        <p className="line-clamp-2 text-sm text-text-dark/75">{book.description}</p>
        {book.collections?.length > 0 && (
          <ul aria-label="Collections" className="flex flex-wrap gap-1.5">
            {book.collections.slice(0, 2).map((name) => <li key={name} className="rounded-full bg-secondary-accent/40 px-2.5 py-0.5 text-xs font-semibold">{name}</li>)}
          </ul>
        )}
        <Link
          href={`/books/${book.id}/read`}
          className="mt-auto self-start rounded-full bg-primary-accent px-4 py-1.5 text-sm font-semibold text-white hover:bg-primary-accent-hover"
        >
          Read Now
        </Link>
      </div>
    </article>
  );
}
