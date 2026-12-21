"use client";

import { useEffect, useLayoutEffect, useRef, useState } from "react";
import Link from "next/link";
import { usePathname, useRouter } from "next/navigation";
import { Lock, User } from "lucide-react";
import { useLanguage } from "@/context/LanguageContext";
import { label } from "@/lib/monetization-labels";
import { createClient } from "@/lib/supabase/client";

const menuItem =
  "block w-full px-4 py-2 text-left text-sm font-medium text-[#3D2C2E] hover:bg-[#FFD166]/20 focus:bg-[#FFD166]/20 focus:outline-none";

// Shared by the public Header and the admin nav so both always show the same account menu.
export default function AccountMenu({ signedIn = false, isAdmin = false, onSignedOut }) {
  const router = useRouter();
  const { lang } = useLanguage();
  const pathname = usePathname();
  const [open, setOpen] = useState(false);
  const [shift, setShift] = useState(0);
  const rootRef = useRef(null);
  const buttonRef = useRef(null);
  const menuRef = useRef(null);
  const restoreFocus = useRef(false);
  const openedByKeyboard = useRef(false);

  // Close on outside click or Escape.
  useEffect(() => {
    if (!open) {
      if (restoreFocus.current) {
        restoreFocus.current = false;
        buttonRef.current?.focus();
      }
      return;
    }
    const onPointerDown = (e) => {
      if (!rootRef.current?.contains(e.target)) setOpen(false);
    };
    const onKeyDown = (e) => {
      if (e.key === "Escape") {
        restoreFocus.current = true;
        setOpen(false);
      }
    };
    document.addEventListener("pointerdown", onPointerDown);
    document.addEventListener("keydown", onKeyDown);
    return () => {
      document.removeEventListener("pointerdown", onPointerDown);
      document.removeEventListener("keydown", onKeyDown);
    };
  }, [open]);

  // Close on route change.
  useEffect(() => {
    setOpen(false);
  }, [pathname]);

  // Keep the popover inside the viewport on narrow screens.
  useLayoutEffect(() => {
    if (!open) {
      setShift(0);
      return;
    }
    const r = menuRef.current?.getBoundingClientRect();
    if (!r) return;
    const margin = 8;
    if (r.left < margin) setShift(margin - r.left);
    else if (r.right > window.innerWidth - margin) setShift(window.innerWidth - margin - r.right);
  }, [open]);

  // Opened from the keyboard: move focus to the first item.
  useEffect(() => {
    if (open && openedByKeyboard.current) {
      openedByKeyboard.current = false;
      menuRef.current?.querySelector('[role="menuitem"]')?.focus();
    }
  }, [open]);

  const onMenuKeyDown = (e) => {
    const items = Array.from(menuRef.current?.querySelectorAll('[role="menuitem"]') ?? []);
    const i = items.indexOf(document.activeElement);
    if (e.key === "ArrowDown") items[(i + 1) % items.length]?.focus();
    else if (e.key === "ArrowUp") items[(i - 1 + items.length) % items.length]?.focus();
    else if (e.key === "Home") items[0]?.focus();
    else if (e.key === "End") items[items.length - 1]?.focus();
    else if (e.key === "Tab") setOpen(false);
    else return;
    if (e.key !== "Tab") e.preventDefault();
  };

  const signOut = async () => {
    setOpen(false);
    await createClient().auth.signOut();
    onSignedOut?.();
    router.push("/");
    router.refresh();
  };

  const close = () => setOpen(false);

  return (
    <div ref={rootRef} className="relative">
      <button
        ref={buttonRef}
        type="button"
        aria-label="Account menu"
        aria-haspopup="menu"
        aria-expanded={open}
        onClick={(e) => {
          openedByKeyboard.current = e.detail === 0 && !open;
          setOpen((v) => !v);
        }}
        onKeyDown={(e) => {
          if (e.key === "ArrowDown" && !open) {
            e.preventDefault();
            openedByKeyboard.current = true;
            setOpen(true);
          }
        }}
        className="flex h-9 w-9 items-center justify-center rounded-full border border-[#3D2C2E]/15 bg-white text-[#3D2C2E] transition-colors hover:bg-[#FFD166]/20"
      >
        <User size={18} aria-hidden="true" />
      </button>

      {open && (
        <div
          ref={menuRef}
          role="menu"
          aria-label="Account"
          onKeyDown={onMenuKeyDown}
          style={shift ? { transform: `translateX(${shift}px)` } : undefined}
          className="absolute right-0 z-50 mt-2 w-52 max-w-[calc(100vw-1rem)] overflow-hidden rounded-2xl border border-[#3D2C2E]/10 bg-white py-2 shadow-lg"
        >
          <Link href="/library" role="menuitem" onClick={close} className={`${menuItem} flex items-center justify-between gap-2`}>
            {label(lang, "myLibrary")}
            {!signedIn && <Lock size={14} className="shrink-0 text-[#3D2C2E]/50" aria-label="Sign in required" />}
          </Link>
          <Link href="/favorites" role="menuitem" onClick={close} className={menuItem}>
            {label(lang, "favorites")}
          </Link>
          {signedIn && isAdmin && (
            <Link href="/admin" role="menuitem" onClick={close} className={menuItem}>
              {label(lang, "adminDashboard")}
            </Link>
          )}
          <div role="separator" className="my-1.5 border-t border-[#3D2C2E]/10" />
          {signedIn ? (
            <button type="button" role="menuitem" onClick={signOut} className={`${menuItem} text-[#D64545] hover:bg-red-50/70 focus:bg-red-50/70`}>
              {label(lang, "signOut")}
            </button>
          ) : (
            <>
              <Link href="/sign-in" role="menuitem" onClick={close} className={menuItem}>
                {label(lang, "signIn")}
              </Link>
              <Link href="/sign-up" role="menuitem" onClick={close} className={menuItem}>
                {label(lang, "signUp")}
              </Link>
            </>
          )}
        </div>
      )}
    </div>
  );
}
