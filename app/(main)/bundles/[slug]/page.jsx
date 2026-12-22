import { notFound } from "next/navigation";
import BundleDetail from "@/components/monetization/BundleDetail";
import { SHOW_MOCK_CATALOG, getBundleBooks, getBundleBySlug } from "@/lib/mock-store";

const find = (slug) => (SHOW_MOCK_CATALOG ? getBundleBySlug(slug) : null);

export async function generateMetadata({ params }) {
  const { slug } = await params;
  const bundle = find(slug);
  if (!bundle) return { title: "Bundle not found", robots: { index: false } };
  return { title: `${bundle.title} Bundle`, description: bundle.description, alternates: { canonical: `/bundles/${bundle.slug}` } };
}

export default async function BundlePage({ params }) {
  const { slug } = await params;
  const bundle = find(slug);
  if (!bundle) notFound();
  return <BundleDetail bundle={bundle} books={getBundleBooks(bundle)} />;
}
