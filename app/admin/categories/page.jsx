import CategoriesManager from "@/components/admin/CategoriesManager";
import { getCategories, getCategoryCounts } from "@/lib/books";

export const metadata = { title: "Categories" };

export default async function AdminCategoriesPage() {
  const [categories, counts] = await Promise.all([getCategories(), getCategoryCounts()]);
  return <CategoriesManager categories={categories} counts={counts} />;
}
