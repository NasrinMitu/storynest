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
