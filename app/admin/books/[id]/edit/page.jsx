import { notFound } from "next/navigation";
import BookBuilder from "@/components/admin/BookBuilder";
import { getBookWithPages, hasPricingColumns } from "@/lib/books";

export const metadata = { title: "Edit book" };

export default async function EditBookPage({ params }) {
  const { id } = await params;
  const book = await getBookWithPages(id);
  if (!book) notFound();
  return <BookBuilder key={book.id} initial={book} pricingEnabled={await hasPricingColumns()} />;
}
