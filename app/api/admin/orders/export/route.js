import { NextResponse } from "next/server";
import { requireAdminApi } from "@/lib/auth/admin";
import { getAdminOrders } from "@/lib/admin-orders";
import { ORDER_SORTS, ORDER_TABS, filterOrders } from "@/lib/orders-filter";
import { ordersToCsv } from "@/lib/orders-csv";

export const dynamic = "force-dynamic";

/** GET /api/admin/orders/export?tab=&q=&gateway=&from=&to=&sort= : the filtered orders as storynest-orders.csv. Admin only. */
export async function GET(request) {
  const { response } = await requireAdminApi();
  if (response) return response;

  const p = new URL(request.url).searchParams;
  const get = (k) => (p.get(k) ?? "").slice(0, 200);
  const date = (k) => (/^\d{4}-\d{2}-\d{2}$/.test(get(k)) ? get(k) : "");
  const filters = {
    tab: ORDER_TABS.includes(get("tab")) ? get("tab") : "all",
    q: get("q"),
    gateway: get("gateway"),
    from: date("from"),
    to: date("to"),
    sort: ORDER_SORTS.includes(get("sort")) ? get("sort") : "newest",
  };

  const { orders, error } = await getAdminOrders();
  if (error) return NextResponse.json({ error }, { status: 500 });
  const csv = "\uFEFF" + ordersToCsv(filterOrders(orders, filters)); // BOM so Excel shows Bengali titles correctly
  return new NextResponse(csv, {
    headers: {
      "content-type": "text/csv; charset=utf-8",
      "content-disposition": 'attachment; filename="storynest-orders.csv"',
      "cache-control": "no-store",
    },
  });
}
