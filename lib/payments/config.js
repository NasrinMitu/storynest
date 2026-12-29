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
