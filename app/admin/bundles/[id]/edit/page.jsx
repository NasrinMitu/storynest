import Link from "next/link";
import BundleBuilder from "@/components/admin/BundleBuilder";
import { getAdminBundle } from "@/lib/bundles";
import { getPickerBooks } from "@/lib/books";

export const metadata = { title: "Edit bundle" };

export default async function EditBundlePage({ params }) {
  const { id } = await params;
  const bundle = await getAdminBundle(decodeURIComponent(id));
  if (!bundle) {
    return (
      <p className="rounded-2xl bg-white p-10 text-center shadow">
        That bundle wasn&apos;t found. <Link href="/admin/bundles" className="font-semibold text-[#E05252] hover:underline">Back to bundles</Link>
      </p>
    );
  }
  return <BundleBuilder initial={bundle} books={await getPickerBooks()} />;
}
