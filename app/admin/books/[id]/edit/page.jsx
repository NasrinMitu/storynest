import { notFound } from "next/navigation";
import BookBuilder from "@/components/admin/BookBuilder";
import { getBookWithPages, getCategories, getCollections } from "@/lib/books";

export const metadata = { title: "Edit book" };

export default async function EditBookPage({ params }) {
  const { id } = await params;
  // getBookWithPages signs private page images for the admin so thumbnails of paid pages still show.
  const [book, categories, collections] = await Promise.all([getBookWithPages(id), getCategories(), getCollections()]);
  if (!book) notFound();
  return (
    <BookBuilder
      key={book.id}
      initial={book}
      categoryOptions={categories.map((c) => ({ name: c.name }))}
      collectionOptions={collections.map((c) => ({ id: c.id, title: c.title }))}
    />
  );
}
