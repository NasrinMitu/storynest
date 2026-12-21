"use client";

import Link from "next/link";
import BundleGrid from "@/components/monetization/BundleGrid";
import { useLanguage } from "@/context/LanguageContext";
import { label } from "@/lib/monetization-labels";

/** Home page strip under Featured Books. Renders nothing when there are no bundles. */
export default function StoryBundlesSection({ bundles }) {
  const { lang } = useLanguage();
  if (!bundles.length) return null;

  return (
    <section className="bg-[#FFF8F0] px-4 py-8 md:px-12 lg:px-24" aria-labelledby="story-bundles-heading">
      <div className="mb-6 flex items-center justify-between gap-4">
        <h2 id="story-bundles-heading" className="text-2xl font-bold md:text-3xl">{label(lang, "storyBundles")}</h2>
        <Link href="/bundles" className="shrink-0 whitespace-nowrap text-sm font-semibold text-primary-accent hover:text-primary-accent-hover hover:underline">
          {label(lang, "viewAllBundles")}
        </Link>
      </div>
      <BundleGrid bundles={bundles} />
    </section>
  );
}
