#!/usr/bin/env bash
# StoryNest Backend Phase 5 files. Run from the repo root: bash apply-backend-phase5.sh (after Backend Phases 1-4)
set -e
[ -f package.json ] || { echo "Run this from the repo root"; exit 1; }
mkdir -p "lib/payments"
cat > "lib/payments/config.js" <<'__SN_EOF__'
import "server-only";
import { createHmac, timingSafeEqual } from "node:crypto";
import { SITE_URL } from "@/lib/site";

// Gateway settings. Every secret is read from a server-only environment variable (never NEXT_PUBLIC_).

export const env = (name) => (process.env[name] ?? "").trim();

/** The sandbox (fake) gateway is for development. In production it must be switched on on purpose, so a missing key can never hand out free books. */
export const sandboxAllowed = () => process.env.NODE_ENV !== "production" || env("PAYMENTS_ALLOW_SANDBOX") === "true";

/** Public origin used in return / IPN URLs: NEXT_PUBLIC_SITE_URL when set, else the origin the request came to. */
export function originFor(request) {
  if (env("NEXT_PUBLIC_SITE_URL")) return SITE_URL;
  const url = new URL(request.url);
  const proto = request.headers.get("x-forwarded-proto") ?? url.protocol.replace(":", "");
  return `${proto}://${request.headers.get("x-forwarded-host") ?? request.headers.get("host") ?? url.host}`;
}

export const hmacHex = (secret, data, algo = "sha256") => createHmac(algo, secret).update(data).digest("hex");

/** Constant-time string comparison. */
export function safeEqual(a, b) {
  const x = Buffer.from(String(a ?? ""));
  const y = Buffer.from(String(b ?? ""));
  return x.length === y.length && timingSafeEqual(x, y);
}

/** Secret for signing sandbox checkout links and fake webhooks: PAYMENTS_SANDBOX_SECRET, else derived from the service role key. */
export function sandboxSecret() {
  const own = env("PAYMENTS_SANDBOX_SECRET");
  if (own) return own;
  const base = env("SUPABASE_SERVICE_ROLE_KEY");
  return base ? hmacHex(base, "storynest-sandbox-v1") : "";
}
__SN_EOF__
mkdir -p "lib/payments"
cat > "lib/payments/sandbox.js" <<'__SN_EOF__'
import "server-only";
import { hmacHex, safeEqual, sandboxSecret } from "./config";

// The sandbox gateway: used only while a real gateway's keys are missing (and only when sandboxAllowed()).
// A checkout link is signed so only this server can mint it, and "Simulate Paid / Failed" posts a signed body to the same
// /api/webhooks/[gateway] route a real gateway would call, so the whole pending -> paid flow runs for real.

export const SANDBOX_SIGNATURE_HEADER = "x-storynest-sandbox-signature";
const LINK_MINUTES = 60;

const linkSig = (orderId, exp) => hmacHex(sandboxSecret(), `checkout:${orderId}:${exp}`);

export function sandboxCheckoutUrl(origin, orderId) {
  const exp = Math.floor(Date.now() / 1000) + LINK_MINUTES * 60;
  return `${origin}/checkout/sandbox/${orderId}?exp=${exp}&sig=${linkSig(orderId, exp)}`;
}

export function verifySandboxLink(orderId, exp, sig) {
  if (!sandboxSecret() || !exp || !sig || Number(exp) < Date.now() / 1000) return false;
  return safeEqual(linkSig(orderId, exp), sig);
}

/** Body + header for a fake gateway notification. status: "paid" | "failed". */
export function signSandboxWebhook({ orderId, status, amount, currency }) {
  const body = JSON.stringify({ sandbox: true, orderId, status, amount, currency, txId: status === "paid" ? `SANDBOX-${orderId}-${Date.now().toString(36)}` : null });
  return { body, signature: hmacHex(sandboxSecret(), body) };
}

/** Verifies a sandbox webhook. Returns { event } or { status, error } like the real adapters. */
export function parseSandboxWebhook(rawBody, headers) {
  if (!sandboxSecret()) return { status: 503, error: "Sandbox is not configured" };
  if (!safeEqual(hmacHex(sandboxSecret(), rawBody), headers.get(SANDBOX_SIGNATURE_HEADER))) return { status: 401, error: "Invalid signature" };
  let data;
  try {
    data = JSON.parse(rawBody);
  } catch {
    return { status: 400, error: "Invalid body" };
  }
  return { event: { orderId: Number(data.orderId), status: data.status === "paid" ? "paid" : "failed", txId: data.txId ?? null, amount: Number(data.amount), currency: data.currency } };
}
__SN_EOF__
mkdir -p "lib/payments"
cat > "lib/payments/sslcommerz.js" <<'__SN_EOF__'
import "server-only";
import { createHash } from "node:crypto";
import { env, safeEqual } from "./config";

// SSLCommerz (bKash, Nagad and cards in Bangladesh). BDT only. Amounts are whole taka.
// Env: SSLCOMMERZ_STORE_ID, SSLCOMMERZ_STORE_PASSWORD, SSLCOMMERZ_LIVE ("true" for the live endpoint; anything else uses the sandbox).

const md5 = (s) => createHash("md5").update(s).digest("hex");
const base = () => (env("SSLCOMMERZ_LIVE") === "true" ? "https://securepay.sslcommerz.com" : "https://sandbox.sslcommerz.com");
const METHODS = { bkash: "bkash", nagad: "nagad", card: "visa,mastercard,amex" };

const sslcommerz = {
  key: "sslcommerz",
  label: "bKash / SSLCommerz", // what orders.gateway stores (matches the admin gateway filter)
  currencies: ["BDT"],
  isConfigured: () => Boolean(env("SSLCOMMERZ_STORE_ID") && env("SSLCOMMERZ_STORE_PASSWORD")),

  async createCheckout({ order, itemTitle, email, origin, method }) {
    const ret = (result) => `${origin}/api/checkout/return?order=${order.id}&result=${result}`;
    const form = new URLSearchParams({
      store_id: env("SSLCOMMERZ_STORE_ID"),
      store_passwd: env("SSLCOMMERZ_STORE_PASSWORD"),
      total_amount: `${order.amount_paid}.00`,
      currency: "BDT",
      tran_id: `SN-${order.id}`,
      success_url: ret("success"),
      fail_url: ret("failed"),
      cancel_url: ret("cancelled"),
      ipn_url: `${origin}/api/webhooks/sslcommerz`,
      product_name: itemTitle.slice(0, 100),
      product_category: "ebook",
      product_profile: "non-physical-goods",
      shipping_method: "NO",
      num_of_item: "1",
      cus_name: "StoryNest customer",
      cus_email: email || "customer@example.com",
      cus_add1: "N/A",
      cus_city: "Dhaka",
      cus_country: "Bangladesh",
      cus_phone: "01700000000",
      value_a: String(order.id),
    });
    if (METHODS[method]) form.set("multi_card_name", METHODS[method]);
    const res = await fetch(`${base()}/gwprocess/v4/api.php`, { method: "POST", body: form, cache: "no-store" });
    const data = await res.json().catch(() => ({}));
    if (data.status !== "SUCCESS" || !data.GatewayPageURL) throw new Error(`SSLCommerz refused the session: ${data.failedreason ?? res.status}`);
    return { redirectUrl: data.GatewayPageURL };
  },

  /** IPN: form-encoded POST. Checks verify_sign, then asks SSLCommerz's validation API so the amount and status come from them, not from the request. */
  async parseWebhook(rawBody) {
    const p = Object.fromEntries(new URLSearchParams(rawBody));
    if (!p.verify_sign || !p.verify_key) return { status: 401, error: "Missing signature" };
    const fields = Object.fromEntries(p.verify_key.split(",").map((k) => [k, p[k] ?? ""]));
    fields.store_passwd = md5(env("SSLCOMMERZ_STORE_PASSWORD"));
    const text = Object.keys(fields).sort().map((k) => `${k}=${fields[k]}`).join("&");
    if (!safeEqual(md5(text), p.verify_sign)) return { status: 401, error: "Invalid signature" };

    const orderId = Number(/^SN-(\d+)$/.exec(p.tran_id ?? "")?.[1]);
    if (!orderId) return { status: 400, error: "Unknown transaction id" };
    if (!["VALID", "VALIDATED"].includes(p.status)) return { event: { orderId, status: ["FAILED", "CANCELLED", "EXPIRED"].includes(p.status) ? "failed" : "ignored", txId: null } };

    const q = new URLSearchParams({ val_id: p.val_id ?? "", store_id: env("SSLCOMMERZ_STORE_ID"), store_passwd: env("SSLCOMMERZ_STORE_PASSWORD"), format: "json", v: "1" });
    const v = await fetch(`${base()}/validator/api/validationserverAPI.php?${q}`, { cache: "no-store" }).then((r) => r.json()).catch(() => null);
    if (!v || !["VALID", "VALIDATED"].includes(v.status) || v.tran_id !== p.tran_id) return { status: 400, error: "Payment could not be validated" };
    return { event: { orderId, status: "paid", txId: v.bank_tran_id || p.bank_tran_id || p.val_id, amount: Math.round(Number(v.currency_amount ?? v.amount)), currency: v.currency_type ?? "BDT" } };
  },
};

export default sslcommerz;
__SN_EOF__
mkdir -p "lib/payments"
cat > "lib/payments/paddle.js" <<'__SN_EOF__'
import "server-only";
import { env, hmacHex, safeEqual } from "./config";

// Paddle Billing (USD). Amounts are cents.
// Env: PADDLE_API_KEY, PADDLE_WEBHOOK_SECRET (the notification destination's secret key), PADDLE_ENV ("live" for production; anything else = sandbox).
// In Paddle: set a Default payment link (Checkout settings) and add a notification destination pointing at /api/webhooks/paddle
// for transaction.completed and transaction.payment_failed.

const api = () => (env("PADDLE_ENV") === "live" ? "https://api.paddle.com" : "https://sandbox-api.paddle.com");

const paddle = {
  key: "paddle",
  label: "Paddle",
  currencies: ["USD"],
  isConfigured: () => Boolean(env("PADDLE_API_KEY") && env("PADDLE_WEBHOOK_SECRET")),

  async createCheckout({ order, itemTitle }) {
    const res = await fetch(`${api()}/transactions`, {
      method: "POST",
      headers: { authorization: `Bearer ${env("PADDLE_API_KEY")}`, "content-type": "application/json" },
      cache: "no-store",
      body: JSON.stringify({
        // A one-off price built from OUR database amount (tax-inclusive), so nothing needs to be set up in Paddle's catalog.
        items: [{ quantity: 1, price: { name: itemTitle, description: itemTitle, tax_mode: "internal", unit_price: { amount: String(order.amount_paid), currency_code: "USD" }, product: { name: itemTitle, tax_category: "ebooks" } } }],
        custom_data: { order_id: String(order.id) },
        collection_mode: "automatic",
      }),
    });
    const data = await res.json().catch(() => ({}));
    const url = data?.data?.checkout?.url;
    if (!res.ok || !url) throw new Error(`Paddle refused the session: ${data?.error?.detail ?? res.status}`);
    return { redirectUrl: url };
  },

  parseWebhook(rawBody, headers) {
    const header = headers.get("paddle-signature") ?? "";
    const parts = Object.fromEntries(header.split(";").map((s) => s.split("=")));
    if (!parts.ts || !parts.h1) return { status: 401, error: "Missing signature" };
    if (Math.abs(Date.now() / 1000 - Number(parts.ts)) > 300) return { status: 401, error: "Signature too old" }; // replay guard
    if (!safeEqual(hmacHex(env("PADDLE_WEBHOOK_SECRET"), `${parts.ts}:${rawBody}`), parts.h1)) return { status: 401, error: "Invalid signature" };

    let evt;
    try {
      evt = JSON.parse(rawBody);
    } catch {
      return { status: 400, error: "Invalid body" };
    }
    const d = evt.data ?? {};
    const orderId = Number(d.custom_data?.order_id);
    if (!["transaction.completed", "transaction.payment_failed"].includes(evt.event_type)) return { event: { orderId, status: "ignored" } };
    if (!orderId) return { status: 400, error: "No order id" };
    const totals = d.details?.totals ?? {};
    return { event: { orderId, status: evt.event_type === "transaction.completed" ? "paid" : "failed", txId: d.id ?? null, amount: Number(totals.grand_total), currency: d.currency_code } };
  },
};

