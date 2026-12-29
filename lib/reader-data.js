import "server-only";
import { isAdminUser } from "@/lib/admin";
import { normalizeStatus, toBook } from "@/lib/book-model";
import { parseRef } from "@/lib/media-refs";
import { getMockBook } from "@/lib/mock-store";
import { PAID_MEDIA_BUCKET, isSupabaseConfigured } from "@/lib/supabase/config";
import { createAdminClient, hasServiceRole } from "@/lib/supabase/admin";
import { createClient } from "@/lib/supabase/server";

const SIGNED_URL_SECONDS = 60 * 60;
const LOCKED_PAGE = Object.freeze({ text: "", illustration: "", secondary: null, locked: true });

export async function getReaderTitle(id) {
  if (getMockBook(id)) return getMockBook(id).title;
  if (!isSupabaseConfigured || !/^\d+$/.test(String(id))) return null;
  const { data } = await (await createClient()).from("books").select("title").eq("id", id).maybeSingle();
  return data?.title ?? null;
}

/**
 * The book for /books/[id]/read.
 *  - Metadata and pages come through the visitor's own session, so row-level security decides which pages they may read.
 *  - The exact page count comes from the service role (a visitor can't count rows RLS hides).
 *  - Private artwork ("paid/..." paths) on the allowed pages becomes a 1-hour signed URL. Locked pages never leave the
 *    server: they are replaced by empty placeholders, so the reader shows "Preview: 2 / 14" without any text or path.
 * Returns { book, hasAccess } or null. `hasAccess` is undefined for the dev-only mock catalog.
 */
export async function getReaderBook(id) {
  const mock = getMockBook(id);
  if (mock) return { book: { ...mock, totalPages: mock.pages.length }, hasAccess: undefined };
  if (!isSupabaseConfigured || !/^\d+$/.test(String(id))) return null;

  const supabase = await createClient();
  const { data } = await supabase.from("books").select("*, book_pages(*)").eq("id", id).maybeSingle();
  if (!data) return null;
  const admin = isAdminUser((await supabase.auth.getUser()).data.user);
  if (normalizeStatus(data.status) !== "published" && !admin) return null;

  const book = toBook(data);
  const allowed = book.pages;

  // Exact total, whatever RLS hides. Without the service key the count falls back to what this visitor can see.
  const service = hasServiceRole() ? createAdminClient() : null;
  let total = allowed.length;
  if (service) {
    const { count, error } = await service.from("book_pages").select("*", { head: true, count: "exact" }).eq("book_id", book.id);
    if (!error && typeof count === "number") total = Math.max(count, allowed.length);
  } else if (process.env.NODE_ENV === "production") {
    console.warn("SUPABASE_SERVICE_ROLE_KEY is not set: the reader can't show locked page counts or sign private artwork.");
  }

  // Sign private artwork for the pages RLS let through (split, double_image and full_image all use illustration; double_image adds secondary).
  const paths = [...new Set(allowed.flatMap((p) => [p.illustration, p.secondary]).filter((r) => parseRef(r)?.bucket === PAID_MEDIA_BUCKET && !parseRef(r).pending))];
  const signed = new Map();
  if (paths.length) {
    const signer = service ?? supabase; // the admin's own session can sign too
    const { data: rows } = await signer.storage.from(PAID_MEDIA_BUCKET).createSignedUrls(paths, SIGNED_URL_SECONDS);
    for (const row of rows ?? []) if (row.signedUrl) signed.set(row.path, row.signedUrl);
  }
  // A storage path never reaches the browser: unsigned private refs become empty.
  const url = (r) => {
    if (!r) return r ?? null;
    if (parseRef(r)?.bucket === PAID_MEDIA_BUCKET) return signed.get(r) ?? "";
    return r;
  };
  const pages = allowed.map((p) => ({ text: p.text, illustration: url(p.illustration), secondary: url(p.secondary) }));
  while (pages.length < total) pages.push(LOCKED_PAGE);

  const { book_pages: _omit, ...rest } = book;
  return { book: { ...rest, pages, pageCount: total, totalPages: total }, hasAccess: allowed.length >= total };
}
