-- SNAPARENA WORLD CUP
-- Nouvelle structure indépendante des anciens battles et des duels.

create table if not exists public.snaparena_world_cups (
  id uuid primary key default gen_random_uuid(),
  title text not null,
  category text not null default 'Style vestimentaire',
  status text not null default 'registration_open'
    check (status in (
      'registration_open',
      'draw_ready',
      'in_progress',
      'finished',
      'cancelled'
    )),
  registration_deadline timestamptz not null,
  first_round_at timestamptz not null,
  min_participants integer not null default 4
    check (min_participants = 4),
  max_participants integer not null default 32
    check (max_participants = 32),
  draw_at timestamptz,
  champion_user_id uuid references auth.users(id),
  created_by uuid references auth.users(id),
  created_at timestamptz not null default now()
);

create table if not exists public.snaparena_world_cup_registrations (
  id uuid primary key default gen_random_uuid(),
  battle_id uuid not null
    references public.snaparena_world_cups(id) on delete cascade,
  user_id uuid not null references auth.users(id),
  entry_id uuid not null references public.entries(id),
  status text not null default 'pending'
    check (status in (
      'pending',
      'approved',
      'selected',
      'not_selected',
      'rejected'
    )),
  registered_at timestamptz not null default now(),
  unique (battle_id, user_id)
);

create table if not exists public.snaparena_world_cup_rounds (
  id uuid primary key default gen_random_uuid(),
  battle_id uuid not null
    references public.snaparena_world_cups(id) on delete cascade,
  round_number integer not null check (round_number > 0),
  round_name text not null,
  scheduled_at timestamptz not null,
  duration_minutes integer not null check (duration_minutes > 0),
  preparation_minutes integer not null default 60
    check (preparation_minutes = 60),
  status text not null default 'scheduled'
    check (status in (
      'scheduled',
      'preparation',
      'open',
      'awaiting_admin',
      'completed'
    )),
  preparation_started_at timestamptz,
  preparation_ends_at timestamptz,
  started_at timestamptz,
  ends_at timestamptz,
  created_at timestamptz not null default now(),
  unique (battle_id, round_number)
);

create table if not exists public.snaparena_world_cup_participants (
  id uuid primary key default gen_random_uuid(),
  battle_id uuid not null
    references public.snaparena_world_cups(id) on delete cascade,
  round_number integer not null,
  user_id uuid not null references auth.users(id),
  entry_id uuid references public.entries(id),
  display_name text not null,
  country text,
  photo_title text not null,
  image_url text not null,
  photo_locked_at timestamptz,
  created_at timestamptz not null default now(),
  unique (battle_id, round_number, user_id)
);

create table if not exists public.snaparena_world_cup_matches (
  id uuid primary key default gen_random_uuid(),
  battle_id uuid not null
    references public.snaparena_world_cups(id) on delete cascade,
  round_number integer not null,
  match_number integer not null check (match_number > 0),
  left_participant_id uuid
    references public.snaparena_world_cup_participants(id),
  right_participant_id uuid
    references public.snaparena_world_cup_participants(id),
  winner_participant_id uuid
    references public.snaparena_world_cup_participants(id),
  status text not null default 'waiting'
    check (status in ('waiting', 'open', 'finished')),
  needs_admin_decision boolean not null default false,
  created_at timestamptz not null default now(),
  unique (battle_id, round_number, match_number)
);

create table if not exists public.snaparena_world_cup_votes (
  id uuid primary key default gen_random_uuid(),
  match_id uuid not null
    references public.snaparena_world_cup_matches(id) on delete cascade,
  voter_email text not null,
  choice text not null check (choice in ('left', 'right')),
  created_at timestamptz not null default now(),
  unique (match_id, voter_email)
);

-- Index pour accélérer les recherches et les comptes à rebours.

create index if not exists snaparena_world_cups_status_idx
  on public.snaparena_world_cups(status, registration_deadline);

