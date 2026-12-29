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
