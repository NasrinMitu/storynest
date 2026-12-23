"use client";

import { useMonetization } from "@/context/MonetizationContext";
import { GATEWAY_LABELS, formatAmount } from "@/lib/mock-store";

const STATUS = {
  paid: { text: "Paid", cls: "bg-[#06D6A0]/20 text-[#04785A]" },
  pending: { text: "Pending", cls: "bg-[#FFD166]/50 text-[#3D2C2E]" },
  refunded: { text: "Refunded", cls: "bg-[#9CA3AF]/25 text-[#4B5563]" },
};

const date = (iso) => new Date(iso).toLocaleString("en-GB", { day: "2-digit", month: "short", year: "numeric", hour: "2-digit", minute: "2-digit" });

/** Read-only orders list. Rows come from the mock store; the shape maps onto a future Supabase `orders` table. */
export default function OrdersTable() {
  const { orders } = useMonetization();

  return (
    <>
      <div className="mb-2 flex flex-wrap items-center justify-between gap-3">
        <h1 className="text-3xl font-bold">Orders</h1>
      </div>
      <p className="mb-6 text-sm text-text-dark/70">Preview data. Orders created with “Simulate Purchase” are saved in this browser only; no real payments are taken.</p>

      {orders.length === 0 ? (
        <p className="rounded-2xl bg-white p-10 text-center shadow">No orders yet.</p>
      ) : (
        <div className="overflow-x-auto rounded-2xl bg-white shadow">
          <table className="w-full min-w-[46rem] text-left text-sm">
            <thead className="bg-secondary-accent/30 text-xs uppercase tracking-wide">
              <tr>
                {["Date", "User", "Item", "Gateway", "Amount", "Status"].map((h) => <th key={h} scope="col" className="px-4 py-3">{h}</th>)}
              </tr>
            </thead>
            <tbody className="divide-y divide-secondary-accent/30">
              {orders.map((o) => {
                const s = STATUS[o.status] ?? STATUS.pending;
                return (
                  <tr key={o.id}>
                    <td className="whitespace-nowrap px-4 py-3">{date(o.createdAt)}</td>
                    <td className="px-4 py-3">{o.userEmail}</td>
                    <td className="px-4 py-3">
                      <span className="font-semibold">{o.itemTitle}</span>
                      <span className="ml-2 text-xs uppercase tracking-wide text-text-dark/60">{o.itemType}</span>
                    </td>
                    <td className="px-4 py-3">{GATEWAY_LABELS[o.gateway] ?? o.gateway}</td>
                    <td className="whitespace-nowrap px-4 py-3 font-semibold">{formatAmount(o.amount, o.currency)}</td>
                    <td className="px-4 py-3"><span className={`rounded-full px-2.5 py-1 text-xs font-bold ${s.cls}`}>{s.text}</span></td>
                  </tr>
                );
              })}
            </tbody>
          </table>
        </div>
      )}
    </>
  );
}
