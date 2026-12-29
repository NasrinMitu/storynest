import "server-only";
import { createClient } from "@supabase/supabase-js";
import { supabaseUrl } from "./config";

// Service-role Supabase client. It BYPASSES row-level security, so it is strictly server-only:
// "server-only" makes the build fail if a client component ever imports this file, and the key is read from
// SUPABASE_SERVICE_ROLE_KEY (never a NEXT_PUBLIC_ variable). Use it only after you have checked who the user is,
// and only for work RLS can't express (an exact page count, signed URLs for private artwork, bundle contents).

/** True when SUPABASE_SERVICE_ROLE_KEY is set, so callers can degrade gracefully instead of throwing. */
export const hasServiceRole = () => Boolean(supabaseUrl && process.env.SUPABASE_SERVICE_ROLE_KEY);

/** A fresh service-role client (no session is stored or refreshed). Throws if the key is missing. */
export function createAdminClient() {
  const key = process.env.SUPABASE_SERVICE_ROLE_KEY;
  if (!supabaseUrl || !key) throw new Error("SUPABASE_SERVICE_ROLE_KEY is not set. Add it to .env.local (server-side only).");
  return createClient(supabaseUrl, key, { auth: { persistSession: false, autoRefreshToken: false } });
}
