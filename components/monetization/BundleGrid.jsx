"use client";

import BundleCard from "@/components/monetization/BundleCard";
import { useLanguage } from "@/context/LanguageContext";
import { useMonetization } from "@/context/MonetizationContext";

/** Responsive grid of bundle cards. One or two bundles are centred instead of stretched. */
export default function BundleGrid({ bundles }) {
  const { lang } = useLanguage();
  const { isBundleUnlocked, openUnlock } = useMonetization();
  // Column count follows the number of bundles so one or two cards stay full size and centred.
  const layout =
    bundles.length === 1 ? "max-w-xs grid-cols-1" : bundles.length === 2 ? "max-w-2xl grid-cols-1 sm:grid-cols-2" : "grid-cols-1 sm:grid-cols-2 lg:grid-cols-3";

  return (
    <ul className={`mx-auto grid justify-items-center gap-6 ${layout}`}>
      {bundles.map((bundle) => (
        <li key={bundle.id} className="flex w-full justify-center">
          <BundleCard bundle={bundle} lang={lang} unlocked={isBundleUnlocked(bundle.id)} onUnlock={() => openUnlock({ bundleId: bundle.id })} href={`/bundles/${bundle.slug}`} />
        </li>
      ))}
    </ul>
  );
}
