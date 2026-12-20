-- StoryNest: book layout templates.
-- Run this once in Supabase > SQL Editor (it is safe to run again).
-- Existing books become 'split' (Storybook Split), so nothing changes for them.
--   split        = Storybook Split: text left, illustration right
--   double_image = Open Spread:     two illustrated pages side by side (text baked into the art)
--   full_image   = Cinema Spread:   one full-screen illustration per page (text baked into the art)

alter table public.books
  add column if not exists template text not null default 'split';

alter table public.books drop constraint if exists books_template_check;
alter table public.books
  add constraint books_template_check check (template in ('split', 'double_image', 'full_image'));

-- Right-hand image of an Open Spread (unused by the other templates).
alter table public.book_pages
  add column if not exists secondary_illustration_url text;

-- Text is optional for templates where the words are part of the artwork.
-- (An empty string was already allowed; this also allows NULL.)
alter table public.book_pages alter column text drop not null;

-- save_book now also stores the template and the secondary image.
create or replace function public.save_book(p_book jsonb, p_pages jsonb)
returns bigint
language plpgsql
security invoker
set search_path = public
as $$
declare
  v_id       bigint;
  v_template text := coalesce(nullif(p_book ->> 'template', ''), 'split');
begin
  if nullif(p_book ->> 'id', '') is not null then
    update public.books set
      title       = p_book ->> 'title',
      author      = p_book ->> 'author',
      category    = p_book ->> 'category',
      age_level   = coalesce((p_book ->> 'age_level')::int, 3),
      description = p_book ->> 'description',
      cover_url   = p_book ->> 'cover_url',
      featured    = coalesce((p_book ->> 'featured')::boolean, false),
      template    = v_template
    where id = (p_book ->> 'id')::bigint
    returning id into v_id;
    if v_id is null then
      raise exception 'Book not found, or you are not allowed to edit it';
    end if;
  else
    insert into public.books (title, author, category, age_level, description, cover_url, featured, template)
    values (
      p_book ->> 'title', p_book ->> 'author', p_book ->> 'category',
      coalesce((p_book ->> 'age_level')::int, 3), p_book ->> 'description',
      p_book ->> 'cover_url', coalesce((p_book ->> 'featured')::boolean, false), v_template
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
