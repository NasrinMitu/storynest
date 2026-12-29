import { redirect } from "next/navigation";
import AdminShell from "@/components/admin/AdminShell";
import { MonetizationProvider } from "@/context/MonetizationContext";
import { isAdminUser } from "@/lib/admin";
import { getMonetizationData } from "@/lib/bundles";
import { isSupabaseConfigured } from "@/lib/supabase/config";
import { createClient } from "@/lib/supabase/server";

export const dynamic = "force-dynamic";
export const metadata = { title: { default: "Admin", template: "%s | StoryNest Admin" }, robots: { index: false, follow: false } };

export default async function AdminLayout({ children }) {
  // The proxy already blocks non-admins; checking again here keeps /admin safe even if the proxy is misconfigured.
  let user = null;
  if (isSupabaseConfigured) {
    const supabase = await createClient();
    user = (await supabase.auth.getUser()).data.user;
  }
  if (!isAdminUser(user)) redirect("/sign-in?next=/admin");
  const email = user.email;
  const { access, bundles } = await getMonetizationData({ includeDrafts: true }); // the admin sees draft bundles too

  return (
    <MonetizationProvider bundles={bundles} access={access}>
      <AdminShell user={{ email, initial: email.charAt(0) || "A" }}>{children}</AdminShell>
    </MonetizationProvider>
  );
}
