-- SNAPARENA WORLD CUP : moteur automatique
-- Exécution chaque minute par pg_cron.

alter table public.snaparena_world_cups
add column if not exists admin_notice text;


-- Décider du gagnant d'une confrontation à égalité.
create or replace function public.resolve_snaparena_world_cup_tie(
  p_match_id uuid,
  p_winner_participant_id uuid
)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_match public.snaparena_world_cup_matches%rowtype;
begin
  if not public.snaparena_is_admin() then
    raise exception 'Action réservée à l’administration.';
  end if;

  select * into v_match
  from public.snaparena_world_cup_matches
  where id = p_match_id
  for update;

  if not found
     or not v_match.needs_admin_decision
     or v_match.status <> 'open' then
    raise exception 'Cette confrontation ne nécessite pas de décision.';
  end if;

  if p_winner_participant_id is null
     or p_winner_participant_id not in (
       v_match.left_participant_id,
       v_match.right_participant_id
     ) then
    raise exception 'Le gagnant doit être l’un des deux participants.';
  end if;

  update public.snaparena_world_cup_matches
  set winner_participant_id = p_winner_participant_id,
      status = 'finished',
      needs_admin_decision = false
  where id = p_match_id;

  return 'Gagnant confirmé. La qualification sera prise en compte automatiquement.';
end;
$$;


-- Moteur interne appelé par pg_cron.
create or replace function public.process_snaparena_world_cup()
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_battle record;
  v_round record;
  v_match record;
  v_previous_round_status text;
  v_left_votes bigint;
  v_right_votes bigint;
  v_previous_max integer;
  v_error text;
  v_champion uuid;
