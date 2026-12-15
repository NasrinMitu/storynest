import Link from "next/link";
import BooksCarousel from "@/components/BooksCarousel";
import BookGrid from "@/components/BookGrid";
import Notice from "@/components/Notice";
import { getBooks } from "@/lib/books";
import { AGE_LEVELS, CATEGORIES } from "@/lib/constants";

export const metadata = { title: "Books" };

const first = (v) => String(Array.isArray(v) ? v[0] : (v ?? "")).trim();
const field = "rounded-full border border-muted-gray/50 bg-white px-3 py-2 text-sm";

export default async function BooksPage({ searchParams }) {
  const sp = await searchParams;
  const q = first(sp.q);
  const category = first(sp.category);
  const age = first(sp.age);
  const filtered = Boolean(q || category || age);

  const { books, error } = await getBooks({ q, category, age });
  const { books: all } = filtered ? await getBooks() : { books };
  const categories = [...new Set([...CATEGORIES, ...all.map((b) => b.category)])];

  const byCategory = [...new Set(books.map((b) => b.category))].map((c) => [c, books.filter((b) => b.category === c)]);
  const featured = books.filter((b) => b.featured);

  return (
    <div className="px-0 py-8">
      <h1 className="sr-only">Books</h1>
      <form method="get" role="search" className="flex flex-wrap items-center gap-3 px-4 md:px-12 lg:px-24">
        <input name="q" type="search" defaultValue={q} placeholder="Search books..." aria-label="Search books" className={`${field} min-w-48 flex-1`} />
        <select name="category" defaultValue={category} aria-label="Category" className={field}>
          <option value="">All categories</option>
          {categories.map((c) => <option key={c}>{c}</option>)}
        </select>
        <select name="age" defaultValue={age} aria-label="Age level" className={field}>
          <option value="">All ages</option>
          {Object.entries(AGE_LEVELS).map(([n, l]) => <option key={n} value={n}>Level {n}: {l.name} ({l.ages})</option>)}
        </select>
        <button type="submit" className="rounded-full bg-primary-accent px-5 py-2 text-sm font-semibold text-white hover:bg-primary-accent-hover">Filter</button>
        {filtered && <Link href="/books" className="text-sm font-semibold text-primary-accent underline">Clear</Link>}
      </form>

      {error && <Notice>Couldn&apos;t load books: {error}</Notice>}

      {!error && books.length === 0 ? (
        <p className="px-4 py-16 text-center text-lg">
          {filtered ? "No books matched. Try different words or filters." : "No books yet. Check back soon!"}
        </p>
      ) : filtered ? (
        <div className="px-4 py-8 md:px-12 lg:px-24">
          <p className="mb-4">{books.length} book(s) found.</p>
          <BookGrid books={books} />
        </div>
      ) : (
        <>
          {featured.length > 0 && <BooksCarousel title="Featured Books" books={featured} />}
          {byCategory.map(([c, list]) => <BooksCarousel key={c} title={c} books={list} />)}
        </>
      )}
    </div>
  );
}
