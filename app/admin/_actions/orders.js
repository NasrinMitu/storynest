"use server";

import { revalidatePath } from "next/cache";
import { requireAdmin } from "@/lib/auth/admin";
import { createAdminClient, hasServiceRole } from "@/lib/supabase/admin";

function refresh() {
  for (const p of ["/admin/orders", "/admin", "/library"]) revalidatePath(p);
}
// Orders are financial records: the database gives customers (and even the admin's own session) no write access, so these
// changes go through the service role, but only after requireAdmin() has confirmed who is asking.
async function adminWriter() {
  await requireAdmin({ redirectTo: "/sign-in?next=/admin/orders" });
  return hasServiceRole() ? createAdminClient() : null;
}
const idOf = (v) => (Number.isInteger(Number(v)) && Number(v) > 0 ? Number(v) : null);

/**
 * Grant or revoke a customer's access to an order.
 *  - Revoke: access off, status unchanged.
 *  - Grant: access on. A pending or failed order is also marked paid (a manual grant, for example after an offline payment).
 *  - A refunded order can't be granted again.
 */
export async function setOrderAccess(orderId, granted) {
  const supabase = await adminWriter();
  if (!supabase) return { error: "SUPABASE_SERVICE_ROLE_KEY isn't set." };
  const id = idOf(orderId);
  if (!id) return { error: "Invalid order." };
  const { data: order } = await supabase.from("orders").select("status").eq("id", id).maybeSingle();
  if (!order) return { error: "Order not found." };
  if (order.status === "refunded") return { error: "Refunded orders can't be granted access again." };
  const patch = granted ? { access_granted: true, ...(order.status === "paid" ? {} : { status: "paid" }) } : { access_granted: false };
  const { data, error } = await supabase.from("orders").update(patch).eq("id", id).neq("status", "refunded").select("id");
  if (error) return { error: error.message };
  if (!data?.length) return { error: "Not updated." };
  refresh();
  return { ok: true };
}

/** Marks an order refunded and switches its access off. (It does not move money: refund the customer in the payment gateway.) */
export async function markOrderRefunded(orderId) {
  const supabase = await adminWriter();
  if (!supabase) return { error: "SUPABASE_SERVICE_ROLE_KEY isn't set." };
  const id = idOf(orderId);
  if (!id) return { error: "Invalid order." };
  const { data, error } = await supabase.from("orders").update({ status: "refunded", access_granted: false }).eq("id", id).select("id");
  if (error) return { error: error.message };
  if (!data?.length) return { error: "Order not found." };
  refresh();
  return { ok: true };
}
