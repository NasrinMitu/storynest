import { FolderHeart } from "lucide-react";
import AdminPlaceholder from "@/components/admin/AdminPlaceholder";

export const metadata = { title: "Collections" };

export default function AdminCollectionsPage() {
  return (
    <AdminPlaceholder title="Collections" icon={FolderHeart}>
      Hand-picked shelves like “Bedtime Favorites” or “Summer Reads” will be managed here.
    </AdminPlaceholder>
  );
}
