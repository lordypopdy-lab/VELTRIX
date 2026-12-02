CREATE OR REPLACE FUNCTION public.admin_check_user_deletion(_target uuid)
RETURNS json LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = public AS $$
DECLARE _admin uuid; _p public.profiles; _paths text[];
BEGIN
  _admin := public.assert_admin();
  IF _target = _admin THEN RAISE EXCEPTION 'You cannot delete your own account'; END IF;
  SELECT * INTO _p FROM public.profiles WHERE id = _target;
  IF NOT FOUND THEN RAISE EXCEPTION 'User not found'; END IF;
  IF public.has_role(_target, 'admin') AND public.active_admin_count(_target) < 1 THEN
    RAISE EXCEPTION 'The last active administrator cannot be deleted';
  END IF;
  SELECT coalesce(array_agg(x), '{}') INTO _paths FROM (
    SELECT document_path x FROM public.kyc_verifications WHERE user_id = _target
    UNION SELECT selfie_path FROM public.kyc_verifications WHERE user_id = _target) s;
  RETURN json_build_object('email', _p.email, 'full_name', _p.full_name,
    'avatar_path', _p.avatar_url, 'kyc_paths', _paths);
END $$;
REVOKE EXECUTE ON FUNCTION public.admin_check_user_deletion(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_check_user_deletion(uuid) TO authenticated;