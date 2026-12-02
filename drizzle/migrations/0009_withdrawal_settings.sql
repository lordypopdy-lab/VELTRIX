-- Singleton settings table that controls the withdrawal error-mode toggle.
-- Admins read and write through SECURITY DEFINER RPCs; customers read only
-- the error_mode and error_message columns via a dedicated RPC so the full
-- row (updated_by, etc.) is never exposed client-side.

CREATE TABLE IF NOT EXISTS public.withdrawal_settings (
  id boolean PRIMARY KEY DEFAULT true,
  CONSTRAINT singleton CHECK (id = true),
  error_mode boolean NOT NULL DEFAULT false,
  error_message text NOT NULL DEFAULT 'Withdrawals are temporarily unavailable. Please try again later or contact support.',
  updated_by uuid,
  updated_at timestamptz NOT NULL DEFAULT now()
);

-- Seed the singleton row so it always exists.
INSERT INTO public.withdrawal_settings (id) VALUES (true) ON CONFLICT DO NOTHING;

GRANT SELECT ON public.withdrawal_settings TO authenticated;
GRANT ALL ON public.withdrawal_settings TO service_role;
ALTER TABLE public.withdrawal_settings ENABLE ROW LEVEL SECURITY;

-- Only admins can read the full row via REST (server functions and RPCs use
-- security definer and bypass RLS anyway).
CREATE POLICY "admins read withdrawal_settings"
  ON public.withdrawal_settings FOR SELECT TO authenticated
  USING (public.has_role(auth.uid(), 'admin'));

-- ── RPC: customer reads only the error_mode fields ─────────────────────────
CREATE OR REPLACE FUNCTION public.get_withdrawal_settings()
RETURNS json LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public'
AS $$
  SELECT json_build_object(
    'error_mode',    error_mode,
    'error_message', error_message
  )
  FROM public.withdrawal_settings
  LIMIT 1;
$$;
REVOKE ALL ON FUNCTION public.get_withdrawal_settings() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_withdrawal_settings() TO authenticated;

-- ── RPC: admin saves the settings ──────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.admin_save_withdrawal_settings(
  _error_mode    boolean,
  _error_message text
)
RETURNS json LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public'
AS $$
DECLARE
  adm uuid := public.assert_admin();
  _msg text := coalesce(btrim(_error_message), '');
BEGIN
  IF length(_msg) > 500 THEN
    RAISE EXCEPTION 'Error message is too long (max 500 characters)';
  END IF;

  UPDATE public.withdrawal_settings
     SET error_mode    = _error_mode,
         error_message = _msg,
         updated_by    = adm,
         updated_at    = now()
   WHERE id = true;

  PERFORM public.log_admin(
    adm,
    CASE WHEN _error_mode THEN 'withdrawal_error_mode_enabled'
                          ELSE 'withdrawal_error_mode_disabled' END,
    NULL,
    NULL,
    _msg,
    NULL
  );

  RETURN json_build_object('error_mode', _error_mode, 'error_message', _msg);
END;
$$;
REVOKE ALL ON FUNCTION public.admin_save_withdrawal_settings(boolean, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_save_withdrawal_settings(boolean, text) TO authenticated;

-- ── Modify request_withdrawal to gate on error_mode ────────────────────────
-- If error_mode is ON, the function raises an exception with the customised
-- message. No withdrawal row, no transaction, no balance change.
CREATE OR REPLACE FUNCTION public.request_withdrawal(
  _amount         numeric,
  _bank_name      text,
  _account_name   text,
  _account_number text,
  _note           text DEFAULT NULL
)
RETURNS public.withdrawals LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public'
AS $function$
DECLARE
  uid       uuid := auth.uid();
  pstatus   public.account_status;
  res       record;
  avail     numeric;
  w         public.withdrawals;
  settings  record;
BEGIN
  IF uid IS NULL THEN RAISE EXCEPTION 'You must be signed in.'; END IF;

  -- ── Error-mode gate (checked before any other work) ───────────────────────
  SELECT error_mode, error_message INTO settings FROM public.withdrawal_settings LIMIT 1;
  IF settings.error_mode THEN
    RAISE EXCEPTION '%', coalesce(nullif(btrim(settings.error_message),''),
      'Withdrawals are temporarily unavailable.');
  END IF;

  PERFORM public.release_due_fund_locks(uid);

  IF _amount IS NULL OR _amount <= 0 THEN
    RAISE EXCEPTION 'Enter a valid withdrawal amount.';
  END IF;
  IF coalesce(trim(_bank_name),'') = ''
     OR coalesce(trim(_account_name),'') = ''
     OR coalesce(trim(_account_number),'') = '' THEN
    RAISE EXCEPTION 'Complete destination account details are required.';
  END IF;

  SELECT status INTO pstatus FROM public.profiles WHERE id = uid;
  IF pstatus <> 'active' THEN
    RAISE EXCEPTION 'Your account is % and cannot request withdrawals.', pstatus;
  END IF;

  SELECT * INTO res FROM public.withdrawal_restrictions WHERE user_id = uid;
  IF res.is_restricted
     AND (res.start_date IS NULL OR res.start_date <= now())
     AND (res.end_date   IS NULL OR res.end_date   >  now()) THEN
    RAISE EXCEPTION 'Withdrawals are currently unavailable on this account.';
  END IF;

  avail := public.available_balance(uid);
  IF _amount > avail THEN
    RAISE EXCEPTION 'Amount exceeds your available balance.';
  END IF;

  INSERT INTO public.withdrawals (
    user_id, amount, bank_name, account_name, account_number, note, expected_completion_date
  ) VALUES (
    uid, _amount, _bank_name, _account_name, _account_number, _note, now() + interval '3 days'
  ) RETURNING * INTO w;

  INSERT INTO public.transactions (
    user_id, type, amount, description, status, balance_before, balance_after
  )
  SELECT uid, 'withdrawal'::public.txn_type, _amount,
         'Withdrawal request ' || w.reference || ' to ' || _bank_name,
         'pending', a.total_balance, a.total_balance
  FROM public.accounts a WHERE a.user_id = uid;

  INSERT INTO public.notifications (user_id, title, message, type)
  VALUES (uid, 'Withdrawal submitted',
          'Your withdrawal request ' || w.reference || ' is pending review.',
          'withdrawal');

  RETURN w;
END;
$function$;
