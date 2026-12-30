# Future Me

A personal space to dream, plan, remember and become.

## Project files
- `index.html` — main web app (add the latest `index.html` from the Future Me project ZIP).
- `future-me-logo.png` — brand logo asset (add from the project ZIP if the HTML references it).
- `database/supabase-schema.sql` — initial database schema.
- `database/supabase-cloud-sync-migration.sql` — cloud-sync migration.

## Deploy with GitHub Pages
1. In the repository, open **Settings → Pages**.
2. Under **Build and deployment**, choose **Deploy from a branch**.
3. Select `main` and `/ (root)`, then Save.
4. Ensure the site entry file is named `index.html` in the repository root.

The site uses Supabase Auth and a browser-safe publishable key. Never commit a Supabase secret/service-role key, database password, user exports, or private media.

## Supabase setup
Run `database/supabase-schema.sql` once in the Supabase SQL Editor, then run `database/supabase-cloud-sync-migration.sql`. Configure the deployed Pages URL in Supabase Authentication → URL Configuration.

Before public launch, review authentication, row-level security, private storage policies, privacy notices, and age-appropriate consent requirements.