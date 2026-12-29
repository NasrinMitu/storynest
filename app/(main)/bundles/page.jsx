import BundlesDirectory from "@/components/monetization/BundlesDirectory";

export const metadata = {
  title: "Story Bundles",
  description: "Try 2 stories free, unlock the rest together and save with StoryNest story bundles.",
  alternates: { canonical: "/bundles" },
};

// The bundles themselves come from the (main) layout, which loads the live published rows and what the visitor owns.
export default function BundlesPage() {
  return <BundlesDirectory />;
}
