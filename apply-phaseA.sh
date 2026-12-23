#!/usr/bin/env bash
# StoryNest Phase A (admin shell): run from the repo root. Writes whole files.
set -euo pipefail
mkdir -p "app/admin"
cat > "app/admin/layout.jsx" <<'__SN_EOF__'
import { redirect } from "next/navigation";
import AdminShell from "@/components/admin/AdminShell";
import { MonetizationProvider } from "@/context/MonetizationContext";
import { isAdminUser } from "@/lib/admin";
import { isSupabaseConfigured } from "@/lib/supabase/config";
import { createClient } from "@/lib/supabase/server";

export const dynamic = "force-dynamic";
export const metadata = { title: { default: "Admin", template: "%s | StoryNest Admin" }, robots: { index: false, follow: false } };

export default async function AdminLayout({ children }) {
  // The proxy already blocks non-admins; checking again here keeps /admin safe even if the proxy is misconfigured.
  let user = null;
  if (isSupabaseConfigured) {
    const supabase = await createClient();
    user = (await supabase.auth.getUser()).data.user;
  }
  if (!isAdminUser(user)) redirect("/sign-in?next=/admin");
  const email = user.email;

  return (
    <MonetizationProvider>
      <AdminShell user={{ email, initial: email.charAt(0) || "A" }}>{children}</AdminShell>
    </MonetizationProvider>
  );
}
__SN_EOF__
mkdir -p "app/admin"
cat > "app/admin/page.jsx" <<'__SN_EOF__'
import Link from "next/link";
import { BookOpen, Layers, Plus, Receipt } from "lucide-react";
import { createClient } from "@/lib/supabase/server";

export const metadata = { title: "Home" };

const cards = [
  { href: "/admin/books/new", label: "New Book", hint: "Start from a template", icon: Plus },
  { href: "/admin/books", label: "All Books", hint: "Edit or remove stories", icon: BookOpen },
  { href: "/admin/bundles", label: "Bundles", hint: "Group stories and set prices", icon: Layers },
  { href: "/admin/orders", label: "Orders", hint: "See recent purchases", icon: Receipt },
];

export default async function AdminHomePage() {
  const supabase = await createClient();
  const { data: books } = await supabase.from("books").select("id, featured");
  const total = books?.length;
  const featured = books?.filter((b) => b.featured).length;

  return (
    <>
      <h1 className="mb-1 text-3xl font-bold">Welcome back</h1>
      <p className="mb-8 text-[#3D2C2E]/70">Here&apos;s a quick look at your StoryNest shelves.</p>

      {total !== undefined && (
        <dl className="mb-8 grid grid-cols-2 gap-4 sm:max-w-md">
          <div className="rounded-2xl border border-[#3D2C2E]/10 bg-white p-5 shadow-sm">
            <dt className="text-xs font-semibold uppercase tracking-wide text-[#3D2C2E]/60">Books</dt>
            <dd className="mt-1 text-3xl font-bold">{total}</dd>
          </div>
          <div className="rounded-2xl border border-[#3D2C2E]/10 bg-white p-5 shadow-sm">
            <dt className="text-xs font-semibold uppercase tracking-wide text-[#3D2C2E]/60">Featured</dt>
            <dd className="mt-1 text-3xl font-bold">{featured}</dd>
          </div>
        </dl>
      )}

      <h2 className="mb-3 text-xl font-bold">Quick actions</h2>
      <ul className="grid grid-cols-1 gap-4 sm:grid-cols-2 lg:grid-cols-4">
        {cards.map(({ href, label, hint, icon: Icon }) => (
          <li key={href}>
            <Link href={href} className="flex h-full items-start gap-3 rounded-2xl border border-[#3D2C2E]/10 bg-white p-4 shadow-sm transition-colors hover:border-[#FF6B6B]/50 hover:bg-[#FFD166]/10">
              <span className="flex h-10 w-10 shrink-0 items-center justify-center rounded-full bg-[#FF6B6B]/10 text-[#E05252]">
                <Icon size={20} aria-hidden="true" />
              </span>
              <span>
                <span className="block font-semibold">{label}</span>
                <span className="block text-sm text-[#3D2C2E]/60">{hint}</span>
              </span>
            </Link>
          </li>
        ))}
      </ul>
    </>
  );
}
__SN_EOF__
mkdir -p "app/admin/books"
cat > "app/admin/books/page.jsx" <<'__SN_EOF__'
import Image from "next/image";
import Link from "next/link";
import DeleteBookButton from "@/components/admin/DeleteBookButton";
import TemplateCard, { TemplateBadge } from "@/components/admin/TemplateCard";
import { PLACEHOLDER_COVER, AGE_LEVELS, TEMPLATES } from "@/lib/constants";
import { createClient } from "@/lib/supabase/server";

export const metadata = { title: "All Books" };

