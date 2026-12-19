-- SNAPARENA WORLD CUP : NOTIFICATIONS AUTOMATIQUES
-- Migration indépendante : conserve les données existantes.

create table if not exists public.snaparena_notifications (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  notification_type text not null,
  title text not null,
  message text not null,
  battle_id uuid references public.snaparena_world_cups(id) on delete cascade,
  round_number integer,
  match_id uuid references public.snaparena_world_cup_matches(id) on delete cascade,
  dedupe_key text not null,
  read_at timestamptz,
  created_at timestamptz not null default now(),
  unique(user_id, dedupe_key)
);

create index if not exists snaparena_notifications_user_date_idx
on public.snaparena_notifications(user_id, created_at desc);

create index if not exists snaparena_notifications_unread_idx
on public.snaparena_notifications(user_id, read_at)
where read_at is null;

alter table public.snaparena_notifications enable row level security;

drop policy if exists "Members read own notifications"
on public.snaparena_notifications;

create policy "Members read own notifications"
on public.snaparena_notifications
for select
to authenticated
using (user_id = (select auth.uid()));

drop policy if exists "Members mark own notifications read"
on public.snaparena_notifications;

create policy "Members mark own notifications read"
on public.snaparena_notifications
for update
to authenticated
using (user_id = (select auth.uid()))
with check (user_id = (select auth.uid()));

revoke all on public.snaparena_notifications from anon, authenticated;
grant select on public.snaparena_notifications to authenticated;
grant update (read_at) on public.snaparena_notifications to authenticated;

