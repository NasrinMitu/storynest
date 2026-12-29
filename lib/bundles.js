import "server-only";
import { isAdminUser } from "@/lib/admin";
import { toBundle } from "@/lib/bundle-model";
import { normalizeStatus, toBook } from "@/lib/book-model";
import { isSupabaseConfigured } from "@/lib/supabase/config";
import { createAdminClient, hasServiceRole } from "@/lib/supabase/admin";
import { createClient } from "@/lib/supabase/server";

const BUNDLE_SELECT = "*, bundle_books(book_id, sort_order, books(*))";
const NO_ACCESS = { signedIn: false, userId: null, bookIds: [], bundleIds: [] };

/** Published bundles for visitors (the admin passes includeDrafts to see every bundle). Row-level security still applies. */
export async function getBundles({ includeDrafts = false } = {}) {
  if (!isSupabaseConfigured) return [];
  const supabase = await createClient();
  let query = supabase.from("bundles").select(BUNDLE_SELECT).order("created_at", { ascending: false });
  if (!includeDrafts) query = query.eq("is_published", true);
  const { data, error } = await query;
  if (error) return [];
  return data.map(toBundle);
}

export async function getBundleBySlug(slug) {
  if (!isSupabaseConfigured || !slug) return null;
  const supabase = await createClient();
  const { data } = await supabase.from("bundles").select(BUNDLE_SELECT).eq("slug", slug).eq("is_published", true).maybeSingle();
  return data ? toBundle(data) : null;
}

/** One bundle by id for /admin/bundles/[id]/edit, drafts included (RLS only returns drafts to the admin). */
export async function getAdminBundle(id) {
  if (!isSupabaseConfigured || !/^\d+$/.test(String(id))) return null;
  const supabase = await createClient();
  const { data } = await supabase.from("bundles").select(BUNDLE_SELECT).eq("id", id).maybeSingle();
  return data ? toBundle(data) : null;
}

/**
 * What the signed-in user owns: paid orders (access switched on) for single books and for bundles.
 * `bookIds` already includes every book inside an owned bundle. Pass the supabase client and user you already have.
 */
export async function getAccess(supabase, user) {
  if (!isSupabaseConfigured || !user) return NO_ACCESS;
  const { data: orders } = await supabase
    .from("orders")
    .select("item_type, book_id, bundle_id")
    .eq("user_id", user.id)
    .eq("status", "paid")
    .eq("access_granted", true);
  const bundleIds = [...new Set((orders ?? []).filter((o) => o.item_type === "bundle").map((o) => o.bundle_id))];
  const bookIds = new Set((orders ?? []).filter((o) => o.item_type === "book").map((o) => o.book_id));
  if (bundleIds.length) {
    // The ids come from this user's own orders. The service role (when set) sees the contents of a bundle that was unpublished after purchase.
    const reader = hasServiceRole() ? createAdminClient() : supabase;
    const { data } = await reader.from("bundle_books").select("book_id").in("bundle_id", bundleIds);
    for (const row of data ?? []) bookIds.add(row.book_id);
  }
  return { signedIn: true, userId: user.id, bookIds: [...bookIds], bundleIds };
}

/** Adds isUnlocked / unlockedBookIds to each bundle for this user. Free books always count as unlocked. */
export function decorate(bundles, access) {
  const owned = new Set(access.bookIds);
  const ownedBundles = new Set(access.bundleIds);
  return bundles.map((b) => {
    const unlockedBookIds = b.bookIds.filter((id) => b.bookSnapshots[id].isFree || owned.has(id));
    const everyPaidOwned = b.stats.paidCount > 0 && b.bookIds.every((id) => b.bookSnapshots[id].isFree || owned.has(id));
    return { ...b, unlockedBookIds, isUnlocked: ownedBundles.has(b.id) || everyPaidOwned };
  });
}

/** Everything the shared layouts need: the user, what they own, and the bundles to show (drafts too for the admin). */
export async function getMonetizationData({ includeDrafts = false } = {}) {
  let user = null;
  let supabase = null;
  if (isSupabaseConfigured) {
    supabase = await createClient();
    user = (await supabase.auth.getUser()).data.user;
  }
  const access = await getAccess(supabase, user);
  const bundles = decorate(await getBundles({ includeDrafts: includeDrafts && isAdminUser(user) }), access);
  return { user, access, bundles };
}

/** The signed-in user's library: bundles they bought, and every book they can read (bought alone or inside a bundle). */
export async function getLibrary(supabase, user) {
  if (!user) return { signedIn: false, bundles: [], books: [] };
  const access = await getAccess(supabase, user);
  // Reads are limited to ids from the user's own orders. The service role is only used so that a bundle or book that was
  // unpublished after purchase still shows up; without it, row-level security decides.
  const reader = hasServiceRole() ? createAdminClient() : supabase;
  const [{ data: bundleRows }, { data: bookRows }] = await Promise.all([
    access.bundleIds.length ? reader.from("bundles").select(BUNDLE_SELECT).in("id", access.bundleIds) : { data: [] },
    access.bookIds.length ? reader.from("books").select("*").in("id", access.bookIds) : { data: [] },
  ]);
  const live = (b) => normalizeStatus(b.status) === "published"; // drafts and archived books have no public page to open
  const books = (bookRows ?? []).map((r) => toBook(r)).filter(live).sort((a, b) => String(b.createdAt).localeCompare(String(a.createdAt)));
  const bundles = decorate((bundleRows ?? []).map(toBundle), access).map((b) => ({ ...b, isUnlocked: true }));
  return { signedIn: true, bundles, books };
}
