#!/usr/bin/env bash
# StoryNest Phase E: Admin Overview. Run from the repo root: bash apply-phaseE.sh (apply Phase D first)
set -e
[ -f package.json ] || { echo "Run this from the repo root"; exit 1; }
mkdir -p "app/admin"
cat > "app/admin/page.jsx" <<'__SN_EOF__'
import AdminOverview from "@/components/admin/AdminOverview";
import { getAdminBooks, getBookSchemaSupport } from "@/lib/books";

export const metadata = { title: "Overview" };

export default async function AdminHomePage() {
  const [{ books }, schema] = await Promise.all([getAdminBooks(), getBookSchemaSupport()]);
  // Only what the overview needs goes to the browser.
  const slim = books.map((b) => ({ id: b.id, status: b.status, isFree: b.isFree, priceUsd: b.priceUsd, priceBdt: b.priceBdt }));
  return <AdminOverview books={slim} support={{ pricing: schema.pricing, crud: schema.crud }} />;
}
__SN_EOF__
mkdir -p "app/admin/orders"
cat > "app/admin/orders/page.jsx" <<'__SN_EOF__'
import OrdersManager from "@/components/admin/OrdersManager";

export const metadata = { title: "Orders" };

export default async function AdminOrdersPage({ searchParams }) {
  const { order } = await searchParams;
  // /admin/orders?order=SN-1042 opens that order's drawer straight away.
  const initialOrder = (Array.isArray(order) ? order[0] : order)?.trim().slice(0, 40) || null;
  return <OrdersManager initialOrder={initialOrder} />;
}
__SN_EOF__
mkdir -p "components/admin"
cat > "components/admin/AdminOverview.jsx" <<'__SN_EOF__'
"use client";

import { useEffect, useMemo, useState } from "react";
import Image from "next/image";
import Link from "next/link";
import { useRouter } from "next/navigation";
import { BookOpen, FolderOpen, Layers, Plus, Receipt } from "lucide-react";
import { useMonetization } from "@/context/MonetizationContext";
import { applyMirror, readAllExtras, readAllPricing } from "@/lib/book-mirror";
import { SHOW_MOCK_CATALOG, formatAmount, getBundleStats, isBundleFeatured, mockBooks } from "@/lib/mock-store";
import { StatusPill } from "./order-ui";

const DAY = 24 * 60 * 60 * 1000;
const card = "rounded-2xl border border-[#3D2C2E]/10 bg-white shadow-xs";
const today = () => new Date().toLocaleDateString("en-US", { timeZone: "Asia/Dhaka", weekday: "long", month: "long", day: "numeric", year: "numeric" });
const sum = (orders, currency) => orders.filter((o) => o.currency === currency).reduce((s, o) => s + Number(o.amount || 0), 0);

function Kpi({ label, icon: Icon, tint, href, children, sub }) {
  const body = (
    <>
      <span className="flex items-start justify-between gap-3">
        <span className="text-xs font-semibold uppercase tracking-wide text-[#3D2C2E]/60">{label}</span>
        <span className="flex h-9 w-9 shrink-0 items-center justify-center rounded-full" style={{ backgroundColor: `${tint}33` }}>
          <Icon size={18} aria-hidden="true" className="text-[#3D2C2E]" />
        </span>
      </span>
      <span className="mt-2 block">{children}</span>
      {sub && <span className="mt-1 block text-xs text-[#3D2C2E]/60">{sub}</span>}
    </>
  );
  const cls = `${card} block p-5 transition-colors hover:border-[#FFD166]/70`;
  return href ? <Link href={href} className={cls}>{body}</Link> : <div className={cls}>{body}</div>;
}

