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
