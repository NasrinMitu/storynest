"use client";

import { useCallback, useEffect, useRef, useState } from "react";
import Image from "next/image";
import Link from "next/link";
import { usePathname, useRouter } from "next/navigation";
import { Bell, BookOpen, ChevronDown, ExternalLink, Home, Layers, Menu, Receipt, Search, X } from "lucide-react";
import { createClient } from "@/lib/supabase/client";

const BOOK_GROUP_PREFIXES = ["/admin/books", "/admin/collections", "/admin/categories"];
const inGroup = (p) => BOOK_GROUP_PREFIXES.some((x) => p === x || p.startsWith(`${x}/`));
const isUnder = (p, base) => p === base || p.startsWith(`${base}/`);

const linkBase = "flex items-center gap-3 rounded-xl px-3 py-2.5 text-sm transition-colors focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-[#FF6B6B]";
const linkIdle = "font-medium text-[#3D2C2E]/80 hover:bg-[#FFD166]/20 hover:text-[#3D2C2E]";
const linkActive = "bg-[#FF6B6B]/10 font-semibold text-[#E05252]";

function NavLink({ href, icon: Icon, active, children, indent = false }) {
  return (
    <Link href={href} aria-current={active ? "page" : undefined} className={`${linkBase} ${active ? linkActive : linkIdle} ${indent ? "py-2 pl-11" : ""}`}>
      {Icon && <Icon size={18} aria-hidden="true" className="shrink-0" />}
      {children}
    </Link>
  );
}

/** Small popover (bell / avatar): closes on outside click or Escape. */
function usePopover() {
  const [open, setOpen] = useState(false);
  const rootRef = useRef(null);
  useEffect(() => {
    if (!open) return;
    const down = (e) => !rootRef.current?.contains(e.target) && setOpen(false);
    const key = (e) => e.key === "Escape" && setOpen(false);
    document.addEventListener("pointerdown", down);
    document.addEventListener("keydown", key);
    return () => {
      document.removeEventListener("pointerdown", down);
      document.removeEventListener("keydown", key);
    };
  }, [open]);
  return { open, setOpen, rootRef };
}

