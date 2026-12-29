import BooksManager from "@/components/admin/BooksManager";
import { getAdminBooks, getCategories, getCollections } from "@/lib/books";

export const metadata = { title: "Books" };

export default async function AdminBooksPage({ searchParams }) {
  const { q } = await searchParams;
  const initialQuery = (Array.isArray(q) ? q[0] : q)?.trim().slice(0, 80) ?? "";
  const [{ books, error }, categories, collections] = await Promise.all([getAdminBooks(), getCategories(), getCollections()]);
  // key: a new search from the top bar remounts the table with that search applied.
  return (
    <BooksManager
      key={initialQuery}
      books={books}
      categoryOptions={categories.map((c) => ({ name: c.name }))}
      collectionOptions={collections.map((c) => ({ id: c.id, title: c.title }))}
      initialQuery={initialQuery}
      loadError={error}
    />
  );
}
