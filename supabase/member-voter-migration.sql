ALTER TABLE public.profiles
ADD COLUMN IF NOT EXISTS membership_status text NOT NULL DEFAULT 'member';

ALTER TABLE public.profiles
DROP CONSTRAINT IF EXISTS profiles_membership_status_check;

ALTER TABLE public.profiles
ADD CONSTRAINT profiles_membership_status_check
CHECK (membership_status IN ('member', 'voter'));

CREATE OR REPLACE FUNCTION public.protect_snaparena_membership()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
  IF NEW.membership_status IS DISTINCT FROM OLD.membership_status
     AND COALESCE(current_setting('app.snaparena_membership_change', true), '') <> 'allowed'
  THEN
    RAISE EXCEPTION 'Modification du statut de membre interdite.';
  END IF;

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS protect_snaparena_membership_trigger
ON public.profiles;

CREATE TRIGGER protect_snaparena_membership_trigger
BEFORE UPDATE OF membership_status ON public.profiles
FOR EACH ROW
EXECUTE FUNCTION public.protect_snaparena_membership();

CREATE OR REPLACE FUNCTION public.handle_new_user()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  INSERT INTO public.profiles (
    id,
    display_name,
    membership_status
  )
  VALUES (
    NEW.id,
    COALESCE(
      NEW.raw_user_meta_data ->> 'full_name',
      NULLIF(split_part(COALESCE(NEW.email, ''), '@', 1), ''),
      'Membre SNAPARENA'
    ),
    CASE
      WHEN COALESCE(NEW.encrypted_password, '') <> '' THEN 'member'
      ELSE 'voter'
    END
  );

  RETURN NEW;
END;
$$;

CREATE OR REPLACE FUNCTION public.complete_snaparena_membership()
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  password_exists boolean;
  email_is_verified boolean;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Connexion requise.';
  END IF;

  SELECT
    COALESCE(u.encrypted_password, '') <> '',
    u.email_confirmed_at IS NOT NULL
  INTO password_exists, email_is_verified
  FROM auth.users AS u
  WHERE u.id = auth.uid();

  IF NOT FOUND OR NOT password_exists OR NOT email_is_verified THEN
    RAISE EXCEPTION 'Un mot de passe et un e-mail vérifié sont nécessaires.';
  END IF;

  PERFORM set_config('app.snaparena_membership_change', 'allowed', true);

  UPDATE public.profiles
  SET membership_status = 'member'
  WHERE id = auth.uid();

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Profil SNAPARENA introuvable.';
  END IF;

  RETURN true;
END;
$$;

REVOKE ALL ON FUNCTION public.complete_snaparena_membership() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.complete_snaparena_membership() TO authenticated;

CREATE OR REPLACE FUNCTION public.snaparena_is_member()
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT EXISTS (
    SELECT 1
    FROM public.profiles
    WHERE id = auth.uid()
      AND (
        membership_status = 'member'
        OR role IN ('founder', 'admin')
      )
  );
$$;

REVOKE ALL ON FUNCTION public.snaparena_is_member() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.snaparena_is_member() TO authenticated;

DROP POLICY IF EXISTS "members submit own entries"
ON public.entries;

CREATE POLICY "members submit own entries"
ON public.entries
FOR INSERT
TO authenticated
WITH CHECK (
  auth.uid() = user_id
  AND status = 'pending'
  AND public.snaparena_is_member()
);

NOTIFY pgrst, 'reload schema';
