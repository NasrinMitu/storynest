import Image from "next/image";
import { notFound } from "next/navigation";
import BookActions from "@/components/BookActions";
import { books, getBookById } from "@/data/booksData";

export const dynamicParams = false;

export function generateStaticParams() {
  return books.map((b) => ({ id: String(b.id) }));
}

export async function generateMetadata({ params }) {
  const { id } = await params;
  return { title: getBookById(id)?.title };
}

export default async function BookDetailsPage({ params }) {
  const { id } = await params;
  const book = getBookById(id);
  if (!book) notFound();

  return (
    <div className="mx-auto grid max-w-5xl gap-10 px-4 py-12 md:grid-cols-2">
      <div className="relative mx-auto aspect-[3/4] w-full max-w-sm overflow-hidden rounded-2xl bg-secondary-accent/20 shadow-lg">
        <Image src={book.image} alt={`Cover of ${book.title}`} fill priority sizes="(min-width: 768px) 384px, 100vw" className="object-cover" />
      </div>
      <div className="space-y-5">
        <div>
          <p className="text-sm font-bold uppercase tracking-wide text-primary-accent">{book.category}</p>
          <h1 className="text-3xl font-extrabold md:text-4xl">{book.title}</h1>
          <p className="mt-1 text-text-dark/70">by {book.author}</p>
        </div>
        <BookActions key={book.id} id={book.id} title={book.title} />
        <p className="text-lg leading-relaxed">{book.description}</p>
      </div>
    </div>
  );
}
