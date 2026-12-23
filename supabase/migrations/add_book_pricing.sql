-- StoryNest: optional pricing columns for books. Run once in the Supabase SQL editor.
-- Until this is run the app still works: every book is free, and prices typed in /admin are only remembered in the admin's browser.

alter table public.books
  add column if not exists is_free       boolean       not null default true,
  add column if not exists price_usd     numeric(8, 2) not null default 0 check (price_usd >= 0),
  add column if not exists price_bdt     integer       not null default 0 check (price_bdt >= 0),
  add column if not exists preview_pages integer       not null default 2 check (preview_pages >= 0);

-- save_book now also stores the pricing fields (replaces the version from add_book_templates.sql).
create or replace function public.save_book(p_book jsonb, p_pages jsonb)
returns bigint
language plpgsql
security invoker
set search_path = public
as $$
declare
  v_id       bigint;
  v_template text    := coalesce(nullif(p_book ->> 'template', ''), 'split');
  v_free     boolean := coalesce((p_book ->> 'is_free')::boolean, true);
  v_usd      numeric := coalesce((p_book ->> 'price_usd')::numeric, 0);
  v_bdt      integer := coalesce((p_book ->> 'price_bdt')::numeric, 0)::integer;
  v_preview  integer := greatest(coalesce((p_book ->> 'preview_pages')::int, 2), 0);
begin
  if nullif(p_book ->> 'id', '') is not null then
    update public.books set
      title         = p_book ->> 'title',
      author        = p_book ->> 'author',
      category      = p_book ->> 'category',
      age_level     = coalesce((p_book ->> 'age_level')::int, 3),
      description   = p_book ->> 'description',
      cover_url     = p_book ->> 'cover_url',
      featured      = coalesce((p_book ->> 'featured')::boolean, false),
      template      = v_template,
      is_free       = v_free,
      price_usd     = v_usd,
      price_bdt     = v_bdt,
      preview_pages = v_preview
    where id = (p_book ->> 'id')::bigint
    returning id into v_id;
    if v_id is null then
      raise exception 'Book not found, or you are not allowed to edit it';
    end if;
  else
    insert into public.books (title, author, category, age_level, description, cover_url, featured, template, is_free, price_usd, price_bdt, preview_pages)
    values (
      p_book ->> 'title', p_book ->> 'author', p_book ->> 'category',
      coalesce((p_book ->> 'age_level')::int, 3), p_book ->> 'description',
      p_book ->> 'cover_url', coalesce((p_book ->> 'featured')::boolean, false), v_template,
      v_free, v_usd, v_bdt, v_preview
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