-- Fonction centrale de création des notifications.
create or replace function public.create_snaparena_notification(
  p_user_id uuid,
  p_type text,
  p_title text,
  p_message text,
  p_dedupe_key text,
  p_battle_id uuid default null,
  p_round_number integer default null,
  p_match_id uuid default null
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if p_user_id is null or p_dedupe_key is null then
    return;
  end if;

  insert into public.snaparena_notifications (
    user_id,
    notification_type,
    title,
    message,
    battle_id,
    round_number,
    match_id,
    dedupe_key
  )
  values (
    p_user_id,
    p_type,
    p_title,
    p_message,
    p_battle_id,
    p_round_number,
    p_match_id,
    p_dedupe_key
  )
  on conflict (user_id, dedupe_key) do nothing;
end;
$$;

revoke all on function public.create_snaparena_notification(
  uuid,text,text,text,text,uuid,integer,uuid
) from public, anon, authenticated;

-- 1. Inscription sélectionnée ou non retenue.
create or replace function public.notify_snaparena_registration()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_title text;
  v_message text;
begin
  if new.status is not distinct from old.status then
    return new;
  end if;

  if new.status = 'selected' then
    v_title := 'Tu es sélectionné !';
    v_message := 'Félicitations ! Tu participeras à la SNAPARENA World Cup.';
  elsif new.status = 'not_selected' then
    v_title := 'Résultat des inscriptions';
    v_message := 'Tu ne fais pas partie des participants retenus pour cette World Cup.';
  else
    return new;
  end if;

  perform public.create_snaparena_notification(
    new.user_id,
    'registration',
    v_title,
    v_message,
    'wc-registration:' || new.id::text || ':' || new.status,
    new.battle_id
  );

  return new;
end;
$$;

drop trigger if exists snaparena_registration_notification
on public.snaparena_world_cup_registrations;

create trigger snaparena_registration_notification
after update of status
on public.snaparena_world_cup_registrations
for each row
execute function public.notify_snaparena_registration();

-- 2. Préparation des photos et ouverture d'un nouveau tour.
create or replace function public.notify_snaparena_round()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_battle_title text;
  v_user record;
begin
  if new.status is not distinct from old.status then
    return new;
  end if;

  if new.status not in ('preparation', 'open') then
    return new;
  end if;

  select title into v_battle_title
  from public.snaparena_world_cups
  where id = new.battle_id;

  for v_user in
    select distinct user_id
    from public.snaparena_world_cup_participants
    where battle_id = new.battle_id
      and round_number = new.round_number
  loop
    if new.status = 'preparation' then
      perform public.create_snaparena_notification(
        v_user.user_id,
        'photo_preparation',
        'Prépare ta photo !',
        'Tu es qualifié(e) pour le tour ' || new.round_name ||
        ' de ' || coalesce(v_battle_title, 'la World Cup') ||
        '. Tu disposes d’une heure pour conserver ou remplacer ta photo.',
        'wc-round-preparation:' || new.id::text,
        new.battle_id,
        new.round_number
      );
    else
      perform public.create_snaparena_notification(
        v_user.user_id,
        'round_started',
        'Nouveau tour commencé !',
        'Les votes du tour ' || new.round_name ||
        ' de ' || coalesce(v_battle_title, 'la World Cup') ||
        ' sont maintenant ouverts.',
        'wc-round-open:' || new.id::text,
        new.battle_id,
        new.round_number
      );
    end if;
  end loop;

  return new;
end;
$$;

drop trigger if exists snaparena_round_notification
on public.snaparena_world_cup_rounds;

create trigger snaparena_round_notification
after update of status
on public.snaparena_world_cup_rounds
for each row
execute function public.notify_snaparena_round();

-- 3. Victoire, qualification, élimination et égalité à départager.
create or replace function public.notify_snaparena_match()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_winner_user uuid;
  v_loser_user uuid;
  v_winner_name text;
  v_battle_title text;
  v_admin record;
  v_new_tie boolean := false;
  v_new_winner boolean := false;
begin
  if tg_op = 'INSERT' then
    v_new_tie := new.needs_admin_decision;
    v_new_winner := new.winner_participant_id is not null
                    and new.left_participant_id is not null
                    and new.right_participant_id is not null
                    and new.status = 'finished';
  else
    v_new_tie := new.needs_admin_decision
                 and old.needs_admin_decision is distinct from true;
    v_new_winner := new.winner_participant_id is not null
                    and new.left_participant_id is not null
                    and new.right_participant_id is not null
                    and new.status = 'finished'
                    and new.winner_participant_id is distinct from old.winner_participant_id;
  end if;

  select title into v_battle_title
  from public.snaparena_world_cups
  where id = new.battle_id;

  if v_new_tie then
    for v_admin in
      select id
      from public.profiles
      where role in ('admin', 'founder')
    loop
      perform public.create_snaparena_notification(
        v_admin.id,
        'tie',
        'Égalité à départager',
        'Un match de ' || coalesce(v_battle_title, 'la World Cup') ||
        ' nécessite une décision administrative.',
        'wc-match-tie:' || new.id::text,
        new.battle_id,
        new.round_number,
        new.id
      );
    end loop;
  end if;

  if not v_new_winner then
    return new;
  end if;

  select user_id, display_name
  into v_winner_user, v_winner_name
  from public.snaparena_world_cup_participants
  where id = new.winner_participant_id;

  if v_winner_user is null then
    return new;
  end if;

  perform public.create_snaparena_notification(
    v_winner_user,
    'qualification',
    'Victoire ! Tu es qualifié(e) !',
    'Félicitations ' || coalesce(v_winner_name, '') ||
    ' ! Tu remportes ton match et avances dans ' ||
    coalesce(v_battle_title, 'la World Cup') || '.',
    'wc-match-winner:' || new.id::text,
    new.battle_id,
    new.round_number,
    new.id
  );

  if new.left_participant_id = new.winner_participant_id then
    select user_id into v_loser_user
    from public.snaparena_world_cup_participants
    where id = new.right_participant_id;
  elsif new.right_participant_id = new.winner_participant_id then
    select user_id into v_loser_user
    from public.snaparena_world_cup_participants
    where id = new.left_participant_id;
  end if;

  if v_loser_user is not null then
    perform public.create_snaparena_notification(
      v_loser_user,
      'elimination',
      'Fin de ton parcours',
      'Ton match est terminé. Tu es éliminé(e) de ' ||
      coalesce(v_battle_title, 'la World Cup') ||
      '. Merci d’avoir participé à SNAPARENA.',
      'wc-match-loser:' || new.id::text,
      new.battle_id,
      new.round_number,
      new.id
    );
  end if;

  return new;
end;
$$;

drop trigger if exists snaparena_match_notification
on public.snaparena_world_cup_matches;

create trigger snaparena_match_notification
after insert or update of winner_participant_id, needs_admin_decision, status
on public.snaparena_world_cup_matches
for each row
execute function public.notify_snaparena_match();

-- 4. Annonce officielle du champion à tous les participants.
create or replace function public.notify_snaparena_champion()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_champion_name text;
  v_battle_title text;
  v_user record;
begin
  if new.status <> 'finished'
     or old.status = 'finished'
     or new.champion_user_id is null then
    return new;
  end if;

  select title into v_battle_title
  from public.snaparena_world_cups
  where id = new.id;

  select display_name into v_champion_name
  from public.profiles
  where id = new.champion_user_id;

  for v_user in
    select distinct user_id
    from public.snaparena_world_cup_participants
    where battle_id = new.id
  loop
    if v_user.user_id = new.champion_user_id then
      perform public.create_snaparena_notification(
        v_user.user_id,
        'champion',
        'Tu es le champion !',
        'Félicitations ! Tu remportes officiellement ' ||
        coalesce(v_battle_title, 'la World Cup') ||
        '. Tu entres dans l’histoire de SNAPARENA !',
        'wc-champion:' || new.id::text,
        new.id
      );
    else
      perform public.create_snaparena_notification(
        v_user.user_id,
        'tournament_finished',
        'World Cup terminée',
        'Le tournoi est terminé. Champion : ' ||
        coalesce(v_champion_name, 'Champion SNAPARENA') || '.',
        'wc-finished:' || new.id::text,
        new.id
      );
    end if;
  end loop;

  return new;
end;
$$;

drop trigger if exists snaparena_champion_notification
on public.snaparena_world_cups;

create trigger snaparena_champion_notification
after update of status, champion_user_id
on public.snaparena_world_cups
for each row
execute function public.notify_snaparena_champion();

-- Permissions minimales sur les fonctions de déclenchement.
revoke all on function public.notify_snaparena_registration() from public, anon, authenticated;
revoke all on function public.notify_snaparena_round() from public, anon, authenticated;
revoke all on function public.notify_snaparena_match() from public, anon, authenticated;
revoke all on function public.notify_snaparena_champion() from public, anon, authenticated;

notify pgrst, 'reload schema';
