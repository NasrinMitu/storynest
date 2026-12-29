"use client";

import { useState, useTransition } from "react";
import { simulateWebhook } from "./actions";

export default function SandboxButtons({ orderId }) {
  const [error, setError] = useState("");
  const [pending, start] = useTransition();
  const run = (outcome) =>
    start(async () => {
      const res = await simulateWebhook(orderId, outcome); // redirects on success
      if (res?.error) setError(res.error);
    });
  return (
    <div className="space-y-3">
      <button type="button" disabled={pending} onClick={() => run("paid")} className="w-full rounded-full bg-[#06D6A0] px-6 py-3 font-bold text-[#3D2C2E] hover:bg-[#05bd8e] disabled:opacity-60">Simulate Paid Webhook</button>
      <button type="button" disabled={pending} onClick={() => run("failed")} className="w-full rounded-full border border-[#E05252]/40 bg-white px-6 py-3 font-bold text-[#E05252] hover:bg-[#FF6B6B]/10 disabled:opacity-60">Simulate Failed</button>
      {error && <p role="alert" className="rounded-xl bg-red-50 p-3 text-sm font-semibold text-red-700">{error}</p>}
    </div>
  );
}
