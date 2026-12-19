-- SNAPARENA MVP database schema
-- Run this entire file in Supabase > SQL Editor > New query.

create extension if not exists pgcrypto;

create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  display_name text not null default 'Membre SNAPARENA',
  country text,
  bio text,
  avatar_url text,
  created_at timestamptz not null default now()
);

create table if not exists public.challenges (
  id uuid primary key default gen_random_uuid(),
  title text not null,
  description text,
  category text not null,
  status text not null default 'open' check (status in ('draft','open','closed','finished')),
  starts_at timestamptz,
  ends_at timestamptz,
  created_at timestamptz not null default now()
);

create table if not exists public.entries (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles(id) on delete cascade,
  challenge_id uuid references public.challenges(id) on delete set null,
  title text not null,
  category text not null,
  image_url text not null,
  status text not null default 'pending' check (status in ('pending','approved','rejected')),
  created_at timestamptz not null default now()
);

create table if not exists public.duels (
  id uuid primary key default gen_random_uuid(),
  title text not null,
  category text not null,
  left_entry_id uuid not null references public.entries(id),
  right_entry_id uuid not null references public.entries(id),
  status text not null default 'open' check (status in ('draft','open','closed','finished')),
  starts_at timestamptz default now(),
  ends_at timestamptz,
  created_at timestamptz not null default now(),
  check (left_entry_id <> right_entry_id)
);

create table if not exists public.votes (
  id uuid primary key default gen_random_uuid(),
  duel_id uuid not null references public.duels(id) on delete cascade,
  voter_email text not null,
  choice text not null check (choice in ('left','right')),
  created_at timestamptz not null default now(),
  constraint one_vote_per_email_per_duel unique (duel_id, voter_email)
);

create index if not exists entries_status_idx on public.entries(status);
create index if not exists duels_status_idx on public.duels(status);
create index if not exists votes_duel_idx on public.votes(duel_id);

-- Automatically create a public profile when a user registers.
create or replace function public.handle_new_user()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  insert into public.profiles (id, display_name)
  values (new.id, coalesce(new.raw_user_meta_data ->> 'full_name', split_part(new.email, '@', 1)));
  return new;
end;
$$;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created
after insert on auth.users
for each row execute procedure public.handle_new_user();

alter table public.profiles enable row level security;
alter table public.challenges enable row level security;
alter table public.entries enable row level security;
alter table public.duels enable row level security;
alter table public.votes enable row level security;

-- Public can view public profiles, open challenges, approved entries, and open duels.
drop policy if exists "profiles are public" on public.profiles;
create policy "profiles are public" on public.profiles for select using (true);
drop policy if exists "users update own profile" on public.profiles;
create policy "users update own profile" on public.profiles for update to authenticated using (auth.uid() = id) with check (auth.uid() = id);
drop policy if exists "challenges are public" on public.challenges;
create policy "challenges are public" on public.challenges for select using (status in ('open','closed','finished'));
drop policy if exists "approved entries are public" on public.entries;
create policy "approved entries are public" on public.entries for select using (status = 'approved' or auth.uid() = user_id);
drop policy if exists "members submit own entries" on public.entries;
create policy "members submit own entries" on public.entries for insert to authenticated with check (auth.uid() = user_id and status = 'pending');
drop policy if exists "open duels are public" on public.duels;
create policy "open duels are public" on public.duels for select using (status in ('open','closed','finished'));

-- Vote insertion must be performed by a verified Supabase Auth user.
-- Guest voting uses Supabase email OTP, which creates/authenticates a user.
drop policy if exists "verified users can vote" on public.votes;
create policy "verified users can vote" on public.votes for insert to authenticated
with check (lower(voter_email) = lower(coalesce(auth.jwt() ->> 'email','')) and auth.jwt() ->> 'email' is not null);
drop policy if exists "vote totals are public" on public.votes;
create policy "vote totals are public" on public.votes for select using (true);

-- IMPORTANT: Do not put the Supabase service_role key in the website.
-- Before a public launch, add server-side/admin-only policies and moderation tools.
