import "server-only";
import { MEDIA_BUCKET, PAID_MEDIA_BUCKET } from "@/lib/supabase/config";
import { normalizeTemplate } from "@/lib/constants";
import { toDbStatus } from "@/lib/book-model";
import { extOf, pageBucket, parseRef } from "@/lib/media-refs";

// Server-side book writes shared by the admin server actions. Every function takes the admin's own Supabase client
// (from requireAdmin()), so Postgres row-level security and the storage policies still apply to each call.

const key = (r) => `${r.bucket}:${r.path}`;
const uid = () => crypto.randomUUID();
const publicUrl = (supabase, path) => supabase.storage.from(MEDIA_BUCKET).getPublicUrl(path).data.publicUrl;
const err = (e, fallback) => (typeof e === "string" ? e : e?.message || fallback);

/** Cleans and checks what the editor sent. Returns { book } or { error }. */
export function validateBook(input) {
  const str = (v, max) => (typeof v === "string" ? v.trim().slice(0, max) : "");
  const status = toDbStatus(input.status);
  const isFree = Boolean(input.isFree);
  const book = {
    id: input.id ? Number(input.id) : null,
    title: str(input.title, 200),
    titleBn: str(input.titleBn, 200),
    author: str(input.author, 120),
    category: str(input.category, 80),
    ageLevel: Number(input.ageLevel),
    description: str(input.description, 5000),
    descriptionBn: str(input.descriptionBn, 5000),
    coverUrl: typeof input.coverUrl === "string" && input.coverUrl ? input.coverUrl : null,
    featured: Boolean(input.featured),
    template: normalizeTemplate(input.template),
    status,
    isFree,
    priceUsdCents: isFree ? 0 : Math.round(Number(input.priceUsdCents)),
    priceBdt: isFree ? 0 : Math.round(Number(input.priceBdt)),
    previewPages: Math.max(0, Math.floor(Number(input.previewPages)) || 0),
    collectionIds: [...new Set((Array.isArray(input.collectionIds) ? input.collectionIds : []).map(Number).filter((n) => Number.isInteger(n) && n > 0))].slice(0, 50),
    pages: (Array.isArray(input.pages) ? input.pages : []).slice(0, 300).map((p) => ({
      text: str(p?.text, 6000),
      illustration: typeof p?.illustration === "string" ? p.illustration : "",
      secondary: typeof p?.secondary === "string" && p.secondary ? p.secondary : null,
    })),
  };
  if (book.id !== null && !Number.isInteger(book.id)) return { error: "Invalid book id." };
  if (!book.title) return { error: "A title is required." };
  if (!Number.isInteger(book.ageLevel) || book.ageLevel < 1 || book.ageLevel > 5) return { error: "Choose an age level from 1 to 5." };
  if (status === "active") {
    if (!book.author || !book.category) return { error: "Title, author and category are required to publish. Save as Draft to finish later." };
    if (book.pages.length === 0) return { error: "Add at least one page before publishing. Save as Draft to finish later." };
  }
  if (book.pages.some((p) => !p.illustration)) return { error: "Every page needs an image." };
  if (!isFree && !(book.priceUsdCents > 0 && book.priceBdt > 0)) return { error: "A paid book needs a price in both USD and BDT." };
  if (book.coverUrl && parseRef(book.coverUrl)?.bucket === PAID_MEDIA_BUCKET) return { error: "The cover must be a public image." };
  return { book };
}

async function copyAcross(supabase, from, to) {
  const { data, error } = await supabase.storage.from(from.bucket).download(from.path);
  if (error || !data) throw new Error(`Couldn't read an image to move it: ${err(error, "not found")}`);
  const { error: upErr } = await supabase.storage.from(to.bucket).upload(to.path, data, { contentType: data.type || undefined, cacheControl: "31536000", upsert: false });
  if (upErr) throw new Error(`Couldn't move an image: ${upErr.message}`);
}

/**
 * Puts one image where its page belongs: public pages in storynest-media (as a public URL), pages past the preview of a
 * paid book in storynest-paid-media (as a "paid/<bookId>/…" path). Moves the file when it is in the wrong place.
 * `track.created` lists new objects (removed again if the save fails); `track.stale` lists old copies to delete after saving.
 */
