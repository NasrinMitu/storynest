#!/usr/bin/env bash
# StoryNest Backend Phase 1 files. Run from the repo root: bash apply-backend-phase1.sh
set -e
[ -f package.json ] || { echo "Run this from the repo root"; exit 1; }
mkdir -p "supabase/migrations"
cat > "supabase/migrations/phase1_backend_schema.sql" <<'__SN_EOF__'
-- StoryNest Backend Phase 1: database schema for the admin screens (Phases A-E).
-- Paste this whole file into Supabase > SQL Editor and run it once. It is idempotent: running it again changes nothing.
-- Needs supabase/schema.sql to have been run first (it uses public.books, public.book_pages and public.is_admin()).
--
-- Types: public.books.id is BIGINT (see schema.sql), so every book foreign key and has_book_access() use bigint.
-- Money: *_usd_cents are integer cents (299 = $2.99). *_bdt and orders.amount_paid for BDT are whole taka.
--        orders.amount_paid is in the minor unit of its currency: cents for USD, whole taka for BDT.
--
-- Compatibility with the current app (nothing is removed, the mock fallbacks keep working):
--  * books.status becomes draft | active | archived. The app still writes "published"; a trigger turns it into "active",
--    and the app already reads any unknown status as published, so books keep showing up.
--  * books.price_usd (dollars, used by the app today) and the new price_usd_cents are kept in sync by a trigger.
--  * The columns from add_book_crud_fields.sql (title_bn, description_bn, collections) are added too if missing.

begin;

-- ============================================================================================================
-- 1. books: pricing, preview and status columns
-- ============================================================================================================
alter table public.books
  add column if not exists is_free         boolean       not null default true,
  add column if not exists price_usd       numeric(8, 2) not null default 0,   -- legacy dollars column the app writes today
  add column if not exists price_usd_cents integer       not null default 0,
  add column if not exists price_bdt       integer       not null default 0,
  add column if not exists preview_pages   integer       not null default 2,
  add column if not exists status          text          not null default 'active',
  add column if not exists title_bn        text,
  add column if not exists description_bn  text,
  add column if not exists collections     text[]        not null default '{}';

-- The old check only allowed "published", so it has to go before the rows are converted.
alter table public.books drop constraint if exists books_status_check;
-- Books saved by the old status column ("published") become "active".
update public.books set status = 'active' where status = 'published';
-- If only the old dollars column was filled in, copy it across once.
update public.books set price_usd_cents = round(price_usd * 100)::integer where price_usd_cents = 0 and price_usd > 0;

alter table public.books alter column status set default 'active';

alter table public.books add constraint books_status_check check (status in ('draft', 'active', 'archived'));
alter table public.books drop constraint if exists books_price_usd_cents_check;
alter table public.books add constraint books_price_usd_cents_check check (price_usd_cents >= 0);
alter table public.books drop constraint if exists books_price_bdt_check;
alter table public.books add constraint books_price_bdt_check check (price_bdt >= 0);
alter table public.books drop constraint if exists books_preview_pages_check;
alter table public.books add constraint books_preview_pages_check check (preview_pages >= 0);
alter table public.books drop constraint if exists books_price_usd_check;
alter table public.books add constraint books_price_usd_check check (price_usd >= 0);

create index if not exists books_status_idx on public.books (status);

-- Keeps old and new column styles working side by side.
create or replace function public.books_normalize()
returns trigger
language plpgsql
as $$
begin
  if new.status = 'published' then
    new.status := 'active';
  end if;

  -- price_usd_cents is the source of truth; price_usd (dollars) is mirrored from it.
  if tg_op = 'INSERT' then
    if new.price_usd_cents = 0 and new.price_usd > 0 then
      new.price_usd_cents := round(new.price_usd * 100)::integer;
    end if;
  elsif new.price_usd_cents is distinct from old.price_usd_cents then
    null;                                                                   -- cents changed: keep them
  elsif new.price_usd is distinct from old.price_usd then
    new.price_usd_cents := round(new.price_usd * 100)::integer;             -- only dollars changed: convert
  end if;
  new.price_usd := new.price_usd_cents / 100.0;
  return new;
end;
$$;

drop trigger if exists books_normalize on public.books;
create trigger books_normalize before insert or update on public.books
  for each row execute function public.books_normalize();

