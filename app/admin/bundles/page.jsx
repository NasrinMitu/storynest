import BundlesAdminList from "@/components/admin/BundlesAdminList";
import { getBundles } from "@/lib/bundles";

export const metadata = { title: "Bundles" };

export default async function AdminBundlesPage() {
  return <BundlesAdminList bundles={await getBundles({ includeDrafts: true })} />;
}
