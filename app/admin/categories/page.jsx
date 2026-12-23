import { Tags } from "lucide-react";
import AdminPlaceholder from "@/components/admin/AdminPlaceholder";

export const metadata = { title: "Categories" };

export default function AdminCategoriesPage() {
  return (
    <AdminPlaceholder title="Categories" icon={Tags}>
      Book categories such as Animals, Fantasy and Adventure will be managed here. For now they are set per book.
    </AdminPlaceholder>
  );
}
