"use client";

import { useMemo, useState } from "react";
import Image from "next/image";
import Link from "next/link";
import { Star } from "lucide-react";
import { useMonetization } from "@/context/MonetizationContext";
import { AGE_LEVELS } from "@/lib/constants";
import { formatAmount, getBundleStats, isBundleFeatured } from "@/lib/mock-store";
import ConfirmDialog from "./ConfirmDialog";

const TABS = [
  ["all", "All", () => true],
  ["published", "Published", (b) => b.status !== "draft"],
  ["draft", "Draft", (b) => b.status === "draft"],
];

/** Bundles table for /admin/bundles. Bundles are stored in this browser (see MonetizationContext) and show on the public site right away. */
export default function BundlesAdminList() {
  const { bundles, deleteBundle } = useMonetization();
  const [tab, setTab] = useState("all");
  const [toDelete, setToDelete] = useState(null);

  const counts = useMemo(() => Object.fromEntries(TABS.map(([k, , fn]) => [k, bundles.filter(fn).length])), [bundles]);
  const rows = bundles.filter(TABS.find(([k]) => k === tab)[2]);

  return (
    <>
      <div className="mb-2 flex flex-wrap items-center justify-between gap-3">
        <h1 className="flex items-center gap-3 text-3xl font-bold">
          Bundles
          <span aria-label={`${bundles.length} bundles in total`} className="rounded-full bg-[#FFD166]/50 px-3 py-0.5 text-base font-bold">{bundles.length}</span>
        </h1>
        <Link href="/admin/bundles/new" className="rounded-full bg-[#FF6B6B] px-5 py-2.5 font-semibold text-white hover:bg-[#E05252]">
          + New Bundle
        </Link>
      </div>
      <p className="mb-6 text-sm text-[#3D2C2E]/70">Preview data. Bundles are saved in this browser only and show on the public site right away.</p>

      <div role="tablist" aria-label="Bundle status" className="no-scrollbar mb-4 flex gap-2 overflow-x-auto pb-1">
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
            <span className={`rounded-full px-2 py-0.5 text-xs font-bold transition-colors duration-200 ${tab === key ? "bg-white/25" : "bg-[#3D2C2E]/8"}`}>{counts[key]}</span>
          </button>
        ))}
      </div>

      {rows.length === 0 ? (
        <p className="rounded-2xl bg-white p-10 text-center shadow">
          {bundles.length === 0 ? (
            <>No bundles yet. Click “+ New Bundle” to create one.</>
          ) : (
            <>No {tab === "draft" ? "draft" : "published"} bundles. <button type="button" onClick={() => setTab("all")} className="font-semibold text-[#E05252] hover:underline">Show all</button></>
          )}
        </p>
      ) : (
        <div className="relative overflow-x-auto rounded-2xl bg-white shadow">
          <table className="w-full min-w-[56rem] text-left text-sm">
            <thead className="bg-[#FFD166]/25 text-xs uppercase tracking-wide">
              <tr>
                {["Cover", "Bundle", "Mix", "Price (USD / BDT)", "Savings", "Status", "Actions"].map((h) => <th key={h} scope="col" className="px-4 py-3">{h}</th>)}
              </tr>
            </thead>
            <tbody className="divide-y divide-[#FFD166]/30">
              {rows.map((b) => {
                const st = getBundleStats(b);
                const published = b.status !== "draft";
                return (
                  <tr key={b.id}>
                    <td className="px-4 py-3">
                      <div className="relative aspect-[4/5] w-12 overflow-hidden rounded-lg bg-[#FFD166]/20">
                        <Image src={b.coverUrl} alt="" fill unoptimized sizes="48px" className="object-cover" />
                      </div>
                    </td>
                    <td className="px-4 py-3">
                      <Link href={`/admin/bundles/${encodeURIComponent(b.id)}/edit`} className="block max-w-[16rem] truncate font-semibold hover:text-[#E05252] hover:underline">{b.title}</Link>
                      {b.titleBn && b.titleBn !== b.title && <span className="block max-w-[16rem] truncate text-[#3D2C2E]/70">{b.titleBn}</span>}
                      <span className="block text-xs text-[#3D2C2E]/55">/{b.slug} · Age {b.ageLevel}{AGE_LEVELS[b.ageLevel] ? ` (${AGE_LEVELS[b.ageLevel].ages})` : ""}</span>
                    </td>
                    <td className="px-4 py-3">
                      <span className="whitespace-nowrap rounded-full bg-[#3D2C2E]/8 px-2.5 py-1 text-xs font-bold">{st.freeCount} Free • {st.paidCount} Paid</span>
                    </td>
                    <td className="whitespace-nowrap px-4 py-3">{formatAmount(b.priceUsd, "USD")} / {formatAmount(b.priceBdt, "BDT")}</td>
                    <td className="px-4 py-3">
                      {st.savingsPercent > 0 ? (
                        <span className="whitespace-nowrap rounded-full bg-[#FF6B6B]/15 px-2.5 py-1 text-xs font-bold text-[#E05252]">Save {st.savingsPercent}%</span>
                      ) : (
                        <span className="text-[#9CA3AF]">0%</span>
                      )}
                    </td>
                    <td className="px-4 py-3">
                      <span className="flex items-center gap-2">
                        <span className={`whitespace-nowrap rounded-full px-2.5 py-1 text-xs font-bold ${published ? "bg-[#06D6A0]/20 text-[#1f6b55]" : "bg-[#FFD166]/50 text-[#3D2C2E]"}`}>{published ? "Published" : "Draft"}</span>
                        {isBundleFeatured(b) && (
                          <span title="Featured on the Home page" aria-label="Featured" role="img">
                            <Star size={16} aria-hidden="true" className="fill-[#FFD166] text-[#E0A800]" />
                          </span>
                        )}
                      </span>
                    </td>
                    <td className="px-4 py-3">
                      <span className="flex items-start gap-4">
                        <Link href={`/admin/bundles/${encodeURIComponent(b.id)}/edit`} aria-label={`Edit ${b.title}`} className="font-semibold text-[#E05252] hover:underline">Edit</Link>
                        <button type="button" aria-label={`Delete ${b.title}`} onClick={() => setToDelete(b)} className="font-semibold text-[#D64545] hover:underline">Delete</button>
                      </span>
                    </td>
                  </tr>
                );
              })}
            </tbody>
          </table>
        </div>
      )}

      <ConfirmDialog
        open={Boolean(toDelete)}
        title={toDelete ? `Delete “${toDelete.title}”?` : ""}
        confirmLabel="Delete Bundle"
        danger
        onConfirm={() => (deleteBundle(toDelete.id), setToDelete(null))}
        onCancel={() => setToDelete(null)}
      >
        The bundle is removed from the site right away. The books inside it are not deleted.
      </ConfirmDialog>
    </>
  );
}
