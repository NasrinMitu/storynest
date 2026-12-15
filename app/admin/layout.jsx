import { redirect } from "next/navigation";
import AdminNav from "@/components/admin/AdminNav";
import { isAdminUser } from "@/lib/admin";
import { isSupabaseConfigured } from "@/lib/supabase/config";
import { createClient } from "@/lib/supabase/server";

export const dynamic = "force-dynamic";
export const metadata = { title: { default: "Admin", template: "%s | StoryNest Admin" }, robots: { index: false } };

export default async function AdminLayout({ children }) {
  // The proxy already blocks non-admins; checking again here keeps /admin safe even if the proxy is misconfigured.
  let user = null;
  if (isSupabaseConfigured) {
    const supabase = await createClient();
    user = (await supabase.auth.getUser()).data.user;
  }
  if (!isAdminUser(user)) redirect("/sign-in?next=/admin");

  return (
    <div className="min-h-screen bg-primary-bg">
      <AdminNav />
      <div className="mx-auto max-w-6xl px-4 py-8">{children}</div>
    </div>
  );
}
