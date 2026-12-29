import OrdersManager from "@/components/admin/OrdersManager";
import { requireAdmin } from "@/lib/auth/admin";
import { getAdminOrders } from "@/lib/admin-orders";

export const metadata = { title: "Orders" };

export default async function AdminOrdersPage({ searchParams }) {
  await requireAdmin({ redirectTo: "/sign-in?next=/admin/orders" }); // the order list uses the service role, so check the admin first
  const { order } = await searchParams;
  // /admin/orders?order=SN-1042 opens that order's drawer straight away.
  const initialOrder = (Array.isArray(order) ? order[0] : order)?.trim().slice(0, 40) || null;
  const { orders, error } = await getAdminOrders();
  return <OrdersManager orders={orders} loadError={error} initialOrder={initialOrder} />;
}
