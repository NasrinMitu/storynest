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
