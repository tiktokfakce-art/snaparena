-- SNAPARENA WORLD CUP : tirage aléatoire et changement de photo.

create or replace function public.draw_snaparena_world_cup(
  p_battle_id uuid
)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_battle public.snaparena_world_cups%rowtype;
  v_selected_ids uuid[];
  v_participant_ids uuid[];
  v_count integer;
  v_size integer := 1;
  v_rounds integer := 0;
  v_round integer;
  v_match integer;
  v_left uuid;
  v_right uuid;
begin
  -- Les utilisateurs connectés doivent être administrateurs.
  -- Le moteur serveur (pg_cron), sans session utilisateur, peut aussi lancer le tirage.
  if auth.uid() is not null and not public.snaparena_is_admin() then
    raise exception 'Action réservée à l’administration.';
  end if;

  select * into v_battle
  from public.snaparena_world_cups
  where id = p_battle_id
  for update;

  if not found then
    raise exception 'Tournoi introuvable.';
  end if;

  if v_battle.status <> 'registration_open' then
    raise exception 'Le tirage a déjà été effectué ou les inscriptions sont fermées.';
  end if;

  if now() < v_battle.registration_deadline then
    raise exception 'Attends la clôture des inscriptions avant le tirage.';
  end if;

  -- Sélection aléatoire de 32 inscriptions au maximum.
  select array_agg(id)
  into v_selected_ids
  from (
    select r.id
    from public.snaparena_world_cup_registrations r
    join public.entries e on e.id = r.entry_id
    where r.battle_id = p_battle_id
      and r.status = 'approved'
      and e.status = 'approved'
    order by random()
    limit 32
  ) selected;

  v_count := coalesce(cardinality(v_selected_ids), 0);

  if v_count < 4 then
    raise exception 'Il faut au moins 4 participants avec une photo validée. Participants disponibles : %.', v_count;
  end if;

  -- Enregistrer définitivement les sélectionnés et les non-sélectionnés.
  update public.snaparena_world_cup_registrations
  set status = case
    when id = any(v_selected_ids) then 'selected'
    else 'not_selected'
  end
  where battle_id = p_battle_id
    and status = 'approved';

  -- Créer la photographie de référence de chaque participant au premier tour.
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
    p_battle_id,
    1,
    r.user_id,
    e.id,
    coalesce(nullif(p.display_name, ''), e.title),
    p.country,
    e.title,
    e.image_url
  from public.snaparena_world_cup_registrations r
  join public.entries e on e.id = r.entry_id
  left join public.profiles p on p.id = r.user_id
  where r.id = any(v_selected_ids);

  -- Calculer le tableau à élimination directe.
  while v_size < v_count loop
    v_size := v_size * 2;
    v_rounds := v_rounds + 1;
  end loop;

  if (
    select count(*)
    from public.snaparena_world_cup_rounds
    where battle_id = p_battle_id
      and round_number <= v_rounds
  ) <> v_rounds then
    raise exception 'Le calendrier ne contient pas assez de tours pour ce nombre de participants.';
  end if;

  -- Supprimer les tours inutiles du calendrier.
  delete from public.snaparena_world_cup_rounds
  where battle_id = p_battle_id
    and round_number > v_rounds;

  -- Adapter les noms des tours au nombre réel de participants.
  update public.snaparena_world_cup_rounds
  set round_name = case
    when round_number = v_rounds then 'Finale'
    when v_rounds - round_number = 1 then 'Demi-finales'
    when v_rounds - round_number = 2 then 'Quarts de finale'
    when v_rounds - round_number = 3 then 'Huitièmes de finale'
    when v_rounds - round_number = 4 then 'Seizièmes de finale'
    else 'Tour ' || round_number
  end
  where battle_id = p_battle_id;

  -- Tirage aléatoire définitif des places.
  select array_agg(id order by random())
  into v_participant_ids
  from public.snaparena_world_cup_participants
  where battle_id = p_battle_id
    and round_number = 1;

  -- Préparer les confrontations du premier tour.
  for v_match in 1..(v_size / 2) loop
    v_left := v_participant_ids[(v_match * 2) - 1];
    v_right := v_participant_ids[v_match * 2];

    insert into public.snaparena_world_cup_matches (
      battle_id,
      round_number,
      match_number,
      left_participant_id,
      right_participant_id,
      winner_participant_id,
      status
    )
    values (
      p_battle_id,
      1,
      v_match,
      v_left,
      v_right,
      case
        when v_left is not null and v_right is null then v_left
        when v_right is not null and v_left is null then v_right
        else null
      end,
      case
        when v_left is not null and v_right is not null then 'waiting'
        else 'finished'
      end
    );
  end loop;

  -- Préparer les cases des tours suivants.
  for v_round in 2..v_rounds loop
    for v_match in 1..(v_size / power(2, v_round)::integer) loop
      insert into public.snaparena_world_cup_matches (
        battle_id,
        round_number,
        match_number,
        status
      )
      values (
        p_battle_id,
        v_round,
        v_match,
        'waiting'
      );
    end loop;
  end loop;

  update public.snaparena_world_cups
  set status = 'draw_ready',
      draw_at = now()
  where id = p_battle_id;

  return format(
    'Tirage terminé : %s participants sélectionnés sur un maximum de 32.',
    v_count
  );
end;
$$;


-- Remplacement de la photo pendant la préparation d'un tour.
-- L'image doit provenir du Cloudinary SNAPARENA.

create or replace function public.update_snaparena_world_cup_photo(
  p_battle_id uuid,
  p_round_number integer,
  p_photo_title text,
  p_image_url text
)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_round public.snaparena_world_cup_rounds%rowtype;
begin
  if auth.uid() is null then
    raise exception 'Connecte-toi pour modifier ta photo.';
  end if;

  if not public.snaparena_is_member() then
    raise exception 'Seuls les membres SNAPARENA peuvent modifier leur photo.';
  end if;

  if coalesce(trim(p_photo_title), '') = '' then
    raise exception 'Le titre de la photo est obligatoire.';
  end if;

  if p_image_url is null
     or p_image_url not like 'https://res.cloudinary.com/ojcqjohl/image/upload/%' then
    raise exception 'Cette photo ne provient pas du Cloudinary SNAPARENA.';
  end if;

  select * into v_round
  from public.snaparena_world_cup_rounds
  where battle_id = p_battle_id
    and round_number = p_round_number
  for update;

  if not found
     or v_round.status <> 'preparation'
     or v_round.preparation_ends_at is null
     or now() >= v_round.preparation_ends_at then
    raise exception 'La période de changement des photos est terminée ou n’a pas commencé.';
  end if;

  update public.snaparena_world_cup_participants
  set photo_title = trim(p_photo_title),
      image_url = p_image_url,
      entry_id = null,
      photo_locked_at = null
  where battle_id = p_battle_id
    and round_number = p_round_number
    and user_id = auth.uid();

  if not found then
    raise exception 'Tu ne participes pas à ce tour.';
  end if;

  return 'Ta photo de compétition a été mise à jour.';
end;
$$;


revoke all on function public.draw_snaparena_world_cup(uuid) from public;
revoke all on function public.update_snaparena_world_cup_photo(uuid,integer,text,text) from public;

grant execute on function public.draw_snaparena_world_cup(uuid) to authenticated;
grant execute on function public.update_snaparena_world_cup_photo(uuid,integer,text,text) to authenticated;

notify pgrst, 'reload schema';