-- Same save_book as add_book_crud_fields.sql (it keeps writing price_usd and "published"; the trigger above converts).
-- Included so this one file is enough on a database that never ran the earlier migrations.
create or replace function public.save_book(p_book jsonb, p_pages jsonb)
returns bigint
language plpgsql
security invoker
set search_path = public
as $$
declare
  v_id          bigint;
  v_template    text    := coalesce(nullif(p_book ->> 'template', ''), 'split');
  v_status      text    := case when p_book ->> 'status' in ('published', 'active', 'draft', 'archived') then p_book ->> 'status' else 'active' end;
  v_collections text[]  := coalesce(array(select jsonb_array_elements_text(coalesce(p_book -> 'collections', '[]'::jsonb))), '{}');
  v_free        boolean := coalesce((p_book ->> 'is_free')::boolean, true);
  v_usd         numeric := coalesce((p_book ->> 'price_usd')::numeric, 0);
  v_bdt         integer := coalesce((p_book ->> 'price_bdt')::numeric, 0)::integer;
  v_preview     integer := greatest(coalesce((p_book ->> 'preview_pages')::int, 2), 0);
begin
  if nullif(p_book ->> 'id', '') is not null then
    update public.books set
      title          = p_book ->> 'title',
      title_bn       = nullif(p_book ->> 'title_bn', ''),
      author         = p_book ->> 'author',
      category       = p_book ->> 'category',
      age_level      = coalesce((p_book ->> 'age_level')::int, 3),
      description    = p_book ->> 'description',
      description_bn = nullif(p_book ->> 'description_bn', ''),
      cover_url      = p_book ->> 'cover_url',
      featured       = coalesce((p_book ->> 'featured')::boolean, false),
      template       = v_template,
      status         = v_status,
      collections    = v_collections,
      is_free        = v_free,
      price_usd      = v_usd,
      price_bdt      = v_bdt,
      preview_pages  = v_preview
    where id = (p_book ->> 'id')::bigint
    returning id into v_id;
    if v_id is null then
      raise exception 'Book not found, or you are not allowed to edit it';
    end if;
  else
    insert into public.books (title, title_bn, author, category, age_level, description, description_bn, cover_url, featured, template, status, collections, is_free, price_usd, price_bdt, preview_pages)
    values (
      p_book ->> 'title', nullif(p_book ->> 'title_bn', ''), p_book ->> 'author', p_book ->> 'category',
      coalesce((p_book ->> 'age_level')::int, 3), p_book ->> 'description', nullif(p_book ->> 'description_bn', ''),
      p_book ->> 'cover_url', coalesce((p_book ->> 'featured')::boolean, false), v_template,
      v_status, v_collections, v_free, v_usd, v_bdt, v_preview
    )
    returning id into v_id;
  end if;

  delete from public.book_pages where book_id = v_id;

  insert into public.book_pages (book_id, page_number, text, illustration_url, secondary_illustration_url)
  select v_id, (t.ord)::int, nullif(t.elem ->> 'text', ''), t.elem ->> 'illustration_url',
         nullif(t.elem ->> 'secondary_illustration_url', '')
  from jsonb_array_elements(coalesce(p_pages, '[]'::jsonb)) with ordinality as t(elem, ord);

  return v_id;
end;
$$;

revoke all on function public.save_book(jsonb, jsonb) from public, anon;
grant execute on function public.save_book(jsonb, jsonb) to authenticated;

-- ============================================================================================================
-- 2. Catalog tables: categories, collections, collection_books
-- ============================================================================================================
create table if not exists public.categories (
  id         bigint generated by default as identity primary key,
  slug       text not null unique,
  name       text not null,
  name_bn    text,
  color      text not null default '#FFD166',
  sort_order integer not null default 0,
  created_at timestamptz not null default now()
);

create table if not exists public.collections (
  id             bigint generated by default as identity primary key,
  slug           text not null unique,
  title          text not null,
  title_bn       text,
  description    text,
  description_bn text,
  cover_url      text,
  is_active      boolean not null default true,
  created_at     timestamptz not null default now()
);

create table if not exists public.collection_books (
  collection_id bigint  not null references public.collections(id) on delete cascade,
  book_id       bigint  not null references public.books(id) on delete cascade,
  sort_order    integer not null default 0,
  primary key (collection_id, book_id)
);

-- ============================================================================================================
-- 3. Monetization tables: bundles, bundle_books, orders
-- ============================================================================================================
create table if not exists public.bundles (
  id             bigint generated by default as identity primary key,
  slug           text not null unique,
  title          text not null,
  title_bn       text,
  description    text,
  description_bn text,
  cover_url      text,
  age_level      integer not null default 3 check (age_level between 1 and 5),
  price_usd_cents integer not null default 0 check (price_usd_cents >= 0),
  price_bdt      integer not null default 0 check (price_bdt >= 0),
  featured       boolean not null default false,
  is_published   boolean not null default false,
  created_at     timestamptz not null default now()
);

