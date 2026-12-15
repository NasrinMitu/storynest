import { notFound } from "next/navigation";
import Reader from "@/components/Reader";
import { books, getBookById } from "@/data/booksData";

export const dynamicParams = false;

export function generateStaticParams() {
  return books.map((b) => ({ id: String(b.id) }));
}

export async function generateMetadata({ params }) {
  const { id } = await params;
  return { title: `Reading ${getBookById(id)?.title ?? "a story"}` };
}

export default async function ReadPage({ params }) {
  const { id } = await params;
  const book = getBookById(id);
  if (!book) notFound();
  return <Reader key={book.id} book={book} />;
}
