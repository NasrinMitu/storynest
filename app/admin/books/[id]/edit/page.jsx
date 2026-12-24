import { notFound } from "next/navigation";
import BookBuilder from "@/components/admin/BookBuilder";
import { getBookSchemaSupport, getBookWithPages } from "@/lib/books";

export const metadata = { title: "Edit book" };

export default async function EditBookPage({ params }) {
  const { id } = await params;
  const [book, schema] = await Promise.all([getBookWithPages(id), getBookSchemaSupport()]);
  if (!book) notFound();
  return <BookBuilder key={book.id} initial={book} pricingEnabled={schema.pricing} crudEnabled={schema.crud} collectionOptions={schema.collections} />;
}
