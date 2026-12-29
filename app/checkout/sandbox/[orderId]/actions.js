"use server";

import { headers } from "next/headers";
import { redirect } from "next/navigation";
import { isAdminUser } from "@/lib/admin";
import { ADAPTERS } from "@/lib/payments";
import { sandboxAllowed } from "@/lib/payments/config";
import { SANDBOX_SIGNATURE_HEADER, signSandboxWebhook } from "@/lib/payments/sandbox";
import { createAdminClient, hasServiceRole } from "@/lib/supabase/admin";
import { createClient } from "@/lib/supabase/server";

/** "paid" | "failed": posts a signed fake notification to the real /api/webhooks/[gateway] route, then sends the buyer to their library. */
export async function simulateWebhook(orderId, outcome) {
  if (!sandboxAllowed() || !hasServiceRole() || !["paid", "failed"].includes(outcome)) return { error: "Sandbox is off." };
  const user = (await (await createClient()).auth.getUser()).data.user;
  const { data: order } = await createAdminClient().from("orders").select("*").eq("id", orderId).maybeSingle();
  if (!user || !order || (order.user_id !== user.id && !isAdminUser(user))) return { error: "Order not found." };

  const key = Object.values(ADAPTERS).find((a) => a.label === order.gateway)?.key;
  const h = await headers();
  const origin = `${h.get("x-forwarded-proto") ?? "http"}://${h.get("x-forwarded-host") ?? h.get("host")}`;
  const { body, signature } = signSandboxWebhook({ orderId: order.id, status: outcome, amount: order.amount_paid, currency: order.currency });
  const res = await fetch(`${origin}/api/webhooks/${key}`, { method: "POST", headers: { "content-type": "application/json", [SANDBOX_SIGNATURE_HEADER]: signature }, body, cache: "no-store" });
  if (!res.ok) return { error: `Webhook answered ${res.status}.` };
  redirect(`/library?checkout=${outcome === "paid" ? "success" : "failed"}`);
}
