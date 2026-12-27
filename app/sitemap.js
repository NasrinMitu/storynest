import { createClient } from "@supabase/supabase-js";
import { SITE_URL } from "@/lib/site";
import { supabaseKey, supabaseUrl } from "@/lib/supabase/config";

// Regenerate at most once an hour.
export const revalidate = 3600;

const staticPaths = ["/", "/books", "/about", "/donate"];

export default async function sitemap() {
  const entries = staticPaths.map((path) => ({
    url: `${SITE_URL}${path}`,
    changeFrequency: path === "/" || path === "/books" ? "daily" : "monthly",
    priority: path === "/" ? 1 : path === "/books" ? 0.9 : 0.5,
  }));

  if (!supabaseUrl || !supabaseKey) return entries;

  // A plain anon client (no cookies) so this route can be cached. The books table is publicly readable.
  const supabase = createClient(supabaseUrl, supabaseKey, { auth: { persistSession: false, autoRefreshToken: false } });
  // Draft and archived books stay out of the sitemap. Before the status column exists, fall back to listing every book.
  let { data, error } = await supabase.from("books").select("id, created_at, status").order("created_at", { ascending: false });
  if (error) ({ data, error } = await supabase.from("books").select("id, created_at").order("created_at", { ascending: false }));
  if (error) {
    console.error("sitemap: could not load books:", error.message);
    return entries;
  }

  return [
    ...entries,
    ...data.filter((b) => !b.status || b.status === "published" || b.status === "active").map((b) => ({
      url: `${SITE_URL}/books/${b.id}`,
      lastModified: b.created_at ? new Date(b.created_at) : undefined,
      changeFrequency: "weekly",
      priority: 0.8,
    })),
  ];
}
