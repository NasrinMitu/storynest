#!/usr/bin/env bash
# Run from the ROOT of your storynest repo:  bash apply-supabase-changes.sh
# Writes/overwrites the files below, deletes data/booksData.js, installs the Supabase packages.
set -e
[ -f package.json ] && [ -d app ] || { echo "Run this from your storynest project root."; exit 1; }

mkdir -p "$(dirname 'proxy.js')"
cat > 'proxy.js' <<'SN_EOF_0'
// Next.js 16 renamed "middleware" to "proxy"; this is the same thing (it was middleware.js in Next 15).
import { NextResponse } from "next/server";
import { isAdminUser } from "@/lib/admin";
import { updateSession } from "@/lib/supabase/proxy";

export async function proxy(request) {
  const { response, user } = await updateSession(request);
  const { pathname, search } = request.nextUrl;

  if ((pathname === "/admin" || pathname.startsWith("/admin/")) && !isAdminUser(user)) {
    const url = request.nextUrl.clone();
    url.pathname = "/sign-in";
    url.search = `?next=${encodeURIComponent(pathname + search)}`;
    const redirect = NextResponse.redirect(url);
    response.cookies.getAll().forEach((c) => redirect.cookies.set(c));
    return redirect;
  }
  return response;
}

export const config = {
  matcher: ["/((?!_next/static|_next/image|favicon.ico|images/|.*\\.(?:svg|png|jpg|jpeg|gif|webp|ico)$).*)"],
};
SN_EOF_0
mkdir -p "$(dirname 'lib/admin.js')"
cat > 'lib/admin.js' <<'SN_EOF_1'
// Fails closed: with no ADMIN_EMAIL set, nobody is an admin.
export function isAdminUser(user) {
  const admin = process.env.ADMIN_EMAIL?.trim().toLowerCase();
  return Boolean(admin && user?.email && user.email.toLowerCase() === admin);
}
SN_EOF_1
mkdir -p "$(dirname 'lib/books.js')"
cat > 'lib/books.js' <<'SN_EOF_2'
import { createClient } from "@/lib/supabase/server";
import { isSupabaseConfigured } from "@/lib/supabase/config";
import { PLACEHOLDER_COVER } from "@/lib/constants";

// Turns a database row into the shape the UI components use.
function toBook(row) {
  const pages = [...(row.book_pages ?? [])]
    .sort((a, b) => a.page_number - b.page_number)
    .map((p) => ({ text: p.text, illustration: p.illustration_url }));
  return {
    id: row.id,
    title: row.title,
    author: row.author,
    category: row.category,
    ageLevel: row.age_level,
    description: row.description ?? "",
    image: row.cover_url || PLACEHOLDER_COVER,
    coverUrl: row.cover_url,
    rating: row.rating,
    featured: row.featured,
    pages,
  };
}

const empty = { books: [], error: isSupabaseConfigured ? null : "Supabase isn't configured yet. Add your keys to .env.local." };

export async function getBooks({ q = "", category = "", age = "" } = {}) {
  if (!isSupabaseConfigured) return empty;
  const supabase = await createClient();
  let query = supabase.from("books").select("*").order("created_at", { ascending: false });

  if (category) query = query.eq("category", category);
  const ageNum = Number(age);
  if (Number.isInteger(ageNum) && ageNum >= 1 && ageNum <= 5) query = query.eq("age_level", ageNum);
  // Strip characters that have meaning inside a PostgREST filter, then match several columns.
  const term = q.replace(/[,()%*\\]/g, " ").trim();
  if (term) {
    query = query.or(["title", "author", "category", "description"].map((c) => `${c}.ilike.%${term}%`).join(","));
  }

  const { data, error } = await query;
  if (error) return { books: [], error: error.message };
  return { books: data.map(toBook), error: null };
}

export async function getFeaturedBooks() {
  if (!isSupabaseConfigured) return empty;
  const supabase = await createClient();
  const { data, error } = await supabase
    .from("books")
    .select("*")
    .eq("featured", true)
    .order("created_at", { ascending: false });
  if (error) return { books: [], error: error.message };
  return { books: data.map(toBook), error: null };
}

// Returns the book with its pages, or null when the id is invalid or missing.
export async function getBookWithPages(id) {
  if (!isSupabaseConfigured || !/^\d+$/.test(String(id))) return null;
  const supabase = await createClient();
  const { data } = await supabase.from("books").select("*, book_pages(*)").eq("id", id).maybeSingle();
  return data ? toBook(data) : null;
}
SN_EOF_2
mkdir -p "$(dirname 'lib/constants.js')"
cat > 'lib/constants.js' <<'SN_EOF_3'
export const CATEGORIES = [
  "Adventure",
  "Mystery",
  "Science Fiction",
  "Fantasy",
  "Nighttime Stories",
  "Animals",
  "Friendship",
  "Educational",
  "Fairy Tales",
];

export const AGE_LEVELS = {
  1: { name: "Toddler Stories", ages: "1-3" },
  2: { name: "Preschool Stories", ages: "3-5" },
  3: { name: "Early Readers", ages: "6-8" },
  4: { name: "Middle Grade", ages: "9-11" },
  5: { name: "Early Teen", ages: "12-14" },
};

export const PLACEHOLDER_COVER = "/images/BirdCharacter.png";
SN_EOF_3
mkdir -p "$(dirname 'lib/media.js')"
cat > 'lib/media.js' <<'SN_EOF_4'
import { MEDIA_BUCKET } from "@/lib/supabase/config";

// Storage path inside the bucket for one of our public URLs, or null for anything else
// (for example the starter images in /public/images).
export function mediaPathFromUrl(url) {
  const marker = `/storage/v1/object/public/${MEDIA_BUCKET}/`;
  const i = url ? url.indexOf(marker) : -1;
  return i === -1 ? null : decodeURIComponent(url.slice(i + marker.length).split("?")[0]);
}
SN_EOF_4
mkdir -p "$(dirname 'lib/splitStory.js')"
cat > 'lib/splitStory.js' <<'SN_EOF_5'
// Splits a pasted story into page-sized chunks.
//   mode "blank":  one or more blank lines separate pages
//   mode "dashes": a line containing only --- separates pages
export function splitStory(text, mode = "blank") {
  const t = String(text).replace(/\r\n?/g, "\n").trim();
  const parts = mode === "dashes" ? t.split(/^[ \t]*---[ \t]*$/m) : t.split(/\n[ \t]*\n/);
  return parts.map((s) => s.trim()).filter(Boolean);
}
SN_EOF_5
mkdir -p "$(dirname 'lib/supabase/config.js')"
cat > 'lib/supabase/config.js' <<'SN_EOF_6'
export const supabaseUrl = process.env.NEXT_PUBLIC_SUPABASE_URL;
export const supabaseKey = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY;
export const isSupabaseConfigured = Boolean(supabaseUrl && supabaseKey);
export const MEDIA_BUCKET = "storynest-media";
SN_EOF_6
mkdir -p "$(dirname 'lib/supabase/client.js')"
cat > 'lib/supabase/client.js' <<'SN_EOF_7'
import { createBrowserClient } from "@supabase/ssr";
import { supabaseKey, supabaseUrl } from "./config";

export function createClient() {
  return createBrowserClient(supabaseUrl, supabaseKey);
}
SN_EOF_7
mkdir -p "$(dirname 'lib/supabase/server.js')"
cat > 'lib/supabase/server.js' <<'SN_EOF_8'
import { createServerClient } from "@supabase/ssr";
import { cookies } from "next/headers";
import { supabaseKey, supabaseUrl } from "./config";

export async function createClient() {
  const cookieStore = await cookies();
  return createServerClient(supabaseUrl, supabaseKey, {
    cookies: {
      getAll: () => cookieStore.getAll(),
      setAll(cookiesToSet) {
        try {
          cookiesToSet.forEach(({ name, value, options }) => cookieStore.set(name, value, options));
        } catch {
          // Called from a Server Component, which cannot set cookies. The proxy refreshes the session instead.
        }
      },
    },
  });
}
SN_EOF_8
mkdir -p "$(dirname 'lib/supabase/proxy.js')"
cat > 'lib/supabase/proxy.js' <<'SN_EOF_9'
import { createServerClient } from "@supabase/ssr";
import { NextResponse } from "next/server";
import { supabaseKey, supabaseUrl, isSupabaseConfigured } from "./config";

// Refreshes the auth cookie on each request and returns the signed-in user (or null).
export async function updateSession(request) {
  let response = NextResponse.next({ request });
  if (!isSupabaseConfigured) return { response, user: null };

  const supabase = createServerClient(supabaseUrl, supabaseKey, {
    cookies: {
      getAll: () => request.cookies.getAll(),
      setAll(cookiesToSet) {
        cookiesToSet.forEach(({ name, value }) => request.cookies.set(name, value));
        response = NextResponse.next({ request });
        cookiesToSet.forEach(({ name, value, options }) => response.cookies.set(name, value, options));
      },
    },
  });

  const { data } = await supabase.auth.getUser();
  return { response, user: data?.user ?? null };
}
SN_EOF_9
mkdir -p "$(dirname 'supabase/schema.sql')"
cat > 'supabase/schema.sql' <<'SN_EOF_10'
-- StoryNest: run this whole file once in Supabase > SQL Editor.
-- BEFORE RUNNING: replace admin@example.com below with the same address you put in ADMIN_EMAIL.
-- It is safe to run again (it drops and recreates the policies and functions).

-- ---------- Admin check ----------
create or replace function public.is_admin()
returns boolean
language sql
stable
as $$
  select lower(coalesce(auth.jwt() ->> 'email', '')) = lower('admin@example.com');
$$;

-- ---------- Tables ----------
create table if not exists public.books (
  id          bigint generated by default as identity primary key,
  title       text not null,
  author      text not null,
  category    text not null,
  age_level   integer not null default 3 check (age_level between 1 and 5),
  description text,
  cover_url   text,
  rating      numeric default 4.8,
  featured    boolean not null default false,
  created_at  timestamptz not null default now()
);

create table if not exists public.book_pages (
  id               bigint generated by default as identity primary key,
  book_id          bigint not null references public.books(id) on delete cascade,
  page_number      integer not null,
  text             text not null,
  illustration_url text not null,
  created_at       timestamptz not null default now(),
  unique (book_id, page_number)
);

create index if not exists book_pages_book_order_idx on public.book_pages (book_id, page_number);

-- ---------- Row-Level Security ----------
alter table public.books      enable row level security;
alter table public.book_pages enable row level security;

