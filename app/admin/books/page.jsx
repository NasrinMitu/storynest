import BooksManager from "@/components/admin/BooksManager";
import { getAdminBooks, getBookSchemaSupport } from "@/lib/books";

export const metadata = { title: "Books" };

export default async function AdminBooksPage({ searchParams }) {
  const { q } = await searchParams;
  const initialQuery = (Array.isArray(q) ? q[0] : q)?.trim().slice(0, 80) ?? "";
  const [{ books, error }, schema] = await Promise.all([getAdminBooks(), getBookSchemaSupport()]);
  // key: a new search from the top bar remounts the table with that search applied.
  return <BooksManager key={initialQuery} books={books} support={{ pricing: schema.pricing, crud: schema.crud }} initialQuery={initialQuery} loadError={error} />;
}
