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
