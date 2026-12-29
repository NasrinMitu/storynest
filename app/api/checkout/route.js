import { NextResponse } from "next/server";
import { createCheckoutSession, modeOf, pickGateway } from "@/lib/payments";
import { originFor } from "@/lib/payments/config";
import { getAccess } from "@/lib/bundles";
import { isSupabaseConfigured } from "@/lib/supabase/config";
import { createAdminClient, hasServiceRole } from "@/lib/supabase/admin";
import { createClient } from "@/lib/supabase/server";

export const dynamic = "force-dynamic";

const json = (body, status = 200) => NextResponse.json(body, { status, headers: { "cache-control": "no-store" } });
const REUSE_MINUTES = 30;

/**
 * POST /api/checkout  { itemType: "book" | "bundle", itemId, currency: "USD" | "BDT", gateway?: "auto" | "sslcommerz" | "paddle" | "creem", method?: "bkash" | "nagad" | "card" }
 * The price is always read from the database here. The browser never sends an amount.
 */
export async function POST(request) {
  if (!isSupabaseConfigured || !hasServiceRole()) return json({ error: "Payments aren't set up yet." }, 503);

  // Same-site JSON only (a cross-site form post can't send this content type or origin).
  const origin = request.headers.get("origin");
  if (!request.headers.get("content-type")?.includes("application/json") || (origin && origin !== new URL(request.url).origin && origin !== originFor(request))) return json({ error: "Bad request." }, 400);

  const supabase = await createClient();
  const user = (await supabase.auth.getUser()).data.user;
  if (!user) return json({ error: "Please sign in to continue." }, 401);

  const input = await request.json().catch(() => null);
  const itemType = input?.itemType;
  const itemId = Number(input?.itemId);
  const currency = input?.currency;
  if (!["book", "bundle"].includes(itemType) || !Number.isInteger(itemId) || itemId <= 0 || !["USD", "BDT"].includes(currency)) return json({ error: "Invalid checkout request." }, 400);

  const picked = pickGateway(currency, typeof input?.gateway === "string" ? input.gateway : "auto");
  if (picked.error) return json({ error: picked.error }, 400);
  const adapter = picked.adapter;
  if (modeOf(adapter) === "unavailable") return json({ error: "Payments aren't available yet." }, 503);

  // Authoritative item + price, straight from the database.
  const admin = createAdminClient();
  let item;
  if (itemType === "book") {
    const { data } = await admin.from("books").select("id, title, status, is_free, price_usd_cents, price_bdt").eq("id", itemId).maybeSingle();
    if (data && data.status === "active" && !data.is_free) item = { title: data.title, usd: data.price_usd_cents, bdt: data.price_bdt };
  } else {
    const { data } = await admin.from("bundles").select("id, title, is_published, price_usd_cents, price_bdt").eq("id", itemId).maybeSingle();
    if (data?.is_published) item = { title: data.title, usd: data.price_usd_cents, bdt: data.price_bdt };
  }
  if (!item) return json({ error: "That item isn't available for purchase." }, 400);
  const amount = currency === "USD" ? item.usd : item.bdt; // cents for USD, whole taka for BDT
  if (!(amount > 0)) return json({ error: `That item isn't priced in ${currency}.` }, 400);

  // Already owned (a paid order for it, or a bundle that contains it)?
  const access = await getAccess(supabase, user);
  let owned;
  if (itemType === "book") owned = access.bookIds.includes(itemId);
  else {
    const { data: links } = await admin.from("bundle_books").select("book_id, books(is_free)").eq("bundle_id", itemId);
    const paidIds = (links ?? []).filter((l) => !l.books?.is_free).map((l) => l.book_id);
    owned = access.bundleIds.includes(itemId) || (paidIds.length > 0 && paidIds.every((id) => access.bookIds.includes(id)));
  }
  if (owned) return json({ error: "You already own this." }, 400);

  // Reuse a recent unfinished order for the same thing instead of piling up pending rows.
  const col = itemType === "book" ? "book_id" : "bundle_id";
  const since = new Date(Date.now() - REUSE_MINUTES * 60_000).toISOString();
  const { data: existing } = await admin.from("orders").select("*").eq("user_id", user.id).eq("status", "pending").eq("item_type", itemType).eq(col, itemId).eq("currency", currency).eq("gateway", adapter.label).eq("amount_paid", amount).gte("created_at", since).order("created_at", { ascending: false }).limit(1);
  let order = existing?.[0];
  if (!order) {
    const { data, error } = await admin.from("orders").insert({ user_id: user.id, item_type: itemType, [col]: itemId, gateway: adapter.label, amount_paid: amount, currency, status: "pending", access_granted: false }).select("*").single();
    if (error) return json({ error: "Couldn't start the order. Please try again." }, 500);
    order = data;
  }

  try {
    const { redirectUrl } = await createCheckoutSession(adapter, { order, itemTitle: item.title, email: user.email, origin: originFor(request), method: input?.method });
    return json({ orderId: order.id, redirectUrl });
  } catch (err) {
    console.error(`[checkout:${adapter.key}]`, err?.message);
    await admin.from("orders").update({ status: "failed" }).eq("id", order.id).eq("status", "pending");
    return json({ error: "The payment provider couldn't start the checkout. Please try again." }, 502);
  }
}

