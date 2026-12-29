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
