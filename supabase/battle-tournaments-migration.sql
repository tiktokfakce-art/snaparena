-- SNAPARENA : battles collectifs à élimination directe.
-- Migration additive : ne modifie ni les tables ni les fonctions des duels individuels.
-- À exécuter UNE SEULE FOIS dans Supabase > SQL Editor.

create table if not exists public.snaparena_battles (
  id uuid primary key default gen_random_uuid(),
  title text not null,
  category text not null,
  status text not null default 'active' check (status in ('active','finished')),
  champion_entry_id uuid references public.entries(id),
  created_by uuid references auth.users(id),
  created_at timestamptz not null default now(),
  finished_at timestamptz
);

create table if not exists public.snaparena_battle_matches (
  id uuid primary key default gen_random_uuid(),
  battle_id uuid not null references public.snaparena_battles(id) on delete cascade,
  round_number integer not null check (round_number > 0),
  round_name text not null,
  match_number integer not null check (match_number > 0),
  left_entry_id uuid references public.entries(id),
  right_entry_id uuid references public.entries(id),
  winner_entry_id uuid references public.entries(id),
  status text not null default 'waiting' check (status in ('waiting','open','finished')),
  created_at timestamptz not null default now(),
  unique (battle_id, round_number, match_number)
);

create table if not exists public.snaparena_battle_votes (
  id uuid primary key default gen_random_uuid(),
  match_id uuid not null references public.snaparena_battle_matches(id) on delete cascade,
  voter_email text not null,
  choice text not null check (choice in ('left','right')),
  created_at timestamptz not null default now(),
  constraint snaparena_one_vote_per_match unique (match_id, voter_email)
);

create index if not exists snaparena_battles_status_idx on public.snaparena_battles(status, created_at desc);
create index if not exists snaparena_battle_matches_battle_idx on public.snaparena_battle_matches(battle_id, round_number, match_number);
create index if not exists snaparena_battle_votes_match_idx on public.snaparena_battle_votes(match_id);

alter table public.snaparena_battles enable row level security;
alter table public.snaparena_battle_matches enable row level security;
alter table public.snaparena_battle_votes enable row level security;

drop policy if exists "snaparena battles are public" on public.snaparena_battles;
create policy "snaparena battles are public" on public.snaparena_battles for select using (true);
drop policy if exists "snaparena battle matches are public" on public.snaparena_battle_matches;
create policy "snaparena battle matches are public" on public.snaparena_battle_matches for select using (true);
drop policy if exists "snaparena battle vote totals are public" on public.snaparena_battle_votes;
create policy "snaparena battle vote totals are public" on public.snaparena_battle_votes for select using (true);
drop policy if exists "snaparena verified battle votes" on public.snaparena_battle_votes;
create policy "snaparena verified battle votes" on public.snaparena_battle_votes for insert to authenticated
with check (
  lower(voter_email) = lower(coalesce(auth.jwt() ->> 'email',''))
  and auth.jwt() ->> 'email' is not null
  and exists (
    select 1 from public.snaparena_battle_matches m
    join public.snaparena_battles b on b.id=m.battle_id
    where m.id=snaparena_battle_votes.match_id and m.status='open' and b.status='active'
  )
);

create or replace view public.snaparena_battle_vote_counts
with (security_invoker = true) as
select match_id,
  count(*) filter (where choice='left')::bigint as left_votes,
  count(*) filter (where choice='right')::bigint as right_votes
from public.snaparena_battle_votes group by match_id;
grant select on public.snaparena_battles, public.snaparena_battle_matches, public.snaparena_battle_votes to anon, authenticated;
grant insert on public.snaparena_battle_votes to authenticated;
grant select on public.snaparena_battle_vote_counts to anon, authenticated;

create or replace function public.create_snaparena_battle(p_title text, p_category text, p_entry_ids uuid[])
returns uuid
language plpgsql security definer set search_path=public,auth
as $$
declare
  v_battle uuid;
  v_count integer;
  v_size integer := 1;
  v_rounds integer := 0;
  v_round integer;
  v_match integer;
  v_round_name text;
  v_left uuid;
  v_right uuid;
  v_match_id uuid;
  v_prev_left uuid;
  v_prev_right uuid;
  v_prev_left_status text;
  v_prev_right_status text;
