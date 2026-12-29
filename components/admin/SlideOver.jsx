"use client";

import { useEffect, useRef } from "react";
import { AnimatePresence, motion } from "framer-motion";
import { X } from "lucide-react";

/** Right-hand slide-over for admin forms. Closes on Escape, backdrop click or ×; keeps focus inside; locks page scroll. */
export default function SlideOver({ open, title, onClose, children, footer, busy = false }) {
  const panel = useRef(null);
  const opener = useRef(null);
  const closeFn = useRef(onClose);
  closeFn.current = onClose;
  const busyRef = useRef(busy);
  busyRef.current = busy;

  useEffect(() => {
    if (!open) return;
    opener.current = document.activeElement;
    const prev = document.body.style.overflow;
    document.body.style.overflow = "hidden";
    panel.current?.querySelector("[data-autofocus]")?.focus();
    const onKey = (e) => {
      if (e.key === "Escape") {
        e.stopPropagation();
        if (!busyRef.current) closeFn.current();
      } else if (e.key === "Tab" && panel.current) {
        const items = [...panel.current.querySelectorAll("a[href],button:not([disabled]),input:not([disabled]),select:not([disabled]),textarea:not([disabled]),[tabindex]:not([tabindex='-1'])")].filter((el) => el.offsetParent !== null || el === document.activeElement);
        if (!items.length) return;
        const first = items[0];
        const last = items[items.length - 1];
        if (e.shiftKey && document.activeElement === first) (e.preventDefault(), last.focus());
        else if (!e.shiftKey && document.activeElement === last) (e.preventDefault(), first.focus());
      }
    };
    document.addEventListener("keydown", onKey, true);
    return () => {
      document.removeEventListener("keydown", onKey, true);
      document.body.style.overflow = prev;
      opener.current?.focus?.();
    };
  }, [open]);

  return (
    <AnimatePresence>
      {open && (
        <>
          <motion.div key="backdrop" className="fixed inset-0 z-[59] bg-[#3D2C2E]/40" initial={{ opacity: 0 }} animate={{ opacity: 1 }} exit={{ opacity: 0 }} onClick={() => !busy && onClose()} aria-hidden="true" />
          <motion.aside
            key="panel"
            ref={panel}
            role="dialog"
            aria-modal="true"
            aria-label={title}
            className="fixed inset-y-0 right-0 z-[60] flex w-full max-w-xl flex-col bg-[#FFF8F0] shadow-2xl"
            initial={{ x: "100%" }}
            animate={{ x: 0 }}
            exit={{ x: "100%" }}
            transition={{ type: "tween", duration: 0.22 }}
          >
            <header className="flex items-center justify-between gap-3 border-b border-[#3D2C2E]/10 bg-white px-5 py-4">
              <h2 className="text-xl font-bold">{title}</h2>
              <button type="button" onClick={onClose} disabled={busy} aria-label={`Close ${title}`} className="flex h-9 w-9 items-center justify-center rounded-full hover:bg-[#3D2C2E]/8 disabled:opacity-40">
                <X size={20} aria-hidden="true" />
              </button>
            </header>
            <div className="flex-1 overflow-y-auto px-5 py-5">{children}</div>
            {footer && <footer className="border-t border-[#3D2C2E]/10 bg-white px-5 py-4">{footer}</footer>}
          </motion.aside>
        </>
      )}
    </AnimatePresence>
  );
}
