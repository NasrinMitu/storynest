"use client";

import { useEffect, useMemo, useRef, useState } from "react";
import Link from "next/link";
import { AnimatePresence, motion, useReducedMotion } from "framer-motion";
import { Check, X } from "lucide-react";
import { useLanguage } from "@/context/LanguageContext";
import { useMonetization } from "@/context/MonetizationContext";
import { gatewayFor, getBundleBooks, getBundleForBook, getBundleStats } from "@/lib/mock-store";
import { createClient } from "@/lib/supabase/client";
import { isSupabaseConfigured } from "@/lib/supabase/config";
import { fmt, label, localizeNumber } from "@/lib/monetization-labels";

const GATEWAYS = { BDT: ["bkash", "nagad", "card"], USD: ["card"] };
const gatewayText = (lang, g) => (g === "bkash" ? "bKash" : g === "nagad" ? "Nagad" : label(lang, "card"));
const CONFETTI = ["#FF6B6B", "#FFD166", "#06D6A0", "#FFF8F0", "#E05252"];

function Pill({ active, onClick, children }) {
  return (
    <button
      type="button"
      aria-pressed={active}
      onClick={onClick}
      className={`shrink-0 whitespace-nowrap rounded-full border px-4 py-1.5 text-sm font-semibold leading-normal transition-colors ${
        active ? "border-[#FF6B6B] bg-[#FF6B6B] text-white" : "border-[#3D2C2E]/15 bg-white text-[#3D2C2E] hover:bg-[#FFD166]/20"
      }`}
    >
      {children}
    </button>
  );
}

function Confetti() {
  const pieces = useMemo(() => Array.from({ length: 26 }, (_, i) => ({ i, x: (i * 37) % 100, delay: (i % 7) * 0.05, size: 6 + (i % 4) * 2, color: CONFETTI[i % CONFETTI.length], rot: (i * 53) % 360 })), []);
  return (
    <div aria-hidden="true" className="pointer-events-none absolute inset-0 overflow-hidden">
      {pieces.map((p) => (
        <motion.span
          key={p.i}
          className="absolute top-0 rounded-sm"
          style={{ left: `${p.x}%`, width: p.size, height: p.size * 1.6, background: p.color }}
          initial={{ y: -20, opacity: 1, rotate: 0 }}
          animate={{ y: 360, opacity: 0, rotate: p.rot + 360 }}
          transition={{ duration: 1.6, delay: p.delay, ease: "easeIn" }}
        />
      ))}
    </div>
  );
}