export default async function AdminBooksPage({ searchParams }) {
  const { q: rawQ } = await searchParams;
  const q = (Array.isArray(rawQ) ? rawQ[0] : rawQ)?.trim().slice(0, 80) ?? "";
  const supabase = await createClient();
  let query = supabase
    .from("books")
    .select("*, book_pages(illustration_url, secondary_illustration_url)")
    .order("created_at", { ascending: false });
  if (q) query = query.ilike("title", `%${q}%`);
  const { data: books, error } = await query;

  return (
    <>
      <div className="mb-6 flex flex-wrap items-center justify-between gap-3">
        <h1 className="text-3xl font-bold">All Books</h1>
        <Link href="/admin/books/new" className="rounded-full bg-primary-accent px-5 py-2.5 font-semibold text-white hover:bg-primary-accent-hover">
          + New Book
        </Link>
      </div>

      <section aria-labelledby="templates-heading" className="mb-8">
        <h2 id="templates-heading" className="mb-3 text-xl font-bold">Create from Template</h2>
        <div className="grid grid-cols-1 gap-4 md:grid-cols-3">
          {Object.keys(TEMPLATES).map((t) => (
            <TemplateCard key={t} template={t} href={`/admin/books/new?template=${t}`} />
          ))}
        </div>
      </section>

      {error && <p role="alert" className="mb-4 rounded-xl bg-red-50 p-4 text-red-700">Couldn&apos;t load books: {error.message}</p>}

      {!error && books.length === 0 ? (
        <p className="rounded-2xl bg-white p-10 text-center shadow">
          {q ? <>No books match “{q}”. <Link href="/admin/books" className="font-semibold text-primary-accent hover:underline">Clear search</Link></> : "No books yet. Click “+ New Book” to add your first story."}
        </p>
      ) : (
        <div className="overflow-x-auto rounded-2xl bg-white shadow">
          <table className="w-full min-w-[52rem] text-left text-sm">
            <thead className="bg-secondary-accent/30 text-xs uppercase tracking-wide">
              <tr>
                {["Cover", "Title", "Author", "Category", "Template", "Age level", "Pages", "Featured", "Actions"].map((h) => (
                  <th key={h} scope="col" className="px-4 py-3">{h}</th>
                ))}
              </tr>
            </thead>
            <tbody className="divide-y divide-secondary-accent/30">
              {books?.map((b) => (
                <tr key={b.id}>
                  <td className="px-4 py-3">
                    <div className="relative h-16 w-12 overflow-hidden rounded bg-secondary-accent/20">
                      <Image src={b.cover_url || PLACEHOLDER_COVER} alt="" fill sizes="48px" className="object-cover" />
                    </div>
                  </td>
                  <td className="px-4 py-3 font-semibold">{b.title}</td>
                  <td className="px-4 py-3">{b.author}</td>
                  <td className="px-4 py-3">{b.category}</td>
                  <td className="px-4 py-3"><TemplateBadge template={b.template} /></td>
                  <td className="px-4 py-3">{b.age_level} <span className="text-text-dark/60">({AGE_LEVELS[b.age_level]?.ages})</span></td>
                  <td className="px-4 py-3">{b.book_pages.length}</td>
                  <td className="px-4 py-3">
                    {b.featured && <span className="rounded-full bg-support-green/20 px-2.5 py-1 text-xs font-bold">Featured</span>}
                  </td>
                  <td className="px-4 py-3">
                    <span className="flex items-start gap-4">
                      <Link href={`/admin/books/${b.id}/edit`} className="font-semibold text-primary-accent hover:underline">Edit</Link>
                      <DeleteBookButton id={b.id} title={b.title} urls={[b.cover_url, ...b.book_pages.flatMap((p) => [p.illustration_url, p.secondary_illustration_url])].filter(Boolean)} />
                    </span>
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      )}
    </>
  );
}
__SN_EOF__
mkdir -p "app/admin/collections"
cat > "app/admin/collections/page.jsx" <<'__SN_EOF__'
import { FolderHeart } from "lucide-react";
import AdminPlaceholder from "@/components/admin/AdminPlaceholder";

export const metadata = { title: "Collections" };

export default function AdminCollectionsPage() {
  return (
    <AdminPlaceholder title="Collections" icon={FolderHeart}>
      Hand-picked shelves like “Bedtime Favorites” or “Summer Reads” will be managed here.
    </AdminPlaceholder>
  );
}
__SN_EOF__
mkdir -p "app/admin/categories"
cat > "app/admin/categories/page.jsx" <<'__SN_EOF__'
import { Tags } from "lucide-react";
import AdminPlaceholder from "@/components/admin/AdminPlaceholder";

export const metadata = { title: "Categories" };

export default function AdminCategoriesPage() {
  return (
    <AdminPlaceholder title="Categories" icon={Tags}>
      Book categories such as Animals, Fantasy and Adventure will be managed here. For now they are set per book.
    </AdminPlaceholder>
  );
}
__SN_EOF__
mkdir -p "components/admin"
cat > "components/admin/AdminShell.jsx" <<'__SN_EOF__'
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
__SN_EOF__
mkdir -p "components/admin"
cat > "components/admin/AdminPlaceholder.jsx" <<'__SN_EOF__'
import Link from "next/link";

/** Minimal styled "coming soon" page so every sidebar link resolves. */
export default function AdminPlaceholder({ title, icon: Icon, children }) {
  return (
    <>
      <h1 className="mb-6 text-3xl font-bold">{title}</h1>
      <div className="flex flex-col items-center gap-3 rounded-2xl border border-[#3D2C2E]/10 bg-white p-10 text-center shadow">
        {Icon && (
          <span className="flex h-14 w-14 items-center justify-center rounded-full bg-[#FFD166]/30">
            <Icon size={26} aria-hidden="true" />
          </span>
        )}
        <p className="text-lg font-semibold">Coming soon</p>
        <p className="max-w-md text-sm text-[#3D2C2E]/70">{children}</p>
        <Link href="/admin/books" className="mt-2 rounded-full bg-[#FF6B6B] px-5 py-2.5 text-sm font-semibold text-white hover:bg-[#E05252]">
          Back to All Books
        </Link>
      </div>
    </>
  );
}
__SN_EOF__
mkdir -p "components/admin"
cat > "components/admin/BookBuilder.jsx" <<'__SN_EOF__'
"use client";

import { useEffect, useRef, useState } from "react";
import Link from "next/link";
import { useRouter } from "next/navigation";
import { ArrowDown, ArrowLeftRight, ArrowUp, ImagePlus, Lock, Trash2 } from "lucide-react";
import { createClient } from "@/lib/supabase/client";
import { MEDIA_BUCKET } from "@/lib/supabase/config";
import { mediaPathFromUrl } from "@/lib/media";
import { splitStory } from "@/lib/splitStory";
import { AGE_LEVELS, CATEGORIES, DEFAULT_TEMPLATE, TEMPLATES } from "@/lib/constants";
import TemplateCard from "./TemplateCard";

// Browsers that saved pricing before the database migration keep it here (see supabase/migrations/add_book_pricing.sql).
const PRICING_MIRROR_KEY = "storynest-mock-pricing";
const readMirror = (id) => {
  try {
    return JSON.parse(window.localStorage.getItem(PRICING_MIRROR_KEY))?.[id] ?? null;
  } catch {
    return null;
  }
};
const writeMirror = (id, value) => {
  try {
    const all = JSON.parse(window.localStorage.getItem(PRICING_MIRROR_KEY)) || {};
    window.localStorage.setItem(PRICING_MIRROR_KEY, JSON.stringify({ ...all, [id]: value }));
  } catch {
    // Storage unavailable; the price just isn't remembered locally.
  }
};

const MAX_BYTES = 10 * 1024 * 1024; // matches the bucket limit in schema.sql
const input = "mt-1 w-full rounded-xl border border-muted-gray/50 bg-white px-3 py-2 font-normal";
const smallButton = "inline-flex items-center gap-1 rounded-full border border-muted-gray/50 bg-white px-3 py-1.5 text-sm font-semibold hover:border-primary-accent disabled:pointer-events-none disabled:opacity-40";

let seq = 0;
const newKey = () => `page-${++seq}`;
const byName = (a, b) => a.name.localeCompare(b.name, undefined, { numeric: true });

// One page (or one spread). `file/url/preview` is the main (left) image, `*2` is the right-hand image of an Open Spread.
const blankPage = (over = {}) => ({
  key: newKey(),
  text: "",
  file: null,
  url: null,
  preview: null,
  file2: null,
  url2: null,
  preview2: null,
  ...over,
});

// One image slot of an Open Spread card.
function ImageSlot({ label, preview, alt, onPick, addLabel, onClear }) {
  return (
    <div className="space-y-2">
      <p className="text-xs font-bold uppercase tracking-wide text-text-dark/60">{label}</p>
      <div className="flex aspect-[4/3] items-center justify-center overflow-hidden rounded-xl bg-secondary-accent/20 text-sm text-text-dark/60">
        {preview ? (
          // eslint-disable-next-line @next/next/no-img-element
          <img src={preview} alt={alt} className="h-full w-full object-contain" />
        ) : (
          "No image"
        )}
      </div>
      <div className="flex flex-wrap gap-2">
        <label className={`${smallButton} cursor-pointer`}>
          {preview ? "Replace" : addLabel}
          <input type="file" accept="image/*" className="sr-only" onChange={(e) => { onPick(Array.from(e.target.files)); e.target.value = ""; }} />
        </label>
        {preview && onClear && (
          <button type="button" className={`${smallButton} text-red-600`} onClick={onClear}>Remove right image</button>
        )}
      </div>
    </div>
  );
}

function AltText({ label, value, onChange }) {
  return (
    <details className="rounded-xl border border-muted-gray/40 px-3 py-2">
      <summary className="cursor-pointer text-sm font-semibold">
        Optional Read-to-Me / Alt text{value.trim() && <span className="ml-2 text-xs font-bold text-support-green">added</span>}
      </summary>
      <textarea
        aria-label={label}
        className="mt-2 min-h-20 w-full rounded-xl border border-muted-gray/50 p-3"
        value={value}
        onChange={(e) => onChange(e.target.value)}
        placeholder="Describe the picture, or type the words so “Read to Me” can say them aloud."
      />
    </details>
  );
}

export default function BookBuilder({ initial, initialTemplate, pricingEnabled = false }) {
  const router = useRouter();
  const editing = Boolean(initial);

  const [template, setTemplate] = useState(initial?.template ?? initialTemplate ?? DEFAULT_TEMPLATE);
  const [meta, setMeta] = useState({
    title: initial?.title ?? "",
    author: initial?.author ?? "",
    category: initial?.category ?? CATEGORIES[0],
    ageLevel: initial?.ageLevel ?? 3,
    description: initial?.description ?? "",
    featured: initial?.featured ?? false,
  });
  const [cover, setCover] = useState({ file: null, url: initial?.coverUrl ?? null, preview: initial?.coverUrl ?? null });
  const [pages, setPages] = useState(() =>
    (initial?.pages ?? []).map((p) =>
      blankPage({ text: p.text, url: p.illustration, preview: p.illustration, url2: p.secondary, preview2: p.secondary }),
    ),
  );
  const [pricing, setPricing] = useState({
    isFree: initial?.isFree ?? true,
    priceUsd: initial && !initial.isFree ? String(initial.priceUsd) : "",
    priceBdt: initial && !initial.isFree ? String(initial.priceBdt) : "",
    previewPages: String(initial?.previewPages ?? 2),
  });
  const [splitOpen, setSplitOpen] = useState(false);
  const [story, setStory] = useState("");
  const [mode, setMode] = useState("blank");
  const [splitMessage, setSplitMessage] = useState("");
  const [error, setError] = useState("");
  const [status, setStatus] = useState("");
  const [saving, setSaving] = useState(false);

  const isSplit = template === "split";
  const isSpread = template === "double_image";
  const unit = isSpread ? "Spread" : "Page";

  // Remember every blob: preview URL so they can be released when the page closes.
  const blobs = useRef(new Set());
  useEffect(() => {
    const set = blobs.current;
    return () => set.forEach((u) => URL.revokeObjectURL(u));
  }, []);
  // Without the pricing columns the database can't hold a price, so an edit shows what this browser last saved.
  useEffect(() => {
    if (pricingEnabled || !initial) return;
    const saved = readMirror(initial.id);
    if (saved) setPricing({ isFree: saved.isFree, priceUsd: saved.isFree ? "" : String(saved.priceUsd), priceBdt: saved.isFree ? "" : String(saved.priceBdt), previewPages: String(saved.previewPages) });
  }, [pricingEnabled, initial]);
  const preview = (file) => {
    const u = URL.createObjectURL(file);
    blobs.current.add(u);
    return u;
  };
  const release = (u) => {
    if (u && blobs.current.delete(u)) URL.revokeObjectURL(u);
  };

  const setPrice = (k) => (e) => setPricing((v) => ({ ...v, [k]: e.target.value }));
  const previewCount = Math.max(0, Math.floor(Number(pricing.previewPages)) || 0);

  const setField = (k) => (e) => setMeta((m) => ({ ...m, [k]: e.target.type === "checkbox" ? e.target.checked : e.target.value }));

  // Switching templates keeps the pages. Right-hand images only exist in Open Spread, so leaving it asks first.
  const changeTemplate = (next) => {
    if (next === template) return;
    if (isSpread && pages.some((p) => p.preview2)) {
      if (!window.confirm("Only Open Spread uses right-hand images. Switching will remove them from this book. Continue?")) return;
      setPages((prev) =>
        prev.map((p) => {
          release(p.preview2);
          return { ...p, file2: null, url2: null, preview2: null };
        }),
      );
    }
    setTemplate(next);
    setSplitOpen(false);
    setError("");
  };

  // Keeps only usable image files and reports the rest.
  const pickImages = (fileList) => {
    const good = [];
    const skipped = [];
    for (const f of fileList) {
      if (!f.type.startsWith("image/")) skipped.push(`${f.name} (not an image)`);
      else if (f.size > MAX_BYTES) skipped.push(`${f.name} (over 10 MB)`);
      else good.push(f);
    }
    setError(skipped.length ? `Skipped: ${skipped.join(", ")}` : "");
    return good;
  };

  const chooseCover = (fileList) => {
    const [file] = pickImages(fileList);
    if (!file) return;
    release(cover.preview);
    setCover({ file, url: cover.url, preview: preview(file) });
  };

  const addPages = (fileList) => {
    const files = pickImages(fileList).sort(byName);
    if (!files.length) return;

    if (!isSpread) {
      const added = files.map((file) => blankPage({ file, preview: preview(file) }));
      setPages((prev) => [...prev, ...added]);
      return;
    }

    // Open Spread: pair files in order (1st = left, 2nd = right). A last spread that has no right image yet gets filled first.
    const next = [...pages];
    const queue = [...files];
    const tail = next[next.length - 1];
    if (tail && !tail.preview2) {
      const file2 = queue.shift();
      next[next.length - 1] = { ...tail, file2, url2: null, preview2: preview(file2) };
    }
    while (queue.length) {
      const left = queue.shift();
      const right = queue.shift();
      next.push(blankPage({ file: left, preview: preview(left), ...(right ? { file2: right, preview2: preview(right) } : {}) }));
    }
    setPages(next);
  };

  // side 1 = main/left image, side 2 = right image of an Open Spread
  const replaceImage = (key, fileList, side = 1) => {
    const [file] = pickImages(fileList);
    if (!file) return;
    setPages((prev) =>
      prev.map((p) => {
        if (p.key !== key) return p;
        if (side === 2) {
          release(p.preview2);
          return { ...p, file2: file, preview2: preview(file) };
        }
        release(p.preview);
        return { ...p, file, preview: preview(file) };
      }),
    );
  };

  const clearRight = (key) =>
    setPages((prev) =>
      prev.map((p) => {
        if (p.key !== key) return p;
        release(p.preview2);
        return { ...p, file2: null, url2: null, preview2: null };
      }),
    );

  const swapSides = (key) =>
    setPages((prev) =>
      prev.map((p) =>
        p.key === key
          ? { ...p, file: p.file2, url: p.url2, preview: p.preview2, file2: p.file, url2: p.url, preview2: p.preview }
          : p,
      ),
    );

  const setText = (key, text) => setPages((prev) => prev.map((p) => (p.key === key ? { ...p, text } : p)));

  const move = (i, step) =>
    setPages((prev) => {
      const j = i + step;
      if (j < 0 || j >= prev.length) return prev;
      const next = [...prev];
      [next[i], next[j]] = [next[j], next[i]];
      return next;
    });

  const removePage = (key) =>
    setPages((prev) => {
      const gone = prev.find((p) => p.key === key);
      release(gone?.preview);
      release(gone?.preview2);
      return prev.filter((p) => p.key !== key);
    });

  const applySplit = () => {
    const chunks = splitStory(story, mode);
    if (!chunks.length) return setSplitMessage("Paste some story text first.");
    const needImages = Math.max(0, chunks.length - pages.length);
    setPages((prev) => {
      const next = [...prev];
      chunks.forEach((text, i) => {
        if (next[i]) next[i] = { ...next[i], text };
        else next.push(blankPage({ text }));
      });
      return next;
    });
    setSplitMessage(
      `Split into ${chunks.length} page${chunks.length === 1 ? "" : "s"}.` +
        (needImages ? ` ${needImages} new card${needImages === 1 ? " needs" : "s need"} an image.` : "") +
        (pages.length > chunks.length ? ` Cards ${chunks.length + 1}–${pages.length} were left as they were.` : ""),
    );
  };

  const dropHandlers = (onFiles) => ({
    onDragOver: (e) => e.preventDefault(),
    onDrop: (e) => {
      e.preventDefault();
      onFiles(Array.from(e.dataTransfer.files));
    },
  });

  const save = async (e) => {
    e.preventDefault();
    setError("");

    const title = meta.title.trim();
    const author = meta.author.trim();
    const category = meta.category.trim();
    if (!title || !author || !category) return setError("Title, author and category are required.");
    for (const [i, p] of pages.entries()) {
      if (!p.file && !p.url) return setError(`${unit} ${i + 1} needs ${isSpread ? "a left" : "an"} image.`);
      if (isSplit && !p.text.trim()) return setError(`Page ${i + 1} needs some story text.`);
    }

    const priceUsd = Number(pricing.priceUsd);
    const priceBdt = Number(pricing.priceBdt);
    if (!pricing.isFree) {
      if (!(priceUsd > 0) || !(priceBdt > 0)) return setError("A paid book needs a price in both USD and BDT.");
      if (!Number.isFinite(Number(pricing.previewPages)) || Number(pricing.previewPages) < 0) return setError("Preview pages can't be negative.");
    }
    const priceFields = pricing.isFree
      ? { is_free: true, price_usd: 0, price_bdt: 0, preview_pages: previewCount }
      : { is_free: false, price_usd: priceUsd, price_bdt: Math.round(priceBdt), preview_pages: previewCount };

    setSaving(true);
    const supabase = createClient();
    const uploaded = [];

    const upload = async (file, folder) => {
      const ext = file.name.split(".").pop()?.toLowerCase().replace(/[^a-z0-9]/g, "") || "png";
      const path = `${folder}/${crypto.randomUUID()}.${ext}`;
      const { error: err } = await supabase.storage.from(MEDIA_BUCKET).upload(path, file, { contentType: file.type, cacheControl: "31536000" });
      if (err) throw new Error(`Couldn't upload ${file.name}: ${err.message}`);
      uploaded.push(path);
      return supabase.storage.from(MEDIA_BUCKET).getPublicUrl(path).data.publicUrl;
    };

    try {
      const newCount =
        pages.filter((p) => p.file).length + (isSpread ? pages.filter((p) => p.file2).length : 0) + (cover.file ? 1 : 0);
      setStatus(newCount ? `Uploading ${newCount} image${newCount === 1 ? "" : "s"}…` : "Saving…");

      // Cover, page images and right-hand images all upload in parallel; allSettled lets us
      // clean up the ones that did succeed if another fails.
      const results = await Promise.allSettled([
        cover.file ? upload(cover.file, "covers") : Promise.resolve(cover.url),
        ...pages.map((p) => (p.file ? upload(p.file, "pages") : Promise.resolve(p.url))),
        ...(isSpread ? pages.map((p) => (p.file2 ? upload(p.file2, "pages") : Promise.resolve(p.preview2 ? p.url2 : null))) : []),
      ]);
      const failed = results.find((r) => r.status === "rejected");
      if (failed) throw failed.reason;
      const urls = results.map((r) => r.value);
      const coverUrl = urls[0];
      const pageUrls = urls.slice(1, 1 + pages.length);
      const secondUrls = isSpread ? urls.slice(1 + pages.length) : [];

      setStatus("Saving…");
      const { data: savedId, error: err } = await supabase.rpc("save_book", {
        p_book: {
          id: initial?.id ?? null,
          title,
          author,
          category,
          age_level: Number(meta.ageLevel),
          description: meta.description.trim() || null,
          cover_url: coverUrl || null,
          featured: meta.featured,
          template,
          // Extra keys are ignored until the pricing migration has been run.
          ...priceFields,
        },
        p_pages: pages.map((p, i) => ({
          text: p.text.trim(),
          illustration_url: pageUrls[i],
          secondary_illustration_url: isSpread ? secondUrls[i] || null : null,
        })),
      });
      if (err) throw new Error(err.message);
      if (!pricingEnabled && savedId) {
        writeMirror(savedId, { isFree: priceFields.is_free, priceUsd: priceFields.price_usd, priceBdt: priceFields.price_bdt, previewPages: priceFields.preview_pages });
      }

      // Saved. Delete images this edit no longer uses (best effort).
      if (editing) {
        const keep = new Set([coverUrl, ...pageUrls, ...secondUrls]);
        const stale = [initial.coverUrl, ...initial.pages.flatMap((p) => [p.illustration, p.secondary])]
          .filter((u) => u && !keep.has(u))
          .map(mediaPathFromUrl)
          .filter(Boolean);
        if (stale.length) await supabase.storage.from(MEDIA_BUCKET).remove(stale);
      }

      router.push("/admin/books");
      router.refresh();
    } catch (err) {
      if (uploaded.length) await supabase.storage.from(MEDIA_BUCKET).remove(uploaded);
      setError(err.message || "Something went wrong. Nothing was saved.");
      setSaving(false);
      setStatus("");
    }
  };

  // Paid books: the first `previewCount` pages are the free preview, the rest sit behind the paywall.
  const accessBadge = (i) =>
    pricing.isFree ? null : i < previewCount ? (
      <span className="inline-flex items-center rounded-full bg-[#06D6A0] px-2.5 py-0.5 text-xs font-bold text-white">Public Preview</span>
    ) : (
      <span className="inline-flex items-center gap-1 rounded-full bg-[#FFD166]/60 px-2.5 py-0.5 text-xs font-bold text-[#3D2C2E]">
        <Lock size={12} aria-hidden="true" /> Locked Paid
      </span>
    );

  const moveButtons = (p, i) => (
    <>
      <button type="button" className={smallButton} disabled={i === 0} onClick={() => move(i, -1)}><ArrowUp size={16} aria-hidden="true" /> Move up</button>
      <button type="button" className={smallButton} disabled={i === pages.length - 1} onClick={() => move(i, 1)}><ArrowDown size={16} aria-hidden="true" /> Move down</button>
      <button type="button" className={`${smallButton} text-red-600`} onClick={() => removePage(p.key)}><Trash2 size={16} aria-hidden="true" /> Remove</button>
    </>
  );

  return (
    <form onSubmit={save} className="space-y-8">
      <div className="flex flex-wrap items-center justify-between gap-3">
        <h1 className="text-3xl font-bold">{editing ? "Edit book" : "New book"}</h1>
        <Link href="/admin/books" className="text-sm font-semibold text-primary-accent hover:underline">← Back to books</Link>
      </div>

      <fieldset disabled={saving} className="grid gap-6 rounded-2xl bg-white p-6 shadow md:grid-cols-[1fr_240px]">
        <legend className="sr-only">Book details</legend>

        <div className="md:col-span-2">
          <p id="template-label" className="text-sm font-semibold">Book template</p>
          <div role="group" aria-labelledby="template-label" className="mt-2 grid gap-3 md:grid-cols-3">
            {Object.keys(TEMPLATES).map((t) => (
              <TemplateCard key={t} template={t} selected={template === t} onSelect={changeTemplate} />
            ))}
          </div>
        </div>

        <div className="grid gap-4 sm:grid-cols-2">
          <label className="text-sm font-semibold sm:col-span-2">Title
            <input className={input} value={meta.title} onChange={setField("title")} required />
          </label>
          <label className="text-sm font-semibold">Author
            <input className={input} value={meta.author} onChange={setField("author")} required />
          </label>
          <label className="text-sm font-semibold">Category
            <input className={input} list="categories" value={meta.category} onChange={setField("category")} required />
            <datalist id="categories">{CATEGORIES.map((c) => <option key={c} value={c} />)}</datalist>
          </label>
          <label className="text-sm font-semibold">Age level
            <select className={input} value={meta.ageLevel} onChange={setField("ageLevel")}>
              {Object.entries(AGE_LEVELS).map(([n, l]) => <option key={n} value={n}>{n} · {l.name} (ages {l.ages})</option>)}
            </select>
          </label>
          <label className="flex items-center gap-3 self-end pb-2 text-sm font-semibold">
            <input type="checkbox" checked={meta.featured} onChange={setField("featured")} className="h-5 w-5 accent-primary-accent" />
            Featured on the home page
          </label>
          <label className="text-sm font-semibold sm:col-span-2">Description
            <textarea className={input} rows={4} value={meta.description} onChange={setField("description")} />
          </label>
        </div>

        <div>
          <p className="text-sm font-semibold">Cover image</p>
          <label {...dropHandlers(chooseCover)} className="mt-1 flex aspect-[3/4] cursor-pointer flex-col items-center justify-center gap-2 overflow-hidden rounded-xl border-2 border-dashed border-muted-gray bg-primary-bg text-center text-sm hover:border-primary-accent">
            {cover.preview ? (
              // eslint-disable-next-line @next/next/no-img-element
              <img src={cover.preview} alt="Cover preview" className="h-full w-full object-cover" />
            ) : (
              <>
                <ImagePlus aria-hidden="true" />
                <span className="px-3">Drop a cover here or click to choose</span>
              </>
            )}
            <input type="file" accept="image/*" className="sr-only" onChange={(e) => { chooseCover(Array.from(e.target.files)); e.target.value = ""; }} />
          </label>
        </div>
      </fieldset>

      <fieldset disabled={saving} className="space-y-4 rounded-2xl bg-white p-6 shadow">
        <legend className="sr-only">Pricing and access</legend>
        <h2 className="text-2xl font-bold">Pricing &amp; Access</h2>
        <div role="group" aria-label="Access" className="inline-grid grid-cols-2 gap-1 rounded-full border border-muted-gray/50 bg-white p-1 text-sm font-semibold">
          {[[true, "Free"], [false, "Paid"]].map(([value, text]) => (
            <button
              key={text}
              type="button"
              aria-pressed={pricing.isFree === value}
              onClick={() => setPricing((v) => ({ ...v, isFree: value }))}
              className={`rounded-full px-6 py-1.5 ${pricing.isFree === value ? "bg-primary-accent text-white" : "hover:bg-[#FFD166]/20"}`}
            >
              {text}
            </button>
          ))}
        </div>
        {!pricing.isFree && (
          <div className="grid gap-4 sm:grid-cols-3">
            <label className="text-sm font-semibold">USD price
              <input className={input} type="number" min="0" step="0.01" inputMode="decimal" placeholder="1.99" value={pricing.priceUsd} onChange={setPrice("priceUsd")} />
            </label>
            <label className="text-sm font-semibold">BDT price
              <input className={input} type="number" min="0" step="1" inputMode="numeric" placeholder="199" value={pricing.priceBdt} onChange={setPrice("priceBdt")} />
            </label>
            <label className="text-sm font-semibold">Preview pages
              <input className={input} type="number" min="0" step="1" inputMode="numeric" value={pricing.previewPages} onChange={setPrice("previewPages")} />
            </label>
          </div>
        )}
        {!pricing.isFree && !pricingEnabled && (
          <p role="note" className="rounded-xl bg-[#FFD166]/30 p-3 text-sm font-semibold">
            The database doesn&apos;t have pricing columns yet, so this price is only remembered in this browser. Run <code>supabase/migrations/add_book_pricing.sql</code> to make it live.
          </p>
        )}
      </fieldset>

      <section className="space-y-4" aria-labelledby="pages-heading">
        <div className="flex flex-wrap items-end justify-between gap-3">
          <h2 id="pages-heading" className="text-2xl font-bold">{isSpread ? "Spreads" : "Pages"} <span className="text-base font-normal text-text-dark/60">({pages.length})</span></h2>
          {isSplit && (
            <button type="button" onClick={() => setSplitOpen((v) => !v)} aria-expanded={splitOpen} className={smallButton}>
              {splitOpen ? "Hide" : "Paste Full Story"}
            </button>
          )}
        </div>

        {isSplit && splitOpen && (
          <div className="space-y-3 rounded-2xl bg-secondary-accent/25 p-5">
            <label className="block text-sm font-semibold">Paste the whole story
              <textarea className={input} rows={8} value={story} onChange={(e) => setStory(e.target.value)} placeholder="Once upon a time…" />
            </label>
            <fieldset className="flex flex-wrap items-center gap-5 text-sm">
              <legend className="sr-only">Split mode</legend>
              <label className="flex items-center gap-2"><input type="radio" name="mode" checked={mode === "blank"} onChange={() => setMode("blank")} className="accent-primary-accent" /> Blank line between pages</label>
              <label className="flex items-center gap-2"><input type="radio" name="mode" checked={mode === "dashes"} onChange={() => setMode("dashes")} className="accent-primary-accent" /> <code>---</code> on its own line</label>
              <button type="button" onClick={applySplit} className="rounded-full bg-primary-accent px-5 py-2 font-semibold text-white hover:bg-primary-accent-hover">Split into Pages</button>
            </fieldset>
            <p role="status" className="text-sm font-semibold empty:hidden">{splitMessage}</p>
          </div>
        )}

        <label {...dropHandlers(addPages)} className="flex cursor-pointer flex-col items-center gap-2 rounded-2xl border-2 border-dashed border-muted-gray bg-white p-8 text-center hover:border-primary-accent">
          <ImagePlus aria-hidden="true" />
          {isSplit && (
            <>
              <span className="font-semibold">Drop all page illustrations here, or click to choose</span>
              <span className="text-sm text-text-dark/60">New files are sorted by name (2.png before 10.png) and added at the end.</span>
            </>
          )}
          {isSpread && (
            <>
              <span className="font-semibold">Drop all spread images here, or click to choose</span>
              <span className="text-sm text-text-dark/60">Files are sorted by name (2.png before 10.png), then paired into spreads: 1st = left page, 2nd = right page, and so on.</span>
            </>
          )}
          {template === "full_image" && (
            <>
              <span className="font-semibold">Drop all page images here, or click to choose</span>
              <span className="text-sm text-text-dark/60">New files are sorted by name (2.png before 10.png) and added at the end, one page per image.</span>
            </>
          )}
          <input type="file" accept="image/*" multiple className="sr-only" onChange={(e) => { addPages(Array.from(e.target.files)); e.target.value = ""; }} />
        </label>

        <ol className="space-y-4">
          {pages.flatMap((p, i) => [
            ...(!pricing.isFree && i === previewCount
              ? [
                  <li key={`paywall-${p.key}`} aria-label="Paywall starts here" className="flex items-center gap-3 text-xs font-bold uppercase tracking-wide text-amber-700">
                    <span aria-hidden="true" className="h-px flex-1 bg-amber-400" />
                    <span>— Paywall starts below this line —</span>
                    <span aria-hidden="true" className="h-px flex-1 bg-amber-400" />
                  </li>,
                ]
              : []),
            isSplit ? (
              <li key={p.key} className="grid gap-4 rounded-2xl bg-white p-4 shadow md:grid-cols-[220px_1fr]">
                <div className="space-y-2">
                  <p className="flex flex-wrap items-center gap-2 text-sm font-bold uppercase tracking-wide text-primary-accent">Page {i + 1} {accessBadge(i)}</p>
                  <div className="flex aspect-[4/3] items-center justify-center overflow-hidden rounded-xl bg-secondary-accent/20 text-sm text-text-dark/60">
                    {p.preview ? (
                      // eslint-disable-next-line @next/next/no-img-element
                      <img src={p.preview} alt={`Illustration for page ${i + 1}`} className="h-full w-full object-contain" />
                    ) : (
                      "No image yet"
                    )}
                  </div>
                  <label className={`${smallButton} cursor-pointer`}>
                    {p.preview ? "Replace image" : "Add image"}
                    <input type="file" accept="image/*" className="sr-only" onChange={(e) => { replaceImage(p.key, Array.from(e.target.files)); e.target.value = ""; }} />
                  </label>
                </div>
                <div className="flex flex-col gap-3">
                  <textarea
                    aria-label={`Story text for page ${i + 1}`}
                    className="min-h-32 w-full flex-1 rounded-xl border border-muted-gray/50 p-3"
                    value={p.text}
                    onChange={(e) => setText(p.key, e.target.value)}
                    placeholder="Write what happens on this page…"
                  />
                  <div className="flex flex-wrap gap-2">{moveButtons(p, i)}</div>
                </div>
              </li>
            ) : isSpread ? (
              <li key={p.key} className="space-y-3 rounded-2xl bg-white p-4 shadow">
                <div className="flex flex-wrap items-center justify-between gap-2">
                  <p className="flex flex-wrap items-center gap-2 text-sm font-bold uppercase tracking-wide text-primary-accent">Spread {i + 1} {accessBadge(i)}</p>
                  <div className="flex flex-wrap gap-2">
                    <button type="button" className={smallButton} disabled={!p.preview2} onClick={() => swapSides(p.key)}>
                      <ArrowLeftRight size={16} aria-hidden="true" /> Swap sides
                    </button>
                    {moveButtons(p, i)}
                  </div>
                </div>
                <div className="grid gap-4 sm:grid-cols-2">
                  <ImageSlot
                    label="Left page"
                    preview={p.preview}
                    alt={`Left image of spread ${i + 1}`}
                    addLabel="Add Left Image"
                    onPick={(files) => replaceImage(p.key, files, 1)}
                  />
                  <ImageSlot
                    label="Right page"
                    preview={p.preview2}
                    alt={`Right image of spread ${i + 1}`}
                    addLabel="Add Right Image"
                    onPick={(files) => replaceImage(p.key, files, 2)}
                    onClear={() => clearRight(p.key)}
                  />
                </div>
                <AltText label={`Read-to-Me / alt text for spread ${i + 1}`} value={p.text} onChange={(t) => setText(p.key, t)} />
              </li>
            ) : (
              <li key={p.key} className="grid gap-4 rounded-2xl bg-white p-4 shadow md:grid-cols-[minmax(0,420px)_1fr]">
                <div className="space-y-2">
                  <p className="flex flex-wrap items-center gap-2 text-sm font-bold uppercase tracking-wide text-primary-accent">Page {i + 1} {accessBadge(i)}</p>
                  <div className="flex aspect-video items-center justify-center overflow-hidden rounded-xl bg-secondary-accent/20 text-sm text-text-dark/60">
                    {p.preview ? (
                      // eslint-disable-next-line @next/next/no-img-element
                      <img src={p.preview} alt={`Image for page ${i + 1}`} className="h-full w-full object-contain" />
                    ) : (
                      "No image yet"
                    )}
                  </div>
                  <label className={`${smallButton} cursor-pointer`}>
                    {p.preview ? "Replace image" : "Add image"}
                    <input type="file" accept="image/*" className="sr-only" onChange={(e) => { replaceImage(p.key, Array.from(e.target.files)); e.target.value = ""; }} />
                  </label>
                </div>
                <div className="flex flex-col gap-3">
                  <div className="flex flex-wrap gap-2">{moveButtons(p, i)}</div>
                  <AltText label={`Read-to-Me / alt text for page ${i + 1}`} value={p.text} onChange={(t) => setText(p.key, t)} />
                </div>
              </li>
            ),
          ])}
        </ol>
      </section>

      {error && <p role="alert" className="rounded-xl bg-red-50 p-4 font-semibold text-red-700">{error}</p>}

      <div className="flex flex-wrap items-center gap-4">
        <button type="submit" disabled={saving} className="rounded-full bg-primary-accent px-8 py-3 font-semibold text-white hover:bg-primary-accent-hover disabled:opacity-60">
          {saving ? status || "Saving…" : editing ? "Save changes" : "Publish book"}
        </button>
        <Link href="/admin/books" className="font-semibold hover:underline">Cancel</Link>
      </div>
    </form>
  );
}
__SN_EOF__
rm -f components/admin/AdminNav.jsx
echo "Phase A applied: 8 files written, AdminNav.jsx removed."
