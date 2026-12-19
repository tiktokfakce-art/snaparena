-- Vérification réelle de l'adresse e-mail dans Supabase Auth.

create or replace function public.snaparena_world_cup_email_verified()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from auth.users u
    where u.id = (select auth.uid())
      and u.email is not null
      and u.email_confirmed_at is not null
  );
$$;

revoke all on function public.snaparena_world_cup_email_verified() from public;
revoke all on function public.snaparena_world_cup_email_verified() from anon;
grant execute on function public.snaparena_world_cup_email_verified() to authenticated;

-- Remplacement de la règle d'insertion des votes World Cup.

drop policy if exists "world verified votes only"
on public.snaparena_world_cup_votes;

create policy "world verified votes only"
on public.snaparena_world_cup_votes
for insert
to authenticated
with check (
  public.snaparena_world_cup_email_verified()
  and lower(voter_email) = lower(coalesce(auth.jwt() ->> 'email', ''))
  and exists (
    select 1
    from public.snaparena_world_cup_matches m
    join public.snaparena_world_cup_rounds r
      on r.battle_id = m.battle_id
     and r.round_number = m.round_number
    join public.snaparena_world_cups b
      on b.id = m.battle_id
    where m.id = snaparena_world_cup_votes.match_id
      and m.status = 'open'
      and r.status = 'open'
      and r.ends_at > now()
      and b.status = 'in_progress'
  )
);

notify pgrst, 'reload schema';
