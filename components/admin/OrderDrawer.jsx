"use client";

import { useEffect, useRef, useState } from "react";
import { AnimatePresence, motion, useReducedMotion } from "framer-motion";
import { Check, Copy, X } from "lucide-react";
import { useRouter } from "next/navigation";
import { markOrderRefunded, setOrderAccess } from "@/app/admin/_actions/orders";
import { formatAmount } from "@/lib/mock-store";
import { StatusPill, dateTime } from "./order-ui";

const btn = "w-full rounded-full px-5 py-2.5 text-sm font-semibold transition-colors disabled:cursor-not-allowed disabled:opacity-45";

function Row({ label, children }) {
  return (
    <div className="flex flex-col gap-0.5 sm:flex-row sm:items-start sm:gap-4">
      <dt className="w-32 shrink-0 text-xs font-bold uppercase tracking-wide text-[#3D2C2E]/55 sm:pt-0.5">{label}</dt>
      <dd className="min-w-0 break-words text-sm font-medium">{children}</dd>
    </div>
  );
}

function Panel({ order, onClose }) {
  const router = useRouter();
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  const [copied, setCopied] = useState(false);
  const [confirmRefund, setConfirmRefund] = useState(false);
  const panelRef = useRef(null);
  const closeRef = useRef(onClose);
  closeRef.current = onClose;

  // Escape closes, the page behind stays put, and focus is kept inside and returned afterwards.
  useEffect(() => {
    const opener = document.activeElement;
    const onKey = (e) => {
      if (e.key === "Escape") {
        e.stopPropagation();
        closeRef.current();
      } else if (e.key === "Tab") {
        const f = Array.from(panelRef.current?.querySelectorAll("button:not([disabled]), a[href]") ?? []);
        if (!f.length) return;
        if (e.shiftKey && document.activeElement === f[0]) (e.preventDefault(), f[f.length - 1].focus());
        else if (!e.shiftKey && document.activeElement === f[f.length - 1]) (e.preventDefault(), f[0].focus());
      }
    };
    document.addEventListener("keydown", onKey, true);
    const prev = document.body.style.overflow;
    document.body.style.overflow = "hidden";
    panelRef.current?.querySelector("[data-autofocus]")?.focus();
    return () => {
      document.removeEventListener("keydown", onKey, true);
      document.body.style.overflow = prev;
      if (opener instanceof HTMLElement && document.contains(opener)) opener.focus();
    };
  }, []);

  useEffect(() => {
    if (!copied) return;
    const t = setTimeout(() => setCopied(false), 1600);
    return () => clearTimeout(t);
  }, [copied]);

  const copy = async () => {
    try {
      await navigator.clipboard.writeText(order.transactionId);
    } catch {
      // Clipboard blocked (for example on plain http): fall back to selecting a hidden field.
      const t = document.createElement("textarea");
      t.value = order.transactionId;
      document.body.appendChild(t);
      t.select();
      document.execCommand("copy");
      t.remove();
    }
    setCopied(true);
  };

  const items = order.unlockedItems ?? [];

  // Runs a guarded server action, then reloads the list so the drawer shows the saved state.
  const run = async (action) => {
    setBusy(true);
    setError("");
    const res = await action();
    setBusy(false);
    if (res?.error) return setError(res.error);
    setConfirmRefund(false);
    router.refresh();
  };

  const refunded = order.status === "refunded";

  return (
    <motion.aside
      ref={panelRef}
      role="dialog"
      aria-modal="true"
      aria-labelledby="order-drawer-title"
      initial={{ x: "100%" }}
      animate={{ x: 0 }}
      exit={{ x: "100%" }}
      transition={{ type: "tween", duration: 0.22, ease: "easeOut" }}
      className="fixed inset-y-0 right-0 z-[60] flex w-full max-w-md flex-col bg-[#FFF8F0] shadow-2xl"
    >
      <header className="flex items-center justify-between gap-3 border-b border-[#3D2C2E]/10 px-6 py-4">
        <div className="flex min-w-0 flex-wrap items-center gap-3">
          <h2 id="order-drawer-title" className="font-mono text-xl font-bold">{order.id}</h2>
          <StatusPill status={order.status} />
        </div>
        <button type="button" data-autofocus aria-label="Close order details" onClick={onClose} className="flex h-9 w-9 shrink-0 items-center justify-center rounded-full hover:bg-[#FFD166]/25">
          <X size={20} aria-hidden="true" />
        </button>
      </header>

      <div className="flex-1 space-y-6 overflow-y-auto px-6 py-5">
        <dl className="space-y-4">
          <Row label="Customer">{order.customerEmail}</Row>
          <Row label="Item">
            {order.itemTitle} <span className="ml-1 rounded-full bg-[#3D2C2E]/8 px-2 py-0.5 text-xs font-bold">{order.itemType === "bundle" ? "Bundle" : "Book"}</span>
          </Row>
          <Row label="Gateway">{order.gateway}</Row>
          <Row label="Transaction ID">
            <span className="flex items-center gap-2">
              <code className="rounded bg-white px-2 py-1 font-mono text-xs">{order.transactionId || "—"}</code>
              <button type="button" disabled={!order.transactionId} onClick={copy} aria-label="Copy transaction ID" className="flex h-8 w-8 items-center justify-center rounded-full border border-[#3D2C2E]/15 bg-white hover:bg-[#FFD166]/25">
                {copied ? <Check size={15} aria-hidden="true" className="text-[#06A07A]" /> : <Copy size={15} aria-hidden="true" />}
              </button>
              <span role="status" className="text-xs font-bold text-[#1f6b55]">{copied ? "Copied" : ""}</span>
            </span>
          </Row>
          <Row label="Created">{dateTime(order.createdAt)}</Row>
          <Row label="Total">{formatAmount(order.amount, order.currency)} <span className="text-[#3D2C2E]/60">{order.currency}</span></Row>
          <Row label="Access">
            <span className={`inline-block rounded-full px-2.5 py-1 text-xs font-bold ${order.accessGranted ? "bg-[#06D6A0]/20 text-[#1f6b55]" : "bg-[#9CA3AF]/25 text-[#4B5563]"}`}>{order.accessGranted ? "Active" : "Revoked"}</span>
          </Row>
        </dl>

        <section aria-labelledby="unlocked-heading">
          <h3 id="unlocked-heading" className="mb-2 text-xs font-bold uppercase tracking-wide text-[#3D2C2E]/55">Unlocked item{items.length === 1 ? "" : "s"} ({items.length})</h3>
          <ul className="space-y-1.5">
            {items.map((i) => (
              <li key={i.id} className="rounded-xl border border-[#3D2C2E]/10 bg-white px-3 py-2 text-sm font-semibold">{i.title}</li>
            ))}
          </ul>
        </section>
      </div>

      <footer className="space-y-3 border-t border-[#3D2C2E]/10 bg-[#FFF8F0] px-6 py-4">
        {error && <p role="alert" className="rounded-xl bg-red-50 p-3 text-sm font-semibold text-red-700">{error}</p>}
        {confirmRefund ? (
          <div role="alertdialog" aria-label="Confirm refund" className="space-y-3 rounded-2xl bg-white p-4 text-sm">
            <p className="font-semibold">Mark {order.id} as refunded?</p>
            <p className="text-[#3D2C2E]/70">The customer loses access to {items.length === 1 ? "this book" : `these ${items.length} books`} right away. This only updates the order. Send the money back from your payment gateway.</p>
            <div className="flex gap-3">
              <button type="button" className={`${btn} border border-[#3D2C2E]/20 bg-white hover:bg-[#FFD166]/20`} onClick={() => setConfirmRefund(false)}>Cancel</button>
              <button type="button" className={`${btn} bg-[#E05252] text-white hover:bg-[#c94545]`} disabled={busy} onClick={() => run(() => markOrderRefunded(order.orderId))}>Confirm refund</button>
            </div>
          </div>
        ) : (
          <>
            <button
              type="button"
              disabled={refunded || busy}
              onClick={() => run(() => setOrderAccess(order.orderId, !order.accessGranted))}
              className={`${btn} ${order.accessGranted ? "border border-[#3D2C2E]/25 bg-white hover:bg-[#9CA3AF]/20" : "bg-[#06D6A0] text-[#3D2C2E] hover:bg-[#05bd8e]"}`}
            >
              {order.accessGranted ? "Revoke Access" : "Grant Access"}
            </button>
            <button type="button" disabled={refunded || busy} onClick={() => setConfirmRefund(true)} className={`${btn} border border-[#E05252]/40 bg-white text-[#E05252] hover:bg-[#FF6B6B]/10`}>
              {refunded ? "Refunded" : "Mark Refunded"}
            </button>
            {refunded && <p className="text-center text-xs text-[#3D2C2E]/60">Refunded orders can&apos;t be granted access again.</p>}
          </>
        )}
      </footer>
    </motion.aside>
  );
}

/** Right-hand slide-over with an order's details and admin actions. */
export default function OrderDrawer({ order, onClose }) {
  const reduce = useReducedMotion();
  return (
    <AnimatePresence>
      {order && (
        <>
          <motion.div
            key="backdrop"
            aria-hidden="true"
            className="fixed inset-0 z-[59] bg-[#3D2C2E]/40"
            initial={{ opacity: 0 }}
            animate={{ opacity: 1 }}
            exit={{ opacity: 0 }}
            transition={{ duration: reduce ? 0 : 0.2 }}
            onClick={onClose}
          />
          <Panel key="panel" order={order} onClose={onClose} />
        </>
      )}
    </AnimatePresence>
  );
}
