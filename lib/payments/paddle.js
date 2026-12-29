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
