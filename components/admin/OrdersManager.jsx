"use client";

import { useMemo, useState } from "react";
import { Download, Eye } from "lucide-react";
import { useMonetization } from "@/context/MonetizationContext";
import { ORDER_GATEWAYS, formatAmount } from "@/lib/mock-store";
import { downloadCsv, ordersToCsv } from "@/lib/orders-csv";
import OrderDrawer from "./OrderDrawer";
import { StatusPill, dayKey, shortDate } from "./order-ui";

const TABS = [
  ["all", "All"],
  ["pending", "Pending"],
  ["paid", "Paid"],
  ["failed", "Failed"],
  ["refunded", "Refunded"],
];
const SORTS = [
  ["newest", "Newest"],
  ["oldest", "Oldest"],
  ["high", "Amount: High to Low"],
  ["low", "Amount: Low to High"],
];
const BDT_PER_USD = 120; // only used to order mixed-currency amounts when sorting
const inUsd = (o) => (o.currency === "BDT" ? o.amount / BDT_PER_USD : o.amount);
const field = "h-10 rounded-full border border-[#3D2C2E]/15 bg-white px-3 text-sm focus:border-[#FF6B6B] focus:outline-none focus:ring-2 focus:ring-[#FF6B6B]/20";

/** Orders list for /admin/orders. Rows come from the mock store, which "Simulate Purchase" in the checkout preview adds to. */
export default function OrdersManager({ initialOrder = null }) {
  const { orders } = useMonetization();
  const [tab, setTab] = useState("all");
  const [q, setQ] = useState("");
  const [gateway, setGateway] = useState("");
  const [from, setFrom] = useState("");
  const [to, setTo] = useState("");
  const [sort, setSort] = useState("newest");
  const [openId, setOpenId] = useState(initialOrder);

  const counts = useMemo(() => Object.fromEntries(TABS.map(([k]) => [k, k === "all" ? orders.length : orders.filter((o) => o.status === k).length])), [orders]);

  const rows = useMemo(() => {
    const term = q.trim().toLowerCase();
    const list = orders.filter((o) => {
      if (tab !== "all" && o.status !== tab) return false;
      if (gateway && o.gateway !== gateway) return false;
      if (term && ![o.customerEmail, o.id, o.transactionId].some((v) => v?.toLowerCase().includes(term))) return false;
      const day = dayKey(o.createdAt);
      if (from && day < from) return false;
      if (to && day > to) return false;
      return true;
    });
    const by = {
      newest: (a, b) => new Date(b.createdAt) - new Date(a.createdAt),
      oldest: (a, b) => new Date(a.createdAt) - new Date(b.createdAt),
      high: (a, b) => inUsd(b) - inUsd(a),
      low: (a, b) => inUsd(a) - inUsd(b),
    }[sort];
    return list.sort(by);
  }, [orders, tab, q, gateway, from, to, sort]);

  const filtered = tab !== "all" || q || gateway || from || to;
  const clear = () => {
    setTab("all");
    setQ("");
    setGateway("");
    setFrom("");
    setTo("");
  };
  const open = orders.find((o) => o.id === openId) ?? null;

  return (
    <>
      <div className="mb-2 flex flex-wrap items-center justify-between gap-3">
        <h1 className="flex items-center gap-3 text-3xl font-bold">
          Orders
          <span aria-label={filtered ? `${rows.length} of ${orders.length} orders` : `${orders.length} orders`} className="rounded-full bg-[#FFD166]/50 px-3 py-0.5 text-base font-bold">
            {filtered ? `${rows.length} of ${orders.length}` : orders.length}
          </span>
        </h1>
        <button
          type="button"
          disabled={rows.length === 0}
          onClick={() => downloadCsv("storynest-orders.csv", ordersToCsv(rows))}
          className="inline-flex items-center gap-2 rounded-full border border-[#3D2C2E]/20 bg-white px-5 py-2.5 font-semibold hover:bg-[#FFD166]/20 disabled:cursor-not-allowed disabled:opacity-45"
        >
          <Download size={18} aria-hidden="true" /> Export CSV
        </button>
      </div>
      <p className="mb-6 text-sm text-[#3D2C2E]/70">Preview data. Orders from “Simulate Purchase” are saved in this browser only; no real payments are taken.</p>

      <div role="tablist" aria-label="Order status" className="no-scrollbar mb-4 flex gap-2 overflow-x-auto pb-1">
        {TABS.map(([key, text]) => (
          <button
            key={key}
            type="button"
            role="tab"
            aria-selected={tab === key}
            onClick={() => setTab(key)}
            className={`flex shrink-0 items-center gap-2 whitespace-nowrap rounded-full border px-4 py-2 text-sm font-semibold transition-colors duration-200 ${tab === key ? "border-[#FF6B6B] bg-[#FF6B6B] text-white" : "border-[#3D2C2E]/15 bg-white hover:bg-[#FFD166]/20"}`}
          >
            {text}
            <span className={`rounded-full px-2 py-0.5 text-xs font-bold ${tab === key ? "bg-white/25" : "bg-[#3D2C2E]/8"}`}>{counts[key]}</span>
          </button>
        ))}
      </div>

      <div className="mb-4 flex flex-wrap items-end gap-2">
        <input type="search" aria-label="Search orders" placeholder="Search email, order # or transaction ID…" value={q} onChange={(e) => setQ(e.target.value)} className={`${field} min-w-[14rem] flex-1`} />
        <select aria-label="Gateway" value={gateway} onChange={(e) => setGateway(e.target.value)} className={field}>
          <option value="">All gateways</option>
          {ORDER_GATEWAYS.map((g) => <option key={g} value={g}>{g}</option>)}
        </select>
        <label className="flex items-center gap-2 text-sm font-semibold">From
          <input type="date" value={from} max={to || undefined} onChange={(e) => setFrom(e.target.value)} className={field} />
        </label>
        <label className="flex items-center gap-2 text-sm font-semibold">To
          <input type="date" value={to} min={from || undefined} onChange={(e) => setTo(e.target.value)} className={field} />
        </label>
        <select aria-label="Sort by" value={sort} onChange={(e) => setSort(e.target.value)} className={field}>
          {SORTS.map(([k, text]) => <option key={k} value={k}>Sort: {text}</option>)}
        </select>
        {filtered && <button type="button" onClick={clear} className="px-2 text-sm font-semibold text-[#E05252] hover:underline">Clear filters</button>}
      </div>

      {rows.length === 0 ? (
        <p className="rounded-2xl bg-white p-10 text-center shadow">
          {orders.length === 0 ? "No orders yet." : <>No orders match these filters. <button type="button" onClick={clear} className="font-semibold text-[#E05252] hover:underline">Clear filters</button></>}
        </p>
      ) : (
        <div className="relative overflow-x-auto rounded-2xl bg-white shadow">
          <table className="w-full min-w-[56rem] text-left text-sm">
            <thead className="bg-[#FFD166]/25 text-xs uppercase tracking-wide">
              <tr>
                {["Order #", "Customer", "Item", "Date", "Gateway", "Status", "Total"].map((h) => <th key={h} scope="col" className="px-4 py-3">{h}</th>)}
                <th scope="col" className="px-4 py-3"><span className="sr-only">Actions</span></th>
              </tr>
            </thead>
            <tbody className="divide-y divide-[#FFD166]/30">
              {rows.map((o) => (
                <tr key={o.id} onClick={() => setOpenId(o.id)} className="cursor-pointer hover:bg-[#FFD166]/10">
                  <td className="whitespace-nowrap px-4 py-3 font-mono font-medium">{o.id}</td>
                  <td className="px-4 py-3">{o.customerEmail}</td>
                  <td className="px-4 py-3">
                    <span className="font-semibold">{o.itemTitle}</span>
                    <span className="ml-2 rounded-full bg-[#3D2C2E]/8 px-2 py-0.5 text-[11px] font-bold">{o.itemType === "bundle" ? "Bundle" : "Book"}</span>
                  </td>
                  <td className="whitespace-nowrap px-4 py-3">{shortDate(o.createdAt)}</td>
                  <td className="whitespace-nowrap px-4 py-3">{o.gateway}</td>
                  <td className="px-4 py-3"><StatusPill status={o.status} /></td>
                  <td className="whitespace-nowrap px-4 py-3 font-semibold">{formatAmount(o.amount, o.currency)}</td>
                  <td className="px-4 py-3">
                    <button
                      type="button"
                      aria-label={`View order ${o.id}`}
                      onClick={(e) => (e.stopPropagation(), setOpenId(o.id))}
                      className="flex h-9 w-9 items-center justify-center rounded-full border border-[#3D2C2E]/15 hover:bg-[#FFD166]/25"
                    >
                      <Eye size={17} aria-hidden="true" />
                    </button>
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      )}

      <OrderDrawer order={open} onClose={() => setOpenId(null)} />
    </>
  );
}
