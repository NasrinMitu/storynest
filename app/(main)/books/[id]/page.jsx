import Image from "next/image";
import { notFound } from "next/navigation";
import BookActions from "@/components/BookActions";
import BookPriceBadge from "@/components/monetization/BookPriceBadge";
import Link from "next/link";
import { Star } from "lucide-react";
import { getBookWithPages } from "@/lib/books";
import { AGE_LEVELS } from "@/lib/constants";

export async function generateMetadata({ params }) {
  const { id } = await params;
  return { title: (await getBookWithPages(id))?.title };
}

export default async function BookDetailsPage({ params }) {
  const { id } = await params;
  const book = await getBookWithPages(id);
  if (!book) notFound();

  return (
    <div className="mx-auto grid max-w-5xl gap-10 px-4 py-12 md:grid-cols-2">
      <div className="relative mx-auto aspect-[3/4] w-full max-w-sm overflow-hidden rounded-2xl bg-secondary-accent/20 shadow-lg">
        <Image src={book.image} alt={`Cover of ${book.title}`} fill priority unoptimized={book.image.endsWith(".svg")} sizes="(min-width: 768px) 384px, 100vw" className="object-cover" />
      </div>
      <div className="space-y-5">
        <div>
          <div className="mb-2 flex flex-wrap items-center gap-2">
            <p className="text-sm font-bold uppercase tracking-wide text-primary-accent">{book.category}</p>
            <BookPriceBadge book={book} />
          </div>
          <h1 className="text-3xl font-extrabold md:text-4xl">{book.title}</h1>
          <p className="mt-1 text-text-dark/70">by {book.author}</p>
          <p className="mt-2 flex flex-wrap items-center gap-x-4 gap-y-1 text-sm font-semibold">
            {AGE_LEVELS[book.ageLevel] && <span>Ages {AGE_LEVELS[book.ageLevel].ages}</span>}
            {book.rating != null && (
              <span className="flex items-center gap-1"><Star size={16} className="fill-secondary-accent text-secondary-accent" aria-hidden="true" />{Number(book.rating).toFixed(1)}</span>
            )}
          </p>
        </div>
        <BookActions
          key={book.id}
          id={book.id}
          title={book.title}
          monetization={{ isFree: book.isFree, priceUsd: book.priceUsd, priceBdt: book.priceBdt, previewPages: book.previewPages }}
        />
        <p className="text-lg leading-relaxed">{book.description}</p>
        {book.collectionLinks?.length > 0 && (
          <ul aria-label="Collections" className="flex flex-wrap gap-2">
            {book.collectionLinks.map((c) => (
              <li key={c.id}>
                <Link href={`/books?collection=${encodeURIComponent(c.slug)}`} className="rounded-full bg-secondary-accent/40 px-3 py-1 text-sm font-semibold hover:bg-secondary-accent/70">{c.title}</Link>
              </li>
            ))}
          </ul>
        )}
      </div>
    </div>
  );
}
