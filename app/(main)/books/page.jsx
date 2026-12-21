import Link from "next/link";
import BooksResults from "@/components/BooksResults";
import Notice from "@/components/Notice";
import AccessPills from "@/components/monetization/AccessPills";
import { getBooks } from "@/lib/books";
import { AGE_LEVELS, CATEGORIES } from "@/lib/constants";
import { SHOW_MOCK_CATALOG, filterMockBooks, withMonetization } from "@/lib/mock-store";

const first = (v) => String(Array.isArray(v) ? v[0] : (v ?? "")).trim();

export async function generateMetadata({ searchParams }) {
  const sp = await searchParams;
  return {
    title: "Books",
    alternates: { canonical: "/books" },
    // Search result pages shouldn't be indexed, but their links can still be followed.
    ...(first(sp.q) && { robots: { index: false, follow: true } }),
  };
}
const field = "rounded-full border border-muted-gray/50 bg-white px-3 py-2 text-sm";

export default async function BooksPage({ searchParams }) {
  const sp = await searchParams;
  const q = first(sp.q);
  const category = first(sp.category);
  const age = first(sp.age);
  const filtered = Boolean(q || category || age);

  const { books: dbBooks, error } = await getBooks({ q, category, age });
  const { books: all } = filtered ? await getBooks() : { books: dbBooks };
  const categories = [...new Set([...CATEGORIES, ...all.map((b) => b.category)])];
  // Books without monetization fields come back as free. The mock catalog only shows in development (see lib/mock-store.js).
  const books = [...dbBooks, ...(SHOW_MOCK_CATALOG ? filterMockBooks({ q, category, age }) : [])].map(withMonetization);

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
        <AccessPills />
      </form>

      {error && <Notice>Couldn&apos;t load books: {error}</Notice>}

      {!error && books.length === 0 ? (
        <p className="px-4 py-16 text-center text-lg">
          {filtered ? "No books matched. Try different words or filters." : "No books yet. Check back soon!"}
        </p>
      ) : (
        <BooksResults books={books} filtered={filtered} />
      )}
    </div>
  );
}