create index if not exists snaparena_world_registrations_idx
  on public.snaparena_world_cup_registrations(battle_id, status);

create index if not exists snaparena_world_rounds_idx
  on public.snaparena_world_cup_rounds(battle_id, round_number, status);

create index if not exists snaparena_world_participants_idx
  on public.snaparena_world_cup_participants(battle_id, round_number);

create index if not exists snaparena_world_matches_idx
  on public.snaparena_world_cup_matches(battle_id, round_number, match_number);

create index if not exists snaparena_world_votes_idx
  on public.snaparena_world_cup_votes(match_id);

-- Permissions minimales : les écritures passent par les fonctions sécurisées.
revoke all privileges on table
  public.snaparena_world_cups,
  public.snaparena_world_cup_registrations,
  public.snaparena_world_cup_rounds,
  public.snaparena_world_cup_participants,
  public.snaparena_world_cup_matches,
  public.snaparena_world_cup_votes
from anon, authenticated;

-- Sécurité RLS.

alter table public.snaparena_world_cups enable row level security;
alter table public.snaparena_world_cup_registrations enable row level security;
alter table public.snaparena_world_cup_rounds enable row level security;
alter table public.snaparena_world_cup_participants enable row level security;
alter table public.snaparena_world_cup_matches enable row level security;
alter table public.snaparena_world_cup_votes enable row level security;

drop policy if exists "world cups public read"
  on public.snaparena_world_cups;
create policy "world cups public read"
  on public.snaparena_world_cups
  for select using (true);

drop policy if exists "world registrations public read"
  on public.snaparena_world_cup_registrations;
drop policy if exists "world registrations private read"
  on public.snaparena_world_cup_registrations;
create policy "world registrations private read"
  on public.snaparena_world_cup_registrations
  for select to authenticated
  using (
    user_id = auth.uid()
    or public.snaparena_is_admin()
  );

drop policy if exists "world rounds public read"
  on public.snaparena_world_cup_rounds;
create policy "world rounds public read"
  on public.snaparena_world_cup_rounds
  for select using (true);

drop policy if exists "world participants public read"
  on public.snaparena_world_cup_participants;
create policy "world participants public read"
  on public.snaparena_world_cup_participants
  for select using (true);

drop policy if exists "world matches public read"
  on public.snaparena_world_cup_matches;
create policy "world matches public read"
  on public.snaparena_world_cup_matches
  for select using (true);

drop policy if exists "world votes public read"
  on public.snaparena_world_cup_votes;

-- Les votes individuels et les e-mails restent privés.
revoke select on public.snaparena_world_cup_votes
  from anon, authenticated;

-- Seuls les totaux sont visibles publiquement.
create or replace view public.snaparena_world_cup_vote_counts
with (security_invoker = false) as
select
  match_id,
  count(*) filter (where choice = 'left')::bigint as left_votes,
  count(*) filter (where choice = 'right')::bigint as right_votes
from public.snaparena_world_cup_votes
group by match_id;

grant select on public.snaparena_world_cup_vote_counts
  to anon, authenticated;

-- Un vote est possible uniquement si le match et son tour sont ouverts,
-- et si la durée officielle du tour n'est pas expirée.

drop policy if exists "world verified votes only"
  on public.snaparena_world_cup_votes;

create policy "world verified votes only"
  on public.snaparena_world_cup_votes
  for insert to authenticated
  with check (
    lower(voter_email) =
      lower(coalesce(auth.jwt() ->> 'email', ''))
    and auth.jwt() ->> 'email' is not null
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

grant select on
  public.snaparena_world_cups,
  public.snaparena_world_cup_registrations,
  public.snaparena_world_cup_rounds,
  public.snaparena_world_cup_participants,
  public.snaparena_world_cup_matches
to anon, authenticated;

grant insert on public.snaparena_world_cup_votes to authenticated;

notify pgrst, 'reload schema';
