"use server";

import { revalidatePath } from "next/cache";
import { requireAdmin } from "@/lib/auth/admin";
import { cleanSlug, slugify } from "@/lib/slug";

function refresh() {
  for (const p of ["/", "/books", "/admin", "/admin/categories", "/admin/books"]) revalidatePath(p);
}

const HEX = /^#[0-9a-fA-F]{6}$/;

function clean(input) {
  const s = (v, max) => (typeof v === "string" ? v.trim().slice(0, max) : "");
  const sort = Math.floor(Number(input?.sortOrder));
  return {
    name: s(input?.name, 60),
    name_bn: s(input?.nameBn, 60) || null,
    color: HEX.test(input?.color ?? "") ? input.color : "#FFD166",
    sort_order: Number.isFinite(sort) ? Math.min(Math.max(sort, 0), 100000) : 0,
  };
}

const dupMessage = "A category with that name or slug already exists.";

/** input: { name, nameBn, slug?, color: "#RRGGBB", sortOrder } */
export async function createCategory(input) {
  const { supabase } = await requireAdmin();
  const row = clean(input);
  if (!row.name) return { error: "A name is required." };
  const slug = cleanSlug(input?.slug) || slugify(row.name, "category");
  const { data, error } = await supabase.from("categories").insert({ ...row, slug }).select("id").single();
  if (error) return { error: error.code === "23505" ? dupMessage : error.message };
  refresh();
  return { id: data.id };
}

export async function updateCategory(id, input) {
  const { supabase } = await requireAdmin();
  if (!Number.isInteger(Number(id))) return { error: "Invalid category id." };
  const row = clean(input);
  if (!row.name) return { error: "A name is required." };
  const slug = cleanSlug(input?.slug);
  const { data: old } = await supabase.from("categories").select("name").eq("id", id).maybeSingle();
  if (!old) return { error: "Category not found." };
  const { error } = await supabase.from("categories").update({ ...row, ...(slug ? { slug } : {}) }).eq("id", id);
  if (error) return { error: error.code === "23505" ? dupMessage : error.message };
  // Books store the category by name, so a rename carries over to them.
  if (old.name !== row.name) {
    const { error: e } = await supabase.from("books").update({ category: row.name }).eq("category", old.name);
    if (e) return { error: `Renamed, but couldn't update the books: ${e.message}` };
  }
  refresh();
  return { id: Number(id) };
}

/** Deletes the category. Books that use it keep their category text and still show up under it on /books. */
export async function deleteCategory(id) {
  const { supabase } = await requireAdmin();
  if (!Number.isInteger(Number(id))) return { error: "Invalid category id." };
  const { data, error } = await supabase.from("categories").delete().eq("id", id).select("id");
  if (error) return { error: error.message };
  if (!data?.length) return { error: "Not deleted. Are you signed in as the admin?" };
  refresh();
  return { ok: true };
}
