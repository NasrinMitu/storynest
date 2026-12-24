-- StoryNest: optional columns for /admin/books (status, Bengali text, collections, pricing).
-- Run once in the Supabase SQL editor. It is safe to run again, and it includes everything in add_book_pricing.sql.
-- Until it is run the app still works: every book counts as "published", and status, Bengali text, collections and
-- prices typed in /admin are only remembered in the admin's own browser (drafts are NOT hidden from the public site).

alter table public.books
  add column if not exists status         text          not null default 'published',
  add column if not exists title_bn       text,
  add column if not exists description_bn text,
  add column if not exists collections    text[]        not null default '{}',
  add column if not exists is_free        boolean       not null default true,
  add column if not exists price_usd      numeric(8, 2) not null default 0 check (price_usd >= 0),
  add column if not exists price_bdt      integer       not null default 0 check (price_bdt >= 0),
  add column if not exists preview_pages  integer       not null default 2 check (preview_pages >= 0);

alter table public.books drop constraint if exists books_status_check;
alter table public.books
  add constraint books_status_check check (status in ('published', 'draft', 'archived'));

create index if not exists books_status_idx on public.books (status);

-- save_book now also stores status, Bengali text, collections and pricing
-- (replaces the versions from add_book_templates.sql and add_book_pricing.sql).
create or replace function public.save_book(p_book jsonb, p_pages jsonb)
returns bigint
language plpgsql
security invoker
set search_path = public
as $$
declare
  v_id          bigint;
  v_template    text    := coalesce(nullif(p_book ->> 'template', ''), 'split');
  v_status      text    := case when p_book ->> 'status' in ('published', 'draft', 'archived') then p_book ->> 'status' else 'published' end;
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

-- OPTIONAL hardening (commented out so nothing changes unless you want it):
-- the app already hides drafts and archived books from the public site, but the table is still readable through the
-- API by anyone. To hide them there too, replace the public read policies with these. Requires public.is_admin()
-- from schema.sql.
--
-- drop policy if exists "books public read" on public.books;
-- create policy "books public read" on public.books for select using (status = 'published' or public.is_admin());
-- drop policy if exists "pages public read" on public.book_pages;
-- create policy "pages public read" on public.book_pages for select using (
--   exists (select 1 from public.books b where b.id = book_id and (b.status = 'published' or public.is_admin()))
-- );
