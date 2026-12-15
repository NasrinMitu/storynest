import Link from "next/link";
import BooksCarousel from "@/components/BooksCarousel";
import { books, featuredBooks, nighttimeBooks } from "@/data/booksData";

export const metadata = { title: "Books" };

export default async function BooksPage({ searchParams }) {
  const { q } = await searchParams;
  const query = String(Array.isArray(q) ? q[0] : q ?? "").trim();
  const needle = query.toLowerCase();
  const matches = (list) =>
    list.filter((b) => [b.title, b.author, b.category, b.description].some((v) => v.toLowerCase().includes(needle)));

  const sections = [
    ["Featured Books", matches(featuredBooks)],
    ["Nighttime Stories", matches(nighttimeBooks)],
  ].filter(([, list]) => list.length > 0);

  return (
    <div className="py-4">
      <h1 className="sr-only">Books</h1>
      {query && (
        <p className="px-4 pt-4 md:px-12 lg:px-24">
          {matches(books).length} result(s) for “{query}”.{" "}
          <Link href="/books" className="font-semibold text-primary-accent underline">Clear search</Link>
        </p>
      )}
      {sections.length === 0 ? (
        <p className="px-4 py-16 text-center text-lg">No books matched. Try another title, author or category.</p>
      ) : (
        sections.map(([title, list]) => <BooksCarousel key={`${title}-${needle}`} title={title} books={list} />)
      )}
    </div>
  );
}
