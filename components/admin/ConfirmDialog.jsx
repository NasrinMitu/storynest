"use client";

import { useEffect, useId, useRef } from "react";
import { AnimatePresence, motion } from "framer-motion";

/** Styled confirmation modal. Closes on Escape, backdrop click or Cancel; focus is kept inside while it is open. */
export default function ConfirmDialog({ open, title, children, confirmLabel = "Confirm", danger = false, busy = false, error = "", onConfirm, onCancel }) {
  const id = useId();
  const cardRef = useRef(null);
  const cancelRef = useRef(null);
  const cancelFn = useRef(onCancel);
  cancelFn.current = onCancel;
  const busyRef = useRef(busy);
  busyRef.current = busy;

  useEffect(() => {
    if (!open) return;
    const before = document.activeElement;
    cancelRef.current?.focus();
    const onKey = (e) => {
      if (e.key === "Escape") {
        e.stopPropagation();
        if (!busyRef.current) cancelFn.current();
      } else if (e.key === "Tab") {
        const f = Array.from(cardRef.current?.querySelectorAll("button:not([disabled])") ?? []);
        if (!f.length) return;
        const first = f[0];
        const last = f[f.length - 1];
        if (e.shiftKey && document.activeElement === first) (e.preventDefault(), last.focus());
        else if (!e.shiftKey && document.activeElement === last) (e.preventDefault(), first.focus());
      }
    };
    document.addEventListener("keydown", onKey, true);
    const prev = document.body.style.overflow;
    document.body.style.overflow = "hidden";
    return () => {
      document.removeEventListener("keydown", onKey, true);
      document.body.style.overflow = prev;
      if (before instanceof HTMLElement && document.contains(before)) before.focus();
    };
  }, [open]);

  return (
    <AnimatePresence>
      {open && (
        <motion.div
          className="fixed inset-0 z-[60] flex items-center justify-center bg-[#3D2C2E]/45 p-4"
          initial={{ opacity: 0 }}
          animate={{ opacity: 1 }}
          exit={{ opacity: 0 }}
          transition={{ duration: 0.15 }}
          onMouseDown={(e) => e.target === e.currentTarget && !busy && onCancel()}
        >
          <motion.div
            ref={cardRef}
            role="alertdialog"
            aria-modal="true"
            aria-labelledby={`${id}-t`}
            aria-describedby={`${id}-d`}
            initial={{ opacity: 0, scale: 0.96, y: 8 }}
            animate={{ opacity: 1, scale: 1, y: 0 }}
            exit={{ opacity: 0, scale: 0.97 }}
            transition={{ duration: 0.18 }}
            className="w-full max-w-md rounded-3xl border border-[#3D2C2E]/10 bg-[#FFF8F0] p-6 shadow-xl"
          >
            <h2 id={`${id}-t`} className="text-xl font-bold">{title}</h2>
            <div id={`${id}-d`} className="mt-2 text-sm text-[#3D2C2E]/80">{children}</div>
            {error && <p role="alert" className="mt-3 rounded-xl bg-red-50 p-3 text-sm font-semibold text-red-700">{error}</p>}
            <div className="mt-6 flex flex-wrap justify-end gap-3">
              <button ref={cancelRef} type="button" onClick={onCancel} disabled={busy} className="rounded-full border border-[#3D2C2E]/20 bg-white px-5 py-2 text-sm font-semibold hover:bg-[#FFD166]/20 disabled:opacity-50">
                Cancel
              </button>
              <button
                type="button"
                onClick={onConfirm}
                disabled={busy}
                className={`rounded-full px-5 py-2 text-sm font-semibold text-white disabled:opacity-60 ${danger ? "bg-[#E05252] hover:bg-[#c94545]" : "bg-[#FF6B6B] hover:bg-[#E05252]"}`}
              >
                {busy ? "Working…" : confirmLabel}
              </button>
            </div>
          </motion.div>
        </motion.div>
      )}
    </AnimatePresence>
  );
}