export default paddle;
__SN_EOF__
mkdir -p "lib/payments"
cat > "lib/payments/creem.js" <<'__SN_EOF__'
import "server-only";
import { env, hmacHex, safeEqual } from "./config";

// Creem (USD). Amounts are cents.
// Env: CREEM_API_KEY, CREEM_WEBHOOK_SECRET, CREEM_PRODUCTS, CREEM_ENV ("live" for production; anything else = test mode).
// Creem prices live on products, so create one product per paid book / bundle (at the same USD price) and map them:
//   CREEM_PRODUCTS={"book:12":"prod_abc","bundle:3":"prod_def"}
// The webhook still checks the paid amount against our database price, so a wrong product price is rejected, never granted.

const api = () => (env("CREEM_ENV") === "live" ? "https://api.creem.io" : "https://test-api.creem.io");
const products = () => {
  try {
    return JSON.parse(env("CREEM_PRODUCTS") || "{}");
  } catch {
    return {};
  }
};

const creem = {
  key: "creem",
  label: "Creem",
  currencies: ["USD"],
  isConfigured: () => Boolean(env("CREEM_API_KEY") && env("CREEM_WEBHOOK_SECRET")),

  async createCheckout({ order, email, origin }) {
    const productId = products()[`${order.item_type}:${order.book_id ?? order.bundle_id}`];
    if (!productId) throw new Error("This item has no Creem product yet (see CREEM_PRODUCTS).");
    const res = await fetch(`${api()}/v1/checkouts`, {
      method: "POST",
      headers: { "x-api-key": env("CREEM_API_KEY"), "content-type": "application/json" },
      cache: "no-store",
      body: JSON.stringify({ product_id: productId, request_id: String(order.id), success_url: `${origin}/api/checkout/return?order=${order.id}&result=success`, metadata: { order_id: String(order.id) }, ...(email ? { customer: { email } } : {}) }),
    });
    const data = await res.json().catch(() => ({}));
    if (!res.ok || !data.checkout_url) throw new Error(`Creem refused the session: ${data?.message ?? res.status}`);
    return { redirectUrl: data.checkout_url };
  },

  parseWebhook(rawBody, headers) {
    if (!safeEqual(hmacHex(env("CREEM_WEBHOOK_SECRET"), rawBody), headers.get("creem-signature"))) return { status: 401, error: "Invalid signature" };
    let evt;
    try {
      evt = JSON.parse(rawBody);
    } catch {
      return { status: 400, error: "Invalid body" };
    }
    const o = evt.object ?? {};
    const orderId = Number(o.metadata?.order_id ?? o.request_id);
    if (evt.eventType !== "checkout.completed") return { event: { orderId, status: "ignored" } };
    if (!orderId) return { status: 400, error: "No order id" };
    return { event: { orderId, status: "paid", txId: o.order?.id ?? o.id ?? null, amount: Number(o.order?.amount), currency: String(o.order?.currency ?? "").toUpperCase() } };
  },
};

export default creem;
__SN_EOF__
mkdir -p "lib/payments"
cat > "lib/payments/index.js" <<'__SN_EOF__'
import "server-only";
import creem from "./creem";
import paddle from "./paddle";
import sslcommerz from "./sslcommerz";
import { sandboxAllowed } from "./config";
import { sandboxCheckoutUrl, parseSandboxWebhook } from "./sandbox";

// The pluggable payment layer. Each adapter exposes the same small interface:
//   key, label (stored in orders.gateway), currencies, isConfigured()
//   createCheckout({ order, itemTitle, email, origin, method }) -> { redirectUrl }
//   parseWebhook(rawBody, headers) -> { event: { orderId, status: "paid"|"failed"|"ignored", txId, amount, currency } } | { status, error }
// To add a gateway: write another adapter file and list it here.

export const ADAPTERS = { sslcommerz, paddle, creem };

/** Picks the adapter for a request. "auto" chooses by currency (BDT -> SSLCommerz; USD -> the first configured of Paddle, Creem, else Paddle). */
export function pickGateway(currency, requested = "auto") {
  if (requested && requested !== "auto") {
    const a = ADAPTERS[requested];
    if (!a) return { error: "Unknown payment gateway." };
    if (!a.currencies.includes(currency)) return { error: `${a.label} can't take ${currency} payments.` };
    return { adapter: a };
  }
  const options = Object.values(ADAPTERS).filter((a) => a.currencies.includes(currency));
  return { adapter: options.find((a) => a.isConfigured()) ?? options[0] };
}

/** live: the gateway's keys are set. sandbox: not set, and the sandbox is allowed here. unavailable: neither. */
export const modeOf = (adapter) => (adapter.isConfigured() ? "live" : sandboxAllowed() ? "sandbox" : "unavailable");

/** Starts a checkout session for an order that is already saved as pending. Returns { redirectUrl }. */
export async function createCheckoutSession(adapter, args) {
  if (modeOf(adapter) === "sandbox") return { redirectUrl: sandboxCheckoutUrl(args.origin, args.order.id) };
  return adapter.createCheckout(args);
}

/** Verifies and decodes a webhook for the given adapter, using the matching mode. */
export async function readWebhook(adapter, rawBody, headers) {
  const mode = modeOf(adapter);
  if (mode === "sandbox") return parseSandboxWebhook(rawBody, headers);
  if (mode === "live") return adapter.parseWebhook(rawBody, headers);
  return { status: 503, error: "Payments are not available" };
}
__SN_EOF__
mkdir -p "lib/payments"
cat > "lib/payments/process.js" <<'__SN_EOF__'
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
__SN_EOF__
mkdir -p "lib"
cat > "lib/orders-filter.js" <<'__SN_EOF__'
// Filtering and sorting shared by the Orders screen (in the browser) and the CSV export (on the server), so both always agree.

const TZ = "Asia/Dhaka"; // a fixed zone keeps server and browser output identical
/** YYYY-MM-DD in the store's time zone, for the From / To filters. */
export const dayKey = (iso) => new Intl.DateTimeFormat("en-CA", { timeZone: TZ }).format(new Date(iso));

const BDT_PER_USD = 120; // only used to order mixed-currency amounts when sorting
const inUsd = (o) => (o.currency === "BDT" ? o.amount / BDT_PER_USD : o.amount);

export const ORDER_TABS = ["all", "pending", "paid", "failed", "refunded"];
export const ORDER_SORTS = ["newest", "oldest", "high", "low"];

/** filters: { tab, q, gateway, from, to, sort }. Returns a new, sorted array. */
export function filterOrders(orders, { tab = "all", q = "", gateway = "", from = "", to = "", sort = "newest" } = {}) {
  const term = q.trim().toLowerCase();
  const list = orders.filter((o) => {
    if (tab !== "all" && o.status !== tab) return false;
    if (gateway && o.gateway !== gateway) return false;
    if (term && ![o.customerEmail, o.id, o.transactionId].some((v) => v?.toLowerCase().includes(term))) return false;
    const day = dayKey(o.createdAt);
    if (from && day < from) return false;
    if (to && day > to) return false;
    return true;
  });
  const by = {
    newest: (a, b) => new Date(b.createdAt) - new Date(a.createdAt),
    oldest: (a, b) => new Date(a.createdAt) - new Date(b.createdAt),
    high: (a, b) => inUsd(b) - inUsd(a),
    low: (a, b) => inUsd(a) - inUsd(b),
  }[sort] ?? ((a, b) => new Date(b.createdAt) - new Date(a.createdAt));
  return list.sort(by);
}
__SN_EOF__
mkdir -p "lib"
cat > "lib/admin-orders.js" <<'__SN_EOF__'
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
__SN_EOF__
mkdir -p "app/api/checkout"
cat > "app/api/checkout/route.js" <<'__SN_EOF__'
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

__SN_EOF__
mkdir -p "app/api/checkout/return"
cat > "app/api/checkout/return/route.js" <<'__SN_EOF__'
import { NextResponse } from "next/server";

// Where a gateway sends the buyer's browser back to (SSLCommerz posts a form here; Creem uses a GET). It grants nothing:
// access only ever changes through the verified webhook. This just lands the buyer in their library with a status note.
function back(request) {
  const url = new URL(request.url);
  const result = ["success", "failed", "cancelled"].includes(url.searchParams.get("result")) ? url.searchParams.get("result") : "success";
  const target = new URL("/library", url);
  target.searchParams.set("checkout", result);
  return NextResponse.redirect(target, 303);
}
export const GET = back;
export const POST = back;
__SN_EOF__
mkdir -p "app/api/webhooks/[gateway]"
cat > "app/api/webhooks/[gateway]/route.js" <<'__SN_EOF__'
import { NextResponse } from "next/server";
import { ADAPTERS, readWebhook } from "@/lib/payments";
import { applyPaymentEvent } from "@/lib/payments/process";
import { createAdminClient, hasServiceRole } from "@/lib/supabase/admin";

export const dynamic = "force-dynamic";

const reply = (body, status) => NextResponse.json(body, { status, headers: { "cache-control": "no-store" } });

/** POST /api/webhooks/[gateway]: payment notifications (IPN). The body is read raw so the signature can be checked byte for byte. */
export async function POST(request, { params }) {
  const { gateway } = await params;
  const adapter = ADAPTERS[gateway];
  if (!adapter) return reply({ error: "Unknown gateway" }, 404);
  if (!hasServiceRole()) return reply({ error: "Server not configured" }, 503);

  const rawBody = await request.text();
  const parsed = await readWebhook(adapter, rawBody, request.headers);
  if (parsed.error) return reply({ error: parsed.error }, parsed.status);

  const { code, body } = await applyPaymentEvent(createAdminClient(), adapter, parsed.event);
  return reply(body, code);
}
__SN_EOF__
mkdir -p "app/api/admin/orders/export"
cat > "app/api/admin/orders/export/route.js" <<'__SN_EOF__'
import { NextResponse } from "next/server";
import { requireAdminApi } from "@/lib/auth/admin";
import { getAdminOrders } from "@/lib/admin-orders";
import { ORDER_SORTS, ORDER_TABS, filterOrders } from "@/lib/orders-filter";
import { ordersToCsv } from "@/lib/orders-csv";

export const dynamic = "force-dynamic";

