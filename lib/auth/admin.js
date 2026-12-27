import "server-only";
import { NextResponse } from "next/server";
import { redirect } from "next/navigation";
import { isAdminUser } from "@/lib/admin";
import { isSupabaseConfigured } from "@/lib/supabase/config";
import { createClient } from "@/lib/supabase/server";

// Shared admin guard for Server Components, Server Actions and Route Handlers. Server-only: importing it from a
// client component fails the build. It uses the signed-in user's own Supabase session, never the service role key,
// so the database's row-level security still applies to everything done with the returned `supabase` client.
// Fails closed: with no ADMIN_EMAIL set, nobody is an admin.

/** Looks at the current session. Returns { user, supabase } for the admin, or { error: { status, message } } with 401 (not signed in) / 403 (signed in, not the admin). */
export async function getAdminSession() {
  if (!isSupabaseConfigured) return { error: { status: 401, message: "Not signed in" } };
  const supabase = await createClient();
  const { data } = await supabase.auth.getUser(); // asks Supabase to validate the token, unlike reading the cookie
  const user = data?.user ?? null;
  if (!user) return { error: { status: 401, message: "Not signed in" } };
  if (!isAdminUser(user)) return { error: { status: 403, message: "Admin access only" } };
  return { user, supabase };
}

/**
 * For Server Components and Server Actions: returns { user, supabase }, or redirects to the sign-in page.
 *   const { user, supabase } = await requireAdmin();
 */
export async function requireAdmin({ redirectTo = "/sign-in?next=/admin" } = {}) {
  const session = await getAdminSession();
  if (session.error) redirect(redirectTo);
  return session;
}

/**
 * For Route Handlers: returns { user, supabase }, or { response } holding a JSON 401 / 403 to send back.
 *   const { user, supabase, response } = await requireAdminApi();
 *   if (response) return response;
 */
export async function requireAdminApi() {
  const session = await getAdminSession();
  if (session.error) return { response: NextResponse.json({ error: session.error.message }, { status: session.error.status }) };
  return session;
}
