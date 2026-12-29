import "server-only";
import { createAdminClient, hasServiceRole } from "@/lib/supabase/admin";

const LIMIT = 5000; // newest orders; the screen filters in the browser, so keep the payload bounded

/** Turns an orders row (joined with its book / bundle) into the shape the Orders screen and CSV use. */
function toOrder(row, email) {
  const isBundle = row.item_type === "bundle";
  const bundleBooks = (row.bundles?.bundle_books ?? []).map((l) => l.books).filter(Boolean);
  return {
    id: `SN-${row.id}`, // what the admin sees and searches
    orderId: row.id, // the real bigint id, used by the actions
    customerEmail: email ?? "(deleted account)",
    itemType: row.item_type,
    itemId: isBundle ? row.bundle_id : row.book_id,
    itemTitle: (isBundle ? row.bundles?.title : row.books?.title) ?? "(deleted item)",
    unlockedItems: isBundle ? bundleBooks.map((b) => ({ id: b.id, title: b.title })) : row.books ? [{ id: row.books.id, title: row.books.title }] : [],
    gateway: row.gateway,
    transactionId: row.gateway_tx_id ?? "",
    currency: row.currency,
    amount: row.currency === "USD" ? row.amount_paid / 100 : row.amount_paid, // dollars / whole taka, like the mock rows
    status: row.status,
    accessGranted: row.access_granted,
    createdAt: row.created_at,
  };
}

/**
 * Every order (newest first) with item titles and the customer's email. Uses the service role, because emails live in
 * auth.users. Call it ONLY after requireAdmin() / requireAdminApi().
 * Returns { orders, error }.
 */
export async function getAdminOrders() {
  if (!hasServiceRole()) return { orders: [], error: "SUPABASE_SERVICE_ROLE_KEY isn't set, so customer emails can't be loaded." };
  const admin = createAdminClient();
  const { data, error } = await admin
    .from("orders")
    .select("*, books(id, title), bundles(id, title, bundle_books(sort_order, books(id, title)))")
    .order("created_at", { ascending: false })
    .limit(LIMIT);
  if (error) return { orders: [], error: error.message };

  const ids = [...new Set(data.map((o) => o.user_id).filter(Boolean))];
  const emails = new Map();
  for (let i = 0; i < ids.length; i += 20) {
    await Promise.all(ids.slice(i, i + 20).map(async (id) => {
      const { data: u } = await admin.auth.admin.getUserById(id);
      if (u?.user?.email) emails.set(id, u.user.email);
    }));
  }
  return { orders: data.map((o) => toOrder(o, emails.get(o.user_id))), error: "" };
}
