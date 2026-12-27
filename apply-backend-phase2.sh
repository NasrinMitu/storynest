#!/usr/bin/env bash
# StoryNest Backend Phase 2 files. Run from the repo root: bash apply-backend-phase2.sh
set -e
[ -f package.json ] || { echo "Run this from the repo root"; exit 1; }
mkdir -p "supabase/migrations"
cat > "supabase/migrations/phase2_rls_and_private_storage.sql" <<'__SN_EOF__'
-- StoryNest Backend Phase 2: row-level security and private storage for paid artwork.
-- Paste this whole file into Supabase > SQL Editor and run it once. It is idempotent (safe to run again).
-- Run supabase/schema.sql and supabase/migrations/phase1_backend_schema.sql first.
--
-- >>> ADMIN EMAIL: change it in ONE place, the public.is_admin() function in section 0 below. <<<
-- Every policy in this file (and in schema.sql / phase 1) calls public.is_admin(), so they all follow that one address.
-- It must be the same address as ADMIN_EMAIL in .env.local. Keep "Confirm email" turned ON in Supabase > Authentication,
-- otherwise someone could sign up with the admin's address without owning it.
--
-- Orders and paid pages are written/served by the server with the service role key (it bypasses these policies).
-- Never put SUPABASE_SERVICE_ROLE_KEY in a NEXT_PUBLIC_ variable or in client code.

begin;

-- ============================================================================================================
-- 0. Admin check (same logic as schema.sql, now with the admin address filled in)
-- ============================================================================================================
create or replace function public.is_admin()
returns boolean
language sql
stable
as $$
  select lower(coalesce(auth.jwt() ->> 'email', '')) = lower('nasrin.shamima32@gmail.com');   -- <== ADMIN EMAIL
$$;

-- ============================================================================================================
-- 1. Private bucket for paid artwork (never public, never readable without a server-signed URL)
-- ============================================================================================================
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('storynest-paid-media', 'storynest-paid-media', false, 10485760, array['image/png','image/jpeg','image/webp','image/gif','image/avif'])
on conflict (id) do update
  set public = false, file_size_limit = excluded.file_size_limit, allowed_mime_types = excluded.allowed_mime_types;

-- Only the admin gets a policy. With no SELECT policy for anyone else, anon and signed-in customers can't list or download
-- from this bucket; the server hands out short-lived signed URLs (created with the service role) after checking has_book_access().
drop policy if exists "paid media admin all" on storage.objects;
create policy "paid media admin all" on storage.objects for all to authenticated
  using (bucket_id = 'storynest-paid-media' and public.is_admin())
  with check (bucket_id = 'storynest-paid-media' and public.is_admin());

-- The public bucket "storynest-media" is unchanged (covers, bundle covers, free pages and preview pages).

-- ============================================================================================================
-- 2. book_pages: only free, preview or purchased pages are readable
-- ============================================================================================================
alter table public.book_pages enable row level security;

-- Remove every older read policy (the wide-open "pages public read" from schema.sql, or anything added by hand).
-- Our own insert / update / delete policies are recreated below.
do $$
declare p record;
begin
  for p in
    select policyname from pg_policies
    where schemaname = 'public' and tablename = 'book_pages' and cmd in ('SELECT', 'ALL')
  loop
    execute format('drop policy %I on public.book_pages', p.policyname);
  end loop;
end $$;

create policy "pages read allowed" on public.book_pages for select using (
  public.is_admin()
  or exists (
    select 1 from public.books b
    where b.id = book_pages.book_id
      and (
        -- free books and the preview pages of paid books, only while the book is live
        (b.status = 'active' and (b.is_free or book_pages.page_number <= b.preview_pages))
        -- readers who bought it (directly or in a bundle) keep it even if it is later archived, but never see drafts
        or (b.status in ('active', 'archived') and public.has_book_access((select auth.uid()), b.id))
      )
  )
);

drop policy if exists "pages admin insert" on public.book_pages;
drop policy if exists "pages admin update" on public.book_pages;
drop policy if exists "pages admin delete" on public.book_pages;
create policy "pages admin insert" on public.book_pages for insert to authenticated with check (public.is_admin());
create policy "pages admin update" on public.book_pages for update to authenticated using (public.is_admin()) with check (public.is_admin());
create policy "pages admin delete" on public.book_pages for delete to authenticated using (public.is_admin());

-- ============================================================================================================
-- 3. Row-level security on the new tables
-- ============================================================================================================
alter table public.categories       enable row level security;
alter table public.collections      enable row level security;
alter table public.collection_books enable row level security;
alter table public.bundles          enable row level security;
alter table public.bundle_books     enable row level security;
alter table public.orders           enable row level security;

