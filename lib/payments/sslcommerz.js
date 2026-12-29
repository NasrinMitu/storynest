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
