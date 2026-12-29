import AdminOverview from "@/components/admin/AdminOverview";
import { getAdminBooks } from "@/lib/books";

export const metadata = { title: "Overview" };

export default async function AdminHomePage() {
  const { books } = await getAdminBooks();
  // Only what the overview needs goes to the browser.
  const slim = books.map((b) => ({ id: b.id, status: b.status, isFree: b.isFree, priceUsd: b.priceUsd, priceBdt: b.priceBdt }));
  return <AdminOverview books={slim} />;
}