begin
  if not public.snaparena_is_admin() then raise exception 'Action réservée à l’administration.'; end if;
  if coalesce(trim(p_title),'')='' then raise exception 'Le nom du battle est obligatoire.'; end if;
  if p_entry_ids is null or cardinality(p_entry_ids)<2 then raise exception 'Il faut au moins deux photos validées.'; end if;
  select count(distinct x) into v_count from unnest(p_entry_ids) x;
  if v_count <> cardinality(p_entry_ids) then raise exception 'Une même photo ne peut pas être inscrite deux fois.'; end if;
  if exists(select 1 from public.entries e where e.id=any(p_entry_ids) and e.status<>'approved')
     or (select count(*) from public.entries e where e.id=any(p_entry_ids)) <> cardinality(p_entry_ids) then
    raise exception 'Toutes les photos doivent exister et être validées.';
  end if;
  while v_size < v_count loop v_size := v_size*2; v_rounds := v_rounds+1; end loop;
  insert into public.snaparena_battles(title,category,created_by)
  values(trim(p_title),coalesce(nullif(trim(p_category),''),'Photographie'),auth.uid()) returning id into v_battle;

  for v_round in 1..v_rounds loop
    v_round_name := case
      when (v_size / power(2,v_round-1)::integer)=2 then 'Finale'
      when (v_size / power(2,v_round-1)::integer)=4 then 'Demi-finales'
      when (v_size / power(2,v_round-1)::integer)=8 then 'Quarts de finale'
      when (v_size / power(2,v_round-1)::integer)=16 then 'Huitièmes de finale'
      when (v_size / power(2,v_round-1)::integer)=32 then 'Seizièmes de finale'
      else 'Tour '||v_round
    end;
    for v_match in 1..(v_size / power(2,v_round)::integer) loop
      insert into public.snaparena_battle_matches(battle_id,round_number,round_name,match_number,status)
      values(v_battle,v_round,v_round_name,v_match,'waiting');
    end loop;
  end loop;

  -- Premier tour : les places libres sont des exemptions (BYE).
  for v_match in 1..(v_size/2) loop
    v_left := p_entry_ids[(v_match-1)*2+1];
    v_right := p_entry_ids[(v_match-1)*2+2];
    update public.snaparena_battle_matches set left_entry_id=v_left,right_entry_id=v_right,
      status=case when v_left is not null and v_right is not null then 'open' else 'finished' end,
      winner_entry_id=case when v_left is not null and v_right is null then v_left when v_right is not null and v_left is null then v_right else null end
    where battle_id=v_battle and round_number=1 and match_number=v_match;
  end loop;

  -- Propagation des exemptions : une place libre ne qualifie personne tant que l'autre match n'est pas terminé.
  for v_round in 1..(v_rounds-1) loop
    for v_match in 1..(v_size / power(2,v_round+1)::integer) loop
      select winner_entry_id,status into v_prev_left,v_prev_left_status from public.snaparena_battle_matches
       where battle_id=v_battle and round_number=v_round and match_number=(v_match*2-1);
      select winner_entry_id,status into v_prev_right,v_prev_right_status from public.snaparena_battle_matches
       where battle_id=v_battle and round_number=v_round and match_number=(v_match*2);
      update public.snaparena_battle_matches set left_entry_id=v_prev_left,right_entry_id=v_prev_right,
        status=case when v_prev_left_status='finished' and v_prev_right_status='finished'
                    then case when v_prev_left is not null and v_prev_right is not null then 'open' else 'finished' end
                    else 'waiting' end,
        winner_entry_id=case when v_prev_left_status='finished' and v_prev_right_status='finished'
                             and ((v_prev_left is null) <> (v_prev_right is null)) then coalesce(v_prev_left,v_prev_right) else null end
      where battle_id=v_battle and round_number=v_round+1 and match_number=v_match;
    end loop;
  end loop;
  update public.snaparena_battles set champion_entry_id=(select winner_entry_id from public.snaparena_battle_matches where battle_id=v_battle and round_number=v_rounds and match_number=1 and status='finished'),
    status=case when (select status from public.snaparena_battle_matches where battle_id=v_battle and round_number=v_rounds and match_number=1)='finished' then 'finished' else 'active' end,
    finished_at=case when (select status from public.snaparena_battle_matches where battle_id=v_battle and round_number=v_rounds and match_number=1)='finished' then now() else null end
  where id=v_battle;
  return v_battle;
end;
$$;

create or replace function public.set_snaparena_battle_match_result(p_match_id uuid, p_winner_entry_id uuid)
returns text
language plpgsql security definer set search_path=public,auth
as $$
declare
  v_match public.snaparena_battle_matches%rowtype;
  v_next public.snaparena_battle_matches%rowtype;
  v_next_round_count integer;
  v_next_match_no integer;
  v_side text;
  v_left uuid;
  v_right uuid;
  v_round_max integer;
begin
  if not public.snaparena_is_admin() then raise exception 'Action réservée à l’administration.'; end if;
  select * into v_match from public.snaparena_battle_matches where id=p_match_id for update;
  if not found or v_match.status<>'open' then raise exception 'Cette confrontation n’est pas ouverte.'; end if;
  if p_winner_entry_id not in (v_match.left_entry_id,v_match.right_entry_id) then raise exception 'Le gagnant doit être l’un des deux participants.'; end if;
  update public.snaparena_battle_matches set winner_entry_id=p_winner_entry_id,status='finished' where id=p_match_id;
  select max(round_number) into v_round_max from public.snaparena_battle_matches where battle_id=v_match.battle_id;
  if v_match.round_number=v_round_max then
    update public.snaparena_battles set champion_entry_id=p_winner_entry_id,status='finished',finished_at=now() where id=v_match.battle_id;
    return 'Champion du battle publié !';
  end if;
  v_next_match_no := (v_match.match_number+1)/2;
  v_side := case when mod(v_match.match_number,2)=1 then 'left' else 'right' end;
  select * into v_next from public.snaparena_battle_matches where battle_id=v_match.battle_id and round_number=v_match.round_number+1 and match_number=v_next_match_no for update;
  if v_side='left' then update public.snaparena_battle_matches set left_entry_id=p_winner_entry_id where id=v_next.id;
  else update public.snaparena_battle_matches set right_entry_id=p_winner_entry_id where id=v_next.id; end if;
  select left_entry_id,right_entry_id into v_left,v_right from public.snaparena_battle_matches where id=v_next.id;
  -- N'ouvrir le match suivant que lorsque les deux places sont remplies.
  if v_left is not null and v_right is not null then
    update public.snaparena_battle_matches set status='open' where id=v_next.id;
  end if;
  return 'Résultat publié et qualification mise à jour.';
end;
$$;

grant execute on function public.create_snaparena_battle(text,text,uuid[]) to authenticated;
grant execute on function public.set_snaparena_battle_match_result(uuid,uuid) to authenticated;
notify pgrst, 'reload schema';
