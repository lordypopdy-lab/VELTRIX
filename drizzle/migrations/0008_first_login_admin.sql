-- Admin bootstrap rework:
-- 1. No hardcoded admin email in the signup trigger.
-- 2. The first user to sign in while no admin exists becomes the initial admin.
-- 3. The last administrator can be deleted; the next first sign-in recovers admin access.

-- 1. Signup trigger without the hardcoded bootstrap-admin email.
CREATE OR REPLACE FUNCTION public.handle_new_user()
 RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public'
AS $function$
begin
  insert into public.profiles (id, full_name, email, phone)
  values (new.id, coalesce(new.raw_user_meta_data->>'full_name',''), coalesce(new.email,''), new.raw_user_meta_data->>'phone');
  insert into public.accounts (user_id) values (new.id);
  insert into public.withdrawal_restrictions (user_id) values (new.id);
  insert into public.user_roles (user_id, role) values (new.id, 'user') on conflict do nothing;
  insert into public.notifications (user_id, title, message, type)
  values (new.id, 'Welcome to Vaultline', 'Your account has been created successfully.', 'account');
  return new;
end
$function$;

-- 2. Idempotent, race-safe first-login promotion.
--    Returns true when the caller is (or just became) the administrator;
--    false when an administrator already exists and it is someone else.
CREATE OR REPLACE FUNCTION public.ensure_initial_admin()
RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public'
AS $function$
declare uid uuid := auth.uid();
begin
  if uid is null then raise exception 'Sign in required.'; end if;
  if public.has_role(uid, 'admin') then return true; end if;
  perform pg_advisory_xact_lock(hashtext('ensure_initial_admin'));
  if exists (select 1 from public.user_roles where role = 'admin') then
    return false;
  end if;
  if not exists (select 1 from public.profiles where id = uid) then
    raise exception 'Profile missing for the signed-in user.';
  end if;
  insert into public.user_roles (user_id, role) values (uid, 'admin') on conflict do nothing;
  perform public.log_admin(uid, 'first_admin_created', uid, 'user', 'admin', 'First administrator claimed by initial sign-in');
  return true;
end $function$;
REVOKE EXECUTE ON FUNCTION public.ensure_initial_admin() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.ensure_initial_admin() TO authenticated;

-- 3. Allow deleting (or demoting) the last administrator. If that leaves the
--    project without any admin, the next first sign-in is promoted by
--    ensure_initial_admin(), so the system can always recover.
DROP TRIGGER IF EXISTS guard_last_admin_role ON public.user_roles;
DROP FUNCTION IF EXISTS public.guard_last_admin_role();

CREATE OR REPLACE FUNCTION public.admin_check_user_deletion(_target uuid)
RETURNS json LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'public' AS $$
DECLARE _admin uuid; _p public.profiles; _paths text[];
BEGIN
  _admin := public.assert_admin();
  IF _target = _admin THEN RAISE EXCEPTION 'You cannot delete your own account'; END IF;
  SELECT * INTO _p FROM public.profiles WHERE id = _target;
  IF NOT FOUND THEN RAISE EXCEPTION 'User not found'; END IF;
  SELECT coalesce(array_agg(x), '{}') INTO _paths FROM (
    SELECT document_path x FROM public.kyc_verifications WHERE user_id = _target
    UNION SELECT selfie_path FROM public.kyc_verifications WHERE user_id = _target) s;
  RETURN json_build_object('email', _p.email, 'full_name', _p.full_name,
    'avatar_path', _p.avatar_url, 'kyc_paths', _paths);
END $$;
REVOKE EXECUTE ON FUNCTION public.admin_check_user_deletion(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_check_user_deletion(uuid) TO authenticated;

-- 4. Drop the previous bootstrap entry point (superseded by ensure_initial_admin).
DROP FUNCTION IF EXISTS public.claim_first_admin();

-- 5. Clear the hardcoded bootstrap admin role so the project starts with no
--    administrator and the next first sign-in claims the role.
DELETE FROM public.user_roles WHERE role = 'admin';