/** GET /api/admin/orders/export?tab=&q=&gateway=&from=&to=&sort= : the filtered orders as storynest-orders.csv. Admin only. */
export async function GET(request) {
  const { response } = await requireAdminApi();
  if (response) return response;

  const p = new URL(request.url).searchParams;
  const get = (k) => (p.get(k) ?? "").slice(0, 200);
  const date = (k) => (/^\d{4}-\d{2}-\d{2}$/.test(get(k)) ? get(k) : "");
  const filters = {
    tab: ORDER_TABS.includes(get("tab")) ? get("tab") : "all",
    q: get("q"),
    gateway: get("gateway"),
    from: date("from"),
    to: date("to"),
    sort: ORDER_SORTS.includes(get("sort")) ? get("sort") : "newest",
  };

  const { orders, error } = await getAdminOrders();
  if (error) return NextResponse.json({ error }, { status: 500 });
  const csv = "\uFEFF" + ordersToCsv(filterOrders(orders, filters)); // BOM so Excel shows Bengali titles correctly
  return new NextResponse(csv, {
    headers: {
      "content-type": "text/csv; charset=utf-8",
      "content-disposition": 'attachment; filename="storynest-orders.csv"',
      "cache-control": "no-store",
    },
  });
}
__SN_EOF__
mkdir -p "app/checkout/sandbox/[orderId]"
cat > "app/checkout/sandbox/[orderId]/page.jsx" <<'__SN_EOF__'
import Link from "next/link";
import { notFound } from "next/navigation";
import SandboxButtons from "./SandboxButtons";
import { isAdminUser } from "@/lib/admin";
import { sandboxAllowed } from "@/lib/payments/config";
import { verifySandboxLink } from "@/lib/payments/sandbox";
import { createAdminClient, hasServiceRole } from "@/lib/supabase/admin";
import { createClient } from "@/lib/supabase/server";

export const metadata = { title: "Sandbox checkout", robots: { index: false, follow: false } };
export const dynamic = "force-dynamic";

export default async function SandboxCheckoutPage({ params, searchParams }) {
  const { orderId } = await params;
  const { exp, sig } = await searchParams;
  if (!sandboxAllowed() || !hasServiceRole() || !/^\d+$/.test(orderId) || !verifySandboxLink(orderId, exp, sig)) notFound();

  const user = (await (await createClient()).auth.getUser()).data.user;
  const { data: order } = await createAdminClient().from("orders").select("*, books(title), bundles(title)").eq("id", orderId).maybeSingle();
  if (!user || !order || (order.user_id !== user.id && !isAdminUser(user))) notFound();

  const title = order.books?.title ?? order.bundles?.title ?? "Your order";
  const price = order.currency === "USD" ? `$${(order.amount_paid / 100).toFixed(2)}` : `৳${order.amount_paid}`;

  return (
    <main className="mx-auto flex min-h-[70vh] max-w-lg flex-col justify-center gap-5 px-4 py-12">
      <p className="w-fit rounded-full bg-[#FFD166] px-3 py-1 text-xs font-bold uppercase tracking-wide">Sandbox · no real money</p>
      <h1 className="text-3xl font-extrabold">Test checkout</h1>
      <dl className="space-y-2 rounded-2xl border border-[#3D2C2E]/10 bg-white p-5 text-sm">
        <div className="flex justify-between gap-4"><dt className="font-semibold">Order</dt><dd className="font-mono">SN-{order.id}</dd></div>
        <div className="flex justify-between gap-4"><dt className="font-semibold">Item</dt><dd>{title}</dd></div>
        <div className="flex justify-between gap-4"><dt className="font-semibold">Amount</dt><dd>{price} {order.currency}</dd></div>
        <div className="flex justify-between gap-4"><dt className="font-semibold">Gateway</dt><dd>{order.gateway} (sandbox)</dd></div>
        <div className="flex justify-between gap-4"><dt className="font-semibold">Status</dt><dd className="font-bold">{order.status}</dd></div>
      </dl>
      {order.status === "pending" ? (
        <SandboxButtons orderId={order.id} />
      ) : (
        <p className="rounded-xl bg-[#FFD166]/30 p-3 text-sm font-semibold">This order is already {order.status}. <Link href="/library" className="underline">Go to My Library</Link></p>
      )}
      <p className="text-xs text-[#3D2C2E]/65">These buttons send a signed notification to <code>/api/webhooks/{order.gateway === "Paddle" ? "paddle" : order.gateway === "Creem" ? "creem" : "sslcommerz"}</code>, the same route a real gateway calls.</p>
    </main>
  );
}
__SN_EOF__
mkdir -p "app/checkout/sandbox/[orderId]"
cat > "app/checkout/sandbox/[orderId]/actions.js" <<'__SN_EOF__'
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
__SN_EOF__
mkdir -p "app/checkout/sandbox/[orderId]"
cat > "app/checkout/sandbox/[orderId]/SandboxButtons.jsx" <<'__SN_EOF__'
"use client";

import { useState, useTransition } from "react";
import { simulateWebhook } from "./actions";

export default function SandboxButtons({ orderId }) {
  const [error, setError] = useState("");
  const [pending, start] = useTransition();
  const run = (outcome) =>
    start(async () => {
      const res = await simulateWebhook(orderId, outcome); // redirects on success
      if (res?.error) setError(res.error);
    });
  return (
    <div className="space-y-3">
      <button type="button" disabled={pending} onClick={() => run("paid")} className="w-full rounded-full bg-[#06D6A0] px-6 py-3 font-bold text-[#3D2C2E] hover:bg-[#05bd8e] disabled:opacity-60">Simulate Paid Webhook</button>
      <button type="button" disabled={pending} onClick={() => run("failed")} className="w-full rounded-full border border-[#E05252]/40 bg-white px-6 py-3 font-bold text-[#E05252] hover:bg-[#FF6B6B]/10 disabled:opacity-60">Simulate Failed</button>
      {error && <p role="alert" className="rounded-xl bg-red-50 p-3 text-sm font-semibold text-red-700">{error}</p>}
    </div>
  );
}
__SN_EOF__
mkdir -p "app/admin/_actions"
cat > "app/admin/_actions/orders.js" <<'__SN_EOF__'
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
__SN_EOF__
mkdir -p "components/admin"
cat > "components/admin/order-ui.jsx" <<'__SN_EOF__'
// Small shared pieces for the Orders manager and its detail drawer.

const TZ = "Asia/Dhaka"; // a fixed zone keeps server and browser output identical (no hydration mismatch)

export const shortDate = (iso) => new Date(iso).toLocaleDateString("en-US", { timeZone: TZ, month: "short", day: "numeric", year: "numeric" });
export const dateTime = (iso) =>
  new Date(iso).toLocaleString("en-US", { timeZone: TZ, month: "short", day: "numeric", year: "numeric", hour: "numeric", minute: "2-digit", timeZoneName: "short" });
export { dayKey } from "@/lib/orders-filter";

export const STATUS = {
  paid: { text: "Paid", cls: "bg-[#06D6A0]/20 text-[#1f6b55]" },
  pending: { text: "Pending", cls: "bg-[#FFD166]/50 text-[#3D2C2E]" },
  failed: { text: "Failed", cls: "bg-[#FF6B6B]/15 text-[#E05252]" },
  refunded: { text: "Refunded", cls: "bg-[#9CA3AF]/25 text-[#4B5563]" },
};

export function StatusPill({ status }) {
  const s = STATUS[status] ?? STATUS.pending;
  return <span className={`inline-block whitespace-nowrap rounded-full px-2.5 py-1 text-xs font-bold ${s.cls}`}>{s.text}</span>;
}
__SN_EOF__
mkdir -p "components/admin"
cat > "components/admin/OrdersManager.jsx" <<'__SN_EOF__'
"use client";

import { useMemo, useState } from "react";
import { Download, Eye } from "lucide-react";
import { ORDER_GATEWAYS, formatAmount } from "@/lib/mock-store";
import { filterOrders } from "@/lib/orders-filter";
import OrderDrawer from "./OrderDrawer";
import { StatusPill, dayKey, shortDate } from "./order-ui";

const TABS = [
  ["all", "All"],
  ["pending", "Pending"],
  ["paid", "Paid"],
  ["failed", "Failed"],
  ["refunded", "Refunded"],
];
const SORTS = [
  ["newest", "Newest"],
  ["oldest", "Oldest"],
  ["high", "Amount: High to Low"],
  ["low", "Amount: Low to High"],
];
const field = "h-10 rounded-full border border-[#3D2C2E]/15 bg-white px-3 text-sm focus:border-[#FF6B6B] focus:outline-none focus:ring-2 focus:ring-[#FF6B6B]/20";

