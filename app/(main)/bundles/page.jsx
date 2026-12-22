import BundlesDirectory from "@/components/monetization/BundlesDirectory";
import { SHOW_MOCK_CATALOG, mockBundles } from "@/lib/mock-store";

export const metadata = {
  title: "Story Bundles",
  description: "Try 2 stories free, unlock the rest together and save with StoryNest story bundles.",
  alternates: { canonical: "/bundles" },
  // Nothing to index while the mock catalog is hidden.
  ...(!SHOW_MOCK_CATALOG && { robots: { index: false, follow: true } }),
};

export default function BundlesPage() {
  return <BundlesDirectory bundles={SHOW_MOCK_CATALOG ? mockBundles : []} />;
}
