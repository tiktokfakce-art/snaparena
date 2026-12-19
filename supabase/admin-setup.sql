-- SNAPARENA ADMIN PANEL — sécurité et droits d'administration
-- 1) Exécuter ce fichier dans Supabase > SQL Editor.
-- 2) Après création/confirmation du compte fondateur, remplacer l'adresse ci-dessous
--    dans la requête d'attribution fournie à la fin de ce fichier, puis l'exécuter.

create table if not exists public.snaparena_admins (
  user_id uuid primary key references auth.users(id) on delete cascade,
  role text not null default 'admin' check (role in ('founder','admin')),
  created_at timestamptz not null default now()
);

alter table public.snaparena_admins enable row level security;
drop policy if exists "admins can read own admin record" on public.snaparena_admins;
create policy "admins can read own admin record" on public.snaparena_admins
  for select to authenticated using (auth.uid() = user_id);

create or replace function public.is_snaparena_admin()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.snaparena_admins a
    where a.user_id = (select auth.uid())
  );
$$;
revoke all on function public.is_snaparena_admin() from public;
grant execute on function public.is_snaparena_admin() to authenticated;

-- Challenges: seuls les comptes administrateurs peuvent créer, modifier ou supprimer.
drop policy if exists "admins manage challenges" on public.challenges;
create policy "admins manage challenges" on public.challenges
  for all to authenticated
  using ((select public.is_snaparena_admin()))
  with check ((select public.is_snaparena_admin()));

-- Entries: seuls les administrateurs peuvent modérer les participations.
drop policy if exists "admins moderate entries" on public.entries;
create policy "admins moderate entries" on public.entries
  for update to authenticated
  using ((select public.is_snaparena_admin()))
  with check ((select public.is_snaparena_admin()));

-- Duels: seuls les administrateurs peuvent créer, modifier et supprimer des duels.
drop policy if exists "admins manage duels" on public.duels;
create policy "admins manage duels" on public.duels
  for all to authenticated
  using ((select public.is_snaparena_admin()))
  with check ((select public.is_snaparena_admin()));

-- Les profils restent visibles selon la politique publique déjà installée.
-- Les administrateurs ne reçoivent jamais la clé service_role dans le navigateur.

-- ATTRIBUER LE RÔLE FONDATEUR :
-- Remplace l'adresse par l'adresse e-mail exacte de ton compte SNAPARENA,
-- puis exécute séparément cette requête après avoir confirmé ton inscription.
-- insert into public.snaparena_admins (user_id, role)
-- select id, 'founder' from auth.users
-- where lower(email) = lower('TON-EMAIL-ICI')
-- on conflict (user_id) do update set role = 'founder';
