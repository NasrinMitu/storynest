import BundleDetailLoader from "@/components/monetization/BundleDetailLoader";
import { SHOW_MOCK_CATALOG, getBundleBySlug } from "@/lib/mock-store";

export async function generateMetadata({ params }) {
  const { slug } = await params;
  const bundle = SHOW_MOCK_CATALOG ? getBundleBySlug(slug) : null;
  if (!bundle) return { title: "Story Bundle", robots: { index: false, follow: true } };
  return { title: `${bundle.title} Bundle`, description: bundle.description, alternates: { canonical: `/bundles/${bundle.slug}` } };
}

export default async function BundlePage({ params }) {
  const { slug } = await params;
  return <BundleDetailLoader slug={slug} />;
}
