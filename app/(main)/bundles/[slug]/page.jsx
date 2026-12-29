import { notFound } from "next/navigation";
import BundleDetail from "@/components/monetization/BundleDetail";
import { getBundleBySlug } from "@/lib/bundles";
import { getBundleBooks } from "@/lib/mock-store";

export async function generateMetadata({ params }) {
  const { slug } = await params;
  const bundle = await getBundleBySlug(slug);
  if (!bundle) return { title: "Story Bundle", robots: { index: false, follow: true } };
  return { title: `${bundle.title} Bundle`, description: bundle.description || undefined, alternates: { canonical: `/bundles/${bundle.slug}` } };
}

export default async function BundlePage({ params }) {
  const { slug } = await params;
  const bundle = await getBundleBySlug(slug);
  if (!bundle) notFound();
  // Which books the visitor owns comes from the layout's access data (useMonetization), not from the browser.
  return <BundleDetail bundle={bundle} books={getBundleBooks(bundle)} />;
}
