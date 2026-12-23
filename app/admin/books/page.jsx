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
