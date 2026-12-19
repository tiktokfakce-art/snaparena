-- SNAPARENA : résultats officiels et classement des victoires
-- Migration additive : conserve les duels, votes et participations existants.
-- À exécuter UNE SEULE FOIS dans Supabase > SQL Editor.

ALTER TABLE public.duels
  ADD COLUMN IF NOT EXISTS winner_entry_id uuid NULL
    REFERENCES public.entries(id) ON DELETE SET NULL,
  ADD COLUMN IF NOT EXISTS completed_at timestamptz NULL;

CREATE INDEX IF NOT EXISTS duels_winner_entry_idx
  ON public.duels(winner_entry_id)
  WHERE winner_entry_id IS NOT NULL;

-- Un résultat ne peut être publié que par un administrateur/fondateur
-- et le gagnant doit obligatoirement être l'un des deux participants.
CREATE OR REPLACE FUNCTION public.set_snaparena_duel_result(
  p_duel_id uuid,
  p_winner_entry_id uuid
)
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  duel_row public.duels%ROWTYPE;
BEGIN
  IF NOT public.snaparena_is_admin() THEN
    RAISE EXCEPTION 'Action réservée à l’administration SNAPARENA.';
  END IF;

  SELECT * INTO duel_row
  FROM public.duels
  WHERE id = p_duel_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Duel introuvable.';
  END IF;

  IF p_winner_entry_id IS NOT NULL
     AND p_winner_entry_id NOT IN (duel_row.left_entry_id, duel_row.right_entry_id) THEN
    RAISE EXCEPTION 'Le gagnant doit être l’un des deux participants du duel.';
  END IF;

  UPDATE public.duels
  SET winner_entry_id = p_winner_entry_id,
      status = 'finished',
      completed_at = now()
  WHERE id = p_duel_id;

  RETURN CASE
    WHEN p_winner_entry_id IS NULL THEN 'Duel clôturé sans gagnant.'
    ELSE 'Résultat du duel publié.'
  END;
END;
$$;

REVOKE ALL ON FUNCTION public.set_snaparena_duel_result(uuid, uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.set_snaparena_duel_result(uuid, uuid) TO authenticated;

-- Permet aux administrateurs d'enregistrer les résultats via la fonction contrôlée.
-- L'application ne reçoit pas de droit UPDATE direct sur les duels.

CREATE OR REPLACE VIEW public.snaparena_leaderboard
WITH (security_invoker = true) AS
SELECT
  p.id AS user_id,
  p.display_name,
  p.country,
  p.avatar_url,
  COUNT(d.id)::bigint AS wins
FROM public.duels d
JOIN public.entries e ON e.id = d.winner_entry_id
JOIN public.profiles p ON p.id = e.user_id
WHERE d.status = 'finished'
  AND d.winner_entry_id IS NOT NULL
GROUP BY p.id, p.display_name, p.country, p.avatar_url
ORDER BY COUNT(d.id) DESC, p.display_name ASC;

GRANT SELECT ON public.snaparena_leaderboard TO anon, authenticated;

NOTIFY pgrst, 'reload schema';
