import BundleGrid from "@/components/monetization/BundleGrid";
import PlaceholderPage from "@/components/monetization/PlaceholderPage";
import { SHOW_MOCK_CATALOG, mockBundles } from "@/lib/mock-store";

// Placeholder until the full bundles page is built. Kept out of search results meanwhile.
export const metadata = { title: "Bundles", robots: { index: false, follow: true } };

export default function BundlesPage() {
  const bundles = SHOW_MOCK_CATALOG ? mockBundles : [];
  return (
    <PlaceholderPage titleKey="bundles">
      <p>Story bundles let you unlock a whole collection at a lower price. More are on the way.</p>
      {bundles.length > 0 && <BundleGrid bundles={bundles} />}
    </PlaceholderPage>
  );
}
