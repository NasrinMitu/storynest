import Image from "next/image";
import Link from "next/link";

export default function BookCard({ book }) {
  return (
    <article className="flex h-full flex-col overflow-hidden rounded-2xl bg-white shadow-md transition hover:-translate-y-1 hover:shadow-lg">
      <Link href={`/books/${book.id}`} className="relative block aspect-[3/4] bg-secondary-accent/20">
        <Image
          src={book.image}
          alt={`Cover of ${book.title}`}
          fill
          sizes="(min-width: 1024px) 25vw, (min-width: 768px) 33vw, (min-width: 640px) 50vw, 100vw"
          className="object-cover"
        />
      </Link>
      <div className="flex flex-1 flex-col gap-2 p-4">
        <h3 className="font-bold">
          <Link href={`/books/${book.id}`} className="hover:text-primary-accent">{book.title}</Link>
        </h3>
        <p className="line-clamp-2 text-sm text-text-dark/75">{book.description}</p>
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
