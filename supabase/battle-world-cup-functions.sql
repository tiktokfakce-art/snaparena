-- SNAPARENA WORLD CUP : création et inscriptions

-- Création d'un tournoi par le fondateur ou un administrateur.
-- p_schedule contient les horaires et durées de tous les tours.

create or replace function public.create_snaparena_world_cup(
  p_title text,
  p_category text,
  p_registration_deadline timestamptz,
  p_first_round_at timestamptz,
  p_schedule jsonb
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_battle_id uuid;
  v_item jsonb;
  v_count integer := 0;
  v_first_time timestamptz;
begin
  if not public.snaparena_is_admin() then
    raise exception 'Action réservée à l’administration.';
  end if;

  if coalesce(trim(p_title), '') = '' then
    raise exception 'Le nom du tournoi est obligatoire.';
  end if;

  if p_registration_deadline <= now() then
    raise exception 'La date limite des inscriptions doit être dans le futur.';
  end if;

  if p_first_round_at < p_registration_deadline + interval '1 hour' then
    raise exception 'Le premier tour doit commencer au moins une heure après la clôture des inscriptions.';
  end if;

  if p_schedule is null or jsonb_typeof(p_schedule) is distinct from 'array' then
    raise exception 'Le programme des tours est invalide.';
  end if;

  v_count := jsonb_array_length(p_schedule);

  if v_count < 2 or v_count > 5 then
    raise exception 'Le programme doit prévoir entre 2 et 5 tours.';
  end if;

  if exists (
    select 1
    from jsonb_array_elements(p_schedule) x
    where coalesce((x->>'round_number')::integer, 0) < 1
       or coalesce((x->>'duration_minutes')::integer, 0) < 1
       or nullif(x->>'scheduled_at', '') is null
       or nullif(x->>'round_name', '') is null
  ) then
    raise exception 'Un horaire ou une durée de tour est invalide.';
  end if;

  if (
    select count(distinct (x->>'round_number')::integer)
    from jsonb_array_elements(p_schedule) x
  ) <> v_count then
    raise exception 'Chaque numéro de tour doit être unique.';
  end if;

  if exists (
    select 1
    from jsonb_array_elements(p_schedule) x
    where (x->>'round_number')::integer > v_count
  ) then
    raise exception 'Les numéros de tours doivent être consécutifs.';
  end if;

  select (x->>'scheduled_at')::timestamptz
  into v_first_time
  from jsonb_array_elements(p_schedule) x
  where (x->>'round_number')::integer = 1;

  if v_first_time is distinct from p_first_round_at then
    raise exception 'La date du premier tour doit correspondre au programme.';
  end if;

  if exists (
    select 1
    from (
      select
        (x->>'round_number')::integer as round_number,
        (x->>'scheduled_at')::timestamptz as scheduled_at,
        lag((x->>'scheduled_at')::timestamptz) over (
          order by (x->>'round_number')::integer
        ) as previous_at
      from jsonb_array_elements(p_schedule) x
    ) schedule_order
    where scheduled_at < p_first_round_at
       or (previous_at is not null and scheduled_at <= previous_at)
  ) then
    raise exception 'Les dates des tours doivent être strictement croissantes.';
  end if;

  insert into public.snaparena_world_cups (
    title,
    category,
    registration_deadline,
    first_round_at,
    created_by
  )
  values (
    trim(p_title),
    coalesce(nullif(trim(p_category), ''), 'Style vestimentaire'),
    p_registration_deadline,
    p_first_round_at,
    auth.uid()
  )
  returning id into v_battle_id;

  for v_item in
    select value
    from jsonb_array_elements(p_schedule)
    order by (value->>'round_number')::integer
  loop
    insert into public.snaparena_world_cup_rounds (
      battle_id,
      round_number,
      round_name,
      scheduled_at,
      duration_minutes
    )
    values (
      v_battle_id,
      (v_item->>'round_number')::integer,
      v_item->>'round_name',
      (v_item->>'scheduled_at')::timestamptz,
      (v_item->>'duration_minutes')::integer
    );
  end loop;

  return v_battle_id;
end;
$$;


-- Inscription d'un membre avec une photo déjà validée.
-- Le membre ne peut inscrire que sa propre photo.

create or replace function public.register_snaparena_world_cup(
  p_battle_id uuid,
  p_entry_id uuid
)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_deadline timestamptz;
  v_status text;
  v_owner uuid;
  v_entry_status text;
begin
  if auth.uid() is null then
    raise exception 'Connecte-toi pour participer.';
  end if;

  if not public.snaparena_is_member() then
    raise exception 'Seuls les membres SNAPARENA peuvent participer.';
  end if;

  select registration_deadline, status
  into v_deadline, v_status
  from public.snaparena_world_cups
  where id = p_battle_id
  for update;

  if not found then
    raise exception 'Ce tournoi n’existe pas.';
  end if;

  if v_status <> 'registration_open' or now() >= v_deadline then
    raise exception 'Les inscriptions à ce tournoi sont fermées.';
  end if;

  select user_id, status
  into v_owner, v_entry_status
  from public.entries
  where id = p_entry_id;

  if not found or v_owner <> auth.uid() then
    raise exception 'Cette photo ne t’appartient pas.';
  end if;

  if v_entry_status <> 'approved' then
    raise exception 'La photo doit être validée avant son inscription.';
  end if;

  insert into public.snaparena_world_cup_registrations (
    battle_id,
    user_id,
    entry_id,
    status
  )
  values (
    p_battle_id,
    auth.uid(),
    p_entry_id,
    'approved'
  )
  on conflict (battle_id, user_id)
  do update set
    entry_id = excluded.entry_id,
    status = 'approved',
    registered_at = now();

  return 'Inscription enregistrée.';
end;
$$;


-- Seuls les administrateurs peuvent consulter la liste complète
-- des inscriptions via cette fonction.

create or replace function public.list_snaparena_world_cup_registrations(
  p_battle_id uuid
)
returns table (
  registration_id uuid,
  user_id uuid,
  entry_id uuid,
  participant_name text,
  country text,
  image_url text,
  registration_status text,
  registered_at timestamptz
)
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not public.snaparena_is_admin() then
    raise exception 'Action réservée à l’administration.';
  end if;

  return query
  select
    r.id,
    r.user_id,
    r.entry_id,
    coalesce(p.display_name, e.title),
    p.country,
    e.image_url,
    r.status,
    r.registered_at
  from public.snaparena_world_cup_registrations r
  join public.entries e on e.id = r.entry_id
  left join public.profiles p on p.id = r.user_id
  where r.battle_id = p_battle_id
  order by r.registered_at;
end;
$$;


revoke all on function public.create_snaparena_world_cup(text,text,timestamptz,timestamptz,jsonb) from public;
revoke all on function public.register_snaparena_world_cup(uuid,uuid) from public;
revoke all on function public.list_snaparena_world_cup_registrations(uuid) from public;

grant execute on function public.create_snaparena_world_cup(text,text,timestamptz,timestamptz,jsonb) to authenticated;
grant execute on function public.register_snaparena_world_cup(uuid,uuid) to authenticated;
grant execute on function public.list_snaparena_world_cup_registrations(uuid) to authenticated;

notify pgrst, 'reload schema';