export default function AdminShell({ user, children }) {
  const pathname = usePathname();
  const router = useRouter();
  const [drawerOpen, setDrawerOpen] = useState(false);
  const [isDesktop, setIsDesktop] = useState(true);
  const [booksOpen, setBooksOpen] = useState(() => inGroup(pathname));
  const [query, setQuery] = useState("");
  const menuBtnRef = useRef(null);
  const asideRef = useRef(null);
  const bell = usePopover();
  const account = usePopover();

  // Track the lg breakpoint so the closed mobile drawer is inert (not focusable / not read out).
  useEffect(() => {
    const mq = window.matchMedia("(min-width: 1024px)");
    const sync = () => setIsDesktop(mq.matches);
    sync();
    mq.addEventListener("change", sync);
    return () => mq.removeEventListener("change", sync);
  }, []);

  // Route change: close the drawer and auto-expand the Books group when entering it.
  useEffect(() => {
    setDrawerOpen(false);
    if (inGroup(pathname)) setBooksOpen(true);
  }, [pathname]);

  // Drawer open: Escape closes, body scroll locks, focus moves in; on close focus returns to the hamburger.
  const wasOpen = useRef(false);
  useEffect(() => {
    if (!drawerOpen) {
      if (wasOpen.current) menuBtnRef.current?.focus();
      wasOpen.current = false;
      return;
    }
    wasOpen.current = true;
    const onKey = (e) => e.key === "Escape" && setDrawerOpen(false);
    document.addEventListener("keydown", onKey);
    const prev = document.body.style.overflow;
    document.body.style.overflow = "hidden";
    asideRef.current?.querySelector("a")?.focus();
    return () => {
      document.removeEventListener("keydown", onKey);
      document.body.style.overflow = prev;
    };
  }, [drawerOpen]);

  // Resizing up to desktop while the drawer is open.
  useEffect(() => {
    if (isDesktop) setDrawerOpen(false);
  }, [isDesktop]);

  const closeDrawer = useCallback(() => setDrawerOpen(false), []);

  const submitSearch = (e) => {
    e.preventDefault();
    const q = query.trim();
    router.push(q ? `/admin/books?q=${encodeURIComponent(q)}` : "/admin/books");
  };

  const signOut = async () => {
    account.setOpen(false);
    await createClient().auth.signOut();
    router.push("/");
    router.refresh();
  };

  const groupActive = inGroup(pathname);

  return (
    <div className="min-h-screen bg-[#FFF8F0] text-[#3D2C2E] lg:flex">
      {/* Mobile backdrop */}
      <div
        aria-hidden="true"
        onClick={closeDrawer}
        className={`fixed inset-0 z-30 bg-[#3D2C2E]/40 transition-opacity duration-200 lg:hidden ${drawerOpen ? "opacity-100" : "pointer-events-none opacity-0"}`}
      />

      <aside
        ref={asideRef}
        id="admin-sidebar"
        aria-label="Admin sidebar"
        inert={!isDesktop && !drawerOpen}
        className={`fixed inset-y-0 left-0 z-40 flex w-[240px] flex-col border-r border-[#3D2C2E]/10 bg-[#FFF8F0] transition-transform duration-200 ease-out lg:sticky lg:top-0 lg:h-screen lg:shrink-0 lg:translate-x-0 ${drawerOpen ? "translate-x-0 shadow-xl" : "-translate-x-full"}`}
      >
        <div className="flex h-16 shrink-0 items-center justify-between gap-2 border-b border-[#3D2C2E]/10 px-4">
          <Link href="/admin" aria-label="Admin home" className="flex min-w-0 items-center gap-2">
            <Image src="/images/StoryNestLogo.png" alt="StoryNest" width={140} height={42} className="h-9 w-auto" />
            <span className="rounded-full bg-[#06D6A0]/20 px-2 py-0.5 text-[10px] font-bold uppercase tracking-wider text-[#3D2C2E]">Admin</span>
          </Link>
          <button type="button" onClick={closeDrawer} aria-label="Close menu" className="flex h-8 w-8 items-center justify-center rounded-full hover:bg-[#FFD166]/20 lg:hidden">
            <X size={18} aria-hidden="true" />
          </button>
        </div>

        <nav aria-label="Admin" className="flex-1 space-y-1 overflow-y-auto px-3 py-4">
          <NavLink href="/admin" icon={Home} active={pathname === "/admin"}>Home</NavLink>
          <NavLink href="/admin/orders" icon={Receipt} active={isUnder(pathname, "/admin/orders")}>Orders</NavLink>

          <div>
            <button
              type="button"
              aria-expanded={booksOpen}
              aria-controls="admin-books-group"
              onClick={() => setBooksOpen((v) => !v)}
              className={`${linkBase} w-full ${groupActive && !booksOpen ? linkActive : linkIdle}`}
            >
              <BookOpen size={18} aria-hidden="true" className="shrink-0" />
              <span className="flex-1 text-left">Books</span>
              <ChevronDown size={16} aria-hidden="true" className={`shrink-0 transition-transform duration-200 ${booksOpen ? "rotate-180" : ""}`} />
            </button>
            <div id="admin-books-group" hidden={!booksOpen} className="mt-1 space-y-1">
              <NavLink href="/admin/books" active={isUnder(pathname, "/admin/books")} indent>All Books</NavLink>
              <NavLink href="/admin/collections" active={isUnder(pathname, "/admin/collections")} indent>Collections</NavLink>
              <NavLink href="/admin/categories" active={isUnder(pathname, "/admin/categories")} indent>Categories</NavLink>
            </div>
          </div>

          <NavLink href="/admin/bundles" icon={Layers} active={isUnder(pathname, "/admin/bundles")}>Bundles</NavLink>
        </nav>

        <div className="shrink-0 border-t border-[#3D2C2E]/10 p-3">
          <Link href="/" className={`${linkBase} ${linkIdle}`}>
            <ExternalLink size={18} aria-hidden="true" className="shrink-0" />
            View Site
          </Link>
        </div>
      </aside>

      <div className="flex min-w-0 flex-1 flex-col">
        <header className="sticky top-0 z-20 flex h-16 shrink-0 items-center gap-3 border-b border-[#3D2C2E]/10 bg-[#FFF8F0]/90 px-4 backdrop-blur-md md:px-6">
          <button
            ref={menuBtnRef}
            type="button"
            aria-label="Open menu"
            aria-controls="admin-sidebar"
            aria-expanded={drawerOpen}
            onClick={() => setDrawerOpen(true)}
            className="flex h-9 w-9 shrink-0 items-center justify-center rounded-full border border-[#3D2C2E]/15 bg-white hover:bg-[#FFD166]/20 lg:hidden"
          >
            <Menu size={18} aria-hidden="true" />
          </button>

          <form role="search" onSubmit={submitSearch} className="relative min-w-0 max-w-md flex-1">
            <Search size={16} aria-hidden="true" className="pointer-events-none absolute left-3.5 top-1/2 -translate-y-1/2 text-[#9CA3AF]" />
            <input
              type="search"
              value={query}
              onChange={(e) => setQuery(e.target.value)}
              aria-label="Search books, bundles, or orders"
              placeholder="Search books, bundles, or orders..."
              className="h-10 w-full rounded-full border border-[#3D2C2E]/15 bg-white pl-10 pr-4 text-sm placeholder:text-[#9CA3AF] focus:border-[#FF6B6B] focus:outline-none focus:ring-2 focus:ring-[#FF6B6B]/20"
            />
          </form>

          <div className="ml-auto flex shrink-0 items-center gap-2">
            <div ref={bell.rootRef} className="relative">
              <button
                type="button"
                aria-label="Notifications"
                aria-haspopup="true"
                aria-expanded={bell.open}
                onClick={() => bell.setOpen((v) => !v)}
                className="flex h-9 w-9 items-center justify-center rounded-full text-[#3D2C2E]/70 hover:bg-[#FFD166]/20"
              >
                <Bell size={18} aria-hidden="true" />
              </button>
              {bell.open && (
                <div role="status" className="absolute right-0 z-50 mt-2 w-60 max-w-[calc(100vw-2rem)] rounded-2xl border border-[#3D2C2E]/10 bg-white p-4 text-sm shadow-lg">
                  <p className="font-semibold">You&apos;re all caught up</p>
                  <p className="mt-1 text-[#3D2C2E]/60">No new notifications.</p>
                </div>
              )}
            </div>

            <Link href="/" className="hidden items-center gap-1.5 rounded-full px-3 py-1.5 text-sm font-semibold hover:bg-[#FFD166]/20 sm:inline-flex">
              <ExternalLink size={15} aria-hidden="true" />
              View Site
            </Link>

            <div ref={account.rootRef} className="relative">
              <button
                type="button"
                aria-label="Account menu"
                aria-haspopup="true"
                aria-expanded={account.open}
                onClick={() => account.setOpen((v) => !v)}
                className="flex h-9 w-9 items-center justify-center rounded-full bg-[#FF6B6B] text-sm font-bold uppercase text-white hover:bg-[#E05252]"
              >
                {user.initial}
              </button>
              {account.open && (
                <div className="absolute right-0 z-50 mt-2 w-64 max-w-[calc(100vw-2rem)] overflow-hidden rounded-2xl border border-[#3D2C2E]/10 bg-white py-2 shadow-lg">
                  <div className="px-4 pb-2 pt-1">
                    <p className="text-xs font-semibold uppercase tracking-wide text-[#3D2C2E]/50">Signed in as</p>
                    <p className="truncate text-sm font-semibold" title={user.email}>{user.email}</p>
                  </div>
                  <div role="separator" className="my-1 border-t border-[#3D2C2E]/10" />
                  <button type="button" onClick={signOut} className="block w-full px-4 py-2 text-left text-sm font-medium text-[#D64545] hover:bg-red-50/70">
                    Sign Out
                  </button>
                </div>
              )}
            </div>
          </div>
        </header>

        <main className="mx-auto w-full max-w-6xl flex-1 px-4 py-8 md:px-6">{children}</main>
      </div>
    </div>
  );
}
