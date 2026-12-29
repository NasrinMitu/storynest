import CollectionsManager from "@/components/admin/CollectionsManager";
import { getBookOptions, getCollections } from "@/lib/books";

export const metadata = { title: "Collections" };

export default async function AdminCollectionsPage() {
  const [collections, books] = await Promise.all([getCollections(), getBookOptions()]);
  return <CollectionsManager collections={collections} books={books} />;
}
