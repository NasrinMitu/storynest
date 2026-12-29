import AdminOverview from "@/components/admin/AdminOverview";
import { getAdminOrders } from "@/lib/admin-orders";
import { getAdminBooks } from "@/lib/books";

export const metadata = { title: "Overview" };

export default async function AdminHomePage() {
  const [{ books }, { orders }] = await Promise.all([getAdminBooks(), getAdminOrders()]); // the admin proxy/layout already checked who is asking
  // Only what the overview needs goes to the browser.
  const slim = books.map((b) => ({ id: b.id, status: b.status, isFree: b.isFree, priceUsd: b.priceUsd, priceBdt: b.priceBdt }));
  const slimOrders = orders.slice(0, 500).map((o) => ({ id: o.id, itemType: o.itemType, itemId: o.itemId, itemTitle: o.itemTitle, customerEmail: o.customerEmail, currency: o.currency, amount: o.amount, status: o.status, createdAt: o.createdAt }));
  return <AdminOverview books={slim} orders={slimOrders} />;
}