create table if not exists public.bundle_books (
  bundle_id  bigint  not null references public.bundles(id) on delete cascade,
  book_id    bigint  not null references public.books(id) on delete cascade,
  sort_order integer not null default 0,
  primary key (bundle_id, book_id)
);

-- Orders are financial records: deleting a purchased book or bundle is blocked (archive it instead),
-- and deleting a user keeps their orders with user_id set to null.
create table if not exists public.orders (
  id            bigint generated by default as identity primary key,
  user_id       uuid references auth.users(id) on delete set null,
  item_type     text not null check (item_type in ('book', 'bundle')),
  book_id       bigint references public.books(id) on delete restrict,
  bundle_id     bigint references public.bundles(id) on delete restrict,
  gateway       text not null,                                   -- e.g. 'bKash / SSLCommerz', 'Moneybag', 'Paddle', 'Creem'
  gateway_tx_id text unique,                                     -- the processor's transaction id
  amount_paid   integer not null check (amount_paid >= 0),       -- cents for USD, whole taka for BDT
  currency      text not null check (currency in ('USD', 'BDT')),
  status        text not null default 'pending' check (status in ('pending', 'paid', 'failed', 'refunded')),
  access_granted boolean not null default true,                  -- the admin's Grant / Revoke Access switch
  created_at    timestamptz not null default now(),
  constraint orders_item_matches_type check (
    (item_type = 'book'   and book_id   is not null and bundle_id is null) or
    (item_type = 'bundle' and bundle_id is not null and book_id   is null)
  )
);
-- Safe to re-run on a table created by an earlier attempt of this file.
alter table public.orders add column if not exists access_granted boolean not null default true;

-- ============================================================================================================
-- 4. Indexes
-- ============================================================================================================
create index if not exists orders_user_status_idx   on public.orders (user_id, status);
create index if not exists orders_created_at_idx    on public.orders (created_at desc);
create index if not exists bundle_books_book_idx    on public.bundle_books (book_id);
create index if not exists collection_books_book_idx on public.collection_books (book_id);
create index if not exists orders_book_idx          on public.orders (book_id) where book_id is not null;
create index if not exists orders_bundle_idx        on public.orders (bundle_id) where bundle_id is not null;

-- ============================================================================================================
-- 5. has_book_access(user, book)
-- ============================================================================================================
-- True when the book is free, or the user has a paid order (with access on) for the book itself or for a bundle that contains it.
-- Runs with elevated rights so it can see bundle contents, but only answers for the signed-in user (or the admin / service role);
-- for anyone else it behaves as if the user had no orders, so it can't be used to look up other people's purchases.
create or replace function public.has_book_access(p_user_id uuid, p_book_id bigint)
returns boolean
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_user uuid := p_user_id;
begin
  if v_user is distinct from auth.uid() and not public.is_admin() and coalesce(auth.role(), '') <> 'service_role' then
    v_user := null;
  end if;

  return exists (select 1 from public.books b where b.id = p_book_id and b.is_free)
      or (v_user is not null and exists (
           select 1 from public.orders o
           where o.user_id = v_user and o.status = 'paid' and o.access_granted
             and (
               (o.item_type = 'book' and o.book_id = p_book_id)
               or (o.item_type = 'bundle' and exists (
                     select 1 from public.bundle_books bb where bb.bundle_id = o.bundle_id and bb.book_id = p_book_id))
             )
         ));
end;
$$;

revoke all on function public.has_book_access(uuid, bigint) from public;
grant execute on function public.has_book_access(uuid, bigint) to anon, authenticated, service_role;

-- ============================================================================================================
-- 6. Row-Level Security (new tables are locked down by default; this opens only what the site needs)
-- ============================================================================================================
alter table public.categories       enable row level security;
alter table public.collections      enable row level security;
alter table public.collection_books enable row level security;
alter table public.bundles          enable row level security;
alter table public.bundle_books     enable row level security;
alter table public.orders           enable row level security;

-- Catalog: everyone can read, only the admin can change.
drop policy if exists "categories public read" on public.categories;
drop policy if exists "categories admin write" on public.categories;
create policy "categories public read" on public.categories for select using (true);
create policy "categories admin write" on public.categories for all to authenticated using (public.is_admin()) with check (public.is_admin());