-- categories: public read, admin writes
drop policy if exists "categories public read"   on public.categories;
drop policy if exists "categories admin write"   on public.categories;
drop policy if exists "categories admin insert"  on public.categories;
drop policy if exists "categories admin update"  on public.categories;
drop policy if exists "categories admin delete"  on public.categories;
create policy "categories public read"  on public.categories for select using (true);
create policy "categories admin insert" on public.categories for insert to authenticated with check (public.is_admin());
create policy "categories admin update" on public.categories for update to authenticated using (public.is_admin()) with check (public.is_admin());
create policy "categories admin delete" on public.categories for delete to authenticated using (public.is_admin());

-- collections: public sees active ones, admin sees all
drop policy if exists "collections public read"  on public.collections;
drop policy if exists "collections admin write"  on public.collections;
drop policy if exists "collections admin insert" on public.collections;
drop policy if exists "collections admin update" on public.collections;
drop policy if exists "collections admin delete" on public.collections;
create policy "collections public read"  on public.collections for select using (is_active or public.is_admin());
create policy "collections admin insert" on public.collections for insert to authenticated with check (public.is_admin());
create policy "collections admin update" on public.collections for update to authenticated using (public.is_admin()) with check (public.is_admin());
create policy "collections admin delete" on public.collections for delete to authenticated using (public.is_admin());

-- collection_books: visible when the parent collection is active
drop policy if exists "collection_books public read"  on public.collection_books;
drop policy if exists "collection_books admin write"  on public.collection_books;
drop policy if exists "collection_books admin insert" on public.collection_books;
drop policy if exists "collection_books admin update" on public.collection_books;
drop policy if exists "collection_books admin delete" on public.collection_books;
create policy "collection_books public read" on public.collection_books for select using (
  public.is_admin() or exists (select 1 from public.collections c where c.id = collection_id and c.is_active)
);
create policy "collection_books admin insert" on public.collection_books for insert to authenticated with check (public.is_admin());
create policy "collection_books admin update" on public.collection_books for update to authenticated using (public.is_admin()) with check (public.is_admin());
create policy "collection_books admin delete" on public.collection_books for delete to authenticated using (public.is_admin());

-- bundles: public sees published ones, admin sees all
drop policy if exists "bundles public read"  on public.bundles;
drop policy if exists "bundles admin write"  on public.bundles;
drop policy if exists "bundles admin insert" on public.bundles;
drop policy if exists "bundles admin update" on public.bundles;
drop policy if exists "bundles admin delete" on public.bundles;
create policy "bundles public read"  on public.bundles for select using (is_published or public.is_admin());
create policy "bundles admin insert" on public.bundles for insert to authenticated with check (public.is_admin());
create policy "bundles admin update" on public.bundles for update to authenticated using (public.is_admin()) with check (public.is_admin());
create policy "bundles admin delete" on public.bundles for delete to authenticated using (public.is_admin());

-- bundle_books: visible when the parent bundle is published
drop policy if exists "bundle_books public read"  on public.bundle_books;
drop policy if exists "bundle_books admin write"  on public.bundle_books;
drop policy if exists "bundle_books admin insert" on public.bundle_books;
drop policy if exists "bundle_books admin update" on public.bundle_books;
drop policy if exists "bundle_books admin delete" on public.bundle_books;
create policy "bundle_books public read" on public.bundle_books for select using (
  public.is_admin() or exists (select 1 from public.bundles b where b.id = bundle_id and b.is_published)
);
create policy "bundle_books admin insert" on public.bundle_books for insert to authenticated with check (public.is_admin());
create policy "bundle_books admin update" on public.bundle_books for update to authenticated using (public.is_admin()) with check (public.is_admin());
create policy "bundle_books admin delete" on public.bundle_books for delete to authenticated using (public.is_admin());

-- orders: customers read their own, the admin reads all. No insert / update / delete policy exists for anyone,
-- so every write has to come from the server with the service role key.
drop policy if exists "orders owner read" on public.orders;
drop policy if exists "orders admin read" on public.orders;
drop policy if exists "orders admin all"  on public.orders;
create policy "orders owner read" on public.orders for select to authenticated using ((select auth.uid()) = user_id);
create policy "orders admin read" on public.orders for select to authenticated using (public.is_admin());