drop policy if exists "books public read"   on public.books;
drop policy if exists "books admin insert"  on public.books;
drop policy if exists "books admin update"  on public.books;
drop policy if exists "books admin delete"  on public.books;
create policy "books public read"  on public.books for select using (true);
create policy "books admin insert" on public.books for insert to authenticated with check (public.is_admin());
create policy "books admin update" on public.books for update to authenticated using (public.is_admin()) with check (public.is_admin());
create policy "books admin delete" on public.books for delete to authenticated using (public.is_admin());

drop policy if exists "pages public read"   on public.book_pages;
drop policy if exists "pages admin insert"  on public.book_pages;
drop policy if exists "pages admin update"  on public.book_pages;
drop policy if exists "pages admin delete"  on public.book_pages;
create policy "pages public read"  on public.book_pages for select using (true);
create policy "pages admin insert" on public.book_pages for insert to authenticated with check (public.is_admin());
create policy "pages admin update" on public.book_pages for update to authenticated using (public.is_admin()) with check (public.is_admin());
create policy "pages admin delete" on public.book_pages for delete to authenticated using (public.is_admin());

-- ---------- Storage bucket (public, images only, 10 MB each) ----------
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('storynest-media', 'storynest-media', true, 10485760, array['image/png','image/jpeg','image/webp','image/gif','image/avif'])
on conflict (id) do update
  set public = true, file_size_limit = excluded.file_size_limit, allowed_mime_types = excluded.allowed_mime_types;

drop policy if exists "media public read"   on storage.objects;
drop policy if exists "media admin insert"  on storage.objects;
drop policy if exists "media admin update"  on storage.objects;
drop policy if exists "media admin delete"  on storage.objects;
create policy "media public read"  on storage.objects for select using (bucket_id = 'storynest-media');
create policy "media admin insert" on storage.objects for insert to authenticated with check (bucket_id = 'storynest-media' and public.is_admin());
create policy "media admin update" on storage.objects for update to authenticated using (bucket_id = 'storynest-media' and public.is_admin()) with check (bucket_id = 'storynest-media' and public.is_admin());
create policy "media admin delete" on storage.objects for delete to authenticated using (bucket_id = 'storynest-media' and public.is_admin());

-- ---------- Save a book and all its pages in ONE transaction ----------
-- Runs with the caller's rights, so the RLS policies above still decide who may save.
create or replace function public.save_book(p_book jsonb, p_pages jsonb)
returns bigint
language plpgsql
security invoker
set search_path = public
as $$
declare
  v_id bigint;
begin
  if nullif(p_book ->> 'id', '') is not null then
    update public.books set
      title       = p_book ->> 'title',
      author      = p_book ->> 'author',
      category    = p_book ->> 'category',
      age_level   = coalesce((p_book ->> 'age_level')::int, 3),
      description = p_book ->> 'description',
      cover_url   = p_book ->> 'cover_url',
      featured    = coalesce((p_book ->> 'featured')::boolean, false)
    where id = (p_book ->> 'id')::bigint
    returning id into v_id;
    if v_id is null then
      raise exception 'Book not found, or you are not allowed to edit it';
    end if;
  else
    insert into public.books (title, author, category, age_level, description, cover_url, featured)
    values (
      p_book ->> 'title', p_book ->> 'author', p_book ->> 'category',
      coalesce((p_book ->> 'age_level')::int, 3), p_book ->> 'description',
      p_book ->> 'cover_url', coalesce((p_book ->> 'featured')::boolean, false)
    )
    returning id into v_id;
  end if;

  delete from public.book_pages where book_id = v_id;

  insert into public.book_pages (book_id, page_number, text, illustration_url)
  select v_id, (t.ord)::int, t.elem ->> 'text', t.elem ->> 'illustration_url'
  from jsonb_array_elements(coalesce(p_pages, '[]'::jsonb)) with ordinality as t(elem, ord);

  return v_id;
end;
$$;

