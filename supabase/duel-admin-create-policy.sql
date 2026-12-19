-- SNAPARENA : droits de création des duels et compteurs publics des votes.
-- Exécuter une seule fois après admin-migration.sql et duel-results-migration.sql.
-- Les admins peuvent créer un duel. La publication d'un résultat reste contrôlée
-- par set_snaparena_duel_result(), sans droit UPDATE direct sur la table duels.

DROP POLICY IF EXISTS "admins create duels" ON public.duels;
CREATE POLICY "admins create duels" ON public.duels
FOR INSERT TO authenticated
WITH CHECK (public.snaparena_is_admin());

-- Un vote n'est accepté que pour un duel encore ouvert.
DROP POLICY IF EXISTS "verified users can vote" ON public.votes;
CREATE POLICY "verified users can vote" ON public.votes
FOR INSERT TO authenticated
WITH CHECK (
  lower(voter_email) = lower(coalesce(auth.jwt() ->> 'email', ''))
  AND auth.jwt() ->> 'email' IS NOT NULL
  AND EXISTS (
    SELECT 1 FROM public.duels d
    WHERE d.id = duel_id AND d.status = 'open'
  )
);

-- Compteurs agrégés côté base : évite de télécharger toutes les lignes de votes.
CREATE OR REPLACE VIEW public.snaparena_duel_vote_counts
WITH (security_invoker = true) AS
SELECT
  duel_id,
  COUNT(*) FILTER (WHERE choice = 'left')::bigint AS left_votes,
  COUNT(*) FILTER (WHERE choice = 'right')::bigint AS right_votes
FROM public.votes
GROUP BY duel_id;

GRANT SELECT ON public.snaparena_duel_vote_counts TO anon, authenticated;
NOTIFY pgrst, 'reload schema';