-- ============================================================================================================
-- 4. Table grants (RLS decides which rows; grants decide which statements are even allowed)
-- ============================================================================================================
-- TRUNCATE, REFERENCES and TRIGGER skip row-level security, so no API role should ever hold them.
revoke truncate, references, trigger on
  public.books, public.book_pages, public.categories, public.collections, public.collection_books,
  public.bundles, public.bundle_books, public.orders
from anon, authenticated;

-- Visitors only ever read.
revoke insert, update, delete on
  public.books, public.book_pages, public.categories, public.collections, public.collection_books,
  public.bundles, public.bundle_books, public.orders
from anon;
grant select on public.books, public.book_pages, public.categories, public.collections, public.collection_books,
  public.bundles, public.bundle_books to anon, authenticated;

-- Orders: signed-in users can read (their own rows, via RLS); nobody on the API can write.
revoke all on public.orders from anon;
revoke insert, update, delete on public.orders from authenticated;
grant select on public.orders to authenticated;

-- The admin's session still writes the catalog tables (guarded by the is_admin() policies above).
grant insert, update, delete on public.books, public.book_pages, public.categories, public.collections, public.collection_books,
  public.bundles, public.bundle_books to authenticated;

commit;

-- ============================================================================================================
-- Verification (optional): remove the leading "-- " from a block and run it on its own in the SQL Editor.
-- ============================================================================================================
-- 1) The paid bucket is private (expect public = false):
-- select id, public from storage.buckets where id in ('storynest-media', 'storynest-paid-media');
--
-- 2) As a visitor (anon), book_pages returns only free-book pages and preview pages of paid books.
--    "paid_pages_visible_to_anon" must be 0 (pages past the preview of a paid book) and "draft_pages_visible_to_anon" must be 0.
-- begin;
--   set local role anon;
--   select count(*) as pages_visible_to_anon,
--          count(*) filter (where not b.is_free and p.page_number > b.preview_pages) as paid_pages_visible_to_anon,
--          count(*) filter (where b.status <> 'active') as draft_pages_visible_to_anon
--   from public.book_pages p join public.books b on b.id = p.book_id;
-- rollback;
--
-- 3) Orders can't be read or written by anon (expect 0 rows, then a "permission denied" error):
-- begin; set local role anon; select count(*) from public.orders; rollback;
--
-- 4) Policies in place on the sensitive tables:
-- select tablename, policyname, cmd from pg_policies
-- where schemaname = 'public' and tablename in ('book_pages', 'orders') order by tablename, cmd;
__SN_EOF__
mkdir -p "lib/auth"
cat > "lib/auth/admin.js" <<'__SN_EOF__'
import "server-only";
import { NextResponse } from "next/server";
import { redirect } from "next/navigation";
import { isAdminUser } from "@/lib/admin";
import { isSupabaseConfigured } from "@/lib/supabase/config";
import { createClient } from "@/lib/supabase/server";

// Shared admin guard for Server Components, Server Actions and Route Handlers. Server-only: importing it from a
// client component fails the build. It uses the signed-in user's own Supabase session, never the service role key,
// so the database's row-level security still applies to everything done with the returned `supabase` client.
// Fails closed: with no ADMIN_EMAIL set, nobody is an admin.

/** Looks at the current session. Returns { user, supabase } for the admin, or { error: { status, message } } with 401 (not signed in) / 403 (signed in, not the admin). */
export async function getAdminSession() {
  if (!isSupabaseConfigured) return { error: { status: 401, message: "Not signed in" } };
  const supabase = await createClient();
  const { data } = await supabase.auth.getUser(); // asks Supabase to validate the token, unlike reading the cookie
  const user = data?.user ?? null;
  if (!user) return { error: { status: 401, message: "Not signed in" } };
  if (!isAdminUser(user)) return { error: { status: 403, message: "Admin access only" } };
  return { user, supabase };
}

/**
 * For Server Components and Server Actions: returns { user, supabase }, or redirects to the sign-in page.
 *   const { user, supabase } = await requireAdmin();
 */
export async function requireAdmin({ redirectTo = "/sign-in?next=/admin" } = {}) {
  const session = await getAdminSession();
  if (session.error) redirect(redirectTo);
  return session;
}

/**
 * For Route Handlers: returns { user, supabase }, or { response } holding a JSON 401 / 403 to send back.
 *   const { user, supabase, response } = await requireAdminApi();
 *   if (response) return response;
 */
export async function requireAdminApi() {
  const session = await getAdminSession();
  if (session.error) return { response: NextResponse.json({ error: session.error.message }, { status: session.error.status }) };
  return session;
}
__SN_EOF__
echo "Now run supabase/migrations/phase2_rls_and_private_storage.sql in the Supabase SQL Editor"
