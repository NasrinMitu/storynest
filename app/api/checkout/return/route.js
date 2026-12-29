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
