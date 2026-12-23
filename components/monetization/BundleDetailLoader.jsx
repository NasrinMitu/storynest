"use client";

import { notFound } from "next/navigation";
import BundleDetail from "@/components/monetization/BundleDetail";
import { useMonetization } from "@/context/MonetizationContext";
import { getBundleBooks, getBundleBySlug } from "@/lib/mock-store";

/**
 * Finds the bundle for the URL. Bundles built in /admin live in this browser's localStorage, so the lookup
 * runs on the client. Seeded bundles are found immediately; others after the saved data has loaded.
 */
export default function BundleDetailLoader({ slug }) {
  const { ready, publishedBundles } = useMonetization();
  const bundle = getBundleBySlug(slug, publishedBundles);

  if (!bundle) {
    if (ready) notFound();
    return <div className="mx-auto min-h-[60vh] max-w-5xl px-4 py-16" aria-busy="true" />;
  }
  return <BundleDetail bundle={bundle} books={getBundleBooks(bundle)} />;
}