/** Control-center summary for /admin. Orders and bundles come from the browser-side mock store, books from the database. */
export default function AdminOverview({ books, support }) {
  const router = useRouter();
  const { orders, bundles } = useMonetization();
  const [mirror, setMirror] = useState(null); // browser-only pricing/status for books whose columns aren't migrated yet
  useEffect(() => {
    const load = () => setMirror({ pricing: readAllPricing(), extras: readAllExtras() });
    load();
    window.addEventListener("storage", load);
    return () => window.removeEventListener("storage", load);
  }, []);

  const stats = useMemo(() => {
    const all = [...books.map((b) => (mirror ? applyMirror(b, support, mirror.pricing, mirror.extras) : b)), ...(SHOW_MOCK_CATALOG ? mockBooks.map((b) => ({ ...b, status: b.status ?? "published" })) : [])];
    const published = all.filter((b) => b.status === "published");
    const cutoff = Date.now() - 30 * DAY;
    const paid = orders.filter((o) => o.status === "paid");
    const recent = paid.filter((o) => new Date(o.createdAt).getTime() >= cutoff);
    return {
      published: published.length,
      free: published.filter((b) => b.isFree).length,
      revenueBdt: sum(recent, "BDT"),
      revenueUsd: sum(recent, "USD"),
      paid: paid.length,
      pending: orders.filter((o) => o.status === "pending").length,
    };
  }, [books, support, mirror, orders]);

  const liveBundles = bundles.filter((b) => b.status !== "draft");
  const orderCount = useMemo(() => {
    const m = new Map();
    for (const o of orders) if (o.itemType === "bundle") m.set(o.itemId, (m.get(o.itemId) ?? 0) + 1);
    return m;
  }, [orders]);
  const topBundles = useMemo(
    () => [...liveBundles].sort((a, b) => Number(isBundleFeatured(b)) - Number(isBundleFeatured(a)) || (orderCount.get(b.id) ?? 0) - (orderCount.get(a.id) ?? 0)).slice(0, 3),
    [liveBundles, orderCount],
  );
  const recentOrders = orders.slice(0, 5); // already newest first

  return (
    <>
      <div className="mb-6 flex flex-wrap items-start justify-between gap-3">
        <div>
          <h1 className="text-3xl font-bold">Overview</h1>
          <p className="mt-1 text-[#3D2C2E]/70">Here&apos;s what&apos;s happening in StoryNest today.</p>
        </div>
        <div className="flex items-center gap-4">
          <span suppressHydrationWarning className="hidden text-sm font-medium text-[#3D2C2E]/60 md:block">{today()}</span>
          <Link href="/admin/books/new" className="inline-flex items-center gap-1.5 rounded-full bg-[#FF6B6B] px-5 py-2.5 font-semibold text-white hover:bg-[#E05252]">
            <Plus size={18} aria-hidden="true" /> New Book
          </Link>
        </div>
      </div>

      <section aria-label="Key numbers" className="mb-6 grid grid-cols-1 gap-4 sm:grid-cols-2 xl:grid-cols-4">
        <Kpi label="Revenue (30d)" icon={Receipt} tint="#06D6A0" sub="Paid orders only">
          <span className="flex flex-wrap items-baseline gap-x-3 gap-y-0 text-2xl font-bold">
            <span data-kpi="revenue-bdt">{formatAmount(stats.revenueBdt, "BDT")}</span>
            <span data-kpi="revenue-usd">{formatAmount(stats.revenueUsd, "USD")}</span>
          </span>
        </Kpi>
        <Kpi label="Paid Orders" icon={Receipt} tint="#FF6B6B" href="/admin/orders" sub={stats.pending > 0 ? `${stats.pending} pending` : null}>
          <span data-kpi="paid-orders" className="text-3xl font-bold">{stats.paid}</span>
        </Kpi>
        <Kpi label="Published Books" icon={BookOpen} tint="#FFD166" href="/admin/books" sub={`${stats.free} Free • ${stats.published - stats.free} Paid`}>
          <span data-kpi="published-books" className="text-3xl font-bold">{stats.published}</span>
        </Kpi>
        <Kpi label="Active Bundles" icon={Layers} tint="#06D6A0" href="/admin/bundles" sub={bundles.length > liveBundles.length ? `${bundles.length - liveBundles.length} draft` : null}>
          <span data-kpi="active-bundles" className="text-3xl font-bold">{liveBundles.length}</span>
        </Kpi>
      </section>

      <div className="grid grid-cols-1 gap-6 lg:grid-cols-3">
        <section aria-labelledby="recent-orders" className={`${card} p-5 lg:col-span-2`}>
          <div className="mb-3 flex items-center justify-between gap-3">
            <h2 id="recent-orders" className="text-xl font-bold">Recent Orders</h2>
            <Link href="/admin/orders" className="text-sm font-semibold text-[#E05252] hover:underline">View all orders →</Link>
          </div>
          {recentOrders.length === 0 ? (
            <p className="rounded-xl bg-[#FFF8F0] p-8 text-center text-sm text-[#3D2C2E]/70">No orders yet. Purchases will show up here.</p>
          ) : (
            <ul className="divide-y divide-[#3D2C2E]/8">
              {recentOrders.map((o) => (
                <li key={o.id}>
                  <button
                    type="button"
                    aria-label={`Open order ${o.id}`}
                    onClick={() => router.push(`/admin/orders?order=${encodeURIComponent(o.id)}`)}
                    className="grid w-full grid-cols-[1fr_auto] items-center gap-x-3 gap-y-1 rounded-xl px-2 py-3 text-left hover:bg-[#FFD166]/15 focus-visible:bg-[#FFD166]/15 focus-visible:outline-none sm:grid-cols-[5.5rem_minmax(0,1fr)_minmax(0,1.2fr)_auto_4.5rem]"
                  >
                    <span className="font-mono text-sm font-semibold">{o.id}</span>
                    <span className="order-3 col-span-2 min-w-0 truncate text-sm text-[#3D2C2E]/75 sm:order-none sm:col-span-1">{o.customerEmail}</span>
                    <span className="order-4 col-span-2 flex min-w-0 items-center gap-2 text-sm sm:order-none sm:col-span-1">
                      <span className="truncate font-medium">{o.itemTitle}</span>
                      <span className="shrink-0 rounded-full bg-[#3D2C2E]/8 px-2 py-0.5 text-[11px] font-bold">{o.itemType === "bundle" ? "Bundle" : "Book"}</span>
                    </span>
                    <span className="justify-self-end sm:justify-self-start"><StatusPill status={o.status} /></span>
                    <span className="order-2 text-right text-sm font-bold sm:order-none">{formatAmount(o.amount, o.currency)}</span>
                  </button>
                </li>
              ))}
            </ul>
          )}
        </section>

        <div className="space-y-6">
          <section aria-labelledby="quick-actions" className={`${card} p-5`}>
            <h2 id="quick-actions" className="mb-3 text-xl font-bold">Quick Actions</h2>
            <div className="space-y-2.5">
              <Link href="/admin/books/new" className="flex items-center gap-2 rounded-full bg-[#FF6B6B] px-5 py-3 font-semibold text-white hover:bg-[#E05252]"><Plus size={18} aria-hidden="true" /> New Book</Link>
              <Link href="/admin/bundles/new" className="flex items-center gap-2 rounded-full bg-[#FFD166]/25 px-5 py-3 font-semibold hover:bg-[#FFD166]/45"><Plus size={18} aria-hidden="true" /> New Bundle</Link>
              <Link href="/admin/collections" className="flex items-center gap-2 rounded-full border border-[#3D2C2E]/15 bg-[#FFF8F0] px-5 py-3 font-semibold hover:bg-[#FFD166]/20"><FolderOpen size={18} aria-hidden="true" /> Manage Collections</Link>
            </div>
          </section>

          <section aria-labelledby="top-bundles" className={`${card} p-5`}>
            <div className="mb-3 flex items-center justify-between gap-3">
              <h2 id="top-bundles" className="text-xl font-bold">Top Bundles</h2>
              <Link href="/admin/bundles" className="text-sm font-semibold text-[#E05252] hover:underline">All →</Link>
            </div>
            {topBundles.length === 0 ? (
              <p className="rounded-xl bg-[#FFF8F0] p-6 text-center text-sm text-[#3D2C2E]/70">No published bundles yet. <Link href="/admin/bundles/new" className="font-semibold text-[#E05252] hover:underline">Create one</Link></p>
            ) : (
              <ul className="space-y-1">
                {topBundles.map((b) => {
                  const st = getBundleStats(b);
                  const n = orderCount.get(b.id) ?? 0;
                  return (
                    <li key={b.id}>
                      <Link href={`/admin/bundles/${encodeURIComponent(b.id)}/edit`} className="flex items-center gap-3 rounded-xl p-2 hover:bg-[#FFD166]/15">
                        <span className="relative aspect-[4/5] w-11 shrink-0 overflow-hidden rounded-lg bg-[#FFD166]/20">
                          <Image src={b.coverUrl} alt="" fill unoptimized sizes="44px" className="object-cover" />
                        </span>
                        <span className="min-w-0 flex-1">
                          <span className="block truncate font-semibold">{b.title}</span>
                          <span className="block truncate text-xs text-[#3D2C2E]/65">{st.freeCount} Free • {st.paidCount} Paid</span>
                          <span className="block truncate text-xs text-[#3D2C2E]/65">{formatAmount(b.priceUsd, "USD")} / {formatAmount(b.priceBdt, "BDT")} · {n} {n === 1 ? "order" : "orders"}</span>
                        </span>
                      </Link>
                    </li>
                  );
                })}
              </ul>
            )}
          </section>
        </div>
      </div>
    </>
  );
}
__SN_EOF__
mkdir -p "components/admin"
cat > "components/admin/OrdersManager.jsx" <<'__SN_EOF__'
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
__SN_EOF__
echo "Phase E applied: /admin"
