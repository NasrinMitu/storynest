import BookBuilder from "@/components/admin/BookBuilder";
import { hasPricingColumns } from "@/lib/books";
import { normalizeTemplate } from "@/lib/constants";

export const metadata = { title: "New book" };

export default async function NewBookPage({ searchParams }) {
  const { template } = await searchParams;
  const value = normalizeTemplate(Array.isArray(template) ? template[0] : template);
  return <BookBuilder key={value} initialTemplate={value} pricingEnabled={await hasPricingColumns()} />;
}
