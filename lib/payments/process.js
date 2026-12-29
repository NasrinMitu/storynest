import "server-only";
import { revalidatePath } from "next/cache";

/**
 * Applies a verified gateway event to an order. Only the service-role client may call this, and only after the
 * signature was verified. The amount and currency must equal what we stored when the order was created.
 * Returns { code, body } for the webhook response.
 */
export async function applyPaymentEvent(admin, adapter, ev) {
  if (ev.status === "ignored") return { code: 200, body: { ok: true, ignored: true } };
  const log = (msg) => console.warn(`[payments:${adapter.key}] order ${ev.orderId}: ${msg}`);

  // Idempotency: a gateway retry for a payment we already recorded is acknowledged and not processed again.
  if (ev.txId) {
    const { data: seen } = await admin.from("orders").select("id, status").eq("gateway_tx_id", ev.txId).maybeSingle();
    if (seen && seen.id !== ev.orderId) {
      log(`transaction ${ev.txId} already belongs to order ${seen.id}`);
      return { code: 409, body: { error: "Transaction already used" } };
    }
    if (seen?.status === "paid") return { code: 200, body: { ok: true, duplicate: true } };
  }

  const { data: order, error } = await admin.from("orders").select("*").eq("id", ev.orderId).maybeSingle();
  if (error) return { code: 500, body: { error: "Database error" } };
  if (!order) return { code: 404, body: { error: "Unknown order" } };
  if (order.gateway !== adapter.label) {
    log(`event from ${adapter.label} for an order created for ${order.gateway}`);
    return { code: 400, body: { error: "Gateway mismatch" } };
  }
  if (order.status === "paid" || order.status === "refunded") return { code: 200, body: { ok: true, unchanged: order.status } }; // never reopen or downgrade

  const done = () => {
    for (const p of ["/library", "/admin/orders", "/admin"]) revalidatePath(p);
  };

  if (ev.status === "failed") {
    await admin.from("orders").update({ status: "failed", access_granted: false }).eq("id", order.id).eq("status", "pending");
    done();
    return { code: 200, body: { ok: true, status: "failed" } };
  }

  // paid: trust our own record of the price, not the request.
  if (ev.amount !== order.amount_paid || ev.currency !== order.currency) {
    log(`amount mismatch: paid ${ev.amount} ${ev.currency}, expected ${order.amount_paid} ${order.currency}`);
    return { code: 400, body: { error: "Amount or currency mismatch" } };
  }
  const { data, error: upErr } = await admin
    .from("orders")
    .update({ status: "paid", access_granted: true, gateway_tx_id: ev.txId ?? `${adapter.key}-${order.id}` })
    .eq("id", order.id)
    .in("status", ["pending", "failed"])
    .select("id");
  if (upErr) return upErr.code === "23505" ? { code: 200, body: { ok: true, duplicate: true } } : { code: 500, body: { error: "Database error" } };
  done();
  return { code: 200, body: { ok: true, status: "paid", updated: data?.length ?? 0 } };
}
