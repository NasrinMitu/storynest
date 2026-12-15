import { notFound } from "next/navigation";
import Reader from "@/components/Reader";
import { getBookWithPages } from "@/lib/books";

export async function generateMetadata({ params }) {
  const { id } = await params;
  return { title: `Reading ${(await getBookWithPages(id))?.title ?? "a story"}` };
}

export default async function ReadPage({ params }) {
  const { id } = await params;
  const book = await getBookWithPages(id);
  if (!book) notFound();
  return <Reader key={book.id} book={book} />;
}