revoke all on function public.save_book(jsonb, jsonb) from public, anon;
grant execute on function public.save_book(jsonb, jsonb) to authenticated;
SN_EOF_10
mkdir -p "$(dirname 'supabase/seed.sql')"
cat > 'supabase/seed.sql' <<'SN_EOF_11'
-- Optional: loads the 16 starter books (covers/pages point at /images/*.png in public/).
-- Run after schema.sql. Run it ONCE (running it twice creates duplicates). Skip it to start empty.
begin;
with b as (insert into public.books (title, author, category, age_level, description, cover_url, featured) values ($q$The Magical Treehouse$q$, $q$Emma Bright$q$, $q$Adventure$q$, 3, $q$A hidden treehouse opens its door to a new adventure every time the leaves rustle.$q$, $q$/images/book1.png$q$, true) returning id)
insert into public.book_pages (book_id, page_number, text, illustration_url)
select b.id, v.n, v.t, v.i from b, (values
  (1, $q$Mia found the ladder on a windy Tuesday, tucked behind the oldest oak in the garden.$q$, $q$/images/book1.png$q$),
  (2, $q$At the top was a little round door. It creaked open before she could even knock.$q$, $q$/images/book1.png$q$),
  (3, $q$Inside, every window showed a different land: snowy hills, sunny seas, and a sky full of kites.$q$, $q$/images/book1.png$q$),
  (4, $q$Mia chose the kites. “I'll be home for supper,” she promised, and stepped through.$q$, $q$/images/book1.png$q$)
) as v(n, t, i);
with b as (insert into public.books (title, author, category, age_level, description, cover_url, featured) values ($q$Whispering Woods Mystery$q$, $q$Oliver Green$q$, $q$Mystery$q$, 4, $q$Someone in the woods is whispering after dark, and Theo means to find out who.$q$, $q$/images/book1.png$q$, true) returning id)
insert into public.book_pages (book_id, page_number, text, illustration_url)
select b.id, v.n, v.t, v.i from b, (values
  (1, $q$Every evening, the trees behind Theo's house seemed to whisper his name.$q$, $q$/images/book1.png$q$),
  (2, $q$He packed a torch, a notebook and two oat biscuits, and followed the sound.$q$, $q$/images/book1.png$q$),
  (3, $q$Under a mossy stump he found a family of hedgehogs, chattering away about bedtime.$q$, $q$/images/book1.png$q$),
  (4, $q$Theo wrote “Case closed” in his notebook and left them one of the biscuits.$q$, $q$/images/book1.png$q$)
) as v(n, t, i);
with b as (insert into public.books (title, author, category, age_level, description, cover_url, featured) values ($q$Journey to the Starfish Planet$q$, $q$Nora Blue$q$, $q$Science Fiction$q$, 4, $q$A cardboard rocket carries two friends to a planet where the stars live in the sea.$q$, $q$/images/book3.png$q$, true) returning id)
insert into public.book_pages (book_id, page_number, text, illustration_url)
select b.id, v.n, v.t, v.i from b, (values
  (1, $q$Ravi and Zuzu built a rocket from three boxes and a great deal of tape.$q$, $q$/images/book3.png$q$),
  (2, $q$Three, two, one! They zoomed past the moon and splashed down on a bright orange planet.$q$, $q$/images/book3.png$q$),
  (3, $q$Starfish as big as sofas waved hello and offered them a ride across the glowing sea.$q$, $q$/images/book3.png$q$),
  (4, $q$When it was time to go, one tiny starfish gave Zuzu a shell that still hums at night.$q$, $q$/images/book3.png$q$)
) as v(n, t, i);
with b as (insert into public.books (title, author, category, age_level, description, cover_url, featured) values ($q$The Grumpy Dragon's Gold$q$, $q$Henry Flame$q$, $q$Fantasy$q$, 3, $q$A dragon who will not share discovers something shinier than gold.$q$, $q$/images/book4.png$q$, true) returning id)
insert into public.book_pages (book_id, page_number, text, illustration_url)
select b.id, v.n, v.t, v.i from b, (values
  (1, $q$Grumbold the dragon sat on his gold and growled at anyone who came near.$q$, $q$/images/book4.png$q$),
  (2, $q$One rainy day, a small girl named Pip asked if she could shelter in his cave.$q$, $q$/images/book4.png$q$),
  (3, $q$She told jokes until Grumbold snorted smoke rings from laughing.$q$, $q$/images/book4.png$q$),
  (4, $q$That night he gave her a coin. A friend, he decided, was worth far more than a pile.$q$, $q$/images/book4.png$q$)
) as v(n, t, i);
with b as (insert into public.books (title, author, category, age_level, description, cover_url, featured) values ($q$The Cloud Napper's Secret$q$, $q$Luna Ray$q$, $q$Fantasy$q$, 3, $q$Who naps on the clouds, and what happens when the sky needs to wake them?$q$, $q$/images/book5.png$q$, true) returning id)
insert into public.book_pages (book_id, page_number, text, illustration_url)
select b.id, v.n, v.t, v.i from b, (values
  (1, $q$High above the village lived Nim, who napped on the softest cloud in the sky.$q$, $q$/images/book5.png$q$),
  (2, $q$Nim had a secret: whenever Nim dreamed, the cloud took the shape of the dream.$q$, $q$/images/book5.png$q$),
  (3, $q$Children below saw rabbits, teapots and whales drifting slowly by.$q$, $q$/images/book5.png$q$),
  (4, $q$So if you spot a sleepy-looking cloud, whisper. Someone is making it just for you.$q$, $q$/images/book5.png$q$)
) as v(n, t, i);
with b as (insert into public.books (title, author, category, age_level, description, cover_url, featured) values ($q$Adventures of Pip the Squirrel$q$, $q$Luna Ray$q$, $q$Fantasy$q$, 3, $q$Pip has lost every single acorn, and winter is on the way.$q$, $q$/images/book6.png$q$, true) returning id)
insert into public.book_pages (book_id, page_number, text, illustration_url)
select b.id, v.n, v.t, v.i from b, (values
  (1, $q$Pip buried forty acorns and forgot where he put every one of them.$q$, $q$/images/book6.png$q$),
  (2, $q$He searched the pond, the hedge and the badger's front step.$q$, $q$/images/book6.png$q$),
  (3, $q$In spring, forty tiny oak shoots popped up across the meadow.$q$, $q$/images/book6.png$q$),
  (4, $q$“I didn't lose them,” said Pip proudly. “I planted a forest.”$q$, $q$/images/book6.png$q$)
) as v(n, t, i);
with b as (insert into public.books (title, author, category, age_level, description, cover_url, featured) values ($q$Princess Luna and the Moonstone$q$, $q$Luna Ray$q$, $q$Fantasy$q$, 3, $q$When the moon goes dim, a brave princess sets out to restore its glow.$q$, $q$/images/book7.png$q$, true) returning id)
insert into public.book_pages (book_id, page_number, text, illustration_url)
select b.id, v.n, v.t, v.i from b, (values
  (1, $q$One night the moon shone so faintly that the owls bumped into trees.$q$, $q$/images/book7.png$q$),
  (2, $q$Princess Luna took the silver moonstone and climbed the tallest tower in the kingdom.$q$, $q$/images/book7.png$q$),
  (3, $q$She held it high and sang the song her grandmother had taught her.$q$, $q$/images/book7.png$q$),
  (4, $q$The moon blinked, brightened and smiled, and the owls flew safely home.$q$, $q$/images/book7.png$q$)
) as v(n, t, i);
with b as (insert into public.books (title, author, category, age_level, description, cover_url, featured) values ($q$Barnaby's Big Day Out$q$, $q$Luna Ray$q$, $q$Fantasy$q$, 3, $q$A very small bear takes a very big trip into town.$q$, $q$/images/book8.png$q$, true) returning id)
insert into public.book_pages (book_id, page_number, text, illustration_url)
select b.id, v.n, v.t, v.i from b, (values
  (1, $q$Barnaby the bear had never been farther than the end of his own path.$q$, $q$/images/book8.png$q$),
  (2, $q$Today he put on his red scarf and caught the yellow bus all the way to town.$q$, $q$/images/book8.png$q$),
  (3, $q$He saw a fountain, a bakery and a dog wearing boots.$q$, $q$/images/book8.png$q$),
  (4, $q$It was the best day ever, and the best part was coming home to tell Mum.$q$, $q$/images/book8.png$q$)
) as v(n, t, i);
with b as (insert into public.books (title, author, category, age_level, description, cover_url, featured) values ($q$Goodnight, Little Lantern$q$, $q$Mira Vale$q$, $q$Nighttime Stories$q$, 2, $q$A lantern bids goodnight to the whole garden before dimming its own light.$q$, $q$/images/book9.png$q$, false) returning id)
insert into public.book_pages (book_id, page_number, text, illustration_url)
select b.id, v.n, v.t, v.i from b, (values
  (1, $q$The little lantern woke as the sun went down behind the gate.$q$, $q$/images/book9.png$q$),
  (2, $q$“Goodnight, roses. Goodnight, snails. Goodnight, watering can.”$q$, $q$/images/book9.png$q$),
  (3, $q$When every corner was tucked in, the lantern yawned and glowed soft and low.$q$, $q$/images/book9.png$q$)
) as v(n, t, i);
with b as (insert into public.books (title, author, category, age_level, description, cover_url, featured) values ($q$The Moon Who Couldn't Sleep$q$, $q$Jonah Reed$q$, $q$Nighttime Stories$q$, 2, $q$The moon tries everything to fall asleep, until a child offers a lullaby.$q$, $q$/images/book10.png$q$, false) returning id)
insert into public.book_pages (book_id, page_number, text, illustration_url)
select b.id, v.n, v.t, v.i from b, (values
  (1, $q$The moon tossed and turned on a pillow of clouds.$q$, $q$/images/book10.png$q$),
  (2, $q$He counted stars, but lost his place somewhere after a hundred.$q$, $q$/images/book10.png$q$),
  (3, $q$Then a little girl hummed from her window, and the moon closed one eye, then the other.$q$, $q$/images/book10.png$q$)
) as v(n, t, i);
with b as (insert into public.books (title, author, category, age_level, description, cover_url, featured) values ($q$Teddy's Midnight Picnic$q$, $q$Clara Finch$q$, $q$Nighttime Stories$q$, 2, $q$Teddy bears tiptoe out for honey sandwiches under the stars.$q$, $q$/images/book11.png$q$, false) returning id)
insert into public.book_pages (book_id, page_number, text, illustration_url)
select b.id, v.n, v.t, v.i from b, (values
  (1, $q$When the clock struck twelve, Teddy slid quietly off the bed.$q$, $q$/images/book11.png$q$),
  (2, $q$His friends were waiting on the rug with honey sandwiches and thimbles of milk.$q$, $q$/images/book11.png$q$),
  (3, $q$They packed up every crumb before morning, so that nobody would ever know.$q$, $q$/images/book11.png$q$),
  (4, $q$Well, nearly every crumb.$q$, $q$/images/book11.png$q$)
) as v(n, t, i);
with b as (insert into public.books (title, author, category, age_level, description, cover_url, featured) values ($q$The Sleepy Lighthouse$q$, $q$Sam Harbor$q$, $q$Nighttime Stories$q$, 2, $q$An old lighthouse keeps watch until the last little boat is home.$q$, $q$/images/book12.png$q$, false) returning id)
insert into public.book_pages (book_id, page_number, text, illustration_url)
select b.id, v.n, v.t, v.i from b, (values
  (1, $q$The old lighthouse blinked over the dark water. One boat, two boats, three.$q$, $q$/images/book12.png$q$),
  (2, $q$But where was the little green boat? The lighthouse stretched its beam as far as it could.$q$, $q$/images/book12.png$q$),
  (3, $q$There it came, bobbing home. Now the harbour could sleep.$q$, $q$/images/book12.png$q$)
) as v(n, t, i);
with b as (insert into public.books (title, author, category, age_level, description, cover_url, featured) values ($q$Starlight Blanket$q$, $q$Ivy Moss$q$, $q$Nighttime Stories$q$, 2, $q$Grandma stitches a quilt with one star for every happy memory.$q$, $q$/images/book13.png$q$, false) returning id)
insert into public.book_pages (book_id, page_number, text, illustration_url)
select b.id, v.n, v.t, v.i from b, (values
  (1, $q$Grandma sewed by the window while the evening turned blue.$q$, $q$/images/book13.png$q$),
  (2, $q$“This star is for your first puddle,” she said. “This one is for your wobbly tooth.”$q$, $q$/images/book13.png$q$),
  (3, $q$Wrapped in all those stars, Ollie felt warm right down to his toes.$q$, $q$/images/book13.png$q$)
) as v(n, t, i);
with b as (insert into public.books (title, author, category, age_level, description, cover_url, featured) values ($q$Where Do Fireflies Go?$q$, $q$Theo Lark$q$, $q$Nighttime Stories$q$, 2, $q$Bela follows the last firefly to find out where the little lights rest.$q$, $q$/images/book14.png$q$, false) returning id)
insert into public.book_pages (book_id, page_number, text, illustration_url)
select b.id, v.n, v.t, v.i from b, (values
  (1, $q$One by one, the fireflies blinked out across the meadow.$q$, $q$/images/book14.png$q$),
  (2, $q$Bela followed the very last one to a bed of tall, feathery grass.$q$, $q$/images/book14.png$q$),
  (3, $q$There they all were, snoozing and softly glowing. Bela tiptoed back to her own bed.$q$, $q$/images/book14.png$q$)
) as v(n, t, i);
with b as (insert into public.books (title, author, category, age_level, description, cover_url, featured) values ($q$The Dreamtime Train$q$, $q$Ada Quill$q$, $q$Nighttime Stories$q$, 2, $q$All aboard for gentle stops at Pillow Hill and Blanket Bay.$q$, $q$/images/book15.png$q$, false) returning id)
insert into public.book_pages (book_id, page_number, text, illustration_url)
select b.id, v.n, v.t, v.i from b, (values
  (1, $q$Toot, toot! The Dreamtime Train pulled up right beside the bed.$q$, $q$/images/book15.png$q$),
  (2, $q$First stop, Pillow Hill, where the sheep were too sleepy to be counted.$q$, $q$/images/book15.png$q$),
  (3, $q$Next stop, Blanket Bay, where the waves whispered hush, hush, hush.$q$, $q$/images/book15.png$q$),
  (4, $q$Last stop: morning. See you there.$q$, $q$/images/book15.png$q$)
) as v(n, t, i);
with b as (insert into public.books (title, author, category, age_level, description, cover_url, featured) values ($q$Hush, Little Owl$q$, $q$Rosa Fern$q$, $q$Nighttime Stories$q$, 2, $q$A young owl learns that even night birds need quiet cuddles.$q$, $q$/images/book16.png$q$, false) returning id)
insert into public.book_pages (book_id, page_number, text, illustration_url)
select b.id, v.n, v.t, v.i from b, (values
  (1, $q$Little Owl wanted to hoot all night long.$q$, $q$/images/book16.png$q$),
  (2, $q$Mama Owl wrapped him in her wing and asked him to listen: wind, leaves, a faraway stream.$q$, $q$/images/book16.png$q$),
  (3, $q$He listened so carefully that he forgot to hoot, and drifted off to sleep.$q$, $q$/images/book16.png$q$)
) as v(n, t, i);
commit;
SN_EOF_11
mkdir -p "$(dirname '.env.local.example')"
cat > '.env.local.example' <<'SN_EOF_12'
# Copy to .env.local and fill in (Supabase > Project Settings > API).
NEXT_PUBLIC_SUPABASE_URL=https://YOUR-PROJECT.supabase.co
NEXT_PUBLIC_SUPABASE_ANON_KEY=your-anon-public-key
# The only account that may open /admin and change books. Must match schema.sql.
ADMIN_EMAIL=admin@example.com
SN_EOF_12
mkdir -p "$(dirname 'app/admin/layout.jsx')"
cat > 'app/admin/layout.jsx' <<'SN_EOF_13'
import { redirect } from "next/navigation";
import AdminNav from "@/components/admin/AdminNav";
import { isAdminUser } from "@/lib/admin";
import { isSupabaseConfigured } from "@/lib/supabase/config";
import { createClient } from "@/lib/supabase/server";

export const dynamic = "force-dynamic";
export const metadata = { title: { default: "Admin", template: "%s | StoryNest Admin" }, robots: { index: false } };

export default async function AdminLayout({ children }) {
  // The proxy already blocks non-admins; checking again here keeps /admin safe even if the proxy is misconfigured.
  let user = null;
  if (isSupabaseConfigured) {
    const supabase = await createClient();
    user = (await supabase.auth.getUser()).data.user;
  }
  if (!isAdminUser(user)) redirect("/sign-in?next=/admin");

  return (
    <div className="min-h-screen bg-primary-bg">
      <AdminNav />
      <div className="mx-auto max-w-6xl px-4 py-8">{children}</div>
    </div>
  );
}
SN_EOF_13
mkdir -p "$(dirname 'app/admin/page.jsx')"
cat > 'app/admin/page.jsx' <<'SN_EOF_14'
import Image from "next/image";
import Link from "next/link";
import DeleteBookButton from "@/components/admin/DeleteBookButton";
import { PLACEHOLDER_COVER, AGE_LEVELS } from "@/lib/constants";
import { createClient } from "@/lib/supabase/server";

export const metadata = { title: "Dashboard" };

export default async function AdminDashboard() {
  const supabase = await createClient();
  const { data: books, error } = await supabase
    .from("books")
    .select("*, book_pages(illustration_url)")
    .order("created_at", { ascending: false });

  return (
    <>
      <div className="mb-6 flex flex-wrap items-center justify-between gap-3">
        <h1 className="text-3xl font-bold">Books</h1>
        <Link href="/admin/books/new" className="rounded-full bg-primary-accent px-5 py-2.5 font-semibold text-white hover:bg-primary-accent-hover">
          + New Book
        </Link>
      </div>

      {error && <p role="alert" className="mb-4 rounded-xl bg-red-50 p-4 text-red-700">Couldn&apos;t load books: {error.message}</p>}

      {!error && books.length === 0 ? (
        <p className="rounded-2xl bg-white p-10 text-center shadow">No books yet. Click “+ New Book” to add your first story.</p>
      ) : (
        <div className="overflow-x-auto rounded-2xl bg-white shadow">
          <table className="w-full min-w-[44rem] text-left text-sm">
            <thead className="bg-secondary-accent/30 text-xs uppercase tracking-wide">
              <tr>
                {["Cover", "Title", "Author", "Category", "Age level", "Pages", "Featured", "Actions"].map((h) => (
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
                  <td className="px-4 py-3">{b.age_level} <span className="text-text-dark/60">({AGE_LEVELS[b.age_level]?.ages})</span></td>
                  <td className="px-4 py-3">{b.book_pages.length}</td>
                  <td className="px-4 py-3">
                    {b.featured && <span className="rounded-full bg-support-green/20 px-2.5 py-1 text-xs font-bold">Featured</span>}
                  </td>
                  <td className="px-4 py-3">
                    <span className="flex items-start gap-4">
                      <Link href={`/admin/books/${b.id}/edit`} className="font-semibold text-primary-accent hover:underline">Edit</Link>
                      <DeleteBookButton id={b.id} title={b.title} urls={[b.cover_url, ...b.book_pages.map((p) => p.illustration_url)].filter(Boolean)} />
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
SN_EOF_14
mkdir -p "$(dirname 'app/admin/books/new/page.jsx')"
cat > 'app/admin/books/new/page.jsx' <<'SN_EOF_15'
import BookBuilder from "@/components/admin/BookBuilder";

export const metadata = { title: "New book" };

export default function NewBookPage() {
  return <BookBuilder />;
}
SN_EOF_15
mkdir -p "$(dirname 'app/admin/books/[id]/edit/page.jsx')"
cat > 'app/admin/books/[id]/edit/page.jsx' <<'SN_EOF_16'
import { notFound } from "next/navigation";
import BookBuilder from "@/components/admin/BookBuilder";
import { getBookWithPages } from "@/lib/books";

export const metadata = { title: "Edit book" };

export default async function EditBookPage({ params }) {
  const { id } = await params;
  const book = await getBookWithPages(id);
  if (!book) notFound();
  return <BookBuilder key={book.id} initial={book} />;
}
SN_EOF_16
mkdir -p "$(dirname 'components/admin/AdminNav.jsx')"
cat > 'components/admin/AdminNav.jsx' <<'SN_EOF_17'
"use client";

import Image from "next/image";
import Link from "next/link";
import { useRouter } from "next/navigation";
import { createClient } from "@/lib/supabase/client";

export default function AdminNav() {
  const router = useRouter();
  const signOut = async () => {
    await createClient().auth.signOut();
    router.push("/");
    router.refresh();
  };

  return (
    <header className="flex flex-wrap items-center justify-between gap-3 border-b border-secondary-accent/40 bg-[#FFF8F0] px-4 py-3 md:px-12">
      <div className="flex items-center gap-4">
        <Link href="/admin" aria-label="Admin dashboard">
          <Image src="/images/StoryNestLogo.png" alt="StoryNest" width={140} height={42} className="h-10 w-auto" />
        </Link>
        <span className="rounded-full bg-support-green/20 px-3 py-1 text-xs font-bold uppercase tracking-wide">Admin</span>
      </div>
      <nav className="flex items-center gap-4 text-sm font-semibold">
        <Link href="/admin" className="hover:text-primary-accent">Dashboard</Link>
        <Link href="/" className="hover:text-primary-accent">View site</Link>
        <button type="button" onClick={signOut} className="rounded-full bg-primary-accent px-4 py-1.5 text-white hover:bg-primary-accent-hover">
          Sign Out
        </button>
      </nav>
    </header>
  );
}
SN_EOF_17
mkdir -p "$(dirname 'components/admin/DeleteBookButton.jsx')"
cat > 'components/admin/DeleteBookButton.jsx' <<'SN_EOF_18'
"use client";

import { useState } from "react";
import { useRouter } from "next/navigation";
import { createClient } from "@/lib/supabase/client";
import { MEDIA_BUCKET } from "@/lib/supabase/config";
import { mediaPathFromUrl } from "@/lib/media";

export default function DeleteBookButton({ id, title, urls }) {
  const router = useRouter();
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");

  const remove = async () => {
    if (!window.confirm(`Delete "${title}" and all of its pages? This can't be undone.`)) return;
    setBusy(true);
    setError("");
    const supabase = createClient();
    // .select() returns the deleted rows, so a silently blocked delete shows up as an empty list.
    const { data, error: err } = await supabase.from("books").delete().eq("id", id).select("id");
    if (err || !data?.length) {
      setError(err?.message || "Not deleted. Are you signed in as the admin?");
      setBusy(false);
      return;
    }
    const paths = urls.map(mediaPathFromUrl).filter(Boolean);
    if (paths.length) await supabase.storage.from(MEDIA_BUCKET).remove(paths); // best effort
    router.refresh();
  };

  return (
    <span className="inline-flex flex-col items-start">
      <button type="button" onClick={remove} disabled={busy} className="font-semibold text-red-600 hover:underline disabled:opacity-50">
        {busy ? "Deleting…" : "Delete"}
      </button>
      {error && <span role="alert" className="text-xs text-red-600">{error}</span>}
    </span>
  );
}
SN_EOF_18
mkdir -p "$(dirname 'components/admin/BookBuilder.jsx')"
cat > 'components/admin/BookBuilder.jsx' <<'SN_EOF_19'
"use client";

import { useEffect, useRef, useState } from "react";
import Link from "next/link";
import { useRouter } from "next/navigation";
import { ArrowDown, ArrowUp, ImagePlus, Trash2 } from "lucide-react";
import { createClient } from "@/lib/supabase/client";
import { MEDIA_BUCKET } from "@/lib/supabase/config";
import { mediaPathFromUrl } from "@/lib/media";
import { splitStory } from "@/lib/splitStory";
import { AGE_LEVELS, CATEGORIES } from "@/lib/constants";

const MAX_BYTES = 10 * 1024 * 1024; // matches the bucket limit in schema.sql
const input = "mt-1 w-full rounded-xl border border-muted-gray/50 bg-white px-3 py-2 font-normal";
const smallButton = "inline-flex items-center gap-1 rounded-full border border-muted-gray/50 bg-white px-3 py-1.5 text-sm font-semibold hover:border-primary-accent disabled:pointer-events-none disabled:opacity-40";

let seq = 0;
const newKey = () => `page-${++seq}`;
const byName = (a, b) => a.name.localeCompare(b.name, undefined, { numeric: true });

export default function BookBuilder({ initial }) {
  const router = useRouter();
  const editing = Boolean(initial);

  const [meta, setMeta] = useState({
    title: initial?.title ?? "",
    author: initial?.author ?? "",
    category: initial?.category ?? CATEGORIES[0],
    ageLevel: initial?.ageLevel ?? 3,
    description: initial?.description ?? "",
    featured: initial?.featured ?? false,
  });
  const [cover, setCover] = useState({ file: null, url: initial?.coverUrl ?? null, preview: initial?.coverUrl ?? null });
  const [pages, setPages] = useState(() =>
    (initial?.pages ?? []).map((p) => ({ key: newKey(), text: p.text, file: null, url: p.illustration, preview: p.illustration })),
  );
  const [splitOpen, setSplitOpen] = useState(false);
  const [story, setStory] = useState("");
  const [mode, setMode] = useState("blank");
  const [splitMessage, setSplitMessage] = useState("");
  const [error, setError] = useState("");
  const [status, setStatus] = useState("");
  const [saving, setSaving] = useState(false);

  // Remember every blob: preview URL so they can be released when the page closes.
  const blobs = useRef(new Set());
  useEffect(() => {
    const set = blobs.current;
    return () => set.forEach((u) => URL.revokeObjectURL(u));
  }, []);
  const preview = (file) => {
    const u = URL.createObjectURL(file);
    blobs.current.add(u);
    return u;
  };
  const release = (u) => {
    if (u && blobs.current.delete(u)) URL.revokeObjectURL(u);
  };

  const setField = (k) => (e) => setMeta((m) => ({ ...m, [k]: e.target.type === "checkbox" ? e.target.checked : e.target.value }));

  // Keeps only usable image files and reports the rest.
  const pickImages = (fileList) => {
    const good = [];
    const skipped = [];
    for (const f of fileList) {
      if (!f.type.startsWith("image/")) skipped.push(`${f.name} (not an image)`);
      else if (f.size > MAX_BYTES) skipped.push(`${f.name} (over 10 MB)`);
      else good.push(f);
    }
    setError(skipped.length ? `Skipped: ${skipped.join(", ")}` : "");
    return good;
  };

  const chooseCover = (fileList) => {
    const [file] = pickImages(fileList);
    if (!file) return;
    release(cover.preview);
    setCover({ file, url: cover.url, preview: preview(file) });
  };

  const addPages = (fileList) => {
    const files = pickImages(fileList).sort(byName);
    if (!files.length) return;
    setPages((prev) => [...prev, ...files.map((file) => ({ key: newKey(), text: "", file, url: null, preview: preview(file) }))]);
  };

  const replaceImage = (key, fileList) => {
    const [file] = pickImages(fileList);
    if (!file) return;
    setPages((prev) =>
      prev.map((p) => {
        if (p.key !== key) return p;
        release(p.preview);
        return { ...p, file, preview: preview(file) };
      }),
    );
  };

  const setText = (key, text) => setPages((prev) => prev.map((p) => (p.key === key ? { ...p, text } : p)));

  const move = (i, step) =>
    setPages((prev) => {
      const j = i + step;
      if (j < 0 || j >= prev.length) return prev;
      const next = [...prev];
      [next[i], next[j]] = [next[j], next[i]];
      return next;
    });

  const removePage = (key) =>
    setPages((prev) => {
      release(prev.find((p) => p.key === key)?.preview);
      return prev.filter((p) => p.key !== key);
    });

  const applySplit = () => {
    const chunks = splitStory(story, mode);
    if (!chunks.length) return setSplitMessage("Paste some story text first.");
    const needImages = Math.max(0, chunks.length - pages.length);
    setPages((prev) => {
      const next = [...prev];
      chunks.forEach((text, i) => {
        if (next[i]) next[i] = { ...next[i], text };
        else next.push({ key: newKey(), text, file: null, url: null, preview: null });
      });
      return next;
    });
    setSplitMessage(
      `Split into ${chunks.length} page${chunks.length === 1 ? "" : "s"}.` +
        (needImages ? ` ${needImages} new card${needImages === 1 ? " needs" : "s need"} an image.` : "") +
        (pages.length > chunks.length ? ` Cards ${chunks.length + 1}–${pages.length} were left as they were.` : ""),
    );
  };

  const dropHandlers = (onFiles) => ({
    onDragOver: (e) => e.preventDefault(),
    onDrop: (e) => {
      e.preventDefault();
      onFiles(Array.from(e.dataTransfer.files));
    },
  });

  const save = async (e) => {
    e.preventDefault();
    setError("");

    const title = meta.title.trim();
    const author = meta.author.trim();
    const category = meta.category.trim();
    if (!title || !author || !category) return setError("Title, author and category are required.");
    for (const [i, p] of pages.entries()) {
      if (!p.file && !p.url) return setError(`Page ${i + 1} needs an image.`);
      if (!p.text.trim()) return setError(`Page ${i + 1} needs some story text.`);
    }

    setSaving(true);
    const supabase = createClient();
    const uploaded = [];

    const upload = async (file, folder) => {
      const ext = file.name.split(".").pop()?.toLowerCase().replace(/[^a-z0-9]/g, "") || "png";
      const path = `${folder}/${crypto.randomUUID()}.${ext}`;
      const { error: err } = await supabase.storage.from(MEDIA_BUCKET).upload(path, file, { contentType: file.type, cacheControl: "31536000" });
      if (err) throw new Error(`Couldn't upload ${file.name}: ${err.message}`);
      uploaded.push(path);
      return supabase.storage.from(MEDIA_BUCKET).getPublicUrl(path).data.publicUrl;
    };

    try {
      const newCount = pages.filter((p) => p.file).length + (cover.file ? 1 : 0);
      setStatus(newCount ? `Uploading ${newCount} image${newCount === 1 ? "" : "s"}…` : "Saving…");

      // All uploads run in parallel; allSettled lets us clean up the ones that did succeed if another fails.
      const results = await Promise.allSettled([
        cover.file ? upload(cover.file, "covers") : Promise.resolve(cover.url),
        ...pages.map((p) => (p.file ? upload(p.file, "pages") : Promise.resolve(p.url))),
      ]);
      const failed = results.find((r) => r.status === "rejected");
      if (failed) throw failed.reason;
      const [coverUrl, ...pageUrls] = results.map((r) => r.value);

      setStatus("Saving…");
      const { error: err } = await supabase.rpc("save_book", {
        p_book: {
          id: initial?.id ?? null,
          title,
          author,
          category,
          age_level: Number(meta.ageLevel),
          description: meta.description.trim() || null,
          cover_url: coverUrl || null,
          featured: meta.featured,
        },
        p_pages: pages.map((p, i) => ({ text: p.text.trim(), illustration_url: pageUrls[i] })),
      });
      if (err) throw new Error(err.message);

      // Saved. Delete images this edit no longer uses (best effort).
      if (editing) {
        const keep = new Set([coverUrl, ...pageUrls]);
        const stale = [initial.coverUrl, ...initial.pages.map((p) => p.illustration)]
          .filter((u) => u && !keep.has(u))
          .map(mediaPathFromUrl)
          .filter(Boolean);
        if (stale.length) await supabase.storage.from(MEDIA_BUCKET).remove(stale);
      }

      router.push("/admin");
      router.refresh();
    } catch (err) {
      if (uploaded.length) await supabase.storage.from(MEDIA_BUCKET).remove(uploaded);
      setError(err.message || "Something went wrong. Nothing was saved.");
      setSaving(false);
      setStatus("");
    }
  };

  return (
    <form onSubmit={save} className="space-y-8">
      <div className="flex flex-wrap items-center justify-between gap-3">
        <h1 className="text-3xl font-bold">{editing ? "Edit book" : "New book"}</h1>
        <Link href="/admin" className="text-sm font-semibold text-primary-accent hover:underline">← Back to dashboard</Link>
      </div>

      <fieldset disabled={saving} className="grid gap-6 rounded-2xl bg-white p-6 shadow md:grid-cols-[1fr_240px]">
        <legend className="sr-only">Book details</legend>
        <div className="grid gap-4 sm:grid-cols-2">
          <label className="text-sm font-semibold sm:col-span-2">Title
            <input className={input} value={meta.title} onChange={setField("title")} required />
          </label>
          <label className="text-sm font-semibold">Author
            <input className={input} value={meta.author} onChange={setField("author")} required />
          </label>
          <label className="text-sm font-semibold">Category
            <input className={input} list="categories" value={meta.category} onChange={setField("category")} required />
            <datalist id="categories">{CATEGORIES.map((c) => <option key={c} value={c} />)}</datalist>
          </label>
          <label className="text-sm font-semibold">Age level
            <select className={input} value={meta.ageLevel} onChange={setField("ageLevel")}>
              {Object.entries(AGE_LEVELS).map(([n, l]) => <option key={n} value={n}>{n} · {l.name} (ages {l.ages})</option>)}
            </select>
          </label>
          <label className="flex items-center gap-3 self-end pb-2 text-sm font-semibold">
            <input type="checkbox" checked={meta.featured} onChange={setField("featured")} className="h-5 w-5 accent-primary-accent" />
            Featured on the home page
          </label>
          <label className="text-sm font-semibold sm:col-span-2">Description
            <textarea className={input} rows={4} value={meta.description} onChange={setField("description")} />
          </label>
        </div>

        <div>
          <p className="text-sm font-semibold">Cover image</p>
          <label {...dropHandlers(chooseCover)} className="mt-1 flex aspect-[3/4] cursor-pointer flex-col items-center justify-center gap-2 overflow-hidden rounded-xl border-2 border-dashed border-muted-gray bg-primary-bg text-center text-sm hover:border-primary-accent">
            {cover.preview ? (
              // eslint-disable-next-line @next/next/no-img-element
              <img src={cover.preview} alt="Cover preview" className="h-full w-full object-cover" />
            ) : (
              <>
                <ImagePlus aria-hidden="true" />
                <span className="px-3">Drop a cover here or click to choose</span>
              </>
            )}
            <input type="file" accept="image/*" className="sr-only" onChange={(e) => { chooseCover(Array.from(e.target.files)); e.target.value = ""; }} />
          </label>
        </div>
      </fieldset>

      <section className="space-y-4" aria-labelledby="pages-heading">
        <div className="flex flex-wrap items-end justify-between gap-3">
          <h2 id="pages-heading" className="text-2xl font-bold">Pages <span className="text-base font-normal text-text-dark/60">({pages.length})</span></h2>
          <button type="button" onClick={() => setSplitOpen((v) => !v)} aria-expanded={splitOpen} className={smallButton}>
            {splitOpen ? "Hide" : "Paste Full Story"}
          </button>
        </div>

        {splitOpen && (
          <div className="space-y-3 rounded-2xl bg-secondary-accent/25 p-5">
            <label className="block text-sm font-semibold">Paste the whole story
              <textarea className={input} rows={8} value={story} onChange={(e) => setStory(e.target.value)} placeholder="Once upon a time…" />
            </label>
            <fieldset className="flex flex-wrap items-center gap-5 text-sm">
              <legend className="sr-only">Split mode</legend>
              <label className="flex items-center gap-2"><input type="radio" name="mode" checked={mode === "blank"} onChange={() => setMode("blank")} className="accent-primary-accent" /> Blank line between pages</label>
              <label className="flex items-center gap-2"><input type="radio" name="mode" checked={mode === "dashes"} onChange={() => setMode("dashes")} className="accent-primary-accent" /> <code>---</code> on its own line</label>
              <button type="button" onClick={applySplit} className="rounded-full bg-primary-accent px-5 py-2 font-semibold text-white hover:bg-primary-accent-hover">Split into Pages</button>
            </fieldset>
            <p role="status" className="text-sm font-semibold empty:hidden">{splitMessage}</p>
          </div>
        )}

        <label {...dropHandlers(addPages)} className="flex cursor-pointer flex-col items-center gap-2 rounded-2xl border-2 border-dashed border-muted-gray bg-white p-8 text-center hover:border-primary-accent">
          <ImagePlus aria-hidden="true" />
          <span className="font-semibold">Drop all page illustrations here, or click to choose</span>
          <span className="text-sm text-text-dark/60">New files are sorted by name (2.png before 10.png) and added at the end.</span>
          <input type="file" accept="image/*" multiple className="sr-only" onChange={(e) => { addPages(Array.from(e.target.files)); e.target.value = ""; }} />
        </label>

        <ol className="space-y-4">
          {pages.map((p, i) => (
            <li key={p.key} className="grid gap-4 rounded-2xl bg-white p-4 shadow md:grid-cols-[220px_1fr]">
              <div className="space-y-2">
                <p className="text-sm font-bold uppercase tracking-wide text-primary-accent">Page {i + 1}</p>
                <div className="flex aspect-[4/3] items-center justify-center overflow-hidden rounded-xl bg-secondary-accent/20 text-sm text-text-dark/60">
                  {p.preview ? (
                    // eslint-disable-next-line @next/next/no-img-element
                    <img src={p.preview} alt={`Illustration for page ${i + 1}`} className="h-full w-full object-contain" />
                  ) : (
                    "No image yet"
                  )}
                </div>
                <label className={`${smallButton} cursor-pointer`}>
                  {p.preview ? "Replace image" : "Add image"}
                  <input type="file" accept="image/*" className="sr-only" onChange={(e) => { replaceImage(p.key, Array.from(e.target.files)); e.target.value = ""; }} />
                </label>
              </div>
              <div className="flex flex-col gap-3">
                <textarea
                  aria-label={`Story text for page ${i + 1}`}
                  className="min-h-32 w-full flex-1 rounded-xl border border-muted-gray/50 p-3"
                  value={p.text}
                  onChange={(e) => setText(p.key, e.target.value)}
                  placeholder="Write what happens on this page…"
                />
                <div className="flex flex-wrap gap-2">
                  <button type="button" className={smallButton} disabled={i === 0} onClick={() => move(i, -1)}><ArrowUp size={16} aria-hidden="true" /> Move up</button>
                  <button type="button" className={smallButton} disabled={i === pages.length - 1} onClick={() => move(i, 1)}><ArrowDown size={16} aria-hidden="true" /> Move down</button>
                  <button type="button" className={`${smallButton} text-red-600`} onClick={() => removePage(p.key)}><Trash2 size={16} aria-hidden="true" /> Remove</button>
                </div>
              </div>
            </li>
          ))}
        </ol>
      </section>

      {error && <p role="alert" className="rounded-xl bg-red-50 p-4 font-semibold text-red-700">{error}</p>}

      <div className="flex flex-wrap items-center gap-4">
        <button type="submit" disabled={saving} className="rounded-full bg-primary-accent px-8 py-3 font-semibold text-white hover:bg-primary-accent-hover disabled:opacity-60">
          {saving ? status || "Saving…" : editing ? "Save changes" : "Publish book"}
        </button>
        <Link href="/admin" className="font-semibold hover:underline">Cancel</Link>
      </div>
    </form>
  );
}
SN_EOF_19
mkdir -p "$(dirname 'components/BookGrid.jsx')"
cat > 'components/BookGrid.jsx' <<'SN_EOF_20'
import BookCard from "./BookCard";

export default function BookGrid({ books }) {
  return (
    <ul className="grid gap-6 sm:grid-cols-2 md:grid-cols-3 lg:grid-cols-4">
      {books.map((book) => (
        <li key={book.id}>
          <BookCard book={book} />
        </li>
      ))}
    </ul>
  );
}
SN_EOF_20
mkdir -p "$(dirname 'components/Notice.jsx')"
cat > 'components/Notice.jsx' <<'SN_EOF_21'
export default function Notice({ children }) {
  return (
    <p role="alert" className="mx-4 my-6 rounded-2xl bg-secondary-accent/30 p-4 text-center font-semibold md:mx-12 lg:mx-24">
      {children}
    </p>
  );
}
SN_EOF_21
mkdir -p "$(dirname 'next.config.mjs')"
cat > 'next.config.mjs' <<'SN_EOF_22'
/** @type {import('next').NextConfig} */
const nextConfig = {
  images: {
    remotePatterns: [{ protocol: "https", hostname: "*.supabase.co" }],
  },
};
export default nextConfig;
SN_EOF_22
mkdir -p "$(dirname 'app/(main)/layout.jsx')"
cat > 'app/(main)/layout.jsx' <<'SN_EOF_23'
export const dynamic = "force-dynamic";

import Header from "@/components/Header";
import Footer from "@/components/Footer";
import { FavoritesProvider } from "@/context/FavoritesContext";
import { isAdminUser } from "@/lib/admin";
import { isSupabaseConfigured } from "@/lib/supabase/config";
import { createClient } from "@/lib/supabase/server";

export default async function MainLayout({ children }) {
  let user = null;
  if (isSupabaseConfigured) {
    const supabase = await createClient();
    user = (await supabase.auth.getUser()).data.user;
  }

  return (
    <FavoritesProvider>
      <div className="flex min-h-screen flex-col">
        <Header signedIn={Boolean(user)} isAdmin={isAdminUser(user)} />
        <main className="flex-1">{children}</main>
        <Footer />
      </div>
    </FavoritesProvider>
  );
}
SN_EOF_23
mkdir -p "$(dirname 'app/(main)/page.jsx')"
cat > 'app/(main)/page.jsx' <<'SN_EOF_24'
import HeroSection from "@/components/HeroSection";
import ExploreAgeLevels from "@/components/ExploreAgeLevels";
import BooksCarousel from "@/components/BooksCarousel";
import WhyStorynest from "@/components/WhyStorynest";
import Notice from "@/components/Notice";
import { getFeaturedBooks } from "@/lib/books";

export default async function HomePage() {
  const { books, error } = await getFeaturedBooks();
  return (
    <>
      <HeroSection />
      <ExploreAgeLevels />
      {error && <Notice>Couldn&apos;t load books: {error}</Notice>}
      {books.length > 0 && <BooksCarousel title="Featured Books" books={books} />}
      <WhyStorynest />
    </>
  );
}
SN_EOF_24
mkdir -p "$(dirname 'app/(main)/books/page.jsx')"
cat > 'app/(main)/books/page.jsx' <<'SN_EOF_25'
import Link from "next/link";
import BooksCarousel from "@/components/BooksCarousel";
import BookGrid from "@/components/BookGrid";
import Notice from "@/components/Notice";
import { getBooks } from "@/lib/books";
import { AGE_LEVELS, CATEGORIES } from "@/lib/constants";

export const metadata = { title: "Books" };

const first = (v) => String(Array.isArray(v) ? v[0] : (v ?? "")).trim();
const field = "rounded-full border border-muted-gray/50 bg-white px-3 py-2 text-sm";

export default async function BooksPage({ searchParams }) {
  const sp = await searchParams;
  const q = first(sp.q);
  const category = first(sp.category);
  const age = first(sp.age);
  const filtered = Boolean(q || category || age);

  const { books, error } = await getBooks({ q, category, age });
  const { books: all } = filtered ? await getBooks() : { books };
  const categories = [...new Set([...CATEGORIES, ...all.map((b) => b.category)])];

  const byCategory = [...new Set(books.map((b) => b.category))].map((c) => [c, books.filter((b) => b.category === c)]);
  const featured = books.filter((b) => b.featured);

  return (
    <div className="px-0 py-8">
      <h1 className="sr-only">Books</h1>
      <form method="get" role="search" className="flex flex-wrap items-center gap-3 px-4 md:px-12 lg:px-24">
        <input name="q" type="search" defaultValue={q} placeholder="Search books..." aria-label="Search books" className={`${field} min-w-48 flex-1`} />
        <select name="category" defaultValue={category} aria-label="Category" className={field}>
          <option value="">All categories</option>
          {categories.map((c) => <option key={c}>{c}</option>)}
        </select>
        <select name="age" defaultValue={age} aria-label="Age level" className={field}>
          <option value="">All ages</option>
          {Object.entries(AGE_LEVELS).map(([n, l]) => <option key={n} value={n}>Level {n}: {l.name} ({l.ages})</option>)}
        </select>
        <button type="submit" className="rounded-full bg-primary-accent px-5 py-2 text-sm font-semibold text-white hover:bg-primary-accent-hover">Filter</button>
        {filtered && <Link href="/books" className="text-sm font-semibold text-primary-accent underline">Clear</Link>}
      </form>

      {error && <Notice>Couldn&apos;t load books: {error}</Notice>}

      {!error && books.length === 0 ? (
        <p className="px-4 py-16 text-center text-lg">
          {filtered ? "No books matched. Try different words or filters." : "No books yet. Check back soon!"}
        </p>
      ) : filtered ? (
        <div className="px-4 py-8 md:px-12 lg:px-24">
          <p className="mb-4">{books.length} book(s) found.</p>
          <BookGrid books={books} />
        </div>
      ) : (
        <>
          {featured.length > 0 && <BooksCarousel title="Featured Books" books={featured} />}
          {byCategory.map(([c, list]) => <BooksCarousel key={c} title={c} books={list} />)}
        </>
      )}
    </div>
  );
}
SN_EOF_25
mkdir -p "$(dirname 'app/(main)/books/[id]/page.jsx')"
cat > 'app/(main)/books/[id]/page.jsx' <<'SN_EOF_26'
import Image from "next/image";
import { notFound } from "next/navigation";
import BookActions from "@/components/BookActions";
import { Star } from "lucide-react";
import { getBookWithPages } from "@/lib/books";
import { AGE_LEVELS } from "@/lib/constants";

export async function generateMetadata({ params }) {
  const { id } = await params;
  return { title: (await getBookWithPages(id))?.title };
}

export default async function BookDetailsPage({ params }) {
  const { id } = await params;
  const book = await getBookWithPages(id);
  if (!book) notFound();

  return (
    <div className="mx-auto grid max-w-5xl gap-10 px-4 py-12 md:grid-cols-2">
      <div className="relative mx-auto aspect-[3/4] w-full max-w-sm overflow-hidden rounded-2xl bg-secondary-accent/20 shadow-lg">
        <Image src={book.image} alt={`Cover of ${book.title}`} fill priority sizes="(min-width: 768px) 384px, 100vw" className="object-cover" />
      </div>
      <div className="space-y-5">
        <div>
          <p className="text-sm font-bold uppercase tracking-wide text-primary-accent">{book.category}</p>
          <h1 className="text-3xl font-extrabold md:text-4xl">{book.title}</h1>
          <p className="mt-1 text-text-dark/70">by {book.author}</p>
          <p className="mt-2 flex flex-wrap items-center gap-x-4 gap-y-1 text-sm font-semibold">
            {AGE_LEVELS[book.ageLevel] && <span>Ages {AGE_LEVELS[book.ageLevel].ages}</span>}
            {book.rating != null && (
              <span className="flex items-center gap-1"><Star size={16} className="fill-secondary-accent text-secondary-accent" aria-hidden="true" />{Number(book.rating).toFixed(1)}</span>
            )}
          </p>
        </div>
        <BookActions key={book.id} id={book.id} title={book.title} />
        <p className="text-lg leading-relaxed">{book.description}</p>
      </div>
    </div>
  );
}
SN_EOF_26
mkdir -p "$(dirname 'app/(reader)/books/[id]/read/page.jsx')"
cat > 'app/(reader)/books/[id]/read/page.jsx' <<'SN_EOF_27'
import { notFound } from "next/navigation";
import Reader from "@/components/Reader";
import { getBookWithPages } from "@/lib/books";

export async function generateMetadata({ params }) {
  const { id } = await params;
  return { title: `Reading ${(await getBookWithPages(id))?.title ?? "a story"}` };
}

export default async function ReadPage({ params }) {
  const { id } = await params;
  const book = await getBookWithPages(id);
  if (!book) notFound();
  return <Reader key={book.id} book={book} />;
}
SN_EOF_27
mkdir -p "$(dirname 'app/(main)/favorites/page.jsx')"
cat > 'app/(main)/favorites/page.jsx' <<'SN_EOF_28'
import FavoritesList from "@/components/FavoritesList";
import Notice from "@/components/Notice";
import { getBooks } from "@/lib/books";

export const metadata = { title: "Favorites" };

export default async function FavoritesPage() {
  const { books, error } = await getBooks();
  return (
    <div className="px-4 py-10 md:px-12 lg:px-24">
      <h1 className="mb-8 text-3xl font-bold">Your Favorites</h1>
      {error && <Notice>Couldn&apos;t load books: {error}</Notice>}
      <FavoritesList books={books} />
    </div>
  );
}
SN_EOF_28
mkdir -p "$(dirname 'app/(main)/sign-in/page.jsx')"
cat > 'app/(main)/sign-in/page.jsx' <<'SN_EOF_29'
import AuthCard from "@/components/AuthCard";

export const metadata = { title: "Sign In" };

// Only allow redirects to paths on this site.
const safe = (n) => (typeof n === "string" && n.startsWith("/") && !n.startsWith("//") ? n : "/");

export default async function SignInPage({ searchParams }) {
  const { next } = await searchParams;
  return <AuthCard mode="sign-in" next={safe(next)} />;
}
SN_EOF_29
mkdir -p "$(dirname 'app/(main)/sign-up/page.jsx')"
cat > 'app/(main)/sign-up/page.jsx' <<'SN_EOF_30'
import AuthCard from "@/components/AuthCard";

export const metadata = { title: "Sign Up" };

// Only allow redirects to paths on this site.
const safe = (n) => (typeof n === "string" && n.startsWith("/") && !n.startsWith("//") ? n : "/");

export default async function SignUpPage({ searchParams }) {
  const { next } = await searchParams;
  return <AuthCard mode="sign-up" next={safe(next)} />;
}
SN_EOF_30
mkdir -p "$(dirname 'components/Header.jsx')"
cat > 'components/Header.jsx' <<'SN_EOF_31'
"use client";

import { useState } from "react";
import Image from "next/image";
import Link from "next/link";
import { usePathname, useRouter } from "next/navigation";
import { Menu, Search, X } from "lucide-react";
import { createClient } from "@/lib/supabase/client";

const links = [
  { href: "/", label: "Home" },
  { href: "/books", label: "Books" },
  { href: "/favorites", label: "Favorites" },
  { href: "/about", label: "About" },
  { href: "/donate", label: "Donate" },
];

export default function Header({ signedIn = false, isAdmin = false }) {
  const router = useRouter();
  const pathname = usePathname();
  const [menuOpen, setMenuOpen] = useState(false);
  const [searchOpen, setSearchOpen] = useState(false);
  const [query, setQuery] = useState("");
  const [language, setLanguage] = useState("en");

  const submitSearch = (e) => {
    e.preventDefault();
    const q = query.trim();
    router.push(q ? `/books?q=${encodeURIComponent(q)}` : "/books");
    setMenuOpen(false);
  };

  const signOut = async () => {
    await createClient().auth.signOut();
    setMenuOpen(false);
    router.push("/");
    router.refresh();
  };

  const navLinks = isAdmin ? [...links, { href: "/admin", label: "Admin" }] : links;

  const isActive = (href) => (href === "/" ? pathname === "/" : pathname.startsWith(href));

  return (
    <header className="border-b border-secondary-accent/40 bg-[#FFF8F0]">
      <div className="flex flex-wrap items-center justify-between gap-3 px-4 py-3 md:px-12 lg:px-24">
        <Link href="/">
          <Image src="/images/StoryNestLogo.png" alt="StoryNest" width={160} height={48} className="h-10 w-auto md:h-12" priority />
        </Link>

        <div className="flex flex-wrap items-center gap-2 md:gap-3">
          <select
            aria-label="Language"
            value={language}
            onChange={(e) => setLanguage(e.target.value)}
            className="rounded-full border border-muted-gray/50 bg-white px-2 py-1.5 text-sm"
          >
            <option value="en">English</option>
            <option value="bn">বাংলা</option>
          </select>

          <form onSubmit={submitSearch} role="search" className="flex items-center rounded-full border border-muted-gray/50 bg-white">
            <button
              type="button"
              aria-label={searchOpen ? "Close search" : "Open search"}
              aria-expanded={searchOpen}
              onClick={() => setSearchOpen((v) => !v)}
              className="p-2"
            >
              {searchOpen ? <X size={18} /> : <Search size={18} />}
            </button>
            {searchOpen && (
              <input
                autoFocus
                type="search"
                value={query}
                onChange={(e) => setQuery(e.target.value)}
                placeholder="Search books..."
                aria-label="Search books"
                className="w-36 rounded-r-full bg-transparent py-1.5 pr-3 text-sm outline-none md:w-56"
              />
            )}
          </form>

          {signedIn ? (
            <button type="button" onClick={signOut} className="rounded-full bg-primary-accent px-4 py-1.5 text-sm font-semibold text-white hover:bg-primary-accent-hover">
              Sign Out
            </button>
          ) : (
            <>
              <Link href="/sign-up" className="rounded-full bg-primary-accent px-4 py-1.5 text-sm font-semibold text-white hover:bg-primary-accent-hover">
                Sign Up
              </Link>
              <Link href="/sign-in" className="rounded-full px-3 py-1.5 text-sm font-semibold hover:text-primary-accent">
                Sign In
              </Link>
            </>
          )}
        </div>
      </div>

      <nav className="flex items-center justify-between px-4 py-2 md:px-12 lg:px-24">
        <button
          type="button"
          className="p-1 md:hidden"
          aria-label="Toggle menu"
          aria-expanded={menuOpen}
          onClick={() => setMenuOpen((v) => !v)}
        >
          {menuOpen ? <X /> : <Menu />}
        </button>
        <ul className="hidden gap-8 font-semibold md:flex">
          {navLinks.map((l) => (
            <li key={l.href}>
              <Link href={l.href} className={isActive(l.href) ? "text-primary-accent" : "hover:text-primary-accent"}>
                {l.label}
              </Link>
            </li>
          ))}
        </ul>
        <Image src="/images/BirdCharacter.png" alt="" width={56} height={56} className="h-12 w-auto" />
      </nav>

      {menuOpen && (
        <ul className="space-y-1 px-4 pb-3 font-semibold md:hidden">
          {navLinks.map((l) => (
            <li key={l.href}>
              <Link
                href={l.href}
                onClick={() => setMenuOpen(false)}
                className={`block rounded-lg px-3 py-2 ${isActive(l.href) ? "bg-secondary-accent/30 text-primary-accent" : ""}`}
              >
                {l.label}
              </Link>
            </li>
          ))}
        </ul>
      )}
    </header>
  );
}
SN_EOF_31
mkdir -p "$(dirname 'components/Reader.jsx')"
cat > 'components/Reader.jsx' <<'SN_EOF_32'
"use client";

import { useCallback, useEffect, useState } from "react";
import Image from "next/image";
import Link from "next/link";
import { motion } from "framer-motion";
import { ChevronLeft, ChevronRight, Home } from "lucide-react";

export default function Reader({ book }) {
  const [page, setPage] = useState(0);
  const last = book.pages.length - 1;

  const turn = useCallback((step) => setPage((p) => Math.min(last, Math.max(0, p + step))), [last]);

  useEffect(() => {
    const onKey = (e) => {
      if (e.altKey || e.ctrlKey || e.metaKey) return;
      if (e.key === "ArrowLeft") turn(-1);
      if (e.key === "ArrowRight") turn(1);
    };
    window.addEventListener("keydown", onKey);
    return () => window.removeEventListener("keydown", onKey);
  }, [turn]);

  if (book.pages.length === 0) {
    return (
      <main className="flex min-h-screen flex-col items-center justify-center gap-4 bg-primary-bg px-4 text-center">
        <h1 className="text-2xl font-bold">{book.title}</h1>
        <p>This story doesn&apos;t have any pages yet.</p>
        <Link href={`/books/${book.id}`} className="rounded-full bg-primary-accent px-6 py-2 font-semibold text-white hover:bg-primary-accent-hover">Back to the book</Link>
      </main>
    );
  }

  const current = book.pages[page];
  const chevron = "fixed top-1/2 z-10 -translate-y-1/2 rounded-full bg-white p-3 shadow-lg hover:bg-secondary-accent disabled:pointer-events-none disabled:opacity-30";

  return (
    <main className="min-h-screen bg-primary-bg">
      <h1 className="sr-only">{book.title}</h1>
      <motion.div key={page} initial={{ opacity: 0 }} animate={{ opacity: 1 }} className="grid min-h-screen md:grid-cols-2">
        <section className="order-2 flex flex-col items-center justify-center px-16 pb-24 pt-8 md:order-1 md:py-20">
          <p className="mb-4 text-sm font-bold uppercase tracking-wide text-primary-accent">{book.title}</p>
          <p className="max-w-md text-center text-2xl leading-relaxed md:text-3xl" aria-live="polite">{current.text}</p>
          <p className="mt-8 text-sm text-text-dark/60">Page {page + 1} of {book.pages.length}</p>
        </section>
        <div className="relative order-1 min-h-[50vh] bg-secondary-accent/20 md:order-2">
          <Image
            src={current.illustration}
            alt={`Illustration for page ${page + 1} of ${book.title}`}
            fill
            priority
            sizes="(min-width: 768px) 50vw, 100vw"
            className="object-contain p-4"
          />
        </div>
      </motion.div>

      <button type="button" onClick={() => turn(-1)} disabled={page === 0} aria-label="Previous page" className={`${chevron} left-3`}>
        <ChevronLeft />
      </button>
      <button type="button" onClick={() => turn(1)} disabled={page === last} aria-label="Next page" className={`${chevron} right-3`}>
        <ChevronRight />
      </button>
      <Link href="/" aria-label="Home" className="fixed bottom-4 right-4 z-10 rounded-full bg-primary-accent p-3 text-white shadow-lg hover:bg-primary-accent-hover">
        <Home />
      </Link>
    </main>
  );
}
SN_EOF_32
mkdir -p "$(dirname 'components/FavoritesList.jsx')"
cat > 'components/FavoritesList.jsx' <<'SN_EOF_33'
"use client";

import Link from "next/link";
import { Heart } from "lucide-react";
import BookCard from "./BookCard";
import { useFavorites } from "@/context/FavoritesContext";

export default function FavoritesList({ books }) {
  const { favorites, toggleFavorite, ready } = useFavorites();
  if (!ready) return <p role="status" className="py-16 text-center">Loading your favorites…</p>;

  const liked = books.filter((b) => favorites.includes(b.id));

  if (liked.length === 0) {
    return (
      <div className="space-y-4 py-16 text-center">
        <Heart className="mx-auto text-primary-accent" size={48} />
        <p className="text-lg">Your nest is empty. Tap the heart on a story to keep it here.</p>
        <Link href="/books" className="inline-block rounded-full bg-primary-accent px-6 py-2.5 font-semibold text-white hover:bg-primary-accent-hover">
          Browse Books
        </Link>
      </div>
    );
  }

  return (
    <ul className="grid gap-6 sm:grid-cols-2 md:grid-cols-3 lg:grid-cols-4">
      {liked.map((book) => (
        <li key={book.id} className="relative">
          <BookCard book={book} />
          <button
            type="button"
            onClick={() => toggleFavorite(book.id)}
            aria-label={`Remove ${book.title} from favorites`}
            className="absolute right-3 top-3 rounded-full bg-white p-2 shadow"
          >
            <Heart size={18} className="fill-primary-accent text-primary-accent" />
          </button>
        </li>
      ))}
    </ul>
  );
}
SN_EOF_33
mkdir -p "$(dirname 'components/ExploreAgeLevels.jsx')"
cat > 'components/ExploreAgeLevels.jsx' <<'SN_EOF_34'
import Link from "next/link";
import { Backpack, Baby, BookOpen, Rocket, Sprout } from "lucide-react";

const levels = [
  { name: "Toddler Stories", ages: "1-3", text: "Simple, repetitive bedtime stories.", Icon: Sprout, style: "bg-emerald-100 text-emerald-800", tilt: "rotate-1" },
  { name: "Preschool Stories", ages: "3-5", text: "Fun learning & moral stories.", Icon: Baby, style: "bg-amber-100 text-amber-800", tilt: "-rotate-2" },
  { name: "Early Readers", ages: "6-8", text: "Short chapter books for growing readers.", Icon: BookOpen, style: "bg-rose-100 text-rose-800", tilt: "rotate-2" },
  { name: "Middle Grade", ages: "9-11", text: "Adventure & confidence-building stories.", Icon: Backpack, style: "bg-teal-100 text-teal-800", tilt: "-rotate-1" },
  { name: "Early Teen", ages: "12-14", text: "Clean fiction & inspiring stories.", Icon: Rocket, style: "bg-zinc-800 text-white", tilt: "rotate-1" },
];

export default function ExploreAgeLevels() {
  return (
    <section className="px-4 py-10 md:px-12 lg:px-24">
      <h2 className="mb-8 text-center text-2xl font-bold md:text-3xl">Children’s eBooks by Age Level (1–14 Years)</h2>
      <ul className="grid gap-6 sm:grid-cols-2 lg:grid-cols-5">
        {levels.map(({ name, ages, text, Icon, style, tilt }, i) => (
          <li key={name}>
            <Link href={`/books?age=${i + 1}`} className={`block h-full rounded-2xl p-5 text-center shadow-md transition-transform hover:rotate-0 ${style} ${tilt}`}>
            <Icon className="mx-auto mb-3" size={36} aria-hidden="true" />
            <p className="text-xs font-bold uppercase tracking-wide">Level {i + 1}</p>
            <h3 className="mt-1 text-lg font-bold">{name}</h3>
            <p className="text-sm font-semibold">(Ages {ages})</p>
            <p className="mt-2 text-sm">{text}</p>
            </Link>
          </li>
        ))}
      </ul>
    </section>
  );
}
SN_EOF_34
mkdir -p "$(dirname 'components/AuthCard.jsx')"
cat > 'components/AuthCard.jsx' <<'SN_EOF_35'
"use client";

import { useState } from "react";
import Image from "next/image";
import Link from "next/link";
import { useRouter } from "next/navigation";
import { Mail } from "lucide-react";
import { FaFacebook } from "react-icons/fa";
import { FcGoogle } from "react-icons/fc";
import { createClient } from "@/lib/supabase/client";
import { isSupabaseConfigured } from "@/lib/supabase/config";

const button = "flex w-full items-center justify-center gap-3 rounded-full border border-muted-gray/50 py-2.5 font-semibold hover:border-primary-accent";
const input = "w-full rounded-full border border-muted-gray/50 px-4 py-2.5";

export default function AuthCard({ mode, next = "/" }) {
  const signUp = mode === "sign-up";
  const router = useRouter();
  const [emailOpen, setEmailOpen] = useState(Boolean(next !== "/"));
  const [notice, setNotice] = useState("");
  const [error, setError] = useState("");
  const [busy, setBusy] = useState(false);

  const submit = async (e) => {
    e.preventDefault();
    setError("");
    setNotice("");
    if (!isSupabaseConfigured) return setError("Supabase isn't configured yet. Add your keys to .env.local.");
    const form = new FormData(e.currentTarget);
    const email = String(form.get("email")).trim();
    const password = String(form.get("password"));
    setBusy(true);
    const supabase = createClient();
    try {
      if (signUp) {
        const { data, error: err } = await supabase.auth.signUp({ email, password });
        if (err) throw err;
        if (data.session) {
          router.push(next);
          router.refresh();
        } else {
          setNotice("Almost there! Check your email for a confirmation link.");
        }
      } else {
        const { error: err } = await supabase.auth.signInWithPassword({ email, password });
        if (err) throw err;
        router.push(next);
        router.refresh();
      }
    } catch (err) {
      setError(err.message || "Something went wrong. Please try again.");
    } finally {
      setBusy(false);
    }
  };

  return (
    <div className="px-4 py-12">
      <div className="mx-auto grid max-w-4xl overflow-hidden rounded-3xl bg-white shadow-xl md:grid-cols-2">
        <div className="relative min-h-56 bg-secondary-accent/20 md:min-h-[30rem]">
          <Image src="/images/signup_image.png" alt="" fill priority sizes="(min-width: 768px) 448px, 100vw" className="object-cover" />
        </div>
        <div className="flex flex-col justify-center gap-3 p-8">
          <h1 className="mb-2 text-3xl font-bold">{signUp ? "Create your account" : "Welcome back"}</h1>
          <button type="button" className={button} onClick={() => setNotice("Google sign-in isn't connected yet.")}>
            <FcGoogle size={20} /> Continue with Google
          </button>
          <button type="button" className={button} onClick={() => setNotice("Facebook sign-in isn't connected yet.")}>
            <FaFacebook size={20} className="text-blue-600" /> Continue with Facebook
          </button>
          <button type="button" className={button} aria-expanded={emailOpen} onClick={() => setEmailOpen((v) => !v)}>
            <Mail size={20} /> Continue with Email
          </button>
          {emailOpen && (
            <form onSubmit={submit} className="space-y-3">
              <input name="email" type="email" required autoComplete="email" placeholder="you@example.com" aria-label="Email address" className={input} />
              <input
                name="password"
                type="password"
                required
                minLength={6}
                autoComplete={signUp ? "new-password" : "current-password"}
                placeholder="Password"
                aria-label="Password"
                className={input}
              />
              <button type="submit" disabled={busy} className="w-full rounded-full bg-primary-accent py-2.5 font-semibold text-white hover:bg-primary-accent-hover disabled:opacity-60">
                {busy ? "Please wait…" : signUp ? "Sign Up" : "Sign In"}
              </button>
            </form>
          )}
          {error && <p role="alert" className="text-sm font-semibold text-red-600">{error}</p>}
          <p role="status" className="text-sm font-semibold text-primary-accent-hover empty:hidden">{notice}</p>
          <p className="mt-2 text-center text-sm">
            {signUp ? "Already have an account?" : "New to StoryNest?"}{" "}
            <Link href={signUp ? "/sign-in" : "/sign-up"} className="font-semibold text-primary-accent underline">
              {signUp ? "Sign In" : "Sign Up"}
            </Link>
          </p>
        </div>
      </div>
    </div>
  );
}
SN_EOF_35
mkdir -p "$(dirname 'README.md')"
cat > 'README.md' <<'SN_EOF_36'
# StoryNest

Children's eBook store and reader. Books, pages and images live in Supabase; `/admin` is the page builder.

## First-time setup
1. Create a project at https://supabase.com.
2. **Database:** open SQL Editor, paste `supabase/schema.sql`, change `admin@example.com` (near the top) to your admin email, and run it. Optionally run `supabase/seed.sql` ONCE to load the 16 starter books.
3. **Admin account:** Authentication > Users > Add user. Use that same email with a password, tick "Auto Confirm User". Then, under Authentication > Sign In / Providers, switch OFF "Allow new users to sign up" if you don't want public accounts (the site's Sign Up page will then stop working; leave it on if you want visitors to register).
4. `cp .env.local.example .env.local` and fill in the project URL, anon key (Project Settings > API) and the same `ADMIN_EMAIL`.
5. Copy your images into `public/images/` (see the README.txt there). The seed uses `book1.png`, `book3.png` ... `book16.png`.
6. `npm install`, `npm run dev`, then open http://localhost:3000 and http://localhost:3000/admin.

Needs Node 20.9 or newer.

## Notes
- The admin email is set in two places that must match: `ADMIN_EMAIL` in `.env.local` (site) and `is_admin()` in `schema.sql` (database). The database check is the real lock; the site check only hides the screens.
- Next.js 16 calls `middleware.js` "proxy", so the session/route guard is `proxy.js`.
- Still not connected: Google/Facebook sign-in buttons, newsletter and donation forms, language selector.
SN_EOF_36
rm -f data/booksData.js
grep -qxF '!.env.local.example' .gitignore 2>/dev/null || printf '\n!.env.local.example\n' >> .gitignore
npm install @supabase/supabase-js @supabase/ssr
echo "Done. Now run supabase/schema.sql in the Supabase SQL Editor, then npm run dev."
