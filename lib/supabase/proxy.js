import { createServerClient } from "@supabase/ssr";
import { NextResponse } from "next/server";
import { supabaseKey, supabaseUrl, isSupabaseConfigured } from "./config";

// Refreshes the auth cookie on each request and returns the signed-in user (or null).
export async function updateSession(request) {
  let response = NextResponse.next({ request });
  if (!isSupabaseConfigured) return { response, user: null };

  const supabase = createServerClient(supabaseUrl, supabaseKey, {
    cookies: {
      getAll: () => request.cookies.getAll(),
      setAll(cookiesToSet) {
        cookiesToSet.forEach(({ name, value }) => request.cookies.set(name, value));
        response = NextResponse.next({ request });
        cookiesToSet.forEach(({ name, value, options }) => response.cookies.set(name, value, options));
      },
    },
  });

  const { data } = await supabase.auth.getUser();
  return { response, user: data?.user ?? null };
}
