-- Future Me initial Supabase schema
-- Run this in the Supabase SQL Editor only after a project is created.
-- This creates user-owned tables and private storage buckets.
-- Text letter bodies are split into a table whose SELECT policy enforces unlock_date.
-- Capsule videos have no direct SELECT policy; an Edge Function must issue signed URLs after checking unlock_date.
-- Never put a Supabase secret/service-role key in browser code.

create extension if not exists pgcrypto;

-- User profile. The row ID is the Supabase Auth user ID.
create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  display_name text not null default '',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create or replace function public.handle_new_future_me_user()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.profiles (id, display_name)
  values (new.id, coalesce(new.raw_user_meta_data ->> 'display_name', ''))
  on conflict (id) do nothing;
  return new;
end;
$$;

drop trigger if exists on_future_me_user_created on auth.users;
create trigger on_future_me_user_created
after insert on auth.users
for each row execute procedure public.handle_new_future_me_user();

-- Bucket-list items.
create table if not exists public.bucket_items (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  title text not null,
  category text not null default 'Other',
  target_date date,
  note text not null default '',
  image_url text,
  is_done boolean not null default false,
  sort_order integer not null default 0,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- Annual or long-term resolutions.
create table if not exists public.resolutions (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  title text not null,
  category text not null default 'Personal',
  target_count integer not null default 1 check (target_count > 0),
  progress_count integer not null default 0 check (progress_count >= 0),
  unit text not null default 'times',
  why text not null default '',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- Planner tasks and their recurrence/completion history.
create table if not exists public.planner_tasks (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  title text not null,
  task_date date not null,
  task_time time,
  repeat_rule text not null default 'Once'
    check (repeat_rule in ('Once','Daily','Weekly','Monthly','Yearly')),
  reminder_enabled boolean not null default false,
  note text not null default '',
  is_done boolean not null default false,
  done_dates date[] not null default '{}',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- Routines: days_of_week uses JavaScript's 0=Sunday ... 6=Saturday convention.
create table if not exists public.routines (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  title text not null,
  category text not null default 'Custom',
  routine_time time,
  days_of_week smallint[] not null default array[0,1,2,3,4,5,6]::smallint[],
  note text not null default '',
  done_dates date[] not null default '{}',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint routines_days_valid check (
    days_of_week <@ array[0,1,2,3,4,5,6]::smallint[]
    and cardinality(days_of_week) between 1 and 7
  )
);

-- Time-capsule metadata remains visible to the owner so locked cards can render.
create table if not exists public.time_capsules (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  title text not null,
  unlock_date date not null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- The letter body is split out so RLS can hide it until the unlock date.
create table if not exists public.time_capsule_content (
  id uuid primary key references public.time_capsules(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  body text not null,
  created_at timestamptz not null default now()
);

-- One future-résumé / life vision per user.
create table if not exists public.future_resume (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null unique references auth.users(id) on delete cascade,
  display_name text not null default '',
  future_title text not null default '',
  summary text not null default '',
  skills text not null default '',
  mission text not null default '',
  milestones text[] not null default '{}',
  updated_at timestamptz not null default now()
);

-- Media metadata. Binary files live in the private Storage buckets below.
create table if not exists public.media_items (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  media_kind text not null check (media_kind in ('memory_photo','memory_video','time_capsule_video')),
  title text not null default '',
  caption text not null default '',
  storage_bucket text not null,
  storage_path text not null,
  mime_type text not null,
  size_bytes bigint not null default 0 check (size_bytes >= 0),
  created_at timestamptz not null default now(),
  unlock_date date,
  unique (storage_bucket, storage_path)
);

-- Every app table is private to its signed-in owner.
do $$
declare
  tbl text;
begin
  foreach tbl in array array[
    'bucket_items','resolutions','planner_tasks','routines',
    'time_capsules','future_resume','media_items'
  ] loop
    execute format('alter table public.%I enable row level security', tbl);
    execute format('revoke all on table public.%I from anon, authenticated', tbl);
    execute format('grant select, insert, update, delete on table public.%I to authenticated', tbl);
    execute format('drop policy if exists "Owner selects own rows" on public.%I', tbl);
    execute format('drop policy if exists "Owner inserts own rows" on public.%I', tbl);
    execute format('drop policy if exists "Owner updates own rows" on public.%I', tbl);
    execute format('drop policy if exists "Owner deletes own rows" on public.%I', tbl);
    execute format('create policy "Owner selects own rows" on public.%I for select to authenticated using ((select auth.uid()) = user_id)', tbl);
    execute format('create policy "Owner inserts own rows" on public.%I for insert to authenticated with check ((select auth.uid()) = user_id)', tbl);
    execute format('create policy "Owner updates own rows" on public.%I for update to authenticated using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id)', tbl);
    execute format('create policy "Owner deletes own rows" on public.%I for delete to authenticated using ((select auth.uid()) = user_id)', tbl);
  end loop;
end $$;

-- Letter content: owner can add/update/delete their own content, but can SELECT it only after unlock.
alter table public.time_capsule_content enable row level security;
revoke all on table public.time_capsule_content from anon, authenticated;
grant select, insert, update, delete on table public.time_capsule_content to authenticated;
drop policy if exists "Owner reads unlocked letter content" on public.time_capsule_content;
create policy "Owner reads unlocked letter content" on public.time_capsule_content
  for select to authenticated
  using (
    (select auth.uid()) = user_id
    and exists (
      select 1 from public.time_capsules c
      where c.id = time_capsule_content.id
        and c.user_id = (select auth.uid())
        and c.unlock_date <= current_date
    )
  );
drop policy if exists "Owner creates own letter content" on public.time_capsule_content;
create policy "Owner creates own letter content" on public.time_capsule_content
  for insert to authenticated with check (
    (select auth.uid()) = user_id
    and exists (
      select 1 from public.time_capsules c
      where c.id = time_capsule_content.id and c.user_id = (select auth.uid())
    )
  );
drop policy if exists "Owner updates own letter content" on public.time_capsule_content;
create policy "Owner updates own letter content" on public.time_capsule_content
  for update to authenticated using ((select auth.uid()) = user_id)
  with check (
    (select auth.uid()) = user_id
    and exists (
      select 1 from public.time_capsules c
      where c.id = time_capsule_content.id and c.user_id = (select auth.uid())
    )
  );
drop policy if exists "Owner deletes own letter content" on public.time_capsule_content;
create policy "Owner deletes own letter content" on public.time_capsule_content
  for delete to authenticated using ((select auth.uid()) = user_id);

alter table public.profiles enable row level security;
revoke all on table public.profiles from anon, authenticated;
grant select, update on table public.profiles to authenticated;
drop policy if exists "Users can read own profile" on public.profiles;
create policy "Users can read own profile" on public.profiles
  for select to authenticated using ((select auth.uid()) = id);
drop policy if exists "Users can update own profile" on public.profiles;
create policy "Users can update own profile" on public.profiles
  for update to authenticated using ((select auth.uid()) = id)
  with check ((select auth.uid()) = id);

-- Private media buckets. Paths must begin with the signed-in user's UUID.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values
  ('future-me-memories', 'future-me-memories', false, 157286400,
   array['image/jpeg','image/png','image/webp','image/heic','image/avif','video/mp4','video/webm','video/quicktime']),
  ('future-me-capsules', 'future-me-capsules', false, 157286400,
   array['video/mp4','video/webm','video/quicktime'])
on conflict (id) do nothing;

-- Memories: owners may upload, view, update and delete their own files.
drop policy if exists "Owners manage their Future Me memories" on storage.objects;
create policy "Owners manage their Future Me memories" on storage.objects
  for all to authenticated
  using (
    bucket_id = 'future-me-memories'
    and (storage.foldername(name))[1] = (select auth.uid())::text
  )
  with check (
    bucket_id = 'future-me-memories'
    and (storage.foldername(name))[1] = (select auth.uid())::text
  );

-- Time-capsule videos: allow owner upload/delete, but do NOT grant direct SELECT.
-- The live app must use a server-side Edge Function to verify unlock_date and
-- issue a short-lived signed URL. This prevents unlocking merely by editing JS.
drop policy if exists "Owners upload Future Me capsule videos" on storage.objects;
create policy "Owners upload Future Me capsule videos" on storage.objects
  for insert to authenticated
  with check (
    bucket_id = 'future-me-capsules'
    and (storage.foldername(name))[1] = (select auth.uid())::text
  );
drop policy if exists "Owners delete Future Me capsule videos" on storage.objects;
create policy "Owners delete Future Me capsule videos" on storage.objects
  for delete to authenticated
  using (
    bucket_id = 'future-me-capsules'
    and (storage.foldername(name))[1] = (select auth.uid())::text
  );

-- Helpful indexes for user-scoped lists.
create index if not exists bucket_items_user_created_idx on public.bucket_items(user_id, created_at desc);
create index if not exists resolutions_user_created_idx on public.resolutions(user_id, created_at desc);
create index if not exists planner_tasks_user_date_idx on public.planner_tasks(user_id, task_date);
create index if not exists routines_user_created_idx on public.routines(user_id, created_at desc);
create index if not exists time_capsules_user_unlock_idx on public.time_capsules(user_id, unlock_date);
create index if not exists media_items_user_created_idx on public.media_items(user_id, created_at desc);