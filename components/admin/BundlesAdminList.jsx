"use client";

import Image from "next/image";
import Link from "next/link";
import { useMonetization } from "@/context/MonetizationContext";
import { formatAmount, getBundleStats } from "@/lib/mock-store";

/** Bundles table for /admin/bundles. Bundles are stored in this browser (see MonetizationContext). */
export default function BundlesAdminList() {
  const { bundles, deleteBundle } = useMonetization();

  return (
    <>
      <div className="mb-2 flex flex-wrap items-center justify-between gap-3">
        <h1 className="text-3xl font-bold">Bundles</h1>
        <Link href="/admin/bundles/new" className="rounded-full bg-primary-accent px-5 py-2.5 font-semibold text-white hover:bg-primary-accent-hover">
          + New Bundle
        </Link>
      </div>
      <p className="mb-6 text-sm text-text-dark/70">Preview data. Bundles are saved in this browser only and show on the public site right away.</p>

      {bundles.length === 0 ? (
        <p className="rounded-2xl bg-white p-10 text-center shadow">No bundles yet. Click “+ New Bundle” to create one.</p>
      ) : (
        <div className="overflow-x-auto rounded-2xl bg-white shadow">
          <table className="w-full min-w-[48rem] text-left text-sm">
            <thead className="bg-secondary-accent/30 text-xs uppercase tracking-wide">
              <tr>
                {["Cover", "Title", "Books", "Bundle price", "Status", "Actions"].map((h) => <th key={h} scope="col" className="px-4 py-3">{h}</th>)}
              </tr>
            </thead>
            <tbody className="divide-y divide-secondary-accent/30">
              {bundles.map((b) => {
                const st = getBundleStats(b);
                const published = b.status !== "draft";
                return (
                  <tr key={b.id}>
                    <td className="px-4 py-3">
                      <div className="relative h-16 w-12 overflow-hidden rounded bg-secondary-accent/20">
                        <Image src={b.coverUrl} alt="" fill unoptimized sizes="48px" className="object-cover" />
                      </div>
                    </td>
                    <td className="px-4 py-3">
                      <p className="font-semibold">{b.title}</p>
                      <p className="text-text-dark/70">{b.titleBn}</p>
                    </td>
                    <td className="whitespace-nowrap px-4 py-3">{st.freeCount} Free • {st.paidCount} Paid</td>
                    <td className="whitespace-nowrap px-4 py-3">{formatAmount(b.priceUsd, "USD")} / {formatAmount(b.priceBdt, "BDT")}</td>
                    <td className="px-4 py-3">
                      <span className={`rounded-full px-2.5 py-1 text-xs font-bold ${published ? "bg-[#06D6A0]/20 text-[#04785A]" : "bg-[#FFD166]/50 text-[#3D2C2E]"}`}>
                        {published ? "Published" : "Draft"}
                      </span>
                    </td>
                    <td className="px-4 py-3">
                      <span className="flex items-start gap-4">
                        <Link href={`/admin/bundles/${encodeURIComponent(b.id)}/edit`} className="font-semibold text-primary-accent hover:underline">Edit</Link>
                        <button
                          type="button"
                          onClick={() => window.confirm(`Delete the bundle “${b.title}”? The books inside are not deleted.`) && deleteBundle(b.id)}
                          className="font-semibold text-red-600 hover:underline"
                        >
                          Delete
                        </button>
                      </span>
                    </td>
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