async function place(supabase, ref, { bookId, pageNumber, second, wantBucket }, track) {
  const r = parseRef(ref);
  if (!r || r.external) return ref;
  if (wantBucket === PAID_MEDIA_BUCKET) {
    if (r.bucket === PAID_MEDIA_BUCKET && !r.pending) return ref;
    const to = { bucket: PAID_MEDIA_BUCKET, path: `paid/${bookId}/page-${pageNumber}${second ? "-b" : ""}-${uid().slice(0, 8)}.${extOf(r.path)}` };
    if (r.bucket === PAID_MEDIA_BUCKET) {
      const { error } = await supabase.storage.from(PAID_MEDIA_BUCKET).move(r.path, to.path);
      if (error) throw new Error(`Couldn't file a private image: ${error.message}`);
    } else {
      await copyAcross(supabase, r, to);
      track.stale.push(r);
    }
    track.created.push(to);
    return to.path;
  }
  if (r.bucket === MEDIA_BUCKET) return ref;
  const to = { bucket: MEDIA_BUCKET, path: `pages/${uid()}.${extOf(r.path)}` };
  await copyAcross(supabase, r, to);
  track.created.push(to);
  track.stale.push(r);
  return publicUrl(supabase, to.path);
}

async function removeObjects(supabase, refs) {
  const byBucket = new Map();
  for (const r of refs) if (r && !r.external && r.bucket) byBucket.set(r.bucket, [...(byBucket.get(r.bucket) ?? []), r.path]);
  for (const [bucket, paths] of byBucket) await supabase.storage.from(bucket).remove([...new Set(paths)]); // best effort
}

const refsOfRow = (row) => [row?.cover_url, ...(row?.book_pages ?? []).flatMap((p) => [p.illustration_url, p.secondary_illustration_url])].map(parseRef).filter((r) => r && !r.external);

async function callSave(supabase, b, id, cover, pages) {
  const { data, error } = await supabase.rpc("save_book", {
    p_book: {
      id,
      title: b.title,
      title_bn: b.titleBn || null,
      author: b.author,
      category: b.category,
      age_level: b.ageLevel,
      description: b.description || null,
      description_bn: b.descriptionBn || null,
      cover_url: cover,
      featured: b.featured,
      template: b.template,
      status: b.status,
      collections: [],
      is_free: b.isFree,
      price_usd: b.priceUsdCents / 100,
      price_bdt: b.priceBdt,
      preview_pages: b.previewPages,
    },
    p_pages: pages.map((p) => ({ text: p.text, illustration_url: p.illustration, secondary_illustration_url: p.secondary })),
  });
  if (error) throw new Error(error.message);
  return data;
}

async function syncCollections(supabase, bookId, wanted) {
  const { data: current, error } = await supabase.from("collection_books").select("collection_id").eq("book_id", bookId);
  if (error) throw new Error(error.message);
  const have = new Set((current ?? []).map((l) => l.collection_id));
  const add = wanted.filter((c) => !have.has(c));
  const drop = [...have].filter((c) => !wanted.includes(c));
  if (drop.length) {
    const { error: e } = await supabase.from("collection_books").delete().eq("book_id", bookId).in("collection_id", drop);
    if (e) throw new Error(e.message);
  }
  if (add.length) {
    // New books go to the end of each collection.
    const { data: last } = await supabase.from("collection_books").select("collection_id, sort_order").in("collection_id", add);
    const max = new Map();
    for (const l of last ?? []) max.set(l.collection_id, Math.max(max.get(l.collection_id) ?? -1, l.sort_order));
    const { error: e } = await supabase.from("collection_books").insert(add.map((c) => ({ collection_id: c, book_id: bookId, sort_order: (max.get(c) ?? -1) + 1 })));
    if (e) throw new Error(e.message);
  }
}

/**
 * Creates or updates a book: files go to the right bucket, then the book, its pages and its collection links are saved.
 * Resolves to { id } or { error }. A failed create leaves nothing behind; a failed update leaves the book as it was.
 */