/** The dialog itself. Mounted only while a request is open, so state resets every time. */
function UnlockDialog({ request, onClose }) {
  const { lang } = useLanguage();
  const reduceMotion = useReducedMotion();
  const { publishedBundles, bundles, unlockBook, unlockBundle, addOrder } = useMonetization();
  const dialogRef = useRef(null);
  const closeRef = useRef(onClose);
  closeRef.current = onClose;
  const [done, setDone] = useState(false);

  const book = request.book ?? null;
  const bundle = request.bundleId ? bundles.find((b) => b.id === request.bundleId) : getBundleForBook(book.id, publishedBundles);
  const stats = bundle ? getBundleStats(bundle) : null;
  const canToggle = Boolean(book && bundle);
  const [mode, setMode] = useState(book ? "book" : "bundle");
  const [currency, setCurrency] = useState(lang === "bn" ? "BDT" : "USD");
  const [gateway, setGateway] = useState(lang === "bn" ? "bkash" : "card");

  const pickCurrency = (c) => {
    setCurrency(c);
    if (!GATEWAYS[c].includes(gateway)) setGateway(GATEWAYS[c][0]);
  };

  const item = mode === "book" ? book : bundle;
  const itemTitle = mode === "book" ? book?.title : bundle?.title;
  const amount = currency === "BDT" ? item.priceBdt : item.priceUsd;
  const priceText = currency === "BDT" ? `৳${localizeNumber(Math.round(amount), lang)}` : `$${Number(amount).toFixed(2)}`;
  const readHref = mode === "book" ? `/books/${book.id}/read` : (() => {
    const first = getBundleBooks(bundle).find((b) => !b.isFree) ?? getBundleBooks(bundle)[0];
    return first ? `/books/${first.id}/read` : "/library";
  })();

  // Escape closes. Arrow keys are swallowed so the reader underneath doesn't turn pages. Focus stays inside the dialog.
  useEffect(() => {
    const opener = document.activeElement;
    const onKey = (e) => {
      if (e.key === "Escape") {
        e.stopPropagation();
        e.preventDefault();
        closeRef.current();
      } else if (e.key === "ArrowLeft" || e.key === "ArrowRight") {
        e.stopPropagation();
      } else if (e.key === "Tab") {
        const nodes = [...(dialogRef.current?.querySelectorAll("button:not(:disabled), a[href]") ?? [])];
        if (!nodes.length) return;
        const first = nodes[0];
        const last = nodes[nodes.length - 1];
        if (e.shiftKey && document.activeElement === first) {
          e.preventDefault();
          last.focus();
        } else if (!e.shiftKey && document.activeElement === last) {
          e.preventDefault();
          first.focus();
        }
      }
    };
    document.addEventListener("keydown", onKey, true);
    const overflow = document.body.style.overflow;
    document.body.style.overflow = "hidden";
    dialogRef.current?.querySelector("[data-autofocus]")?.focus();
    return () => {
      document.removeEventListener("keydown", onKey, true);
      document.body.style.overflow = overflow;
      opener?.focus?.();
    };
  }, []);

  // After the purchase, move focus to "Start Reading".
  useEffect(() => {
    if (done) dialogRef.current?.querySelector("[data-autofocus]")?.focus();
  }, [done]);

  const simulate = async () => {
    // Who bought it: the signed-in email when there is one.
    let userEmail = "guest";
    if (isSupabaseConfigured) {
      try {
        userEmail = (await createClient().auth.getUser()).data.user?.email ?? "guest";
      } catch {
        // Not signed in; keep "guest".
      }
    }
    if (mode === "book") unlockBook(book.id);
    else unlockBundle(bundle.id);
    addOrder({
      customerEmail: userEmail,
      itemType: mode,
      itemId: String(item.id),
      itemTitle,
      unlockedItems: mode === "book" ? [{ id: book.id, title: book.title }] : getBundleBooks(bundle).map((b) => ({ id: b.id, title: b.title })),
      gateway: gatewayFor(gateway, currency), // the processor behind what the buyer picked
      paymentMethod: gateway,
      currency,
      amount,
      status: "paid",
      accessGranted: true,
    });
    setDone(true);
  };

  const closeOnly = (e) => e.stopPropagation();

  return (
    <motion.div
      className="fixed inset-0 z-[100] flex items-end justify-center bg-[#3D2C2E]/50 p-4 backdrop-blur-sm sm:items-center"
      initial={{ opacity: 0 }}
      animate={{ opacity: 1 }}
      exit={{ opacity: 0 }}
      transition={{ duration: reduceMotion ? 0 : 0.2 }}
      onClick={(e) => {
        e.stopPropagation();
        onClose();
      }}
    >
      <motion.div
        ref={dialogRef}
        role="dialog"
        aria-modal="true"
        aria-labelledby="unlock-title"
        onClick={closeOnly}
        initial={{ opacity: 0, y: reduceMotion ? 0 : 24, scale: reduceMotion ? 1 : 0.97 }}
        animate={{ opacity: 1, y: 0, scale: 1 }}
        exit={{ opacity: 0, y: reduceMotion ? 0 : 24, scale: reduceMotion ? 1 : 0.97 }}
        transition={{ duration: reduceMotion ? 0 : 0.25, ease: "easeOut" }}
        className="relative max-h-[92vh] w-full max-w-md overflow-y-auto rounded-3xl border border-[#3D2C2E]/10 bg-[#FFF8F0] p-6 text-[#3D2C2E] shadow-2xl"
      >
        <button type="button" onClick={onClose} aria-label={label(lang, "close")} className="absolute right-4 top-4 z-10 flex h-9 w-9 items-center justify-center rounded-full border border-[#3D2C2E]/15 bg-white hover:bg-[#FFD166]/20">
          <X size={18} aria-hidden="true" />
        </button>

        {done ? (
          <div className="relative flex flex-col items-center gap-4 px-2 py-6 text-center">
            {!reduceMotion && <Confetti />}
            <motion.span
              initial={{ scale: reduceMotion ? 1 : 0.3, opacity: 0 }}
              animate={{ scale: 1, opacity: 1 }}
              transition={{ type: "spring", stiffness: 300, damping: 18 }}
              className="flex h-20 w-20 items-center justify-center rounded-full bg-[#06D6A0] text-white"
            >
              <Check size={44} strokeWidth={3} aria-hidden="true" />
            </motion.span>
            <h2 id="unlock-title" role="status" className="text-2xl font-extrabold">{label(lang, mode === "book" ? "purchaseDone" : "purchaseDoneBundle")}</h2>
            <p className="font-semibold">{itemTitle}</p>
            <div className="flex w-full flex-col gap-3 pt-2">
              <Link data-autofocus href={readHref} onClick={onClose} className="rounded-full bg-[#FF6B6B] px-6 py-3 font-bold leading-normal text-white transition-colors hover:bg-[#E05252]">
                {label(lang, "startReading")}
              </Link>
              <Link href="/library" onClick={onClose} className="rounded-full border-2 border-[#FFD166] bg-[#FFD166]/20 px-6 py-2.5 font-bold leading-normal transition-colors hover:bg-[#FFD166]/40">
                {label(lang, "goToLibrary")}
              </Link>
            </div>
          </div>
        ) : (
          <div className="space-y-5">
            <div className="pr-10">
              <h2 id="unlock-title" className="text-2xl font-extrabold leading-snug">{label(lang, mode === "book" ? "checkoutBook" : "checkoutBundle")}</h2>
              <p className="mt-1 font-semibold">{itemTitle}</p>
              {mode === "bundle" && <p className="text-sm text-[#3D2C2E]/70">{fmt(lang, "includesStories", { n: getBundleBooks(bundle).length })}</p>}
            </div>

            {canToggle && (
              <div role="group" aria-label={label(lang, "checkoutBook")} className="grid grid-cols-2 gap-1 rounded-full border border-[#3D2C2E]/15 bg-white p-1">
                {[["book", label(lang, "singleBook")], ["bundle", fmt(lang, "fullBundle", { pct: stats.savingsPercent })]].map(([value, text]) => (
                  <button
                    key={value}
                    type="button"
                    data-autofocus={value === mode ? "" : undefined}
                    aria-pressed={mode === value}
                    onClick={() => setMode(value)}
                    className={`rounded-full px-3 py-2 text-sm font-semibold leading-tight transition-colors ${mode === value ? "bg-[#FF6B6B] text-white" : "hover:bg-[#FFD166]/20"}`}
                  >
                    {text}
                  </button>
                ))}
              </div>
            )}

            <div>
              <p className="mb-2 text-sm font-bold">{label(lang, "currencyLabel")}</p>
              <div role="group" aria-label={label(lang, "currencyLabel")} className="flex gap-2">
                <Pill active={currency === "BDT"} onClick={() => pickCurrency("BDT")}>BDT (৳)</Pill>
                <Pill active={currency === "USD"} onClick={() => pickCurrency("USD")}>USD ($)</Pill>
              </div>
            </div>

            <div>
              <p className="mb-2 text-sm font-bold">{label(lang, "payWith")}</p>
              <div role="group" aria-label={label(lang, "payWith")} className="no-scrollbar flex gap-2 overflow-x-auto pb-1">
                {GATEWAYS[currency].map((g) => (
                  <Pill key={g} active={gateway === g} onClick={() => setGateway(g)}>{gatewayText(lang, g)}</Pill>
                ))}
              </div>
            </div>

            <p className="rounded-xl bg-[#FFD166]/25 px-3 py-2 text-sm font-semibold">{label(lang, "previewCheckoutNote")}</p>

            <button type="button" onClick={simulate} className="w-full rounded-full bg-[#FF6B6B] px-6 py-3.5 text-base font-bold leading-normal text-white transition-colors hover:bg-[#E05252]">
              {fmt(lang, "simulatePurchase", { price: priceText })}
            </button>
          </div>
        )}
      </motion.div>
    </motion.div>
  );
}

/** Render once inside MonetizationProvider. Every "unlock" button calls openUnlock(...) and this shows the checkout preview. */
export function UnlockModalHost() {
  const { unlockRequest, closeUnlock, bundles } = useMonetization();
  // A request for a bundle that no longer exists is ignored.
  const valid = unlockRequest && (unlockRequest.book || bundles.some((b) => b.id === unlockRequest.bundleId));
  return <AnimatePresence>{valid && <UnlockDialog key="unlock" request={unlockRequest} onClose={closeUnlock} />}</AnimatePresence>;
}

export default UnlockModalHost;