drop policy if exists "collections public read" on public.collections;
drop policy if exists "collections admin write" on public.collections;
create policy "collections public read" on public.collections for select using (is_active or public.is_admin());
create policy "collections admin write" on public.collections for all to authenticated using (public.is_admin()) with check (public.is_admin());

drop policy if exists "collection_books public read" on public.collection_books;
drop policy if exists "collection_books admin write" on public.collection_books;
create policy "collection_books public read" on public.collection_books for select using (true);
create policy "collection_books admin write" on public.collection_books for all to authenticated using (public.is_admin()) with check (public.is_admin());

-- Bundles: the public sees published ones; the admin sees and edits everything.
drop policy if exists "bundles public read" on public.bundles;
drop policy if exists "bundles admin write" on public.bundles;
create policy "bundles public read" on public.bundles for select using (is_published or public.is_admin());
create policy "bundles admin write" on public.bundles for all to authenticated using (public.is_admin()) with check (public.is_admin());

drop policy if exists "bundle_books public read" on public.bundle_books;
drop policy if exists "bundle_books admin write" on public.bundle_books;
create policy "bundle_books public read" on public.bundle_books for select using (
  public.is_admin() or exists (select 1 from public.bundles b where b.id = bundle_id and b.is_published)
);
create policy "bundle_books admin write" on public.bundle_books for all to authenticated using (public.is_admin()) with check (public.is_admin());

-- Orders: a customer reads only their own; the admin reads and edits all.
-- There is no insert policy for customers on purpose: orders are created by the server (service role) once a payment gateway confirms.
drop policy if exists "orders owner read" on public.orders;
drop policy if exists "orders admin all"  on public.orders;
create policy "orders owner read" on public.orders for select to authenticated using (user_id = auth.uid());
create policy "orders admin all"  on public.orders for all    to authenticated using (public.is_admin()) with check (public.is_admin());

-- ============================================================================================================
-- 7. Seed categories (existing, unchanged rows are left alone so admin edits survive a re-run)
-- ============================================================================================================
insert into public.categories (slug, name, name_bn, color, sort_order) values
  ('adventure',         'Adventure',         'অ্যাডভেঞ্চার',          '#FF6B6B', 10),
  ('mystery',           'Mystery',           'রহস্য',                 '#9CA3AF', 20),
  ('science-fiction',   'Science Fiction',   'বিজ্ঞান কল্পকাহিনি',    '#06D6A0', 30),
  ('fantasy',           'Fantasy',           'ফ্যান্টাসি',            '#E05252', 40),
  ('nighttime-stories', 'Nighttime Stories', 'ঘুমের গল্প',            '#3D2C2E', 50),
  ('animals',           'Animals',           'পশুপাখি',               '#FFD166', 60),
  ('friendship',        'Friendship',        'বন্ধুত্ব',              '#FF6B6B', 70),
  ('educational',       'Educational',       'শিক্ষামূলক',            '#06D6A0', 80),
  ('fairy-tales',       'Fairy Tales',       'রূপকথা',                '#FFD166', 90)
on conflict (slug) do nothing;

-- Any other category already typed on a book (so the /books filters never lose one). A name that is already
-- in the table, in any letter case, is skipped. Slugs for non-Latin names fall back to a short hash.
insert into public.categories (slug, name, color, sort_order)
select coalesce(nullif(trim(both '-' from lower(regexp_replace(d.name, '[^a-zA-Z0-9]+', '-', 'g'))), ''), 'category-' || substr(md5(d.name), 1, 8)),
       d.name, '#9CA3AF', 100 + row_number() over (order by d.name)
from (select distinct trim(category) as name from public.books where nullif(trim(category), '') is not null) d
where not exists (select 1 from public.categories c where lower(c.name) = lower(d.name))
on conflict (slug) do nothing;

commit;

