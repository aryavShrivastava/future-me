-- Future Me cloud sync migration
-- Run this AFTER the original supabase-schema.sql in the same Supabase project.
-- Uses the public publishable key with authenticated-user Row Level Security.

create table if not exists public.future_me_user_state (
  user_id uuid primary key references auth.users(id) on delete cascade,
  payload jsonb not null default '{}'::jsonb,
  updated_at timestamptz not null default now()
);

alter table public.future_me_user_state enable row level security;
revoke all on table public.future_me_user_state from anon, authenticated;
grant select, insert, update, delete on table public.future_me_user_state to authenticated;

drop policy if exists "Users manage their own Future Me state" on public.future_me_user_state;
create policy "Users manage their own Future Me state"
on public.future_me_user_state
for all to authenticated
using ((select auth.uid()) = user_id)
with check ((select auth.uid()) = user_id);

-- Memory media is already protected by the original owner-folder policy.
-- This additional rule permits a user to READ a time-capsule video only
-- after its unlock date. Upload/delete remain covered by the original policies.
drop policy if exists "Owners watch unlocked Future Me capsule videos" on storage.objects;
create policy "Owners watch unlocked Future Me capsule videos"
on storage.objects
for select to authenticated
using (
  bucket_id = 'future-me-capsules'
  and (storage.foldername(name))[1] = (select auth.uid())::text
  and exists (
    select 1
    from public.media_items m
    where m.user_id = (select auth.uid())
      and m.storage_bucket = 'future-me-capsules'
      and m.storage_path = name
      and m.media_kind = 'time_capsule_video'
      and m.unlock_date is not null
      and m.unlock_date <= current_date
  )
);

create index if not exists future_me_user_state_updated_idx
on public.future_me_user_state(updated_at desc);

-- Permit safe retries/replacements of the owner's own capsule object when an
-- upload succeeded but its metadata write needed to be retried.
drop policy if exists "Owners update own Future Me capsule videos" on storage.objects;
create policy "Owners update own Future Me capsule videos"
on storage.objects
for update to authenticated
using (
  bucket_id = 'future-me-capsules'
  and (storage.foldername(name))[1] = (select auth.uid())::text
)
with check (
  bucket_id = 'future-me-capsules'
  and (storage.foldername(name))[1] = (select auth.uid())::text
);