begin

  -- 1. Clôture des inscriptions et tirage automatique à la date limite.
  for v_battle in
    select id
    from public.snaparena_world_cups
    where status = 'registration_open'
      and registration_deadline <= now()
    for update
  loop
    begin
      perform public.draw_snaparena_world_cup(v_battle.id);

      update public.snaparena_world_cups
      set admin_notice = null
      where id = v_battle.id;

    exception when others then
      get stacked diagnostics v_error = message_text;

      update public.snaparena_world_cups
      set admin_notice = v_error
      where id = v_battle.id;
    end;
  end loop;


  -- 2. Traitement des tournois dont le tirage est effectué.
  for v_battle in
    select id
    from public.snaparena_world_cups
    where status in ('draw_ready', 'in_progress')
    for update
  loop

    -- Les exemptions du premier tour gagnent automatiquement.
    update public.snaparena_world_cup_matches
    set winner_participant_id =
          coalesce(left_participant_id, right_participant_id)
    where battle_id = v_battle.id
      and status = 'finished'
      and winner_participant_id is null
      and (
        (left_participant_id is not null and right_participant_id is null)
        or
        (left_participant_id is null and right_participant_id is not null)
      );

    for v_round in
      select *
      from public.snaparena_world_cup_rounds
      where battle_id = v_battle.id
      order by round_number
      for update
    loop

      -- 3. Préparer le prochain tour lorsque le précédent est terminé.
      if v_round.status = 'scheduled'
         and now() >= v_round.scheduled_at - interval '1 hour' then

        if v_round.round_number = 1 then
          v_previous_round_status := 'completed';
        else
          select status into v_previous_round_status
          from public.snaparena_world_cup_rounds
          where battle_id = v_battle.id
            and round_number = v_round.round_number - 1;

          if v_previous_round_status = 'completed' then

            -- Copier les gagnants et leur photo dans le nouveau tour.
            insert into public.snaparena_world_cup_participants (
              battle_id,
              round_number,
              user_id,
              entry_id,
              display_name,
              country,
              photo_title,
              image_url
            )
            select
              oldp.battle_id,
              v_round.round_number,
              oldp.user_id,
              oldp.entry_id,
              oldp.display_name,
              oldp.country,
              oldp.photo_title,
              oldp.image_url
            from public.snaparena_world_cup_matches m
            join public.snaparena_world_cup_participants oldp
              on oldp.id = m.winner_participant_id
            where m.battle_id = v_battle.id
              and m.round_number = v_round.round_number - 1
              and m.status = 'finished'
            on conflict (battle_id, round_number, user_id)
            do nothing;

            -- Construire les confrontations du nouveau tour.
            update public.snaparena_world_cup_matches nextm
            set
              left_participant_id = (
                select newp.id
                from public.snaparena_world_cup_matches prevm
                join public.snaparena_world_cup_participants oldp
                  on oldp.id = prevm.winner_participant_id
                join public.snaparena_world_cup_participants newp
                  on newp.battle_id = oldp.battle_id
                 and newp.round_number = v_round.round_number
                 and newp.user_id = oldp.user_id
                where prevm.battle_id = v_battle.id
                  and prevm.round_number = v_round.round_number - 1
                  and prevm.match_number = (nextm.match_number * 2) - 1
              ),
              right_participant_id = (
                select newp.id
                from public.snaparena_world_cup_matches prevm
                join public.snaparena_world_cup_participants oldp
                  on oldp.id = prevm.winner_participant_id
                join public.snaparena_world_cup_participants newp
                  on newp.battle_id = oldp.battle_id
                 and newp.round_number = v_round.round_number
                 and newp.user_id = oldp.user_id
                where prevm.battle_id = v_battle.id
                  and prevm.round_number = v_round.round_number - 1
                  and prevm.match_number = nextm.match_number * 2
              )
            where nextm.battle_id = v_battle.id
              and nextm.round_number = v_round.round_number;

            -- Résoudre automatiquement les confrontations avec un ou zéro participant.
            update public.snaparena_world_cup_matches
            set winner_participant_id =
                  coalesce(left_participant_id, right_participant_id),
                status = 'finished'
            where battle_id = v_battle.id
              and round_number = v_round.round_number
              and status = 'waiting'
              and (
                left_participant_id is null
                or right_participant_id is null
              );


          end if;
        end if;

        if v_previous_round_status = 'completed' then
          update public.snaparena_world_cup_rounds
          set status = 'preparation',
              preparation_started_at = now(),
              preparation_ends_at = now() + interval '1 hour'
          where id = v_round.id;

          update public.snaparena_world_cups
          set status = 'in_progress'
          where id = v_battle.id;
        end if;
      end if;


      -- 4. Fin de l'heure de préparation : verrouillage des photos.
      if v_round.status = 'preparation'
         and v_round.preparation_ends_at <= now() then

        update public.snaparena_world_cup_participants
        set photo_locked_at = now()
        where battle_id = v_battle.id
          and round_number = v_round.round_number
          and photo_locked_at is null;

        update public.snaparena_world_cup_matches
        set status = 'open'
        where battle_id = v_battle.id
          and round_number = v_round.round_number
          and status = 'waiting'
          and left_participant_id is not null
          and right_participant_id is not null;

        update public.snaparena_world_cup_rounds
        set status = 'open',
            started_at = now(),
            ends_at = now() + make_interval(mins => duration_minutes)
        where id = v_round.id;

      end if;


      -- 5. Fin du vote à expiration du chronomètre.
      if v_round.status = 'open'
         and v_round.ends_at <= now() then

        for v_match in
          select id
          from public.snaparena_world_cup_matches
          where battle_id = v_battle.id
            and round_number = v_round.round_number
            and status = 'open'
            and needs_admin_decision = false
          for update
        loop
          select
            count(*) filter (where choice = 'left'),
            count(*) filter (where choice = 'right')
          into v_left_votes, v_right_votes
          from public.snaparena_world_cup_votes
          where match_id = v_match.id;

          if v_left_votes = v_right_votes then
            update public.snaparena_world_cup_matches
            set needs_admin_decision = true
            where id = v_match.id;
          else
            update public.snaparena_world_cup_matches
            set winner_participant_id =
                  case
                    when v_left_votes > v_right_votes
                      then left_participant_id
                    else right_participant_id
                  end,
                status = 'finished'
            where id = v_match.id;
          end if;
        end loop;

      end if;


      -- 6. Vérifier si tous les résultats du tour sont disponibles.
      if v_round.status in ('open', 'awaiting_admin') then

        if exists (
          select 1
          from public.snaparena_world_cup_matches
          where battle_id = v_battle.id
            and round_number = v_round.round_number
            and needs_admin_decision = true
        ) then

          update public.snaparena_world_cup_rounds
          set status = 'awaiting_admin'
          where id = v_round.id;

        elsif not exists (
          select 1
          from public.snaparena_world_cup_matches
          where battle_id = v_battle.id
            and round_number = v_round.round_number
            and status <> 'finished'
        ) then

          update public.snaparena_world_cup_rounds
          set status = 'completed'
          where id = v_round.id;

        end if;
      end if;

    end loop;


    -- 7. Déclarer le champion après la finale.
    select max(round_number)
    into v_previous_max
    from public.snaparena_world_cup_rounds
    where battle_id = v_battle.id;

    if exists (
      select 1
      from public.snaparena_world_cup_rounds
      where battle_id = v_battle.id
        and round_number = v_previous_max
        and status = 'completed'
    ) then

      select p.user_id
      into v_champion
      from public.snaparena_world_cup_matches m
      join public.snaparena_world_cup_participants p
        on p.id = m.winner_participant_id
      where m.battle_id = v_battle.id
        and m.round_number = v_previous_max
        and m.match_number = 1;

      if v_champion is not null then
        update public.snaparena_world_cups
        set status = 'finished',
            champion_user_id = v_champion
        where id = v_battle.id;
      end if;

    end if;

  end loop;
end;
$$;


-- Permissions.
revoke all on function public.resolve_snaparena_world_cup_tie(uuid,uuid) from public;
grant execute on function public.resolve_snaparena_world_cup_tie(uuid,uuid) to authenticated;

revoke all on function public.process_snaparena_world_cup() from public;


-- Planifier le moteur chaque minute.
do $$
declare
  v_job_id bigint;
begin
  select jobid into v_job_id
  from cron.job
  where jobname = 'snaparena-world-cup-engine';

  if v_job_id is not null then
    perform cron.unschedule(v_job_id);
  end if;

  perform cron.schedule(
    'snaparena-world-cup-engine',
    '* * * * *',
    'select public.process_snaparena_world_cup();'
  );
end;
$$;

notify pgrst, 'reload schema';