-- ============================================================================================================
-- Verification (optional): remove the leading "-- " from the block below and run it on its own.
-- Expect: every "table" row true, books_total = books_free_active, bad_books = 0, access_free_book = true.
-- ============================================================================================================
-- select
--   (select bool_and(to_regclass('public.' || t) is not null)
--      from unnest(array['categories','collections','collection_books','bundles','bundle_books','orders']) as t) as all_tables_exist,
--   (select count(*) from public.books)                                              as books_total,
--   (select count(*) from public.books where is_free and status = 'active')          as books_free_active,
--   (select count(*) from public.books where status not in ('draft','active','archived') or price_usd_cents < 0) as bad_books,
--   (select count(*) from public.categories)                                         as categories,
--   (select count(*) from public.books b where not exists
--      (select 1 from public.categories c where lower(c.name) = lower(trim(b.category)))) as books_without_category_row,
--   (select count(*) from pg_policies where schemaname = 'public'
--      and tablename in ('categories','collections','collection_books','bundles','bundle_books','orders')) as policies,
--   public.has_book_access(null, (select id from public.books where is_free order by id limit 1)) as access_free_book;
__SN_EOF__
mkdir -p "lib"
cat > "lib/book-model.js" <<'__SN_EOF__'
import { PLACEHOLDER_COVER, normalizeTemplate } from "@/lib/constants";

// books.status values. Run supabase/migrations/add_book_crud_fields.sql to store them; without it every book is "published".
export const BOOK_STATUSES = ["published", "draft", "archived"];
export const STATUS_LABELS = { published: "Active", draft: "Draft", archived: "Archived" };
// The database may store "active" (phase1_backend_schema.sql); the UI calls the same state "published".
export const normalizeStatus = (s) => (s === "active" ? "published" : BOOK_STATUSES.includes(s) ? s : "published");

// Turns a database row into the shape the UI components use. Safe on the server and in the browser.
export function toBook(row) {
  const pages = [...(row.book_pages ?? [])]
    .sort((a, b) => (a.page_number ?? 0) - (b.page_number ?? 0))
    .map((p) => ({ text: p.text ?? "", illustration: p.illustration_url, secondary: p.secondary_illustration_url ?? null }));
  return {
    id: row.id,
    title: row.title,
    titleBn: row.title_bn ?? "",
    author: row.author,
    category: row.category,
    ageLevel: row.age_level,
    description: row.description ?? "",
    descriptionBn: row.description_bn ?? "",
    image: row.cover_url || PLACEHOLDER_COVER,
    coverUrl: row.cover_url,
    rating: row.rating,
    featured: row.featured,
    template: normalizeTemplate(row.template),
    status: normalizeStatus(row.status),
    collections: Array.isArray(row.collections) ? row.collections.filter((c) => typeof c === "string" && c.trim()) : [],
    createdAt: row.created_at ?? null,
    // Pricing columns come from supabase/migrations/add_book_pricing.sql. Without them every book is free.
    isFree: row.is_free ?? true,
    priceUsd: Number(row.price_usd ?? 0),
    priceBdt: Number(row.price_bdt ?? 0),
    previewPages: row.preview_pages ?? 2,
    pageCount: (row.book_pages ?? []).length,
    pages,
  };
}
__SN_EOF__
mkdir -p "app"
cat > "app/sitemap.js" <<'__SN_EOF__'
import { createClient } from "@supabase/supabase-js";
import { SITE_URL } from "@/lib/site";
import { supabaseKey, supabaseUrl } from "@/lib/supabase/config";

// Regenerate at most once an hour.
export const revalidate = 3600;

const staticPaths = ["/", "/books", "/about", "/donate"];

export default async function sitemap() {
  const entries = staticPaths.map((path) => ({
    url: `${SITE_URL}${path}`,
    changeFrequency: path === "/" || path === "/books" ? "daily" : "monthly",
    priority: path === "/" ? 1 : path === "/books" ? 0.9 : 0.5,
  }));

  if (!supabaseUrl || !supabaseKey) return entries;

  // A plain anon client (no cookies) so this route can be cached. The books table is publicly readable.
  const supabase = createClient(supabaseUrl, supabaseKey, { auth: { persistSession: false, autoRefreshToken: false } });
  // Draft and archived books stay out of the sitemap. Before the status column exists, fall back to listing every book.
  let { data, error } = await supabase.from("books").select("id, created_at, status").order("created_at", { ascending: false });
  if (error) ({ data, error } = await supabase.from("books").select("id, created_at").order("created_at", { ascending: false }));
  if (error) {
    console.error("sitemap: could not load books:", error.message);
    return entries;
  }

  return [
    ...entries,
    ...data.filter((b) => !b.status || b.status === "published" || b.status === "active").map((b) => ({
      url: `${SITE_URL}/books/${b.id}`,
      lastModified: b.created_at ? new Date(b.created_at) : undefined,
      changeFrequency: "weekly",
      priority: 0.8,
    })),
  ];
}
__SN_EOF__
echo "Now run supabase/migrations/phase1_backend_schema.sql in the Supabase SQL Editor"