export async function persistBook(supabase, input) {
  const checked = validateBook(input);
  if (checked.error) return { error: checked.error };
  const b = checked.book;
  const track = { created: [], stale: [] };
  let id = b.id;
  const created = id === null;
  let before = null;

  try {
    if (!created) {
      const { data } = await supabase.from("books").select("id, cover_url, book_pages(illustration_url, secondary_illustration_url)").eq("id", id).maybeSingle();
      if (!data) return { error: "Book not found." };
      before = data;
    } else {
      // The new book needs its id before private images can be filed under paid/<id>/, so save once with the raw references first.
      id = await callSave(supabase, b, null, b.coverUrl, b.pages);
    }

    const resolvedPages = [];
    for (const [i, p] of b.pages.entries()) {
      const n = i + 1;
      const wantBucket = pageBucket(b, n);
      resolvedPages.push({
        text: p.text,
        illustration: await place(supabase, p.illustration, { bookId: id, pageNumber: n, second: false, wantBucket }, track),
        secondary: p.secondary ? await place(supabase, p.secondary, { bookId: id, pageNumber: n, second: true, wantBucket }, track) : null,
      });
    }

    const changed = resolvedPages.some((p, i) => p.illustration !== b.pages[i].illustration || p.secondary !== b.pages[i].secondary);
    if (!created || changed) await callSave(supabase, b, id, b.coverUrl, resolvedPages);
    await syncCollections(supabase, id, b.collectionIds);

    // Saved. Delete files this save no longer uses, in either bucket (best effort).
    const keep = new Set([b.coverUrl, ...resolvedPages.flatMap((p) => [p.illustration, p.secondary])].map(parseRef).filter((r) => r && !r.external).map(key));
    const old = before ? refsOfRow(before) : [];
    await removeObjects(supabase, [...old, ...track.stale].filter((r) => !keep.has(key(r))));
    return { id };
  } catch (e) {
    await removeObjects(supabase, track.created);
    if (created && id) await supabase.from("books").delete().eq("id", id);
    return { error: err(e, "Something went wrong. Nothing was saved.") };
  }
}

/** Deletes a book row, then every image it owned in both buckets. Resolves to { ok } or { error }. */
export async function removeBook(supabase, ids) {
  const { data: rows } = await supabase.from("books").select("id, cover_url, book_pages(illustration_url, secondary_illustration_url)").in("id", ids);
  const refs = (rows ?? []).flatMap(refsOfRow);
  // .select() returns the deleted rows, so a delete that row-level security silently blocked shows up as a short list.
  const { data, error } = await supabase.from("books").delete().in("id", ids).select("id");
  if (error) {
    return { error: error.code === "23503" ? "This book has orders, so it can't be deleted. Archive it instead." : error.message };
  }
  if (data?.length !== ids.length) return { error: "Not deleted. Are you signed in as the admin?" };
  // Anything still filed under paid/<id>/ (for example images from an interrupted save).
  for (const id of ids) {
    const { data: files } = await supabase.storage.from(PAID_MEDIA_BUCKET).list(`paid/${id}`, { limit: 1000 });
    for (const f of files ?? []) refs.push({ bucket: PAID_MEDIA_BUCKET, path: `paid/${id}/${f.name}` });
  }
  await removeObjects(supabase, refs);
  return { ok: true };
}

/** Copies a book as a draft titled "… (Copy)", with its own copy of every image and the same collections. */
export async function copyBook(supabase, id) {
  const { data: row, error } = await supabase.from("books").select("*, book_pages(*), collection_books(collection_id)").eq("id", id).maybeSingle();
  if (error || !row) return { error: error?.message || "Book not found." };
  const created = [];
  const copy = async (ref, folder) => {
    const r = parseRef(ref);
    if (!r || r.external) return ref || null;
    const ext = extOf(r.path);
    const to = r.bucket === PAID_MEDIA_BUCKET ? `paid/pending/${uid()}.${ext}` : `${folder}/${uid()}.${ext}`;
    const { error: e } = await supabase.storage.from(r.bucket).copy(r.path, to);
    if (e) throw new Error(`Couldn't copy an image: ${e.message}`);
    created.push({ bucket: r.bucket, path: to });
    return r.bucket === PAID_MEDIA_BUCKET ? to : publicUrl(supabase, to);
  };
  try {
    const pages = [];
    for (const p of [...row.book_pages].sort((a, b) => a.page_number - b.page_number)) {
      pages.push({ text: p.text ?? "", illustration: await copy(p.illustration_url, "pages"), secondary: p.secondary_illustration_url ? await copy(p.secondary_illustration_url, "pages") : null });
    }
    const res = await persistBook(supabase, {
      id: null,
      title: `${row.title} (Copy)`,
      titleBn: row.title_bn ? `${row.title_bn} (Copy)` : "",
      author: row.author,
      category: row.category,
      ageLevel: row.age_level,
      description: row.description ?? "",
      descriptionBn: row.description_bn ?? "",
      coverUrl: await copy(row.cover_url, "covers"),
      featured: false,
      template: row.template,
      status: "draft",
      isFree: row.is_free,
      priceUsdCents: row.price_usd_cents,
      priceBdt: row.price_bdt,
      previewPages: row.preview_pages,
      collectionIds: (row.collection_books ?? []).map((l) => l.collection_id),
      pages,
    });
    if (res.error) await removeObjects(supabase, created);
    return res;
  } catch (e) {
    await removeObjects(supabase, created);
    return { error: err(e, "Couldn't duplicate the book.") };
  }
}
