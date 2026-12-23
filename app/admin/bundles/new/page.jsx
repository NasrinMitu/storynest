import BundleBuilder from "@/components/admin/BundleBuilder";
import { getPickerBooks } from "@/lib/books";

export const metadata = { title: "New bundle" };

export default async function NewBundlePage() {
  return <BundleBuilder books={await getPickerBooks()} />;
}
