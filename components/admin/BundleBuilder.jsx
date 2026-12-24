"use client";

import Link from "next/link";
import { useMonetization } from "@/context/MonetizationContext";
import BundleForm from "./BundleForm";

/** Create (no bundleId) or edit (bundleId) a bundle. Bundles live in browser storage, so the lookup happens on the client. */
export default function BundleBuilder({ bundleId, books }) {
  const { ready, bundles } = useMonetization();
  const existing = bundleId ? bundles.find((b) => b.id === bundleId) : null;

  if (bundleId && !existing) {
    return ready ? (
      <p className="rounded-2xl bg-white p-10 text-center shadow">
        That bundle wasn&apos;t found. <Link href="/admin/bundles" className="font-semibold text-[#E05252] hover:underline">Back to bundles</Link>
      </p>
    ) : (
      <div aria-busy="true" className="min-h-60" />
    );
  }
  return <BundleForm key={existing?.id ?? "new"} initial={existing} books={books} />;
}
