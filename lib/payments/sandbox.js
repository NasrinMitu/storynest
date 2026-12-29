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
