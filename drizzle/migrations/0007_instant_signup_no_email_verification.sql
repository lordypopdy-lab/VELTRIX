-- Email verification is disabled for signups, so the first-admin claim no
-- longer requires a confirmed email address. New users are confirmed at
-- creation time, and this keeps the claim working for any signed-in user.
CREATE OR REPLACE FUNCTION public.claim_first_admin()
 RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public'
AS $function$
declare uid uuid := auth.uid();
begin
  if uid is null then raise exception 'Sign in required.'; end if;
  perform pg_advisory_xact_lock(hashtext('claim_first_admin'));
  if exists (select 1 from public.user_roles where role = 'admin') then
    raise exception 'Initial setup is no longer available.';
  end if;
  insert into public.user_roles (user_id, role) values (uid, 'admin') on conflict do nothing;
  perform public.log_admin(uid, 'first_admin_created', uid, 'user', 'admin', 'Initial administrator setup');
  return true;
end $function$;
REVOKE EXECUTE ON FUNCTION public.claim_first_admin() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.claim_first_admin() TO authenticated;
