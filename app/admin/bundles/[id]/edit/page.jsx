import BundleBuilder from "@/components/admin/BundleBuilder";
import { getPickerBooks } from "@/lib/books";

export const metadata = { title: "Edit bundle" };

export default async function EditBundlePage({ params }) {
  const { id } = await params;
  return <BundleBuilder bundleId={decodeURIComponent(id)} books={await getPickerBooks()} />;
}
