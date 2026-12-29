import BookBuilder from "@/components/admin/BookBuilder";
import { getCategories, getCollections } from "@/lib/books";
import { normalizeTemplate } from "@/lib/constants";

export const metadata = { title: "New book" };

export default async function NewBookPage({ searchParams }) {
  const { template } = await searchParams;
  const value = normalizeTemplate(Array.isArray(template) ? template[0] : template);
  const [categories, collections] = await Promise.all([getCategories(), getCollections()]);
  return (
    <BookBuilder
      key={value}
      initialTemplate={value}
      categoryOptions={categories.map((c) => ({ name: c.name }))}
      collectionOptions={collections.map((c) => ({ id: c.id, title: c.title }))}
    />
  );
}
