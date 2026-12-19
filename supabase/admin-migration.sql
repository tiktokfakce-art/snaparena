-- SNAPARENA : activer l'espace fondateur et les droits d'administration
-- 1) Remplace VOTRE_EMAIL_DE_CONNEXION par l'adresse utilisée pour SNAPARENA.
-- 2) Exécute tout ce fichier dans Supabase > SQL Editor.

alter table public.profiles add column if not exists role text not null default 'member';

create or replace function public.snaparena_is_admin()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from public.profiles
    where id = auth.uid() and role in ('founder','admin')
  );
$$;

-- Empêche un membre de se donner lui-même le rôle fondateur/admin.
create or replace function public.protect_snaparena_role()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if new.role is distinct from old.role
     and auth.uid() = old.id
     and not public.snaparena_is_admin() then
    raise exception 'Modification du rôle interdite';
  end if;
  return new;
end;
$$;
drop trigger if exists protect_snaparena_role_trigger on public.profiles;
create trigger protect_snaparena_role_trigger
before update on public.profiles
for each row execute function public.protect_snaparena_role();

-- Accès de gestion réservé aux comptes fondateur/admin.
drop policy if exists "admins manage challenges" on public.challenges;
create policy "admins manage challenges" on public.challenges
for all to authenticated
using (public.snaparena_is_admin())
with check (public.snaparena_is_admin());

drop policy if exists "admins view all entries" on public.entries;
create policy "admins view all entries" on public.entries
for select to authenticated using (public.snaparena_is_admin());
drop policy if exists "admins moderate entries" on public.entries;
create policy "admins moderate entries" on public.entries
for update to authenticated
using (public.snaparena_is_admin())
with check (public.snaparena_is_admin());

drop policy if exists "admins view all profiles" on public.profiles;
create policy "admins view all profiles" on public.profiles
for select to authenticated using (public.snaparena_is_admin());
drop policy if exists "admins view duels" on public.duels;
create policy "admins view duels" on public.duels
for select to authenticated using (public.snaparena_is_admin());
drop policy if exists "admins view votes" on public.votes;
create policy "admins view votes" on public.votes
for select to authenticated using (public.snaparena_is_admin());

-- Attribue le rôle fondateur au compte dont l'adresse est indiquée ici.
update public.profiles p
set role = 'founder'
from auth.users u
where p.id = u.id
  and lower(u.email) = lower('VOTRE_EMAIL_DE_CONNEXION');

-- Vérification : cette requête doit retourner votre profil avec role = founder.
select id, display_name, role from public.profiles
where role in ('founder','admin');
