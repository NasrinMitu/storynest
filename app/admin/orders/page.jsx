import OrdersManager from "@/components/admin/OrdersManager";

export const metadata = { title: "Orders" };

export default async function AdminOrdersPage({ searchParams }) {
  const { order } = await searchParams;
  // /admin/orders?order=SN-1042 opens that order's drawer straight away.
  const initialOrder = (Array.isArray(order) ? order[0] : order)?.trim().slice(0, 40) || null;
  return <OrdersManager initialOrder={initialOrder} />;
}
