// Canonical site origin (no trailing slash). Set NEXT_PUBLIC_SITE_URL in .env.local and in Vercel.
export const SITE_URL = (process.env.NEXT_PUBLIC_SITE_URL ?? "https://storynest.net").replace(/\/+$/, "");
