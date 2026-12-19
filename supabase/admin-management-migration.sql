-- SNAPARENA : gestion sécurisée des administrateurs par le fondateur
-- À exécuter UNE FOIS dans Supabase > SQL Editor après la mise à jour du site.
-- Le compte connecté ayant le rôle founder reste le seul à pouvoir gérer les admins.

CREATE OR REPLACE FUNCTION public.is_snaparena_founder()
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.profiles
    WHERE id = auth.uid() AND role = 'founder'
  );
$$;

REVOKE ALL ON FUNCTION public.is_snaparena_founder() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.is_snaparena_founder() TO authenticated;

-- Toute modification de rôle doit passer par la fonction contrôlée ci-dessous.
CREATE OR REPLACE FUNCTION public.protect_snaparena_role()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  IF NEW.role IS DISTINCT FROM OLD.role
     AND COALESCE(current_setting('app.snaparena_role_change', true), '') <> 'allowed' THEN
    RAISE EXCEPTION 'Les rôles ne peuvent être modifiés que par le fondateur via le panneau.';
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS protect_snaparena_role_trigger ON public.profiles;
CREATE TRIGGER protect_snaparena_role_trigger
BEFORE UPDATE OF role ON public.profiles
FOR EACH ROW EXECUTE FUNCTION public.protect_snaparena_role();

-- Liste des comptes ayant un rôle privilégié (visible uniquement par le fondateur).
CREATE OR REPLACE FUNCTION public.list_snaparena_admins()
RETURNS TABLE(email text, display_name text, role text)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, auth
AS $$
BEGIN
  IF NOT public.is_snaparena_founder() THEN
    RAISE EXCEPTION 'Accès réservé au fondateur.';
  END IF;
  RETURN QUERY
    SELECT u.email::text, p.display_name::text, p.role::text
    FROM public.profiles p
    JOIN auth.users u ON u.id = p.id
    WHERE p.role IN ('founder', 'admin')
    ORDER BY CASE WHEN p.role = 'founder' THEN 0 ELSE 1 END, lower(u.email);
END;
$$;

-- Ajouter un admin ou lui retirer ce rôle (retour au rôle member).
CREATE OR REPLACE FUNCTION public.set_snaparena_admin(p_email text, p_make_admin boolean)
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth
AS $$
DECLARE
  target_id uuid;
  target_role text;
BEGIN
  IF NOT public.is_snaparena_founder() THEN
    RAISE EXCEPTION 'Seul le fondateur peut gérer les administrateurs.';
  END IF;
  IF p_email IS NULL OR length(trim(p_email)) = 0 THEN
    RAISE EXCEPTION 'Adresse e-mail obligatoire.';
  END IF;

  SELECT u.id INTO target_id
  FROM auth.users u
  WHERE lower(u.email) = lower(trim(p_email))
  LIMIT 1;

  IF target_id IS NULL THEN
    RAISE EXCEPTION 'Aucun compte SNAPARENA ne correspond à cette adresse e-mail.';
  END IF;

  SELECT p.role INTO target_role
  FROM public.profiles p WHERE p.id = target_id;

  IF target_role IS NULL THEN
    RAISE EXCEPTION 'Le profil de ce compte est introuvable.';
  END IF;
  IF target_role = 'founder' THEN
    RAISE EXCEPTION 'Le rôle du fondateur ne peut pas être modifié.';
  END IF;

  PERFORM set_config('app.snaparena_role_change', 'allowed', true);
  UPDATE public.profiles
  SET role = CASE WHEN p_make_admin THEN 'admin' ELSE 'member' END
  WHERE id = target_id;

  IF p_make_admin THEN
    RETURN 'Administrateur ajouté avec succès.';
  ELSE
    RETURN 'Droits administrateur retirés. Le compte est redevenu membre.';
  END IF;
END;
$$;

REVOKE ALL ON FUNCTION public.list_snaparena_admins() FROM PUBLIC;
REVOKE ALL ON FUNCTION public.set_snaparena_admin(text, boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.list_snaparena_admins() TO authenticated;
GRANT EXECUTE ON FUNCTION public.set_snaparena_admin(text, boolean) TO authenticated;

-- Actualise le cache PostgREST.
-- La vérification de la liste doit se faire depuis le site connecté en fondateur,
-- pas depuis SQL Editor où auth.uid() est NULL.
NOTIFY pgrst, 'reload schema';