/** Orders list for /admin/orders. `orders` are the real rows from Supabase, loaded on the server. */
export default function OrdersManager({ orders, loadError = "", initialOrder = null }) {
  const [tab, setTab] = useState("all");
  const [q, setQ] = useState("");
  const [gateway, setGateway] = useState("");
  const [from, setFrom] = useState("");
  const [to, setTo] = useState("");
  const [sort, setSort] = useState("newest");
  const [openId, setOpenId] = useState(initialOrder);

  const counts = useMemo(() => Object.fromEntries(TABS.map(([k]) => [k, k === "all" ? orders.length : orders.filter((o) => o.status === k).length])), [orders]);

  const rows = useMemo(() => filterOrders(orders, { tab, q, gateway, from, to, sort }), [orders, tab, q, gateway, from, to, sort]);

  const filtered = tab !== "all" || q || gateway || from || to;
  const clear = () => {
    setTab("all");
    setQ("");
    setGateway("");
    setFrom("");
    setTo("");
  };
  const open = orders.find((o) => o.id === openId) ?? null;

  return (
    <>
      <div className="mb-2 flex flex-wrap items-center justify-between gap-3">
        <h1 className="flex items-center gap-3 text-3xl font-bold">
          Orders
          <span aria-label={filtered ? `${rows.length} of ${orders.length} orders` : `${orders.length} orders`} className="rounded-full bg-[#FFD166]/50 px-3 py-0.5 text-base font-bold">
            {filtered ? `${rows.length} of ${orders.length}` : orders.length}
          </span>
        </h1>
        {/* The server builds the file from the same filters, so the export always matches what is on screen. */}
        <a
          href={`/api/admin/orders/export?${new URLSearchParams(Object.entries({ tab, q, gateway, from, to, sort }).filter(([, v]) => v && v !== "all")).toString()}`}
          download="storynest-orders.csv"
          aria-disabled={rows.length === 0}
          className={`inline-flex items-center gap-2 rounded-full border border-[#3D2C2E]/20 bg-white px-5 py-2.5 font-semibold hover:bg-[#FFD166]/20 ${rows.length === 0 ? "pointer-events-none opacity-45" : ""}`}
        >
          <Download size={18} aria-hidden="true" /> Export CSV
        </a>
      </div>
      <p className="mb-6 text-sm text-[#3D2C2E]/70">Live orders from your store. Refunds here only update the order; send the money back from your payment gateway.</p>
      {loadError && <p role="alert" className="mb-4 rounded-xl bg-red-50 p-3 text-sm font-semibold text-red-700">{loadError}</p>}

      <div role="tablist" aria-label="Order status" className="no-scrollbar mb-4 flex gap-2 overflow-x-auto pb-1">
        {TABS.map(([key, text]) => (
          <button
            key={key}
            type="button"
            role="tab"
            aria-selected={tab === key}
            onClick={() => setTab(key)}
            className={`flex shrink-0 items-center gap-2 whitespace-nowrap rounded-full border px-4 py-2 text-sm font-semibold transition-colors duration-200 ${tab === key ? "border-[#FF6B6B] bg-[#FF6B6B] text-white" : "border-[#3D2C2E]/15 bg-white hover:bg-[#FFD166]/20"}`}
          >
            {text}
            <span className={`rounded-full px-2 py-0.5 text-xs font-bold ${tab === key ? "bg-white/25" : "bg-[#3D2C2E]/8"}`}>{counts[key]}</span>
          </button>
        ))}
      </div>

      <div className="mb-4 flex flex-wrap items-end gap-2">
        <input type="search" aria-label="Search orders" placeholder="Search email, order # or transaction ID…" value={q} onChange={(e) => setQ(e.target.value)} className={`${field} min-w-[14rem] flex-1`} />
        <select aria-label="Gateway" value={gateway} onChange={(e) => setGateway(e.target.value)} className={field}>
          <option value="">All gateways</option>
          {ORDER_GATEWAYS.map((g) => <option key={g} value={g}>{g}</option>)}
        </select>
        <label className="flex items-center gap-2 text-sm font-semibold">From
          <input type="date" value={from} max={to || undefined} onChange={(e) => setFrom(e.target.value)} className={field} />
        </label>
        <label className="flex items-center gap-2 text-sm font-semibold">To
          <input type="date" value={to} min={from || undefined} onChange={(e) => setTo(e.target.value)} className={field} />
        </label>
        <select aria-label="Sort by" value={sort} onChange={(e) => setSort(e.target.value)} className={field}>
          {SORTS.map(([k, text]) => <option key={k} value={k}>Sort: {text}</option>)}
        </select>
        {filtered && <button type="button" onClick={clear} className="px-2 text-sm font-semibold text-[#E05252] hover:underline">Clear filters</button>}
      </div>

      {rows.length === 0 ? (
        <p className="rounded-2xl bg-white p-10 text-center shadow">
          {orders.length === 0 ? "No orders yet." : <>No orders match these filters. <button type="button" onClick={clear} className="font-semibold text-[#E05252] hover:underline">Clear filters</button></>}
        </p>
      ) : (
        <div className="relative overflow-x-auto rounded-2xl bg-white shadow">
          <table className="w-full min-w-[56rem] text-left text-sm">
            <thead className="bg-[#FFD166]/25 text-xs uppercase tracking-wide">
              <tr>
                {["Order #", "Customer", "Item", "Date", "Gateway", "Status", "Total"].map((h) => <th key={h} scope="col" className="px-4 py-3">{h}</th>)}
                <th scope="col" className="px-4 py-3"><span className="sr-only">Actions</span></th>
              </tr>
            </thead>
            <tbody className="divide-y divide-[#FFD166]/30">
              {rows.map((o) => (
                <tr key={o.id} onClick={() => setOpenId(o.id)} className="cursor-pointer hover:bg-[#FFD166]/10">
                  <td className="whitespace-nowrap px-4 py-3 font-mono font-medium">{o.id}</td>
                  <td className="px-4 py-3">{o.customerEmail}</td>
                  <td className="px-4 py-3">
                    <span className="font-semibold">{o.itemTitle}</span>
                    <span className="ml-2 rounded-full bg-[#3D2C2E]/8 px-2 py-0.5 text-[11px] font-bold">{o.itemType === "bundle" ? "Bundle" : "Book"}</span>
                  </td>
                  <td className="whitespace-nowrap px-4 py-3">{shortDate(o.createdAt)}</td>
                  <td className="whitespace-nowrap px-4 py-3">{o.gateway}</td>
                  <td className="px-4 py-3"><StatusPill status={o.status} /></td>
                  <td className="whitespace-nowrap px-4 py-3 font-semibold">{formatAmount(o.amount, o.currency)}</td>
                  <td className="px-4 py-3">
                    <button
                      type="button"
                      aria-label={`View order ${o.id}`}
                      onClick={(e) => (e.stopPropagation(), setOpenId(o.id))}
                      className="flex h-9 w-9 items-center justify-center rounded-full border border-[#3D2C2E]/15 hover:bg-[#FFD166]/25"
                    >
                      <Eye size={17} aria-hidden="true" />
                    </button>
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      )}

      <OrderDrawer order={open} onClose={() => setOpenId(null)} />
    </>
  );
}
__SN_EOF__
mkdir -p "components/admin"
cat > "components/admin/OrderDrawer.jsx" <<'__SN_EOF__'
"use client";

import { useEffect, useRef, useState } from "react";
import { AnimatePresence, motion, useReducedMotion } from "framer-motion";
import { Check, Copy, X } from "lucide-react";
import { useRouter } from "next/navigation";
import { markOrderRefunded, setOrderAccess } from "@/app/admin/_actions/orders";
import { formatAmount } from "@/lib/mock-store";
import { StatusPill, dateTime } from "./order-ui";

const btn = "w-full rounded-full px-5 py-2.5 text-sm font-semibold transition-colors disabled:cursor-not-allowed disabled:opacity-45";

function Row({ label, children }) {
  return (
    <div className="flex flex-col gap-0.5 sm:flex-row sm:items-start sm:gap-4">
      <dt className="w-32 shrink-0 text-xs font-bold uppercase tracking-wide text-[#3D2C2E]/55 sm:pt-0.5">{label}</dt>
      <dd className="min-w-0 break-words text-sm font-medium">{children}</dd>
    </div>
  );
}

function Panel({ order, onClose }) {
  const router = useRouter();
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  const [copied, setCopied] = useState(false);
  const [confirmRefund, setConfirmRefund] = useState(false);
  const panelRef = useRef(null);
  const closeRef = useRef(onClose);
  closeRef.current = onClose;

  // Escape closes, the page behind stays put, and focus is kept inside and returned afterwards.
  useEffect(() => {
    const opener = document.activeElement;
    const onKey = (e) => {
      if (e.key === "Escape") {
        e.stopPropagation();
        closeRef.current();
      } else if (e.key === "Tab") {
        const f = Array.from(panelRef.current?.querySelectorAll("button:not([disabled]), a[href]") ?? []);
        if (!f.length) return;
        if (e.shiftKey && document.activeElement === f[0]) (e.preventDefault(), f[f.length - 1].focus());
        else if (!e.shiftKey && document.activeElement === f[f.length - 1]) (e.preventDefault(), f[0].focus());
      }
    };
    document.addEventListener("keydown", onKey, true);
    const prev = document.body.style.overflow;
    document.body.style.overflow = "hidden";
    panelRef.current?.querySelector("[data-autofocus]")?.focus();
    return () => {
      document.removeEventListener("keydown", onKey, true);
      document.body.style.overflow = prev;
      if (opener instanceof HTMLElement && document.contains(opener)) opener.focus();
    };
  }, []);

  useEffect(() => {
    if (!copied) return;
    const t = setTimeout(() => setCopied(false), 1600);
    return () => clearTimeout(t);
  }, [copied]);

  const copy = async () => {
    try {
      await navigator.clipboard.writeText(order.transactionId);
    } catch {
      // Clipboard blocked (for example on plain http): fall back to selecting a hidden field.
      const t = document.createElement("textarea");
      t.value = order.transactionId;
      document.body.appendChild(t);
      t.select();
      document.execCommand("copy");
      t.remove();
    }
    setCopied(true);
  };

  const items = order.unlockedItems ?? [];

  // Runs a guarded server action, then reloads the list so the drawer shows the saved state.
  const run = async (action) => {
    setBusy(true);
    setError("");
    const res = await action();
    setBusy(false);
    if (res?.error) return setError(res.error);
    setConfirmRefund(false);
    router.refresh();
  };

  const refunded = order.status === "refunded";

  return (
    <motion.aside
      ref={panelRef}
      role="dialog"
      aria-modal="true"
      aria-labelledby="order-drawer-title"
      initial={{ x: "100%" }}
      animate={{ x: 0 }}
      exit={{ x: "100%" }}
      transition={{ type: "tween", duration: 0.22, ease: "easeOut" }}
      className="fixed inset-y-0 right-0 z-[60] flex w-full max-w-md flex-col bg-[#FFF8F0] shadow-2xl"
    >
      <header className="flex items-center justify-between gap-3 border-b border-[#3D2C2E]/10 px-6 py-4">
        <div className="flex min-w-0 flex-wrap items-center gap-3">
          <h2 id="order-drawer-title" className="font-mono text-xl font-bold">{order.id}</h2>
          <StatusPill status={order.status} />
        </div>
        <button type="button" data-autofocus aria-label="Close order details" onClick={onClose} className="flex h-9 w-9 shrink-0 items-center justify-center rounded-full hover:bg-[#FFD166]/25">
          <X size={20} aria-hidden="true" />
        </button>
      </header>

      <div className="flex-1 space-y-6 overflow-y-auto px-6 py-5">
        <dl className="space-y-4">
          <Row label="Customer">{order.customerEmail}</Row>
          <Row label="Item">
            {order.itemTitle} <span className="ml-1 rounded-full bg-[#3D2C2E]/8 px-2 py-0.5 text-xs font-bold">{order.itemType === "bundle" ? "Bundle" : "Book"}</span>
          </Row>
          <Row label="Gateway">{order.gateway}</Row>
          <Row label="Transaction ID">
            <span className="flex items-center gap-2">
              <code className="rounded bg-white px-2 py-1 font-mono text-xs">{order.transactionId || "—"}</code>
              <button type="button" disabled={!order.transactionId} onClick={copy} aria-label="Copy transaction ID" className="flex h-8 w-8 items-center justify-center rounded-full border border-[#3D2C2E]/15 bg-white hover:bg-[#FFD166]/25">
                {copied ? <Check size={15} aria-hidden="true" className="text-[#06A07A]" /> : <Copy size={15} aria-hidden="true" />}
              </button>
              <span role="status" className="text-xs font-bold text-[#1f6b55]">{copied ? "Copied" : ""}</span>
            </span>
          </Row>
          <Row label="Created">{dateTime(order.createdAt)}</Row>
          <Row label="Total">{formatAmount(order.amount, order.currency)} <span className="text-[#3D2C2E]/60">{order.currency}</span></Row>
          <Row label="Access">
            <span className={`inline-block rounded-full px-2.5 py-1 text-xs font-bold ${order.accessGranted ? "bg-[#06D6A0]/20 text-[#1f6b55]" : "bg-[#9CA3AF]/25 text-[#4B5563]"}`}>{order.accessGranted ? "Active" : "Revoked"}</span>
          </Row>
        </dl>

        <section aria-labelledby="unlocked-heading">
          <h3 id="unlocked-heading" className="mb-2 text-xs font-bold uppercase tracking-wide text-[#3D2C2E]/55">Unlocked item{items.length === 1 ? "" : "s"} ({items.length})</h3>
          <ul className="space-y-1.5">
            {items.map((i) => (
              <li key={i.id} className="rounded-xl border border-[#3D2C2E]/10 bg-white px-3 py-2 text-sm font-semibold">{i.title}</li>
            ))}
          </ul>
        </section>
      </div>

      <footer className="space-y-3 border-t border-[#3D2C2E]/10 bg-[#FFF8F0] px-6 py-4">
        {error && <p role="alert" className="rounded-xl bg-red-50 p-3 text-sm font-semibold text-red-700">{error}</p>}
        {confirmRefund ? (
          <div role="alertdialog" aria-label="Confirm refund" className="space-y-3 rounded-2xl bg-white p-4 text-sm">
            <p className="font-semibold">Mark {order.id} as refunded?</p>
            <p className="text-[#3D2C2E]/70">The customer loses access to {items.length === 1 ? "this book" : `these ${items.length} books`} right away. This only updates the order. Send the money back from your payment gateway.</p>
            <div className="flex gap-3">
              <button type="button" className={`${btn} border border-[#3D2C2E]/20 bg-white hover:bg-[#FFD166]/20`} onClick={() => setConfirmRefund(false)}>Cancel</button>
              <button type="button" className={`${btn} bg-[#E05252] text-white hover:bg-[#c94545]`} disabled={busy} onClick={() => run(() => markOrderRefunded(order.orderId))}>Confirm refund</button>
            </div>
          </div>
        ) : (
          <>
            <button
              type="button"
              disabled={refunded || busy}
              onClick={() => run(() => setOrderAccess(order.orderId, !order.accessGranted))}
              className={`${btn} ${order.accessGranted ? "border border-[#3D2C2E]/25 bg-white hover:bg-[#9CA3AF]/20" : "bg-[#06D6A0] text-[#3D2C2E] hover:bg-[#05bd8e]"}`}
            >
              {order.accessGranted ? "Revoke Access" : "Grant Access"}
            </button>
            <button type="button" disabled={refunded || busy} onClick={() => setConfirmRefund(true)} className={`${btn} border border-[#E05252]/40 bg-white text-[#E05252] hover:bg-[#FF6B6B]/10`}>
              {refunded ? "Refunded" : "Mark Refunded"}
            </button>
            {refunded && <p className="text-center text-xs text-[#3D2C2E]/60">Refunded orders can&apos;t be granted access again.</p>}
          </>
        )}
      </footer>
    </motion.aside>
  );
}

/** Right-hand slide-over with an order's details and admin actions. */
export default function OrderDrawer({ order, onClose }) {
  const reduce = useReducedMotion();
  return (
    <AnimatePresence>
      {order && (
        <>
          <motion.div
            key="backdrop"
            aria-hidden="true"
            className="fixed inset-0 z-[59] bg-[#3D2C2E]/40"
            initial={{ opacity: 0 }}
            animate={{ opacity: 1 }}
            exit={{ opacity: 0 }}
            transition={{ duration: reduce ? 0 : 0.2 }}
            onClick={onClose}
          />
          <Panel key="panel" order={order} onClose={onClose} />
        </>
      )}
    </AnimatePresence>
  );
}
__SN_EOF__
mkdir -p "components/admin"
cat > "components/admin/AdminOverview.jsx" <<'__SN_EOF__'
"use client";

import { useMemo } from "react";
import Image from "next/image";
import Link from "next/link";
import { useRouter } from "next/navigation";
import { BookOpen, FolderOpen, Layers, Plus, Receipt } from "lucide-react";
import { useMonetization } from "@/context/MonetizationContext";
import { SHOW_MOCK_CATALOG, formatAmount, getBundleStats, isBundleFeatured, mockBooks } from "@/lib/mock-store";
import { StatusPill } from "./order-ui";

const DAY = 24 * 60 * 60 * 1000;
const card = "rounded-2xl border border-[#3D2C2E]/10 bg-white shadow-xs";
const today = () => new Date().toLocaleDateString("en-US", { timeZone: "Asia/Dhaka", weekday: "long", month: "long", day: "numeric", year: "numeric" });
const sum = (orders, currency) => orders.filter((o) => o.currency === currency).reduce((s, o) => s + Number(o.amount || 0), 0);

function Kpi({ label, icon: Icon, tint, href, children, sub }) {
  const body = (
    <>
      <span className="flex items-start justify-between gap-3">
        <span className="text-xs font-semibold uppercase tracking-wide text-[#3D2C2E]/60">{label}</span>
        <span className="flex h-9 w-9 shrink-0 items-center justify-center rounded-full" style={{ backgroundColor: `${tint}33` }}>
          <Icon size={18} aria-hidden="true" className="text-[#3D2C2E]" />
        </span>
      </span>
      <span className="mt-2 block">{children}</span>
      {sub && <span className="mt-1 block text-xs text-[#3D2C2E]/60">{sub}</span>}
    </>
  );
  const cls = `${card} block p-5 transition-colors hover:border-[#FFD166]/70`;
  return href ? <Link href={href} className={cls}>{body}</Link> : <div className={cls}>{body}</div>;
}

/** Control-center summary for /admin. Books, orders and bundles all come from the database. */
export default function AdminOverview({ books, orders = [] }) {
  const router = useRouter();
  const { bundles } = useMonetization();
  const stats = useMemo(() => {
    const all = [...books, ...(SHOW_MOCK_CATALOG ? mockBooks.map((b) => ({ ...b, status: b.status ?? "published" })) : [])];
    const published = all.filter((b) => b.status === "published");
    const cutoff = Date.now() - 30 * DAY;
    const paid = orders.filter((o) => o.status === "paid");
    const recent = paid.filter((o) => new Date(o.createdAt).getTime() >= cutoff);
    return {
      published: published.length,
      free: published.filter((b) => b.isFree).length,
      revenueBdt: sum(recent, "BDT"),
      revenueUsd: sum(recent, "USD"),
      paid: paid.length,
      pending: orders.filter((o) => o.status === "pending").length,
    };
  }, [books, orders]);

  const liveBundles = bundles.filter((b) => b.status !== "draft");
  const orderCount = useMemo(() => {
    const m = new Map();
    for (const o of orders) if (o.itemType === "bundle") m.set(o.itemId, (m.get(o.itemId) ?? 0) + 1);
    return m;
  }, [orders]);
  const topBundles = useMemo(
    () => [...liveBundles].sort((a, b) => Number(isBundleFeatured(b)) - Number(isBundleFeatured(a)) || (orderCount.get(b.id) ?? 0) - (orderCount.get(a.id) ?? 0)).slice(0, 3),
    [liveBundles, orderCount],
  );
  const recentOrders = orders.slice(0, 5); // already newest first

  return (
    <>
      <div className="mb-6 flex flex-wrap items-start justify-between gap-3">
        <div>
          <h1 className="text-3xl font-bold">Overview</h1>
          <p className="mt-1 text-[#3D2C2E]/70">Here&apos;s what&apos;s happening in StoryNest today.</p>
        </div>
        <div className="flex items-center gap-4">
          <span suppressHydrationWarning className="hidden text-sm font-medium text-[#3D2C2E]/60 md:block">{today()}</span>
          <Link href="/admin/books/new" className="inline-flex items-center gap-1.5 rounded-full bg-[#FF6B6B] px-5 py-2.5 font-semibold text-white hover:bg-[#E05252]">
            <Plus size={18} aria-hidden="true" /> New Book
          </Link>
        </div>
      </div>

      <section aria-label="Key numbers" className="mb-6 grid grid-cols-1 gap-4 sm:grid-cols-2 xl:grid-cols-4">
        <Kpi label="Revenue (30d)" icon={Receipt} tint="#06D6A0" sub="Paid orders only">
          <span className="flex flex-wrap items-baseline gap-x-3 gap-y-0 text-2xl font-bold">
            <span data-kpi="revenue-bdt">{formatAmount(stats.revenueBdt, "BDT")}</span>
            <span data-kpi="revenue-usd">{formatAmount(stats.revenueUsd, "USD")}</span>
          </span>
        </Kpi>
        <Kpi label="Paid Orders" icon={Receipt} tint="#FF6B6B" href="/admin/orders" sub={stats.pending > 0 ? `${stats.pending} pending` : null}>
          <span data-kpi="paid-orders" className="text-3xl font-bold">{stats.paid}</span>
        </Kpi>
        <Kpi label="Published Books" icon={BookOpen} tint="#FFD166" href="/admin/books" sub={`${stats.free} Free • ${stats.published - stats.free} Paid`}>
          <span data-kpi="published-books" className="text-3xl font-bold">{stats.published}</span>
        </Kpi>
        <Kpi label="Active Bundles" icon={Layers} tint="#06D6A0" href="/admin/bundles" sub={bundles.length > liveBundles.length ? `${bundles.length - liveBundles.length} draft` : null}>
          <span data-kpi="active-bundles" className="text-3xl font-bold">{liveBundles.length}</span>
        </Kpi>
      </section>

      <div className="grid grid-cols-1 gap-6 lg:grid-cols-3">
        <section aria-labelledby="recent-orders" className={`${card} p-5 lg:col-span-2`}>
          <div className="mb-3 flex items-center justify-between gap-3">
            <h2 id="recent-orders" className="text-xl font-bold">Recent Orders</h2>
            <Link href="/admin/orders" className="text-sm font-semibold text-[#E05252] hover:underline">View all orders →</Link>
          </div>
          {recentOrders.length === 0 ? (
            <p className="rounded-xl bg-[#FFF8F0] p-8 text-center text-sm text-[#3D2C2E]/70">No orders yet. Purchases will show up here.</p>
          ) : (
            <ul className="divide-y divide-[#3D2C2E]/8">
              {recentOrders.map((o) => (
                <li key={o.id}>
                  <button
                    type="button"
                    aria-label={`Open order ${o.id}`}
                    onClick={() => router.push(`/admin/orders?order=${encodeURIComponent(o.id)}`)}
                    className="grid w-full grid-cols-[1fr_auto] items-center gap-x-3 gap-y-1 rounded-xl px-2 py-3 text-left hover:bg-[#FFD166]/15 focus-visible:bg-[#FFD166]/15 focus-visible:outline-none sm:grid-cols-[5.5rem_minmax(0,1fr)_minmax(0,1.2fr)_auto_4.5rem]"
                  >
                    <span className="font-mono text-sm font-semibold">{o.id}</span>
                    <span className="order-3 col-span-2 min-w-0 truncate text-sm text-[#3D2C2E]/75 sm:order-none sm:col-span-1">{o.customerEmail}</span>
                    <span className="order-4 col-span-2 flex min-w-0 items-center gap-2 text-sm sm:order-none sm:col-span-1">
                      <span className="truncate font-medium">{o.itemTitle}</span>
                      <span className="shrink-0 rounded-full bg-[#3D2C2E]/8 px-2 py-0.5 text-[11px] font-bold">{o.itemType === "bundle" ? "Bundle" : "Book"}</span>
                    </span>
                    <span className="justify-self-end sm:justify-self-start"><StatusPill status={o.status} /></span>
                    <span className="order-2 text-right text-sm font-bold sm:order-none">{formatAmount(o.amount, o.currency)}</span>
                  </button>
                </li>
              ))}
            </ul>
          )}
        </section>

        <div className="space-y-6">
          <section aria-labelledby="quick-actions" className={`${card} p-5`}>
            <h2 id="quick-actions" className="mb-3 text-xl font-bold">Quick Actions</h2>
            <div className="space-y-2.5">
              <Link href="/admin/books/new" className="flex items-center gap-2 rounded-full bg-[#FF6B6B] px-5 py-3 font-semibold text-white hover:bg-[#E05252]"><Plus size={18} aria-hidden="true" /> New Book</Link>
              <Link href="/admin/bundles/new" className="flex items-center gap-2 rounded-full bg-[#FFD166]/25 px-5 py-3 font-semibold hover:bg-[#FFD166]/45"><Plus size={18} aria-hidden="true" /> New Bundle</Link>
              <Link href="/admin/collections" className="flex items-center gap-2 rounded-full border border-[#3D2C2E]/15 bg-[#FFF8F0] px-5 py-3 font-semibold hover:bg-[#FFD166]/20"><FolderOpen size={18} aria-hidden="true" /> Manage Collections</Link>
            </div>
          </section>

          <section aria-labelledby="top-bundles" className={`${card} p-5`}>
            <div className="mb-3 flex items-center justify-between gap-3">
              <h2 id="top-bundles" className="text-xl font-bold">Top Bundles</h2>
              <Link href="/admin/bundles" className="text-sm font-semibold text-[#E05252] hover:underline">All →</Link>
            </div>
            {topBundles.length === 0 ? (
              <p className="rounded-xl bg-[#FFF8F0] p-6 text-center text-sm text-[#3D2C2E]/70">No published bundles yet. <Link href="/admin/bundles/new" className="font-semibold text-[#E05252] hover:underline">Create one</Link></p>
            ) : (
              <ul className="space-y-1">
                {topBundles.map((b) => {
                  const st = getBundleStats(b);
                  const n = orderCount.get(b.id) ?? 0;
                  return (
                    <li key={b.id}>
                      <Link href={`/admin/bundles/${encodeURIComponent(b.id)}/edit`} className="flex items-center gap-3 rounded-xl p-2 hover:bg-[#FFD166]/15">
                        <span className="relative aspect-[4/5] w-11 shrink-0 overflow-hidden rounded-lg bg-[#FFD166]/20">
                          <Image src={b.coverUrl} alt="" fill unoptimized sizes="44px" className="object-cover" />
                        </span>
                        <span className="min-w-0 flex-1">
                          <span className="block truncate font-semibold">{b.title}</span>
                          <span className="block truncate text-xs text-[#3D2C2E]/65">{st.freeCount} Free • {st.paidCount} Paid</span>
                          <span className="block truncate text-xs text-[#3D2C2E]/65">{formatAmount(b.priceUsd, "USD")} / {formatAmount(b.priceBdt, "BDT")} · {n} {n === 1 ? "order" : "orders"}</span>
                        </span>
                      </Link>
                    </li>
                  );
                })}
              </ul>
            )}
          </section>
        </div>
      </div>
    </>
  );
}
__SN_EOF__
mkdir -p "app/admin/orders"
cat > "app/admin/orders/page.jsx" <<'__SN_EOF__'
import OrdersManager from "@/components/admin/OrdersManager";
import { requireAdmin } from "@/lib/auth/admin";
import { getAdminOrders } from "@/lib/admin-orders";

export const metadata = { title: "Orders" };

export default async function AdminOrdersPage({ searchParams }) {
  await requireAdmin({ redirectTo: "/sign-in?next=/admin/orders" }); // the order list uses the service role, so check the admin first
  const { order } = await searchParams;
  // /admin/orders?order=SN-1042 opens that order's drawer straight away.
  const initialOrder = (Array.isArray(order) ? order[0] : order)?.trim().slice(0, 40) || null;
  const { orders, error } = await getAdminOrders();
  return <OrdersManager orders={orders} loadError={error} initialOrder={initialOrder} />;
}
__SN_EOF__
mkdir -p "app/admin"
cat > "app/admin/page.jsx" <<'__SN_EOF__'
import AdminOverview from "@/components/admin/AdminOverview";
import { getAdminOrders } from "@/lib/admin-orders";
import { getAdminBooks } from "@/lib/books";

export const metadata = { title: "Overview" };

export default async function AdminHomePage() {
  const [{ books }, { orders }] = await Promise.all([getAdminBooks(), getAdminOrders()]); // the admin proxy/layout already checked who is asking
  // Only what the overview needs goes to the browser.
  const slim = books.map((b) => ({ id: b.id, status: b.status, isFree: b.isFree, priceUsd: b.priceUsd, priceBdt: b.priceBdt }));
  const slimOrders = orders.slice(0, 500).map((o) => ({ id: o.id, itemType: o.itemType, itemId: o.itemId, itemTitle: o.itemTitle, customerEmail: o.customerEmail, currency: o.currency, amount: o.amount, status: o.status, createdAt: o.createdAt }));
  return <AdminOverview books={slim} orders={slimOrders} />;
}
__SN_EOF__
mkdir -p "context"
cat > "context/MonetizationContext.jsx" <<'__SN_EOF__'
"use client";

import { createContext, useCallback, useContext, useMemo, useState } from "react";
import { getBookMonetization } from "@/lib/mock-store";

const MonetizationContext = createContext(null);

const NO_ACCESS = { signedIn: false, bookIds: [], bundleIds: [] };

/**
 * `bundles` (live Supabase rows, drafts only for the admin) and `access` (what the signed-in user has paid for) come from
 * the server layouts via lib/bundles.js getMonetizationData(), so unlock state is never read from the browser.
 */
export function MonetizationProvider({ children, bundles = [], access = NO_ACCESS }) {
  const [unlockRequest, setUnlockRequest] = useState(null);
  const openUnlock = useCallback((request) => setUnlockRequest(request), []);
  const closeUnlock = useCallback(() => setUnlockRequest(null), []);

  const publishedBundles = useMemo(() => bundles.filter((b) => b.status !== "draft"), [bundles]);
  const unlockedBooks = useMemo(() => new Set(access.bookIds), [access.bookIds]);
  const unlockedBundles = useMemo(() => new Set(access.bundleIds), [access.bundleIds]);

  // Free, or covered by a paid order (the book itself or a bundle containing it). Accepts a book id or a book object.
  const isBookUnlocked = useCallback(
    (bookOrId) => {
      const id = typeof bookOrId === "object" && bookOrId !== null ? bookOrId.id : bookOrId;
      return getBookMonetization(bookOrId).isFree || unlockedBooks.has(Number(id));
    },
    [unlockedBooks],
  );

  const value = useMemo(
    () => ({
      ready: true,
      signedIn: access.signedIn,
      isBookUnlocked,
      isBundleUnlocked: (bundleId) => unlockedBundles.has(bundleId) || Boolean(bundles.find((b) => b.id === bundleId)?.isUnlocked),

      // Bundles: `bundles` includes drafts (admin layout only), `publishedBundles` is what the public site shows.
      bundles,
      publishedBundles,

      // The checkout dialog. openUnlock({ book: { id, title, priceUsd, priceBdt } }) or openUnlock({ bundleId }).
      unlockRequest,
      openUnlock,
      closeUnlock,
    }),
    [access.signedIn, isBookUnlocked, unlockedBundles, bundles, publishedBundles, unlockRequest, openUnlock, closeUnlock],
  );

  return <MonetizationContext.Provider value={value}>{children}</MonetizationContext.Provider>;
}

export function useMonetization() {
  const context = useContext(MonetizationContext);
  if (!context) throw new Error("useMonetization must be used inside MonetizationProvider");
  return context;
}
__SN_EOF__
mkdir -p "components/monetization"
cat > "components/monetization/UnlockModal.jsx" <<'__SN_EOF__'
"use client";

import { useEffect, useRef, useState } from "react";
import Link from "next/link";
import { usePathname } from "next/navigation";
import { AnimatePresence, motion, useReducedMotion } from "framer-motion";
import { X } from "lucide-react";
import { useLanguage } from "@/context/LanguageContext";
import { useMonetization } from "@/context/MonetizationContext";
import { getBundleBooks, getBundleForBook, getBundleStats } from "@/lib/mock-store";
import { fmt, label, localizeNumber } from "@/lib/monetization-labels";

const GATEWAYS = { BDT: ["bkash", "nagad", "card"], USD: ["card"] };
const gatewayText = (lang, g) => (g === "bkash" ? "bKash" : g === "nagad" ? "Nagad" : label(lang, "card"));
function Pill({ active, onClick, children }) {
  return (
    <button
      type="button"
      aria-pressed={active}
      onClick={onClick}
      className={`shrink-0 whitespace-nowrap rounded-full border px-4 py-1.5 text-sm font-semibold leading-normal transition-colors ${
        active ? "border-[#FF6B6B] bg-[#FF6B6B] text-white" : "border-[#3D2C2E]/15 bg-white text-[#3D2C2E] hover:bg-[#FFD166]/20"
      }`}
    >
      {children}
    </button>
  );
}

/** The dialog itself. Mounted only while a request is open, so state resets every time. */
function UnlockDialog({ request, onClose }) {
  const { lang } = useLanguage();
  const reduceMotion = useReducedMotion();
  const { publishedBundles, bundles, signedIn } = useMonetization();
  const pathname = usePathname();
  const dialogRef = useRef(null);
  const closeRef = useRef(onClose);
  closeRef.current = onClose;
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");

  const book = request.book ?? null;
  const bundle = request.bundleId ? bundles.find((b) => b.id === request.bundleId) : getBundleForBook(book.id, publishedBundles);
  const stats = bundle ? getBundleStats(bundle) : null;
  const canToggle = Boolean(book && bundle);
  const [mode, setMode] = useState(book ? "book" : "bundle");
  const [currency, setCurrency] = useState(lang === "bn" ? "BDT" : "USD");
  const [gateway, setGateway] = useState(lang === "bn" ? "bkash" : "card");

  const pickCurrency = (c) => {
    setCurrency(c);
    if (!GATEWAYS[c].includes(gateway)) setGateway(GATEWAYS[c][0]);
  };

  const item = mode === "book" ? book : bundle;
  const itemTitle = mode === "book" ? book?.title : bundle?.title;
  const amount = currency === "BDT" ? item.priceBdt : item.priceUsd;
  const priceText = currency === "BDT" ? `৳${localizeNumber(Math.round(amount), lang)}` : `$${Number(amount).toFixed(2)}`;

  // Escape closes. Arrow keys are swallowed so the reader underneath doesn't turn pages. Focus stays inside the dialog.
  useEffect(() => {
    const opener = document.activeElement;
    const onKey = (e) => {
      if (e.key === "Escape") {
        e.stopPropagation();
        e.preventDefault();
        closeRef.current();
      } else if (e.key === "ArrowLeft" || e.key === "ArrowRight") {
        e.stopPropagation();
      } else if (e.key === "Tab") {
        const nodes = [...(dialogRef.current?.querySelectorAll("button:not(:disabled), a[href]") ?? [])];
        if (!nodes.length) return;
        const first = nodes[0];
        const last = nodes[nodes.length - 1];
        if (e.shiftKey && document.activeElement === first) {
          e.preventDefault();
          last.focus();
        } else if (!e.shiftKey && document.activeElement === last) {
          e.preventDefault();
          first.focus();
        }
      }
    };
    document.addEventListener("keydown", onKey, true);
    const overflow = document.body.style.overflow;
    document.body.style.overflow = "hidden";
    dialogRef.current?.querySelector("[data-autofocus]")?.focus();
    return () => {
      document.removeEventListener("keydown", onKey, true);
      document.body.style.overflow = overflow;
      opener?.focus?.();
    };
  }, []);

  // Where "Sign In to Continue" returns to.
  const here = `${pathname}${window.location.search}`; // this dialog only ever mounts in the browser, after a click

  // Only the item id and the buyer's choices are sent. The server looks the price up itself and creates the order,
  // and access is granted only by the payment webhook, never from this page.
  const startCheckout = async () => {
    setBusy(true);
    setError("");
    try {
      const res = await fetch("/api/checkout", {
        method: "POST",
        headers: { "content-type": "application/json" },
        body: JSON.stringify({ itemType: mode, itemId: item.id, currency, gateway: currency === "BDT" ? "sslcommerz" : "auto", method: gateway }),
      });
      const data = await res.json().catch(() => ({}));
      if (res.status === 401) throw new Error(label(lang, "signInToBuy"));
      if (!res.ok || !data.redirectUrl) throw new Error(data.error || label(lang, "checkoutError"));
      window.location.assign(data.redirectUrl);
    } catch (e) {
      setError(e.message || label(lang, "checkoutError"));
      setBusy(false);
    }
  };

  const closeOnly = (e) => e.stopPropagation();

  return (
    <motion.div
      className="fixed inset-0 z-[100] flex items-end justify-center bg-[#3D2C2E]/50 p-4 backdrop-blur-sm sm:items-center"
      initial={{ opacity: 0 }}
      animate={{ opacity: 1 }}
      exit={{ opacity: 0 }}
      transition={{ duration: reduceMotion ? 0 : 0.2 }}
      onClick={(e) => {
        e.stopPropagation();
        onClose();
      }}
    >
      <motion.div
        ref={dialogRef}
        role="dialog"
        aria-modal="true"
        aria-labelledby="unlock-title"
        onClick={closeOnly}
        initial={{ opacity: 0, y: reduceMotion ? 0 : 24, scale: reduceMotion ? 1 : 0.97 }}
        animate={{ opacity: 1, y: 0, scale: 1 }}
        exit={{ opacity: 0, y: reduceMotion ? 0 : 24, scale: reduceMotion ? 1 : 0.97 }}
        transition={{ duration: reduceMotion ? 0 : 0.25, ease: "easeOut" }}
        className="relative max-h-[92vh] w-full max-w-md overflow-y-auto rounded-3xl border border-[#3D2C2E]/10 bg-[#FFF8F0] p-6 text-[#3D2C2E] shadow-2xl"
      >
        <button type="button" onClick={onClose} aria-label={label(lang, "close")} className="absolute right-4 top-4 z-10 flex h-9 w-9 items-center justify-center rounded-full border border-[#3D2C2E]/15 bg-white hover:bg-[#FFD166]/20">
          <X size={18} aria-hidden="true" />
        </button>

        <div className="space-y-5">
            <div className="pr-10">
              <h2 id="unlock-title" className="text-2xl font-extrabold leading-snug">{label(lang, mode === "book" ? "checkoutBook" : "checkoutBundle")}</h2>
              <p className="mt-1 font-semibold">{itemTitle}</p>
              {mode === "bundle" && <p className="text-sm text-[#3D2C2E]/70">{fmt(lang, "includesStories", { n: getBundleBooks(bundle).length })}</p>}
            </div>

            {canToggle && (
              <div role="group" aria-label={label(lang, "checkoutBook")} className="grid grid-cols-2 gap-1 rounded-full border border-[#3D2C2E]/15 bg-white p-1">
                {[["book", label(lang, "singleBook")], ["bundle", fmt(lang, "fullBundle", { pct: stats.savingsPercent })]].map(([value, text]) => (
                  <button
                    key={value}
                    type="button"
                    data-autofocus={value === mode ? "" : undefined}
                    aria-pressed={mode === value}
                    onClick={() => setMode(value)}
                    className={`rounded-full px-3 py-2 text-sm font-semibold leading-tight transition-colors ${mode === value ? "bg-[#FF6B6B] text-white" : "hover:bg-[#FFD166]/20"}`}
                  >
                    {text}
                  </button>
                ))}
              </div>
            )}

            <div>
              <p className="mb-2 text-sm font-bold">{label(lang, "currencyLabel")}</p>
              <div role="group" aria-label={label(lang, "currencyLabel")} className="flex gap-2">
                <Pill active={currency === "BDT"} onClick={() => pickCurrency("BDT")}>BDT (৳)</Pill>
                <Pill active={currency === "USD"} onClick={() => pickCurrency("USD")}>USD ($)</Pill>
              </div>
            </div>

            <div>
              <p className="mb-2 text-sm font-bold">{label(lang, "payWith")}</p>
              <div role="group" aria-label={label(lang, "payWith")} className="no-scrollbar flex gap-2 overflow-x-auto pb-1">
                {GATEWAYS[currency].map((g) => (
                  <Pill key={g} active={gateway === g} onClick={() => setGateway(g)}>{gatewayText(lang, g)}</Pill>
                ))}
              </div>
            </div>

            {error && <p role="alert" className="rounded-xl bg-[#FF6B6B]/10 px-3 py-2 text-sm font-semibold">{error}</p>}
            {signedIn ? (
              <button type="button" disabled={busy} onClick={startCheckout} className="w-full rounded-full bg-[#FF6B6B] px-6 py-3.5 text-base font-bold leading-normal text-white transition-colors hover:bg-[#E05252] disabled:opacity-60">
                {busy ? label(lang, "checkoutRedirecting") : fmt(lang, "simulatePurchase", { price: priceText })}
              </button>
            ) : (
              <Link href={`/sign-in?next=${encodeURIComponent(here)}`} onClick={onClose} className="block w-full rounded-full bg-[#FF6B6B] px-6 py-3.5 text-center text-base font-bold leading-normal text-white transition-colors hover:bg-[#E05252]">
                {label(lang, "signInToContinue")}
              </Link>
            )}
        </div>
      </motion.div>
    </motion.div>
  );
}

/** Render once inside MonetizationProvider. Every "unlock" button calls openUnlock(...) and this shows the checkout preview. */
export function UnlockModalHost() {
  const { unlockRequest, closeUnlock, bundles } = useMonetization();
  // A request for a bundle that no longer exists is ignored.
  const valid = unlockRequest && (unlockRequest.book || bundles.some((b) => b.id === unlockRequest.bundleId));
  return <AnimatePresence>{valid && <UnlockDialog key="unlock" request={unlockRequest} onClose={closeUnlock} />}</AnimatePresence>;
}

export default UnlockModalHost;
__SN_EOF__
mkdir -p "components/monetization"
cat > "components/monetization/LibraryView.jsx" <<'__SN_EOF__'
"use client";

import { useState } from "react";
import Link from "next/link";
import { AnimatePresence, MotionConfig, motion } from "framer-motion";
import { Sparkles } from "lucide-react";
import BookCard from "@/components/BookCard";
import BundleCard from "@/components/monetization/BundleCard";
import { useLanguage } from "@/context/LanguageContext";
import { useMonetization } from "@/context/MonetizationContext";
import { label, localizeNumber } from "@/lib/monetization-labels";

/** Everything the signed-in reader has paid for: bundles, and every book (bought alone or inside a bundle). Loaded from orders on the server. */
export default function LibraryView({ signedIn, bundles, books, checkout = null }) {
  const { lang } = useLanguage();
  const { openUnlock } = useMonetization();
  const [tab, setTab] = useState("bundles");

  const tabs = [
    { id: "bundles", text: label(lang, "myBundles"), count: bundles.length },
    { id: "books", text: label(lang, "unlockedBooks"), count: books.length },
  ];
  const items = tab === "bundles" ? bundles : books;
  const emptyKey = bundles.length + books.length === 0 ? "libraryEmpty" : tab === "bundles" ? "libraryEmptyBundles" : "libraryEmptyBooks";

  return (
    <MotionConfig reducedMotion="user">
      <section className="mx-auto max-w-6xl px-4 py-10 md:px-8 md:py-14">
        <div className="mb-8 text-center">
          <h1 className="text-3xl font-extrabold text-[#3D2C2E] md:text-5xl">{label(lang, "myLibrary")}</h1>
          <p className="mx-auto mt-3 max-w-xl text-lg text-[#3D2C2E]/80">{label(lang, "libraryIntro")}</p>
        </div>

        <div role="tablist" hidden={!signedIn} aria-label={label(lang, "myLibrary")} className="no-scrollbar mb-8 flex justify-start gap-2 overflow-x-auto pb-1 sm:justify-center">
          {tabs.map((t) => {
            const active = tab === t.id;
            return (
              <button
                key={t.id}
                type="button"
                role="tab"
                id={`library-tab-${t.id}`}
                aria-selected={active}
                aria-controls="library-panel"
                onClick={() => setTab(t.id)}
                className={`relative shrink-0 whitespace-nowrap rounded-full border px-5 py-2 text-sm font-semibold leading-normal transition-colors ${
                  active ? "border-transparent text-white" : "border-[#3D2C2E]/15 bg-white text-[#3D2C2E] hover:bg-[#FFD166]/20"
                }`}
              >
                {active && <motion.span layoutId="library-tab-pill" className="absolute inset-0 rounded-full bg-[#FF6B6B]" transition={{ type: "spring", stiffness: 500, damping: 40 }} />}
                <span className="relative">{t.text} ({localizeNumber(t.count, lang)})</span>
              </button>
            );
          })}
        </div>

        {checkout && (
          <p role="status" className={`mb-6 rounded-2xl px-4 py-3 text-sm font-semibold ${checkout === "success" ? "bg-[#06D6A0]/20" : "bg-[#FFD166]/30"}`}>{label(lang, checkout === "success" ? "checkoutReturnSuccess" : "checkoutReturnFailed")}</p>
        )}

        <div id="library-panel" role="tabpanel" aria-labelledby={`library-tab-${tab}`} className="min-h-48">
          {!signedIn ? (
            <div className="mx-auto flex max-w-md flex-col items-center gap-5 rounded-3xl border border-[#3D2C2E]/10 bg-white p-10 text-center">
              <span className="flex h-16 w-16 items-center justify-center rounded-full bg-[#FFD166]/40 text-[#3D2C2E]">
                <Sparkles size={30} aria-hidden="true" />
              </span>
              <p className="text-lg leading-relaxed text-[#3D2C2E]/80">{label(lang, "librarySignedOut")}</p>
              <Link href="/sign-in?next=/library" className="rounded-full bg-[#FF6B6B] px-7 py-3 font-bold leading-normal text-white transition-colors hover:bg-[#E05252]">{label(lang, "signInToLibrary")}</Link>
              <Link href="/bundles" className="text-sm font-semibold underline underline-offset-4">{label(lang, "exploreBundles")}</Link>
            </div>
          ) : (
            <AnimatePresence mode="wait" initial={false}>
              <motion.div key={tab} initial={{ opacity: 0, y: 8 }} animate={{ opacity: 1, y: 0 }} exit={{ opacity: 0, y: -8 }} transition={{ duration: 0.2 }}>
                {items.length === 0 ? (
                  <div className="mx-auto flex max-w-md flex-col items-center gap-5 rounded-3xl border border-[#3D2C2E]/10 bg-white p-10 text-center">
                    <span className="flex h-16 w-16 items-center justify-center rounded-full bg-[#FFD166]/40 text-[#3D2C2E]">
                      <Sparkles size={30} aria-hidden="true" />
                    </span>
                    <p className="text-lg leading-relaxed text-[#3D2C2E]/80">{label(lang, emptyKey)}</p>
                    <Link href="/bundles" className="rounded-full bg-[#FF6B6B] px-7 py-3 font-bold leading-normal text-white transition-colors hover:bg-[#E05252]">
                      {label(lang, "exploreBundles")}
                    </Link>
                  </div>
                ) : tab === "bundles" ? (
                  <ul className="grid grid-cols-1 justify-items-center gap-6 sm:grid-cols-2 lg:grid-cols-3">
                    {bundles.map((bundle) => (
                      <li key={bundle.id} className="flex w-full justify-center">
                        <BundleCard bundle={bundle} lang={lang} unlocked onUnlock={() => openUnlock({ bundleId: bundle.id })} href={`/bundles/${bundle.slug}`} />
                      </li>
                    ))}
                  </ul>
                ) : (
                  <ul className="grid grid-cols-1 gap-6 sm:grid-cols-2 md:grid-cols-3 lg:grid-cols-4">
                    {books.map((book) => (
                      <li key={book.id}>
                        <BookCard book={book} />
                      </li>
                    ))}
                  </ul>
                )}
              </motion.div>
            </AnimatePresence>
          )}
        </div>
      </section>
    </MotionConfig>
  );
}
__SN_EOF__
mkdir -p "lib"
cat > "lib/monetization-labels.js" <<'__SN_EOF__'
import { toBengaliDigits } from "@/lib/mock-store";

// No central i18n dictionary exists yet, so the monetization strings live here.
export const monetizationLabels = {
  en: {
    free: "Free",
    unlocked: "Unlocked",
    preview: "Preview",
    unlockBundle: "Unlock Bundle",
    save: "Save",
    myLibrary: "My Library",
    bundles: "Bundles",
    paid: "Paid",
    paywallHeadline: "Unlock the rest of this story",
    paywallSubtext: "You've reached the end of the free preview.",
    // Navigation and account menu
    home: "Home",
    books: "Books",
    about: "About",
    admin: "Admin",
    favorites: "Favorites",
    adminDashboard: "Admin Dashboard",
    signIn: "Sign In",
    signUp: "Sign Up",
    signOut: "Sign Out",
    // Discovery
    storyBundles: "Story Bundles",
    viewAllBundles: "View All Bundles",
    all: "All",
    inBundle: "In a Bundle",
    accessFilter: "Access",
    comingSoon: "Coming soon",
    // Bundles pages
    bundlesSubtitle: "Try 2 stories free, unlock the rest together and save.",
    allAges: "All Ages",
    agesLabel: "Ages",
    ageFilter: "Age level",
    noBundlesForAge: "No bundles for this age level yet. Try another age group.",
    storiesUnlocked: "{n} of {total} stories unlocked",
    unlockRemaining: "Unlock {n} Remaining Stories — {price}",
    unlockRemainingOne: "Unlock 1 Remaining Story — {price}",
    allStoriesUnlocked: "All Stories Unlocked",
    unlockAll: "Unlock All",
    remainingLeft: "{n} left",
    readFree: "Read Free",
    readNow: "Read Now",
    storiesInBundle: "Stories in this bundle",
    separately: "{price} separately",
    // Book details
    readFreePreview: "Read Free Preview ({n} pages)",
    readFreePreviewOne: "Read Free Preview (1 page)",
    buyBook: "Buy Book — {price}",
    thisBookAlone: "This book alone",
    allPaidInBundle: "All {n} paid stories in the bundle",
    viewBundle: "View bundle",
    // Reader paywall
    finishAdventure: "Want to finish this adventure?",
    askGrownUp: "Ask a grown-up to unlock the rest of this story.",
    unlockThisBook: "Unlock This Book",
    getFullBundle: "Get Full Bundle (Best Value)",
    saveAmount: "Save {pct}%",
    signInRestore: "Sign In to Restore Purchase",
    previewProgress: "Preview: {n} / {total}",
    previewComplete: "Preview Complete",
    // My Library
    myBundles: "My Bundles",
    unlockedBooks: "Unlocked Books",
    libraryIntro: "Everything you've unlocked, ready to read.",
    exploreBundles: "Explore Story Bundles",
    libraryEmpty: "Your library is waiting for its first story. Unlock a bundle or a book and it will show up here.",
    libraryEmptyBundles: "No bundles unlocked yet. Bundles bring a whole set of stories home at a lower price.",
    libraryEmptyBooks: "No unlocked books yet. Books you buy, or get through a bundle, will appear here.",
    librarySignedOut: "Sign in to see the stories you've unlocked. You can also browse our story bundles.",
    signInToLibrary: "Sign In",
    signInToContinue: "Sign In to Continue",
    signInToBuy: "Please sign in to continue to checkout.",
    checkoutError: "We couldn't start the checkout. Please try again.",
    checkoutRedirecting: "Taking you to secure checkout…",
    checkoutReturnSuccess: "Thanks! Your payment is being confirmed. Your stories appear here as soon as it is. Refresh in a moment if you don't see them yet.",
    checkoutReturnFailed: "The payment didn't go through, so nothing was charged to your library. You can try again any time.",
    // Checkout preview
    checkoutBook: "Unlock this story",
    checkoutBundle: "Unlock the full bundle",
    singleBook: "Single Book",
    fullBundle: "Full Bundle (Save {pct}%)",
    currencyLabel: "Currency",
    payWith: "Pay with",
    card: "Card",
    previewCheckoutNote: "Checkout preview: no payment is taken yet.",
    simulatePurchase: "Unlock — {price}",
    includesStories: "Includes {n} stories",
    purchaseDone: "Unlocked! Enjoy the story.",
    purchaseDoneBundle: "Bundle unlocked! Enjoy the stories.",
    startReading: "Start Reading",
    goToLibrary: "Go to My Library",
    close: "Close",
  },
  bn: {
    free: "ফ্রি",
    unlocked: "আনলক করা",
    preview: "প্রিভিউ",
    unlockBundle: "বান্ডেল আনলক করুন",
    save: "সাশ্রয়",
    myLibrary: "আমার লাইব্রেরি",
    bundles: "বান্ডেলসমূহ",
    paid: "পেইড",
    paywallHeadline: "পুরো গল্পটি আনলক করুন",
    paywallSubtext: "ফ্রি প্রিভিউ শেষ হয়েছে। পুরো গল্প পড়তে আনলক করুন।",
    home: "হোম",
    books: "বই",
    about: "আমাদের সম্পর্কে",
    admin: "অ্যাডমিন",
    favorites: "প্রিয় বই",
    adminDashboard: "অ্যাডমিন ড্যাশবোর্ড",
    signIn: "সাইন ইন",
    signUp: "সাইন আপ",
    signOut: "সাইন আউট",
    storyBundles: "গল্পের বান্ডেল",
    viewAllBundles: "সব বান্ডেল দেখুন",
    all: "সব",
    inBundle: "বান্ডেলে আছে",
    accessFilter: "অ্যাক্সেস",
    comingSoon: "শীঘ্রই আসছে",
    bundlesSubtitle: "২টি গল্প বিনামূল্যে পড়ুন, বাকিগুলো একসাথে আনলক করুন আর সাশ্রয় করুন।",
    allAges: "সব বয়স",
    agesLabel: "বয়স",
    ageFilter: "বয়সের স্তর",
    noBundlesForAge: "এই বয়সের জন্য এখনো কোনো বান্ডেল নেই। অন্য বয়স বেছে নিন।",
    storiesUnlocked: "{total}টির মধ্যে {n}টি গল্প আনলক করা",
    unlockRemaining: "বাকি {n}টি গল্প আনলক করুন — {price}",
    unlockRemainingOne: "বাকি ১টি গল্প আনলক করুন — {price}",
    allStoriesUnlocked: "সব গল্প আনলক করা হয়েছে",
    unlockAll: "সব আনলক করুন",
    remainingLeft: "আরও {n}টি বাকি",
    readFree: "ফ্রি পড়ুন",
    readNow: "এখন পড়ুন",
    storiesInBundle: "এই বান্ডেলের গল্পগুলো",
    separately: "আলাদাভাবে {price}",
    readFreePreview: "ফ্রি প্রিভিউ পড়ুন ({n} পৃষ্ঠা)",
    readFreePreviewOne: "ফ্রি প্রিভিউ পড়ুন (১ পৃষ্ঠা)",
    buyBook: "বই কিনুন — {price}",
    thisBookAlone: "শুধু এই বইটি",
    allPaidInBundle: "বান্ডেলে সব {n}টি পেইড গল্প",
    viewBundle: "বান্ডেল দেখুন",
    finishAdventure: "গল্পের বাকি অংশ পড়তে চাও?",
    askGrownUp: "পুরো গল্পটি আনলক করতে বড় কাউকে বলো।",
    unlockThisBook: "এই বইটি আনলক করুন",
    getFullBundle: "পুরো বান্ডেল নিন (সেরা মূল্য)",
    saveAmount: "সাশ্রয় {pct}%",
    signInRestore: "কেনা বই ফিরে পেতে সাইন ইন করুন",
    previewProgress: "প্রিভিউ: {n} / {total}",
    previewComplete: "প্রিভিউ শেষ",
    myBundles: "আমার বান্ডেল",
    unlockedBooks: "আনলক করা বই",
    libraryIntro: "তোমার আনলক করা সব গল্প, পড়ার জন্য তৈরি।",
    exploreBundles: "গল্পের বান্ডেল দেখুন",
    libraryEmpty: "তোমার লাইব্রেরি প্রথম গল্পের অপেক্ষায়। একটি বান্ডেল বা বই আনলক করলে এখানে দেখা যাবে।",
    libraryEmptyBundles: "এখনো কোনো বান্ডেল আনলক করা হয়নি। বান্ডেলে কম দামে একসাথে অনেক গল্প পাওয়া যায়।",
    libraryEmptyBooks: "এখনো কোনো বই আনলক করা হয়নি। কেনা বা বান্ডেলের বইগুলো এখানে দেখা যাবে।",
    librarySignedOut: "তোমার আনলক করা গল্পগুলো দেখতে সাইন ইন করো। চাইলে আমাদের গল্পের বান্ডেলও ঘুরে দেখতে পারো।",
    signInToLibrary: "সাইন ইন",
    signInToContinue: "চালিয়ে যেতে সাইন ইন করুন",
    signInToBuy: "চেকআউটে যেতে অনুগ্রহ করে সাইন ইন করুন।",
    checkoutError: "চেকআউট শুরু করা যায়নি। আবার চেষ্টা করুন।",
    checkoutRedirecting: "নিরাপদ চেকআউটে নিয়ে যাওয়া হচ্ছে…",
    checkoutReturnSuccess: "ধন্যবাদ! তোমার পেমেন্ট নিশ্চিত করা হচ্ছে। নিশ্চিত হলেই গল্পগুলো এখানে দেখা যাবে। না দেখলে একটু পরে রিফ্রেশ করো।",
    checkoutReturnFailed: "পেমেন্ট সম্পন্ন হয়নি। যেকোনো সময় আবার চেষ্টা করতে পারো।",
    checkoutBook: "এই গল্পটি আনলক করুন",
    checkoutBundle: "পুরো বান্ডেল আনলক করুন",
    singleBook: "একটি বই",
    fullBundle: "পুরো বান্ডেল (সাশ্রয় {pct}%)",
    currencyLabel: "মুদ্রা",
    payWith: "পেমেন্ট মাধ্যম",
    card: "কার্ড",
    previewCheckoutNote: "চেকআউট প্রিভিউ: এখনো কোনো টাকা কাটা হয় না।",
    simulatePurchase: "আনলক করুন — {price}",
    includesStories: "{n}টি গল্প আছে",
    purchaseDone: "আনলক হয়েছে! গল্পটি উপভোগ করো।",
    purchaseDoneBundle: "বান্ডেল আনলক হয়েছে! গল্পগুলো উপভোগ করো।",
    startReading: "পড়া শুরু করুন",
    goToLibrary: "আমার লাইব্রেরিতে যান",
    close: "বন্ধ করুন",
  },
};

/** Look up a label; falls back to English for an unknown language or key. */
export const label = (lang, key) => monetizationLabels[lang]?.[key] ?? monetizationLabels.en[key];

/** Numbers in Bengali digits when the language is Bengali. */
export const localizeNumber = (n, lang) => (lang === "bn" ? toBengaliDigits(n) : String(n));

/** A label with {placeholders} filled in. Numbers become Bengali digits in Bengali; strings are used as-is. */
export const fmt = (lang, key, vars = {}) =>
  label(lang, key).replace(/\{(\w+)\}/g, (_, k) => (typeof vars[k] === "number" ? localizeNumber(vars[k], lang) : String(vars[k] ?? "")));
__SN_EOF__
mkdir -p "app/(main)/library"
cat > "app/(main)/library/page.jsx" <<'__SN_EOF__'
import LibraryView from "@/components/monetization/LibraryView";
import { getLibrary } from "@/lib/bundles";
import { isSupabaseConfigured } from "@/lib/supabase/config";
import { createClient } from "@/lib/supabase/server";

export const metadata = { title: "My Library", robots: { index: false, follow: false } };

export default async function LibraryPage({ searchParams }) {
  const { checkout } = await searchParams; // set by /api/checkout/return and the sandbox
  let user = null;
  let supabase = null;
  if (isSupabaseConfigured) {
    supabase = await createClient();
    user = (await supabase.auth.getUser()).data.user;
  }
  const { signedIn, bundles, books } = await getLibrary(supabase, user);
  return <LibraryView signedIn={signedIn} bundles={bundles} books={books} checkout={["success", "failed", "cancelled"].includes(checkout) ? checkout : null} />;
}
__SN_EOF__
echo "Phase 5 applied"
