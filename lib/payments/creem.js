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
