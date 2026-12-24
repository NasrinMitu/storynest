// Browser-side book operations shared by /admin/books and the book editor.
import { MEDIA_BUCKET } from "@/lib/supabase/config";
import { mediaPathFromUrl } from "@/lib/media";
import { toBook } from "@/lib/book-model";
import { clearMirror, writeExtras, writePricing } from "@/lib/book-mirror";

// `support` = { pricing, crud }: which optional column groups the database has. Missing groups are kept in this browser instead.

/** Sets books.featured for the given ids. Returns an error message or null. */
export async function setFeatured(supabase, ids, featured) {
  const { data, error } = await supabase.from("books").update({ featured }).in("id", ids).select("id");
  if (error || data?.length !== ids.length) return error?.message || "Not updated. Are you signed in as the admin?";
  return null;
}

/** Sets the status ("published" | "draft" | "archived") of the given books. Returns an error message or null. */
export async function setStatus(supabase, ids, status, support) {
  if (!support.crud) {
    ids.forEach((id) => writeExtras(id, { status }));
    return null;
  }
  const { data, error } = await supabase.from("books").update({ status }).in("id", ids).select("id");
  if (error || data?.length !== ids.length) return error?.message || "Not updated. Are you signed in as the admin?";
  return null;
}

/** Deletes books (their pages go with them) and, best effort, their uploaded images. Returns an error message or null. */
export async function deleteBooks(supabase, ids) {
  const { data: rows } = await supabase.from("books").select("id, cover_url, book_pages(illustration_url, secondary_illustration_url)").in("id", ids);
  const urls = (rows ?? []).flatMap((b) => [b.cover_url, ...(b.book_pages ?? []).flatMap((p) => [p.illustration_url, p.secondary_illustration_url])]);
  // .select() returns the deleted rows, so a silently blocked delete shows up as a short list.
  const { data, error } = await supabase.from("books").delete().in("id", ids).select("id");
  if (error || data?.length !== ids.length) return error?.message || "Not deleted. Are you signed in as the admin?";
  const paths = [...new Set(urls.map(mediaPathFromUrl).filter(Boolean))];
  if (paths.length) await supabase.storage.from(MEDIA_BUCKET).remove(paths); // best effort
  clearMirror(ids);
  return null;
}

/** Copies a book (including its images) as a Draft. Resolves to { id } or { error }. */
export async function duplicateBook(supabase, id, support) {
  const { data: row, error: loadError } = await supabase.from("books").select("*, book_pages(*)").eq("id", id).single();
  if (loadError || !row) return { error: loadError?.message || "Book not found." };
  const book = toBook(row);

  // Each uploaded image is copied to its own file so deleting one book never breaks the other.
  const copied = [];
  const copyImage = async (url) => {
    const from = mediaPathFromUrl(url);
    if (!from) return url || null; // starter images in /public are shared on purpose
    const ext = from.split(".").pop()?.toLowerCase().replace(/[^a-z0-9]/g, "") || "png";
    const to = `${from.split("/")[0]}/${crypto.randomUUID()}.${ext}`;
    const { error } = await supabase.storage.from(MEDIA_BUCKET).copy(from, to);
    if (error) throw new Error(`Couldn't copy an image: ${error.message}`);
    copied.push(to);
    return supabase.storage.from(MEDIA_BUCKET).getPublicUrl(to).data.publicUrl;
  };

  try {
    const coverUrl = await copyImage(book.coverUrl);
    const pages = [];
    for (const p of book.pages) {
      pages.push({ text: p.text, illustration_url: await copyImage(p.illustration), secondary_illustration_url: p.secondary ? await copyImage(p.secondary) : null });
    }
    const { data: newId, error } = await supabase.rpc("save_book", {
      p_book: {
        id: null,
        title: `${book.title} (Copy)`,
        title_bn: book.titleBn ? `${book.titleBn} (Copy)` : null,
        author: book.author,
        category: book.category,
        age_level: book.ageLevel,
        description: book.description || null,
        description_bn: book.descriptionBn || null,
        cover_url: coverUrl,
        featured: false,
        template: book.template,
        status: "draft",
        collections: book.collections,
        is_free: book.isFree,
        price_usd: book.priceUsd,
        price_bdt: book.priceBdt,
        preview_pages: book.previewPages,
      },
      p_pages: pages,
    });
    if (error) throw new Error(error.message);
    if (!support.crud) writeExtras(newId, { status: "draft", titleBn: book.titleBn ? `${book.titleBn} (Copy)` : "", descriptionBn: book.descriptionBn, collections: book.collections });
    if (!support.pricing) writePricing(newId, { isFree: book.isFree, priceUsd: book.priceUsd, priceBdt: book.priceBdt, previewPages: book.previewPages });
    return { id: newId };
  } catch (err) {
    if (copied.length) await supabase.storage.from(MEDIA_BUCKET).remove(copied);
    return { error: err.message || "Couldn't duplicate the book." };
  }
}
