-- ======================================================================
-- PART: 01_base.sql
-- ======================================================================

-- ENUMS
create type public.app_role as enum ('admin','user');
create type public.account_status as enum ('active','restricted','suspended');
create type public.txn_type as enum ('deposit','withdrawal','adjustment','fund_lock','fund_unlock','investment','investment_return');
create type public.withdrawal_status as enum ('pending','under_review','approved','rejected','processing','completed');

-- PROFILES
create table public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  full_name text not null default '',
  email text not null default '',
  phone text,
  avatar_url text,
  account_number text not null unique default (lpad((floor(random()*1000000000))::bigint::text, 10, '0')),
  status public.account_status not null default 'active',
  status_message text,
  created_at timestamptz not null default now(),
  last_active_at timestamptz not null default now()
);
grant select, insert, update on public.profiles to authenticated;
grant all on public.profiles to service_role;
alter table public.profiles enable row level security;

-- ROLES
create table public.user_roles (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  role public.app_role not null,
  unique (user_id, role)
);
grant select on public.user_roles to authenticated;
grant all on public.user_roles to service_role;
alter table public.user_roles enable row level security;

create or replace function public.has_role(_user_id uuid, _role public.app_role)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.user_roles where user_id = _user_id and role = _role)
$$;

create policy "own profile" on public.profiles for select to authenticated using (id = auth.uid() or public.has_role(auth.uid(),'admin'));
create policy "update own profile" on public.profiles for update to authenticated using (id = auth.uid()) with check (id = auth.uid());
create policy "own roles" on public.user_roles for select to authenticated using (user_id = auth.uid() or public.has_role(auth.uid(),'admin'));

-- ACCOUNTS
create table public.accounts (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null unique references auth.users(id) on delete cascade,
  total_balance numeric(14,2) not null default 0,
  locked_balance numeric(14,2) not null default 0,
  currency text not null default 'USD',
  updated_at timestamptz not null default now()
);
grant select on public.accounts to authenticated;
grant all on public.accounts to service_role;
alter table public.accounts enable row level security;
create policy "own account" on public.accounts for select to authenticated using (user_id = auth.uid() or public.has_role(auth.uid(),'admin'));

-- TRANSACTIONS
create table public.transactions (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  type public.txn_type not null,
  amount numeric(14,2) not null,
  description text not null default '',
  reference text not null unique default ('TXN-' || upper(substr(md5(random()::text),1,10))),
  balance_before numeric(14,2) not null default 0,
  balance_after numeric(14,2) not null default 0,
  status text not null default 'completed',
  created_by uuid,
  created_at timestamptz not null default now()
);
create index on public.transactions (user_id, created_at desc);
grant select on public.transactions to authenticated;
grant all on public.transactions to service_role;
alter table public.transactions enable row level security;
create policy "own txns" on public.transactions for select to authenticated using (user_id = auth.uid() or public.has_role(auth.uid(),'admin'));

-- WITHDRAWALS
create table public.withdrawals (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  amount numeric(14,2) not null,
  bank_name text not null,
  account_name text not null,
  account_number text not null,
  note text,
  status public.withdrawal_status not null default 'pending',
  reference text not null unique default ('WDR-' || upper(substr(md5(random()::text),1,10))),
  requested_at timestamptz not null default now(),
  processing_date timestamptz,
  expected_completion_date timestamptz,
  completed_at timestamptz,
  rejected_at timestamptz,
  rejection_reason text,
  reviewed_by uuid,
  updated_at timestamptz not null default now()
);
create index on public.withdrawals (user_id, requested_at desc);
create index on public.withdrawals (status);
grant select on public.withdrawals to authenticated;
grant all on public.withdrawals to service_role;
alter table public.withdrawals enable row level security;
create policy "own withdrawals" on public.withdrawals for select to authenticated using (user_id = auth.uid() or public.has_role(auth.uid(),'admin'));

-- FUND LOCKS
create table public.fund_locks (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  amount numeric(14,2) not null,
  locked_at timestamptz not null default now(),
  unlock_date timestamptz not null,
  status text not null default 'active',
  released_at timestamptz,
  reference text not null unique default ('LCK-' || upper(substr(md5(random()::text),1,10)))
);
create index on public.fund_locks (user_id, status);
grant select on public.fund_locks to authenticated;
grant all on public.fund_locks to service_role;
alter table public.fund_locks enable row level security;
create policy "own locks" on public.fund_locks for select to authenticated using (user_id = auth.uid() or public.has_role(auth.uid(),'admin'));

-- NOTIFICATIONS
create table public.notifications (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  title text not null,
  message text not null default '',
  type text not null default 'info',
  read boolean not null default false,
  created_at timestamptz not null default now()
);
create index on public.notifications (user_id, created_at desc);
grant select, update on public.notifications to authenticated;
grant all on public.notifications to service_role;
alter table public.notifications enable row level security;
create policy "own notifications" on public.notifications for select to authenticated using (user_id = auth.uid() or public.has_role(auth.uid(),'admin'));
create policy "mark own read" on public.notifications for update to authenticated using (user_id = auth.uid()) with check (user_id = auth.uid());

-- WITHDRAWAL RESTRICTIONS
create table public.withdrawal_restrictions (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null unique references auth.users(id) on delete cascade,
  is_restricted boolean not null default false,
  message text,
  reason text,
  start_date timestamptz,
  end_date timestamptz,
  updated_by uuid,
  updated_at timestamptz not null default now()
);
grant select on public.withdrawal_restrictions to authenticated;
grant all on public.withdrawal_restrictions to service_role;
alter table public.withdrawal_restrictions enable row level security;
create policy "own restriction" on public.withdrawal_restrictions for select to authenticated using (user_id = auth.uid() or public.has_role(auth.uid(),'admin'));

-- ADMIN ACTIVITY
create table public.admin_activity (
  id uuid primary key default gen_random_uuid(),
  admin_id uuid not null,
  admin_email text,
  action text not null,
  target_user_id uuid,
  previous_value text,
  new_value text,
  reason text,
  reference text not null unique default ('AUD-' || upper(substr(md5(random()::text),1,10))),
  created_at timestamptz not null default now()
);
create index on public.admin_activity (created_at desc);
grant select on public.admin_activity to authenticated;
grant all on public.admin_activity to service_role;
alter table public.admin_activity enable row level security;
create policy "admins read audit" on public.admin_activity for select to authenticated using (public.has_role(auth.uid(),'admin'));

-- SIGNUP TRIGGER
create or replace function public.handle_new_user()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  insert into public.profiles (id, full_name, email, phone)
  values (new.id, coalesce(new.raw_user_meta_data->>'full_name',''), coalesce(new.email,''), new.raw_user_meta_data->>'phone');
  insert into public.accounts (user_id) values (new.id);
  insert into public.withdrawal_restrictions (user_id) values (new.id);
  insert into public.user_roles (user_id, role) values (new.id, 'user') on conflict do nothing;
  insert into public.notifications (user_id, title, message, type)
  values (new.id, 'Welcome to Vaultline', 'Your account has been created successfully.', 'account');
  return new;
end;
$$;
create trigger on_auth_user_created after insert on auth.users
for each row execute function public.handle_new_user();

-- HELPERS
create or replace function public.pending_withdrawal_total(_user_id uuid)
returns numeric language sql stable security definer set search_path = public as $$
  select coalesce(sum(amount),0) from public.withdrawals
  where user_id = _user_id and status in ('pending','under_review','approved','processing')
$$;

create or replace function public.available_balance(_user_id uuid)
returns numeric language sql stable security definer set search_path = public as $$
  select coalesce((select total_balance - locked_balance from public.accounts where user_id = _user_id),0)
         - public.pending_withdrawal_total(_user_id)
$$;

-- RELEASE DUE LOCKS
create or replace function public.release_due_fund_locks(_user_id uuid default null)
returns void language plpgsql security definer set search_path = public as $$
declare r record;
begin
  for r in select * from public.fund_locks
           where status = 'active' and unlock_date <= now()
             and (_user_id is null or user_id = _user_id)
  loop
    update public.fund_locks set status='released', released_at=now() where id = r.id;
    update public.accounts set locked_balance = greatest(locked_balance - r.amount, 0), updated_at=now() where user_id = r.user_id;
    insert into public.transactions (user_id, type, amount, description, balance_before, balance_after)
    select r.user_id, 'fund_unlock', r.amount,
      'Fund lock released ('||r.reference||') locked on '||to_char(r.locked_at,'DD Mon YYYY'),
      a.total_balance, a.total_balance from public.accounts a where a.user_id = r.user_id;
    insert into public.notifications (user_id, title, message, type)
    values (r.user_id, 'Funds unlocked', 'Your locked funds of '||to_char(r.amount,'FM999999999.00')||' are now available.', 'fund_lock');
  end loop;
end;
$$;

-- CUSTOMER: REQUEST WITHDRAWAL
create or replace function public.request_withdrawal(_amount numeric, _bank_name text, _account_name text, _account_number text, _note text default null)
returns public.withdrawals language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid(); pstatus public.account_status; res record; avail numeric; w public.withdrawals;
begin
  if uid is null then raise exception 'You must be signed in.'; end if;
  perform public.release_due_fund_locks(uid);
  if _amount is null or _amount <= 0 then raise exception 'Enter a valid withdrawal amount.'; end if;
  if coalesce(trim(_bank_name),'')='' or coalesce(trim(_account_name),'')='' or coalesce(trim(_account_number),'')='' then
    raise exception 'Complete destination account details are required.'; end if;
  select status into pstatus from public.profiles where id = uid;
  if pstatus <> 'active' then raise exception 'Your account is % and cannot request withdrawals.', pstatus; end if;
  select * into res from public.withdrawal_restrictions where user_id = uid;
  if res.is_restricted and (res.start_date is null or res.start_date <= now()) and (res.end_date is null or res.end_date > now()) then
    raise exception 'Withdrawals are currently unavailable on this account.';
  end if;
  avail := public.available_balance(uid);
  if _amount > avail then raise exception 'Amount exceeds your available balance.'; end if;
  insert into public.withdrawals (user_id, amount, bank_name, account_name, account_number, note, expected_completion_date)
  values (uid, _amount, _bank_name, _account_name, _account_number, _note, now() + interval '3 days')
  returning * into w;
  insert into public.transactions (user_id, type, amount, description, status, balance_before, balance_after)
  select uid, 'withdrawal', _amount, 'Withdrawal request '||w.reference||' to '||_bank_name, 'pending', a.total_balance, a.total_balance
  from public.accounts a where a.user_id = uid;
  insert into public.notifications (user_id, title, message, type)
  values (uid, 'Withdrawal submitted', 'Your withdrawal request '||w.reference||' is pending review.', 'withdrawal');
  return w;
end;
$$;

-- CUSTOMER: FUND LOCK
create or replace function public.create_fund_lock(_amount numeric, _unlock_date timestamptz)
returns public.fund_locks language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid(); avail numeric; l public.fund_locks;
begin
  if uid is null then raise exception 'You must be signed in.'; end if;
  perform public.release_due_fund_locks(uid);
  if _amount is null or _amount <= 0 then raise exception 'Enter a valid amount to lock.'; end if;
  if _unlock_date is null or _unlock_date <= now() then raise exception 'The unlock date must be in the future.'; end if;
  avail := public.available_balance(uid);
  if _amount > avail then raise exception 'Amount exceeds your available balance.'; end if;
  insert into public.fund_locks (user_id, amount, unlock_date) values (uid, _amount, _unlock_date) returning * into l;
  update public.accounts set locked_balance = locked_balance + _amount, updated_at = now() where user_id = uid;
  insert into public.transactions (user_id, type, amount, description, balance_before, balance_after)
  select uid, 'fund_lock', _amount, 'Funds locked ('||l.reference||') until '||to_char(_unlock_date,'DD Mon YYYY'), a.total_balance, a.total_balance
  from public.accounts a where a.user_id = uid;
  insert into public.notifications (user_id, title, message, type)
  values (uid, 'Funds locked', to_char(_amount,'FM999999999.00')||' locked until '||to_char(_unlock_date,'DD Mon YYYY')||'.', 'fund_lock');
  return l;
end;
$$;

-- ADMIN GUARD
create or replace function public.assert_admin()
returns uuid language plpgsql stable security definer set search_path = public as $$
declare uid uuid := auth.uid();
begin
  if uid is null or not public.has_role(uid,'admin') then raise exception 'Not authorised.'; end if;
  return uid;
end;
$$;

create or replace function public.log_admin(_admin uuid, _action text, _target uuid, _prev text, _new text, _reason text)
returns void language plpgsql security definer set search_path = public as $$
begin
  insert into public.admin_activity (admin_id, admin_email, action, target_user_id, previous_value, new_value, reason)
  values (_admin, (select email from public.profiles where id=_admin), _action, _target, _prev, _new, _reason);
end;
$$;

-- ADMIN: BALANCE ADJUSTMENT
create or replace function public.admin_adjust_balance(_target uuid, _amount numeric, _direction text, _reason text)
returns public.accounts language plpgsql security definer set search_path = public as $$
declare adm uuid := public.assert_admin(); acct public.accounts; prev numeric; delta numeric;
begin
  if _amount is null or _amount <= 0 then raise exception 'Enter a valid amount.'; end if;
  if coalesce(trim(_reason),'')='' then raise exception 'A reason is required.'; end if;
  select * into acct from public.accounts where user_id = _target for update;
  if not found then raise exception 'Account not found.'; end if;
  prev := acct.total_balance;
  delta := case when _direction = 'debit' then -_amount else _amount end;
  if prev + delta < acct.locked_balance then raise exception 'Adjustment would drop the balance below locked funds.'; end if;
  if prev + delta < 0 then raise exception 'Adjustment would make the balance negative.'; end if;
  update public.accounts set total_balance = prev + delta, updated_at = now() where user_id = _target returning * into acct;
  insert into public.transactions (user_id, type, amount, description, balance_before, balance_after, created_by)
  values (_target, case when _direction='debit' then 'adjustment' else 'deposit' end, abs(delta),
          case when _direction='debit' then 'Administrative debit: ' else 'Administrative credit: ' end || _reason,
          prev, acct.total_balance, adm);
  insert into public.notifications (user_id, title, message, type)
  values (_target, 'Balance updated', 'Your account balance was '||case when _direction='debit' then 'debited' else 'credited' end||' by '||to_char(abs(delta),'FM999999999.00')||'.', 'balance');
  perform public.log_admin(adm, case when _direction='debit' then 'balance_debited' else 'balance_credited' end, _target, prev::text, acct.total_balance::text, _reason);
  return acct;
end;
$$;

-- ADMIN: WITHDRAWAL MANAGEMENT
create or replace function public.admin_update_withdrawal(
  _id uuid, _status public.withdrawal_status default null, _processing_date timestamptz default null,
  _expected_date timestamptz default null, _completed_at timestamptz default null, _reason text default null)
returns public.withdrawals language plpgsql security definer set search_path = public as $$
declare adm uuid := public.assert_admin(); w public.withdrawals; prev public.withdrawals; acct public.accounts;
begin
  select * into prev from public.withdrawals where id = _id for update;
  if not found then raise exception 'Withdrawal not found.'; end if;
  if _status = 'rejected' and coalesce(trim(_reason),'')='' then raise exception 'A rejection reason is required.'; end if;

  update public.withdrawals set
    status = coalesce(_status, prev.status),
    processing_date = coalesce(_processing_date, prev.processing_date),
    expected_completion_date = coalesce(_expected_date, prev.expected_completion_date),
    completed_at = case when coalesce(_status, prev.status) = 'completed' then coalesce(_completed_at, prev.completed_at, now()) else coalesce(_completed_at, prev.completed_at) end,
    rejected_at = case when _status = 'rejected' then now() else prev.rejected_at end,
    rejection_reason = case when _status = 'rejected' then _reason else prev.rejection_reason end,
    reviewed_by = adm, updated_at = now()
  where id = _id returning * into w;

  if _status is not null and _status <> prev.status then
    perform public.log_admin(adm, 'withdrawal_status_changed', prev.user_id, prev.status::text, w.status::text, _reason);
    insert into public.notifications (user_id, title, message, type)
    values (prev.user_id, 'Withdrawal '||replace(w.status::text,'_',' '), 'Your withdrawal '||w.reference||' is now '||replace(w.status::text,'_',' ')||coalesce('. Reason: '||_reason,'')||'.', 'withdrawal');
    update public.transactions set status = w.status::text where user_id = prev.user_id and description like '%'||w.reference||'%';

    if w.status = 'completed' then
      select * into acct from public.accounts where user_id = prev.user_id for update;
      update public.accounts set total_balance = greatest(acct.total_balance - w.amount,0), updated_at=now() where user_id = prev.user_id;
      insert into public.transactions (user_id, type, amount, description, balance_before, balance_after, created_by, status)
      values (prev.user_id, 'withdrawal', w.amount, 'Withdrawal completed '||w.reference, acct.total_balance, greatest(acct.total_balance - w.amount,0), adm, 'completed');
    end if;
  end if;

  if _processing_date is distinct from null and _processing_date is distinct from prev.processing_date then
    perform public.log_admin(adm, 'withdrawal_date_changed', prev.user_id, coalesce(prev.processing_date::text,'none'), _processing_date::text, coalesce(_reason,'Processing date updated'));
  end if;
  if _expected_date is distinct from null and _expected_date is distinct from prev.expected_completion_date then
    perform public.log_admin(adm, 'withdrawal_date_changed', prev.user_id, coalesce(prev.expected_completion_date::text,'none'), _expected_date::text, coalesce(_reason,'Expected completion date updated'));
  end if;
  return w;
end;
$$;

-- ADMIN: RESTRICTIONS
create or replace function public.admin_set_restriction(_target uuid, _is_restricted boolean, _message text, _reason text, _start timestamptz, _end timestamptz)
returns public.withdrawal_restrictions language plpgsql security definer set search_path = public as $$
declare adm uuid := public.assert_admin(); prev public.withdrawal_restrictions; r public.withdrawal_restrictions;
begin
  select * into prev from public.withdrawal_restrictions where user_id = _target;
  insert into public.withdrawal_restrictions (user_id, is_restricted, message, reason, start_date, end_date, updated_by, updated_at)
  values (_target, coalesce(_is_restricted,false), _message, _reason, _start, _end, adm, now())
  on conflict (user_id) do update set is_restricted = excluded.is_restricted, message = excluded.message,
    reason = excluded.reason, start_date = excluded.start_date, end_date = excluded.end_date,
    updated_by = adm, updated_at = now()
  returning * into r;
  perform public.log_admin(adm, case when r.is_restricted then 'withdrawal_restriction_enabled' else 'withdrawal_restriction_disabled' end,
    _target, coalesce(prev.is_restricted::text,'false'), r.is_restricted::text, _reason);
  insert into public.notifications (user_id, title, message, type)
  values (_target, case when r.is_restricted then 'Withdrawals restricted' else 'Withdrawal restriction removed' end,
    coalesce(nullif(_message,''), case when r.is_restricted then 'Withdrawals are currently unavailable on your account.' else 'You can now request withdrawals again.' end), 'withdrawal');
  return r;
end;
$$;

-- ADMIN: ACCOUNT STATUS
create or replace function public.admin_set_status(_target uuid, _status public.account_status, _message text, _reason text)
returns public.profiles language plpgsql security definer set search_path = public as $$
declare adm uuid := public.assert_admin(); prev public.account_status; p public.profiles;
begin
  select status into prev from public.profiles where id = _target;
  update public.profiles set status = _status, status_message = _message where id = _target returning * into p;
  perform public.log_admin(adm, 'account_status_changed', _target, prev::text, _status::text, _reason);
  insert into public.notifications (user_id, title, message, type)
  values (_target, 'Account status updated', 'Your account status is now '||_status::text||'.'||coalesce(' '||_message,''), 'account');
  return p;
end;
$$;

-- ADMIN: AVATAR
create or replace function public.admin_set_avatar(_target uuid, _url text)
returns public.profiles language plpgsql security definer set search_path = public as $$
declare adm uuid := public.assert_admin(); prev text; p public.profiles;
begin
  select avatar_url into prev from public.profiles where id = _target;
  update public.profiles set avatar_url = _url where id = _target returning * into p;
  perform public.log_admin(adm, 'profile_picture_changed', _target, coalesce(prev,'none'), coalesce(_url,'removed'), null);
  return p;
end;
$$;

create or replace function public.admin_log_event(_action text, _target uuid default null, _reason text default null)
returns void language plpgsql security definer set search_path = public as $$
declare adm uuid := public.assert_admin();
begin perform public.log_admin(adm, _action, _target, null, null, _reason); end;
$$;

-- ADMIN OVERVIEW (aggregates)
create or replace function public.admin_overview()
returns json language plpgsql stable security definer set search_path = public as $$
declare adm uuid := public.assert_admin();
begin
  return (select json_build_object(
    'total_users', (select count(*) from public.profiles),
    'active_users', (select count(*) from public.profiles where status='active'),
    'restricted_users', (select count(*) from public.profiles where status<>'active'),
    'total_balance', (select coalesce(sum(total_balance),0) from public.accounts),
    'locked_balance', (select coalesce(sum(locked_balance),0) from public.accounts),
    'pending_withdrawals', (select coalesce(sum(amount),0) from public.withdrawals where status in ('pending','under_review','approved')),
    'processing_withdrawals', (select coalesce(sum(amount),0) from public.withdrawals where status='processing'),
    'completed_withdrawals', (select coalesce(sum(amount),0) from public.withdrawals where status='completed'),
    'pending_count', (select count(*) from public.withdrawals where status in ('pending','under_review'))
  ));
end;
$$;

-- ADMIN: LIST USERS WITH FINANCIALS
create or replace function public.admin_users()
returns table (
  id uuid, full_name text, email text, phone text, avatar_url text, account_number text,
  status public.account_status, created_at timestamptz, last_active_at timestamptz,
  total_balance numeric, locked_balance numeric, available_balance numeric, pending_withdrawals numeric, is_restricted boolean
) language plpgsql stable security definer set search_path = public as $$
declare adm uuid := public.assert_admin();
begin
  return query
  select p.id, p.full_name, p.email, p.phone, p.avatar_url, p.account_number, p.status, p.created_at, p.last_active_at,
    coalesce(a.total_balance,0), coalesce(a.locked_balance,0),
    public.available_balance(p.id), public.pending_withdrawal_total(p.id), coalesce(r.is_restricted,false)
  from public.profiles p
  left join public.accounts a on a.user_id = p.id
  left join public.withdrawal_restrictions r on r.user_id = p.id
  order by p.created_at desc;
end;
$$;

grant execute on all functions in schema public to authenticated;

-- ======================================================================
-- PART: 02_fn_grants.sql
-- ======================================================================

do $$
declare f record;
begin
  for f in select p.oid::regprocedure::text as sig
           from pg_proc p join pg_namespace n on n.oid = p.pronamespace
           where n.nspname = 'public'
  loop
    execute format('revoke all on function %s from public, anon', f.sig);
    execute format('grant execute on function %s to authenticated, service_role', f.sig);
  end loop;
end $$;

-- ======================================================================
-- PART: 03_avatar_storage.sql
-- ======================================================================

create policy "avatars readable by signed in" on storage.objects for select to authenticated using (bucket_id = 'avatars');
create policy "avatars own write" on storage.objects for insert to authenticated with check (bucket_id='avatars' and ((storage.foldername(name))[1] = auth.uid()::text or public.has_role(auth.uid(),'admin')));
create policy "avatars own update" on storage.objects for update to authenticated using (bucket_id='avatars' and ((storage.foldername(name))[1] = auth.uid()::text or public.has_role(auth.uid(),'admin')));
create policy "avatars own delete" on storage.objects for delete to authenticated using (bucket_id='avatars' and ((storage.foldername(name))[1] = auth.uid()::text or public.has_role(auth.uid(),'admin')));

-- ======================================================================
-- PART: 04_typed_txn.sql
-- ======================================================================
-- Ensure every transaction insert supplies a properly typed txn_type value.

CREATE OR REPLACE FUNCTION public.admin_adjust_balance(_target uuid, _amount numeric, _direction text, _reason text)
 RETURNS accounts
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare adm uuid := public.assert_admin(); acct public.accounts; prev numeric; delta numeric; ttype public.txn_type;
begin
  if _amount is null or _amount <= 0 then raise exception 'Enter a valid amount.'; end if;
  if coalesce(trim(_reason),'')='' then raise exception 'A reason is required.'; end if;
  if _direction not in ('debit','credit') then raise exception 'Direction must be debit or credit.'; end if;
  select * into acct from public.accounts where user_id = _target for update;
  if not found then raise exception 'Account not found.'; end if;
  prev := acct.total_balance;
  delta := case when _direction = 'debit' then -_amount else _amount end;
  ttype := (case when _direction = 'debit' then 'adjustment' else 'deposit' end)::public.txn_type;
  if prev + delta < acct.locked_balance then raise exception 'Adjustment would drop the balance below locked funds.'; end if;
  if prev + delta < 0 then raise exception 'Adjustment would make the balance negative.'; end if;
  update public.accounts set total_balance = prev + delta, updated_at = now() where user_id = _target returning * into acct;
  insert into public.transactions (user_id, type, amount, description, balance_before, balance_after, created_by)
  values (_target, ttype, abs(delta),
          case when _direction='debit' then 'Administrative debit: ' else 'Administrative credit: ' end || _reason,
          prev, acct.total_balance, adm);
  insert into public.notifications (user_id, title, message, type)
  values (_target, 'Balance updated', 'Your account balance was '||case when _direction='debit' then 'debited' else 'credited' end||' by '||to_char(abs(delta),'FM999999999.00')||'.', 'balance');
  perform public.log_admin(adm, case when _direction='debit' then 'balance_debited' else 'balance_credited' end, _target, prev::text, acct.total_balance::text, _reason);
  return acct;
end;
$function$;

CREATE OR REPLACE FUNCTION public.create_fund_lock(_amount numeric, _unlock_date timestamp with time zone)
 RETURNS fund_locks
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare uid uuid := auth.uid(); avail numeric; l public.fund_locks;
begin
  if uid is null then raise exception 'You must be signed in.'; end if;
  perform public.release_due_fund_locks(uid);
  if _amount is null or _amount <= 0 then raise exception 'Enter a valid amount to lock.'; end if;
  if _unlock_date is null or _unlock_date <= now() then raise exception 'The unlock date must be in the future.'; end if;
  avail := public.available_balance(uid);
  if _amount > avail then raise exception 'Amount exceeds your available balance.'; end if;
  insert into public.fund_locks (user_id, amount, unlock_date) values (uid, _amount, _unlock_date) returning * into l;
  update public.accounts set locked_balance = locked_balance + _amount, updated_at = now() where user_id = uid;
  insert into public.transactions (user_id, type, amount, description, balance_before, balance_after)
  select uid, 'fund_lock'::public.txn_type, _amount, 'Funds locked ('||l.reference||') until '||to_char(_unlock_date,'DD Mon YYYY'), a.total_balance, a.total_balance
  from public.accounts a where a.user_id = uid;
  insert into public.notifications (user_id, title, message, type)
  values (uid, 'Funds locked', to_char(_amount,'FM999999999.00')||' locked until '||to_char(_unlock_date,'DD Mon YYYY')||'.', 'fund_lock');
  return l;
end;
$function$;

CREATE OR REPLACE FUNCTION public.release_due_fund_locks(_user_id uuid DEFAULT NULL::uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare r record;
begin
  for r in select * from public.fund_locks
           where status = 'active' and unlock_date <= now()
             and (_user_id is null or user_id = _user_id)
  loop
    update public.fund_locks set status='released', released_at=now() where id = r.id;
    update public.accounts set locked_balance = greatest(locked_balance - r.amount, 0), updated_at=now() where user_id = r.user_id;
    insert into public.transactions (user_id, type, amount, description, balance_before, balance_after)
    select r.user_id, 'fund_unlock'::public.txn_type, r.amount,
      'Fund lock released ('||r.reference||') locked on '||to_char(r.locked_at,'DD Mon YYYY'),
      a.total_balance, a.total_balance from public.accounts a where a.user_id = r.user_id;
    insert into public.notifications (user_id, title, message, type)
    values (r.user_id, 'Funds unlocked', 'Your locked funds of '||to_char(r.amount,'FM999999999.00')||' are now available.', 'fund_lock');
  end loop;
end;
$function$;

CREATE OR REPLACE FUNCTION public.request_withdrawal(_amount numeric, _bank_name text, _account_name text, _account_number text, _note text DEFAULT NULL::text)
 RETURNS withdrawals
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare uid uuid := auth.uid(); pstatus public.account_status; res record; avail numeric; w public.withdrawals;
begin
  if uid is null then raise exception 'You must be signed in.'; end if;
  perform public.release_due_fund_locks(uid);
  if _amount is null or _amount <= 0 then raise exception 'Enter a valid withdrawal amount.'; end if;
  if coalesce(trim(_bank_name),'')='' or coalesce(trim(_account_name),'')='' or coalesce(trim(_account_number),'')='' then
    raise exception 'Complete destination account details are required.'; end if;
  select status into pstatus from public.profiles where id = uid;
  if pstatus <> 'active' then raise exception 'Your account is % and cannot request withdrawals.', pstatus; end if;
  select * into res from public.withdrawal_restrictions where user_id = uid;
  if res.is_restricted and (res.start_date is null or res.start_date <= now()) and (res.end_date is null or res.end_date > now()) then
    raise exception 'Withdrawals are currently unavailable on this account.';
  end if;
  avail := public.available_balance(uid);
  if _amount > avail then raise exception 'Amount exceeds your available balance.'; end if;
  insert into public.withdrawals (user_id, amount, bank_name, account_name, account_number, note, expected_completion_date)
  values (uid, _amount, _bank_name, _account_name, _account_number, _note, now() + interval '3 days')
  returning * into w;
  insert into public.transactions (user_id, type, amount, description, status, balance_before, balance_after)
  select uid, 'withdrawal'::public.txn_type, _amount, 'Withdrawal request '||w.reference||' to '||_bank_name, 'pending', a.total_balance, a.total_balance
  from public.accounts a where a.user_id = uid;
  insert into public.notifications (user_id, title, message, type)
  values (uid, 'Withdrawal submitted', 'Your withdrawal request '||w.reference||' is pending review.', 'withdrawal');
  return w;
end;
$function$;

CREATE OR REPLACE FUNCTION public.admin_update_withdrawal(_id uuid, _status withdrawal_status DEFAULT NULL::withdrawal_status, _processing_date timestamp with time zone DEFAULT NULL::timestamp with time zone, _expected_date timestamp with time zone DEFAULT NULL::timestamp with time zone, _completed_at timestamp with time zone DEFAULT NULL::timestamp with time zone, _reason text DEFAULT NULL::text)
 RETURNS withdrawals
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare adm uuid := public.assert_admin(); w public.withdrawals; prev public.withdrawals; acct public.accounts;
begin
  select * into prev from public.withdrawals where id = _id for update;
  if not found then raise exception 'Withdrawal not found.'; end if;
  if _status = 'rejected' and coalesce(trim(_reason),'')='' then raise exception 'A rejection reason is required.'; end if;

  update public.withdrawals set
    status = coalesce(_status, prev.status),
    processing_date = coalesce(_processing_date, prev.processing_date),
    expected_completion_date = coalesce(_expected_date, prev.expected_completion_date),
    completed_at = case when coalesce(_status, prev.status) = 'completed' then coalesce(_completed_at, prev.completed_at, now()) else coalesce(_completed_at, prev.completed_at) end,
    rejected_at = case when _status = 'rejected' then now() else prev.rejected_at end,
    rejection_reason = case when _status = 'rejected' then _reason else prev.rejection_reason end,
    reviewed_by = adm, updated_at = now()
  where id = _id returning * into w;

  if _status is not null and _status <> prev.status then
    perform public.log_admin(adm, 'withdrawal_status_changed', prev.user_id, prev.status::text, w.status::text, _reason);
    insert into public.notifications (user_id, title, message, type)
    values (prev.user_id, 'Withdrawal '||replace(w.status::text,'_',' '), 'Your withdrawal '||w.reference||' is now '||replace(w.status::text,'_',' ')||coalesce('. Reason: '||_reason,'')||'.', 'withdrawal');
    update public.transactions set status = w.status::text where user_id = prev.user_id and description like '%'||w.reference||'%';

    if w.status = 'completed' then
      select * into acct from public.accounts where user_id = prev.user_id for update;
      update public.accounts set total_balance = greatest(acct.total_balance - w.amount,0), updated_at=now() where user_id = prev.user_id;
      insert into public.transactions (user_id, type, amount, description, balance_before, balance_after, created_by, status)
      values (prev.user_id, 'withdrawal'::public.txn_type, w.amount, 'Withdrawal completed '||w.reference, acct.total_balance, greatest(acct.total_balance - w.amount,0), adm, 'completed');
    end if;
  end if;

  if _processing_date is distinct from null and _processing_date is distinct from prev.processing_date then
    perform public.log_admin(adm, 'withdrawal_date_changed', prev.user_id, coalesce(prev.processing_date::text,'none'), _processing_date::text, coalesce(_reason,'Processing date updated'));
  end if;
  if _expected_date is distinct from null and _expected_date is distinct from prev.expected_completion_date then
    perform public.log_admin(adm, 'withdrawal_date_changed', prev.user_id, coalesce(prev.expected_completion_date::text,'none'), _expected_date::text, coalesce(_reason,'Expected completion date updated'));
  end if;
  return w;
end;
$function$;
-- ======================================================================
-- PART: 05_admin_profile.sql
-- ======================================================================
CREATE OR REPLACE FUNCTION public.admin_update_profile(
  _target uuid,
  _full_name text,
  _phone text,
  _account_number text,
  _created_at timestamptz,
  _reason text DEFAULT NULL
) RETURNS public.profiles
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  _admin uuid := public.assert_admin();
  _prev public.profiles;
  _row public.profiles;
BEGIN
  SELECT * INTO _prev FROM public.profiles WHERE id = _target;
  IF NOT FOUND THEN RAISE EXCEPTION 'Customer not found'; END IF;

  IF _account_number IS NOT NULL AND btrim(_account_number) <> ''
     AND EXISTS (SELECT 1 FROM public.profiles WHERE account_number = btrim(_account_number) AND id <> _target) THEN
    RAISE EXCEPTION 'That account number is already in use';
  END IF;

  UPDATE public.profiles SET
    full_name = COALESCE(NULLIF(btrim(_full_name), ''), full_name),
    phone = CASE WHEN _phone IS NULL THEN phone ELSE NULLIF(btrim(_phone), '') END,
    account_number = COALESCE(NULLIF(btrim(_account_number), ''), account_number),
    created_at = COALESCE(_created_at, created_at)
  WHERE id = _target
  RETURNING * INTO _row;

  PERFORM public.log_admin(
    _admin,
    'profile_updated',
    _target,
    _prev.full_name || ' · ' || COALESCE(_prev.phone, '—') || ' · ' || _prev.account_number || ' · ' || to_char(_prev.created_at, 'YYYY-MM-DD'),
    _row.full_name || ' · ' || COALESCE(_row.phone, '—') || ' · ' || _row.account_number || ' · ' || to_char(_row.created_at, 'YYYY-MM-DD'),
    _reason
  );

  RETURN _row;
END;
$$;

CREATE OR REPLACE FUNCTION public.admin_upsert_notification(
  _id uuid,
  _target uuid,
  _title text,
  _message text,
  _type text,
  _created_at timestamptz,
  _read boolean DEFAULT NULL
) RETURNS public.notifications
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  _admin uuid := public.assert_admin();
  _row public.notifications;
BEGIN
  IF _title IS NULL OR btrim(_title) = '' THEN RAISE EXCEPTION 'A title is required'; END IF;

  IF _id IS NULL THEN
    INSERT INTO public.notifications (user_id, title, message, type, read, created_at)
    VALUES (_target, btrim(_title), COALESCE(_message, ''), COALESCE(NULLIF(btrim(_type), ''), 'info'), COALESCE(_read, false), COALESCE(_created_at, now()))
    RETURNING * INTO _row;
    PERFORM public.log_admin(_admin, 'notification_created', _target, NULL, _row.title, NULL);
  ELSE
    UPDATE public.notifications SET
      title = btrim(_title),
      message = COALESCE(_message, message),
      type = COALESCE(NULLIF(btrim(_type), ''), type),
      read = COALESCE(_read, read),
      created_at = COALESCE(_created_at, created_at)
    WHERE id = _id
    RETURNING * INTO _row;
    IF NOT FOUND THEN RAISE EXCEPTION 'Notification not found'; END IF;
    PERFORM public.log_admin(_admin, 'notification_updated', _row.user_id, _row.id::text, _row.title || ' · ' || to_char(_row.created_at, 'YYYY-MM-DD HH24:MI'), NULL);
  END IF;

  RETURN _row;
END;
$$;

CREATE OR REPLACE FUNCTION public.admin_delete_notification(_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  _admin uuid := public.assert_admin();
  _row public.notifications;
BEGIN
  DELETE FROM public.notifications WHERE id = _id RETURNING * INTO _row;
  IF NOT FOUND THEN RAISE EXCEPTION 'Notification not found'; END IF;
  PERFORM public.log_admin(_admin, 'notification_deleted', _row.user_id, _row.title, NULL, NULL);
END;
$$;

REVOKE ALL ON FUNCTION public.admin_update_profile(uuid, text, text, text, timestamptz, text) FROM public, anon;
REVOKE ALL ON FUNCTION public.admin_upsert_notification(uuid, uuid, text, text, text, timestamptz, boolean) FROM public, anon;
REVOKE ALL ON FUNCTION public.admin_delete_notification(uuid) FROM public, anon;
GRANT EXECUTE ON FUNCTION public.admin_update_profile(uuid, text, text, text, timestamptz, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_upsert_notification(uuid, uuid, text, text, text, timestamptz, boolean) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_delete_notification(uuid) TO authenticated;
-- ======================================================================
-- PART: 06_investments.sql
-- ======================================================================
-- ENUMS
DO $$ BEGIN CREATE TYPE public.invest_category AS ENUM ('stocks','crypto','forex'); EXCEPTION WHEN duplicate_object THEN NULL; END $$;
DO $$ BEGIN CREATE TYPE public.invest_status AS ENUM ('active','paused','closed'); EXCEPTION WHEN duplicate_object THEN NULL; END $$;
DO $$ BEGIN CREATE TYPE public.risk_level AS ENUM ('low','medium','high'); EXCEPTION WHEN duplicate_object THEN NULL; END $$;

-- ASSETS
CREATE TABLE IF NOT EXISTS public.investment_assets (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  name text NOT NULL,
  symbol text NOT NULL UNIQUE,
  category public.invest_category NOT NULL,
  description text NOT NULL DEFAULT '',
  icon_url text,
  min_investment numeric NOT NULL DEFAULT 200 CHECK (min_investment >= 200),
  risk public.risk_level NOT NULL DEFAULT 'medium',
  enabled boolean NOT NULL DEFAULT true,
  price numeric NOT NULL CHECK (price > 0),
  day_open numeric NOT NULL DEFAULT 0,
  day_open_at timestamptz NOT NULL DEFAULT now(),
  volatility numeric NOT NULL DEFAULT 0.015 CHECK (volatility >= 0 AND volatility <= 0.25),
  trend numeric NOT NULL DEFAULT 0 CHECK (trend >= -0.05 AND trend <= 0.05),
  max_daily_move numeric NOT NULL DEFAULT 0.12 CHECK (max_daily_move > 0 AND max_daily_move <= 0.5),
  update_interval_seconds integer NOT NULL DEFAULT 20 CHECK (update_interval_seconds >= 5),
  last_tick_at timestamptz NOT NULL DEFAULT now(),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);
GRANT SELECT ON public.investment_assets TO authenticated;
GRANT ALL ON public.investment_assets TO service_role;
ALTER TABLE public.investment_assets ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "assets readable" ON public.investment_assets;
CREATE POLICY "assets readable" ON public.investment_assets FOR SELECT TO authenticated USING (true);

-- POSITIONS
CREATE TABLE IF NOT EXISTS public.investment_positions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  asset_id uuid NOT NULL REFERENCES public.investment_assets(id),
  category public.invest_category NOT NULL,
  amount numeric NOT NULL CHECK (amount >= 200),
  entry_price numeric NOT NULL CHECK (entry_price > 0),
  quantity numeric NOT NULL CHECK (quantity > 0),
  current_value numeric NOT NULL DEFAULT 0,
  status public.invest_status NOT NULL DEFAULT 'active',
  reference text NOT NULL DEFAULT ('INV-' || upper(substr(md5(random()::text),1,10))),
  paused_at timestamptz,
  closed_at timestamptz,
  final_value numeric,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS investment_positions_user_idx ON public.investment_positions(user_id);
GRANT SELECT ON public.investment_positions TO authenticated;
GRANT ALL ON public.investment_positions TO service_role;
ALTER TABLE public.investment_positions ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "own positions" ON public.investment_positions;
CREATE POLICY "own positions" ON public.investment_positions FOR SELECT TO authenticated
  USING (user_id = auth.uid() OR public.has_role(auth.uid(),'admin'));

-- INVESTMENT TRANSACTIONS
CREATE TABLE IF NOT EXISTS public.investment_transactions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  position_id uuid NOT NULL REFERENCES public.investment_positions(id) ON DELETE CASCADE,
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  asset_id uuid NOT NULL REFERENCES public.investment_assets(id),
  type text NOT NULL,
  amount numeric NOT NULL,
  price numeric NOT NULL,
  quantity numeric NOT NULL,
  note text,
  created_at timestamptz NOT NULL DEFAULT now()
);
GRANT SELECT ON public.investment_transactions TO authenticated;
GRANT ALL ON public.investment_transactions TO service_role;
ALTER TABLE public.investment_transactions ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "own investment txns" ON public.investment_transactions;
CREATE POLICY "own investment txns" ON public.investment_transactions FOR SELECT TO authenticated
  USING (user_id = auth.uid() OR public.has_role(auth.uid(),'admin'));

-- PRICE HISTORY
CREATE TABLE IF NOT EXISTS public.investment_price_history (
  id bigserial PRIMARY KEY,
  asset_id uuid NOT NULL REFERENCES public.investment_assets(id) ON DELETE CASCADE,
  price numeric NOT NULL,
  recorded_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS price_history_asset_idx ON public.investment_price_history(asset_id, recorded_at DESC);
GRANT SELECT ON public.investment_price_history TO authenticated;
GRANT ALL ON public.investment_price_history TO service_role;
GRANT USAGE, SELECT ON SEQUENCE public.investment_price_history_id_seq TO service_role;
ALTER TABLE public.investment_price_history ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "price history readable" ON public.investment_price_history;
CREATE POLICY "price history readable" ON public.investment_price_history FOR SELECT TO authenticated USING (true);

-- SIMULATION SETTINGS (singleton)
CREATE TABLE IF NOT EXISTS public.investment_simulation_settings (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  singleton boolean NOT NULL DEFAULT true UNIQUE,
  engine_enabled boolean NOT NULL DEFAULT true,
  update_interval_seconds integer NOT NULL DEFAULT 20 CHECK (update_interval_seconds >= 5),
  max_daily_move numeric NOT NULL DEFAULT 0.12 CHECK (max_daily_move > 0 AND max_daily_move <= 0.5),
  default_volatility numeric NOT NULL DEFAULT 0.015 CHECK (default_volatility >= 0 AND default_volatility <= 0.25),
  market_trend numeric NOT NULL DEFAULT 0 CHECK (market_trend >= -0.05 AND market_trend <= 0.05),
  updated_by uuid,
  updated_at timestamptz NOT NULL DEFAULT now()
);
GRANT SELECT ON public.investment_simulation_settings TO authenticated;
GRANT ALL ON public.investment_simulation_settings TO service_role;
ALTER TABLE public.investment_simulation_settings ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "simulation settings readable" ON public.investment_simulation_settings;
CREATE POLICY "simulation settings readable" ON public.investment_simulation_settings FOR SELECT TO authenticated USING (true);
INSERT INTO public.investment_simulation_settings (singleton) VALUES (true) ON CONFLICT (singleton) DO NOTHING;

-- SEED ASSETS
INSERT INTO public.investment_assets (name, symbol, category, description, price, day_open, min_investment, risk, volatility, trend, max_daily_move)
VALUES
 ('Apple Inc.','AAPL','stocks','Consumer technology leader with hardware, services and wearables revenue streams.',214.35,212.90,200,'low',0.010,0.0008,0.08),
 ('NVIDIA Corp.','NVDA','stocks','Semiconductor designer powering accelerated computing and AI infrastructure.',121.80,118.40,200,'high',0.028,0.0015,0.15),
 ('Tesla, Inc.','TSLA','stocks','Electric vehicle and energy storage manufacturer with a high-beta profile.',248.10,254.70,250,'high',0.030,-0.0005,0.15),
 ('Nike, Inc.','NKE','stocks','Global athletic apparel and footwear brand with broad retail distribution.',78.20,77.65,200,'medium',0.014,0.0002,0.09),
 ('Bitcoin','BTC','crypto','The largest digital asset by market capitalisation, traded around the clock.',67350.00,66120.00,200,'high',0.032,0.0010,0.18),
 ('Ethereum','ETH','crypto','Smart-contract network asset underpinning decentralised applications.',3412.55,3488.20,200,'high',0.035,0.0006,0.18),
 ('Solana','SOL','crypto','High-throughput blockchain asset with elevated volatility.',148.90,143.10,200,'high',0.042,0.0012,0.20),
 ('Euro / US Dollar','EURUSD','forex','The most traded currency pair in global foreign exchange markets.',1.0862,1.0879,200,'low',0.004,0.0000,0.03),
 ('British Pound / US Dollar','GBPUSD','forex','Major currency pair sensitive to UK and US rate expectations.',1.2714,1.2688,200,'medium',0.005,0.0001,0.04)
ON CONFLICT (symbol) DO NOTHING;

-- SIMULATION ENGINE
CREATE OR REPLACE FUNCTION public.tick_market()
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE cfg public.investment_simulation_settings; a record; shock numeric; np numeric; cap numeric;
BEGIN
  SELECT * INTO cfg FROM public.investment_simulation_settings LIMIT 1;
  IF cfg IS NULL OR NOT cfg.engine_enabled THEN RETURN; END IF;

  FOR a IN SELECT * FROM public.investment_assets WHERE enabled = true FOR UPDATE LOOP
    IF now() - a.last_tick_at < make_interval(secs => greatest(a.update_interval_seconds, cfg.update_interval_seconds)) THEN
      CONTINUE;
    END IF;
    IF now() - a.day_open_at > interval '24 hours' OR a.day_open <= 0 THEN
      UPDATE public.investment_assets SET day_open = a.price, day_open_at = now() WHERE id = a.id;
      a.day_open := a.price; a.day_open_at := now();
    END IF;

    shock := (random() - 0.5) * 2 * a.volatility + a.trend + cfg.market_trend;
    np := round(a.price * (1 + shock), 6);
    cap := least(a.max_daily_move, cfg.max_daily_move);
    np := least(a.day_open * (1 + cap), greatest(a.day_open * (1 - cap), np));
    IF np <= 0 THEN np := a.price; END IF;

    UPDATE public.investment_assets SET price = np, last_tick_at = now(), updated_at = now() WHERE id = a.id;
    INSERT INTO public.investment_price_history (asset_id, price) VALUES (a.id, np);

    UPDATE public.investment_positions p
       SET current_value = round(p.quantity * np, 2), updated_at = now()
     WHERE p.asset_id = a.id AND p.status = 'active';
  END LOOP;

  DELETE FROM public.investment_price_history WHERE recorded_at < now() - interval '30 days';
END;
$$;

-- DETERMINISTIC SIMULATED SERIES FOR CHARTS
CREATE OR REPLACE FUNCTION public.asset_series(_asset_id uuid, _period text)
RETURNS TABLE(t timestamptz, price numeric) LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = public AS $$
DECLARE a public.investment_assets; pts int; span interval; i int; seed int; dev numeric; scale numeric; noise numeric;
BEGIN
  SELECT * INTO a FROM public.investment_assets WHERE id = _asset_id;
  IF NOT FOUND THEN RETURN; END IF;
  CASE upper(coalesce(_period,'1D'))
    WHEN '1W' THEN span := interval '7 days'; pts := 56; scale := 2.2;
    WHEN '1M' THEN span := interval '30 days'; pts := 60; scale := 4.0;
    WHEN '3M' THEN span := interval '90 days'; pts := 90; scale := 6.5;
    WHEN '1Y' THEN span := interval '365 days'; pts := 73; scale := 11.0;
    ELSE span := interval '1 day'; pts := 48; scale := 1.0;
  END CASE;
  seed := abs(hashtext(a.id::text || upper(coalesce(_period,'1D'))));
  FOR i IN 0..pts LOOP
    noise := ((abs(hashtext(seed::text || i::text)) % 2000)::numeric / 1000.0) - 1.0;
    dev := a.volatility * scale * (0.6 * sin((i + (seed % 19))::numeric / 3.4) + 0.7 * noise);
    dev := dev * (1 - (i::numeric / pts));
    t := now() - span + (span * i / pts);
    price := round(greatest(a.price * (1 + dev), a.price * 0.2), 6);
    RETURN NEXT;
  END LOOP;
END;
$$;

-- CREATE INVESTMENT
CREATE OR REPLACE FUNCTION public.create_investment(_asset_id uuid, _amount numeric)
RETURNS public.investment_positions LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE uid uuid := auth.uid(); a public.investment_assets; pstatus public.account_status; avail numeric; acct public.accounts; qty numeric; p public.investment_positions;
BEGIN
  IF uid IS NULL THEN RAISE EXCEPTION 'You must be signed in.'; END IF;
  PERFORM public.release_due_fund_locks(uid);
  SELECT status INTO pstatus FROM public.profiles WHERE id = uid;
  IF pstatus <> 'active' THEN RAISE EXCEPTION 'Your account is % and cannot open investments.', pstatus; END IF;
  SELECT * INTO a FROM public.investment_assets WHERE id = _asset_id;
  IF NOT FOUND OR NOT a.enabled THEN RAISE EXCEPTION 'This investment is not available.'; END IF;
  IF _amount IS NULL OR _amount < 200 THEN RAISE EXCEPTION 'The minimum investment is 200.00.'; END IF;
  IF _amount < a.min_investment THEN RAISE EXCEPTION 'The minimum investment for % is %.', a.symbol, to_char(a.min_investment,'FM999999999.00'); END IF;
  avail := public.available_balance(uid);
  IF _amount > avail THEN RAISE EXCEPTION 'Amount exceeds your available balance.'; END IF;

  SELECT * INTO acct FROM public.accounts WHERE user_id = uid FOR UPDATE;
  qty := round(_amount / a.price, 8);

  INSERT INTO public.investment_positions (user_id, asset_id, category, amount, entry_price, quantity, current_value)
  VALUES (uid, a.id, a.category, _amount, a.price, qty, _amount) RETURNING * INTO p;

  UPDATE public.accounts SET total_balance = acct.total_balance - _amount, updated_at = now() WHERE user_id = uid;

  INSERT INTO public.transactions (user_id, type, amount, description, balance_before, balance_after, status)
  VALUES (uid, 'investment'::public.txn_type, _amount, 'Investment opened '||p.reference||' · '||a.symbol,
          acct.total_balance, acct.total_balance - _amount, 'completed');

  INSERT INTO public.investment_transactions (position_id, user_id, asset_id, type, amount, price, quantity, note)
  VALUES (p.id, uid, a.id, 'open', _amount, a.price, qty, 'Simulated position opened');

  INSERT INTO public.notifications (user_id, title, message, type)
  VALUES (uid, 'Investment opened', 'Your simulated position in '||a.symbol||' of '||to_char(_amount,'FM999999999.00')||' is now active.', 'investment');

  RETURN p;
END;
$$;

-- CLOSE (owner or admin)
CREATE OR REPLACE FUNCTION public.close_investment(_id uuid, _reason text DEFAULT NULL)
RETURNS public.investment_positions LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE uid uuid := auth.uid(); p public.investment_positions; a public.investment_assets; acct public.accounts; val numeric; is_adm boolean;
BEGIN
  IF uid IS NULL THEN RAISE EXCEPTION 'You must be signed in.'; END IF;
  is_adm := public.has_role(uid,'admin');
  SELECT * INTO p FROM public.investment_positions WHERE id = _id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Investment not found.'; END IF;
  IF p.user_id <> uid AND NOT is_adm THEN RAISE EXCEPTION 'Not authorised.'; END IF;
  IF p.status = 'closed' THEN RAISE EXCEPTION 'This investment is already closed.'; END IF;

  SELECT * INTO a FROM public.investment_assets WHERE id = p.asset_id;
  val := round(p.quantity * a.price, 2);
  SELECT * INTO acct FROM public.accounts WHERE user_id = p.user_id FOR UPDATE;

  UPDATE public.investment_positions
     SET status = 'closed', closed_at = now(), final_value = val, current_value = val, updated_at = now()
   WHERE id = p.id RETURNING * INTO p;

  UPDATE public.accounts SET total_balance = acct.total_balance + val, updated_at = now() WHERE user_id = p.user_id;

  INSERT INTO public.transactions (user_id, type, amount, description, balance_before, balance_after, status)
  VALUES (p.user_id, 'investment_return'::public.txn_type, val, 'Investment closed '||p.reference||' · '||a.symbol,
          acct.total_balance, acct.total_balance + val, 'completed');

  INSERT INTO public.investment_transactions (position_id, user_id, asset_id, type, amount, price, quantity, note)
  VALUES (p.id, p.user_id, a.id, 'close', val, a.price, p.quantity, coalesce(_reason,'Position closed'));

  INSERT INTO public.notifications (user_id, title, message, type)
  VALUES (p.user_id, 'Investment closed', 'Your simulated position '||p.reference||' in '||a.symbol||' closed at '||to_char(val,'FM999999999.00')||'.', 'investment');

  IF is_adm AND p.user_id <> uid THEN
    PERFORM public.log_admin(uid, 'investment_closed', p.user_id, 'active', val::text, _reason);
  END IF;
  RETURN p;
END;
$$;

-- ADMIN: pause / resume
CREATE OR REPLACE FUNCTION public.admin_set_investment_status(_id uuid, _status public.invest_status, _reason text DEFAULT NULL)
RETURNS public.investment_positions LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE adm uuid := public.assert_admin(); prev public.invest_status; p public.investment_positions;
BEGIN
  IF _status = 'closed' THEN RETURN public.close_investment(_id, _reason); END IF;
  SELECT status INTO prev FROM public.investment_positions WHERE id = _id;
  IF NOT FOUND THEN RAISE EXCEPTION 'Investment not found.'; END IF;
  IF prev = 'closed' THEN RAISE EXCEPTION 'A closed investment cannot be reopened.'; END IF;
  UPDATE public.investment_positions
     SET status = _status, paused_at = CASE WHEN _status = 'paused' THEN now() ELSE NULL END, updated_at = now()
   WHERE id = _id RETURNING * INTO p;
  PERFORM public.log_admin(adm, CASE WHEN _status='paused' THEN 'investment_paused' ELSE 'investment_resumed' END,
                           p.user_id, prev::text, _status::text, _reason);
  INSERT INTO public.notifications (user_id, title, message, type)
  VALUES (p.user_id, 'Investment '||_status::text, 'Your simulated position '||p.reference||' is now '||_status::text||'.', 'investment');
  RETURN p;
END;
$$;

-- ADMIN: assets
CREATE OR REPLACE FUNCTION public.admin_upsert_asset(
  _id uuid, _name text, _symbol text, _category public.invest_category, _description text,
  _icon_url text, _min_investment numeric, _risk public.risk_level, _enabled boolean,
  _price numeric, _volatility numeric, _trend numeric, _max_daily_move numeric,
  _update_interval_seconds integer, _reason text DEFAULT NULL)
RETURNS public.investment_assets LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE adm uuid := public.assert_admin(); prev public.investment_assets; a public.investment_assets;
BEGIN
  IF coalesce(btrim(_name),'') = '' OR coalesce(btrim(_symbol),'') = '' THEN RAISE EXCEPTION 'Name and symbol are required.'; END IF;
  IF coalesce(_min_investment,200) < 200 THEN RAISE EXCEPTION 'The minimum investment cannot be below 200.00.'; END IF;
  IF _id IS NULL THEN
    IF _price IS NULL OR _price <= 0 THEN RAISE EXCEPTION 'A starting price is required.'; END IF;
    INSERT INTO public.investment_assets (name, symbol, category, description, icon_url, min_investment, risk, enabled, price, day_open, volatility, trend, max_daily_move, update_interval_seconds)
    VALUES (btrim(_name), upper(btrim(_symbol)), _category, coalesce(_description,''), _icon_url, coalesce(_min_investment,200), coalesce(_risk,'medium'), coalesce(_enabled,true),
            _price, _price, coalesce(_volatility,0.015), coalesce(_trend,0), coalesce(_max_daily_move,0.12), coalesce(_update_interval_seconds,20))
    RETURNING * INTO a;
    PERFORM public.log_admin(adm, 'asset_created', NULL, NULL, a.symbol||' @ '||to_char(a.price,'FM999999999.000000'), _reason);
  ELSE
    SELECT * INTO prev FROM public.investment_assets WHERE id = _id;
    IF NOT FOUND THEN RAISE EXCEPTION 'Asset not found.'; END IF;
    UPDATE public.investment_assets SET
      name = coalesce(nullif(btrim(_name),''), name),
      symbol = coalesce(nullif(upper(btrim(_symbol)),''), symbol),
      category = coalesce(_category, category),
      description = coalesce(_description, description),
      icon_url = _icon_url,
      min_investment = coalesce(_min_investment, min_investment),
      risk = coalesce(_risk, risk),
      enabled = coalesce(_enabled, enabled),
      price = coalesce(nullif(_price,0), price),
      day_open = CASE WHEN _price IS NOT NULL AND _price <> 0 AND prev.day_open = 0 THEN _price ELSE day_open END,
      volatility = coalesce(_volatility, volatility),
      trend = coalesce(_trend, trend),
      max_daily_move = coalesce(_max_daily_move, max_daily_move),
      update_interval_seconds = coalesce(_update_interval_seconds, update_interval_seconds),
      updated_at = now()
    WHERE id = _id RETURNING * INTO a;
    PERFORM public.log_admin(adm,
      CASE WHEN prev.enabled AND NOT a.enabled THEN 'asset_disabled'
           WHEN NOT prev.enabled AND a.enabled THEN 'asset_enabled'
           ELSE 'asset_edited' END,
      NULL,
      prev.symbol||' · '||prev.category::text||' · min '||to_char(prev.min_investment,'FM999999999.00')||' · '||prev.enabled::text,
      a.symbol||' · '||a.category::text||' · min '||to_char(a.min_investment,'FM999999999.00')||' · '||a.enabled::text,
      _reason);
  END IF;
  RETURN a;
END;
$$;

-- ADMIN: simulation settings
CREATE OR REPLACE FUNCTION public.admin_update_simulation(
  _engine_enabled boolean, _update_interval_seconds integer, _max_daily_move numeric,
  _default_volatility numeric, _market_trend numeric, _reason text DEFAULT NULL)
RETURNS public.investment_simulation_settings LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE adm uuid := public.assert_admin(); prev public.investment_simulation_settings; s public.investment_simulation_settings;
BEGIN
  SELECT * INTO prev FROM public.investment_simulation_settings LIMIT 1;
  UPDATE public.investment_simulation_settings SET
    engine_enabled = coalesce(_engine_enabled, engine_enabled),
    update_interval_seconds = coalesce(_update_interval_seconds, update_interval_seconds),
    max_daily_move = coalesce(_max_daily_move, max_daily_move),
    default_volatility = coalesce(_default_volatility, default_volatility),
    market_trend = coalesce(_market_trend, market_trend),
    updated_by = adm, updated_at = now()
  WHERE singleton = true RETURNING * INTO s;
  PERFORM public.log_admin(adm, 'simulation_config_changed', NULL,
    prev.update_interval_seconds::text||'s · cap '||prev.max_daily_move::text||' · vol '||prev.default_volatility::text||' · trend '||prev.market_trend::text||' · on '||prev.engine_enabled::text,
    s.update_interval_seconds::text||'s · cap '||s.max_daily_move::text||' · vol '||s.default_volatility::text||' · trend '||s.market_trend::text||' · on '||s.engine_enabled::text,
    _reason);
  RETURN s;
END;
$$;

-- ADMIN: all investments
CREATE OR REPLACE FUNCTION public.admin_investments()
RETURNS TABLE(id uuid, user_id uuid, full_name text, email text, avatar_url text, asset_id uuid, symbol text, asset_name text,
  category public.invest_category, amount numeric, entry_price numeric, quantity numeric, current_price numeric,
  current_value numeric, status public.invest_status, reference text, created_at timestamptz, updated_at timestamptz,
  closed_at timestamptz, final_value numeric)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = public AS $$
DECLARE adm uuid := public.assert_admin();
BEGIN
  RETURN QUERY
  SELECT p.id, p.user_id, pr.full_name, pr.email, pr.avatar_url, a.id, a.symbol, a.name, p.category,
         p.amount, p.entry_price, p.quantity, a.price,
         CASE WHEN p.status = 'active' THEN round(p.quantity * a.price,2) ELSE p.current_value END,
         p.status, p.reference, p.created_at, p.updated_at, p.closed_at, p.final_value
  FROM public.investment_positions p
  JOIN public.investment_assets a ON a.id = p.asset_id
  LEFT JOIN public.profiles pr ON pr.id = p.user_id
  ORDER BY p.created_at DESC;
END;
$$;
-- ======================================================================
-- PART: 07_invest_grants.sql
-- ======================================================================
REVOKE ALL ON FUNCTION public.tick_market() FROM anon, public;
REVOKE ALL ON FUNCTION public.asset_series(uuid, text) FROM anon, public;
REVOKE ALL ON FUNCTION public.create_investment(uuid, numeric) FROM anon, public;
REVOKE ALL ON FUNCTION public.close_investment(uuid, text) FROM anon, public;
REVOKE ALL ON FUNCTION public.admin_set_investment_status(uuid, public.invest_status, text) FROM anon, public;
REVOKE ALL ON FUNCTION public.admin_upsert_asset(uuid, text, text, public.invest_category, text, text, numeric, public.risk_level, boolean, numeric, numeric, numeric, numeric, integer, text) FROM anon, public;
REVOKE ALL ON FUNCTION public.admin_update_simulation(boolean, integer, numeric, numeric, numeric, text) FROM anon, public;
REVOKE ALL ON FUNCTION public.admin_investments() FROM anon, public;

GRANT EXECUTE ON FUNCTION public.tick_market() TO authenticated;
GRANT EXECUTE ON FUNCTION public.asset_series(uuid, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.create_investment(uuid, numeric) TO authenticated;
GRANT EXECUTE ON FUNCTION public.close_investment(uuid, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_set_investment_status(uuid, public.invest_status, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_upsert_asset(uuid, text, text, public.invest_category, text, text, numeric, public.risk_level, boolean, numeric, numeric, numeric, numeric, integer, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_update_simulation(boolean, integer, numeric, numeric, numeric, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_investments() TO authenticated;
-- ======================================================================
-- PART: 08_postgres_grants.sql
-- ======================================================================
GRANT EXECUTE ON FUNCTION public.tick_market() TO postgres;
GRANT EXECUTE ON FUNCTION public.asset_series(uuid, text) TO postgres;
-- ======================================================================
-- PART: 09_invest_concurrency.sql
-- ======================================================================
CREATE OR REPLACE FUNCTION public.create_investment(_asset_id uuid, _amount numeric)
 RETURNS investment_positions
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE uid uuid := auth.uid(); a public.investment_assets; pstatus public.account_status; avail numeric; acct public.accounts; qty numeric; p public.investment_positions; amt numeric;
BEGIN
  IF uid IS NULL THEN RAISE EXCEPTION 'You must be signed in.'; END IF;

  -- one investment request per user at a time (blocks duplicate submissions)
  PERFORM pg_advisory_xact_lock(hashtext('create_investment:' || uid::text));

  PERFORM public.release_due_fund_locks(uid);

  SELECT status INTO pstatus FROM public.profiles WHERE id = uid;
  IF pstatus <> 'active' THEN RAISE EXCEPTION 'Your account is % and cannot open investments.', pstatus; END IF;

  SELECT * INTO a FROM public.investment_assets WHERE id = _asset_id;
  IF NOT FOUND OR NOT a.enabled THEN RAISE EXCEPTION 'This investment is not available.'; END IF;

  amt := round(coalesce(_amount, 0), 2);
  IF amt IS NULL OR amt <= 0 THEN RAISE EXCEPTION 'Enter a valid investment amount.'; END IF;
  IF amt < 200 THEN RAISE EXCEPTION 'The minimum investment is 200.00.'; END IF;
  IF amt < a.min_investment THEN RAISE EXCEPTION 'The minimum investment for % is %.', a.symbol, to_char(a.min_investment,'FM999999999.00'); END IF;

  -- lock the account row first, then recompute available funds server-side
  SELECT * INTO acct FROM public.accounts WHERE user_id = uid FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Account not found.'; END IF;

  avail := public.available_balance(uid);
  IF avail <= 0 THEN
    RAISE EXCEPTION 'You have no available balance to invest. Locked or pending funds cannot be invested.';
  END IF;
  IF amt > avail THEN
    RAISE EXCEPTION 'Insufficient available balance. You can invest up to %.', to_char(avail,'FM999999999.00');
  END IF;
  IF acct.total_balance - amt < acct.locked_balance THEN
    RAISE EXCEPTION 'This investment would use locked funds. Locked funds cannot be invested.';
  END IF;

  qty := round(amt / a.price, 8);

  INSERT INTO public.investment_positions (user_id, asset_id, category, amount, entry_price, quantity, current_value)
  VALUES (uid, a.id, a.category, amt, a.price, qty, amt) RETURNING * INTO p;

  UPDATE public.accounts SET total_balance = acct.total_balance - amt, updated_at = now() WHERE user_id = uid;

  INSERT INTO public.transactions (user_id, type, amount, description, balance_before, balance_after, status)
  VALUES (uid, 'investment'::public.txn_type, amt, 'Investment opened '||p.reference||' · '||a.symbol,
          acct.total_balance, acct.total_balance - amt, 'completed');

  INSERT INTO public.investment_transactions (position_id, user_id, asset_id, type, amount, price, quantity, note)
  VALUES (p.id, uid, a.id, 'open', amt, a.price, qty, 'Simulated position opened');

  INSERT INTO public.notifications (user_id, title, message, type)
  VALUES (uid, 'Investment opened', 'Your simulated position in '||a.symbol||' of '||to_char(amt,'FM999999999.00')||' is now active.', 'investment');

  RETURN p;
END;
$function$;

CREATE OR REPLACE FUNCTION public.close_investment(_id uuid, _reason text DEFAULT NULL::text)
 RETURNS investment_positions
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE uid uuid := auth.uid(); p public.investment_positions; a public.investment_assets; acct public.accounts; val numeric; is_adm boolean;
BEGIN
  IF uid IS NULL THEN RAISE EXCEPTION 'You must be signed in.'; END IF;
  is_adm := public.has_role(uid,'admin');

  -- serialise concurrent close attempts on the same position
  PERFORM pg_advisory_xact_lock(hashtext('close_investment:' || _id::text));

  SELECT * INTO p FROM public.investment_positions WHERE id = _id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Investment not found.'; END IF;
  IF p.user_id <> uid AND NOT is_adm THEN RAISE EXCEPTION 'Not authorised.'; END IF;
  IF p.status = 'closed' OR p.closed_at IS NOT NULL THEN RAISE EXCEPTION 'This investment is already closed.'; END IF;

  SELECT * INTO a FROM public.investment_assets WHERE id = p.asset_id;
  val := round(p.quantity * a.price, 2);
  IF val IS NULL OR val < 0 THEN val := 0; END IF;

  SELECT * INTO acct FROM public.accounts WHERE user_id = p.user_id FOR UPDATE;

  UPDATE public.investment_positions
     SET status = 'closed', closed_at = now(), final_value = val, current_value = val, updated_at = now()
   WHERE id = p.id AND status <> 'closed' RETURNING * INTO p;
  IF NOT FOUND THEN RAISE EXCEPTION 'This investment is already closed.'; END IF;

  UPDATE public.accounts SET total_balance = acct.total_balance + val, updated_at = now() WHERE user_id = p.user_id;

  INSERT INTO public.transactions (user_id, type, amount, description, balance_before, balance_after, status)
  VALUES (p.user_id, 'investment_return'::public.txn_type, val, 'Investment closed '||p.reference||' · '||a.symbol,
          acct.total_balance, acct.total_balance + val, 'completed');

  INSERT INTO public.investment_transactions (position_id, user_id, asset_id, type, amount, price, quantity, note)
  VALUES (p.id, p.user_id, a.id, 'close', val, a.price, p.quantity, coalesce(_reason,'Position closed'));

  INSERT INTO public.notifications (user_id, title, message, type)
  VALUES (p.user_id, 'Investment closed', 'Your simulated position '||p.reference||' in '||a.symbol||' closed at '||to_char(val,'FM999999999.00')||'.', 'investment');

  IF is_adm AND p.user_id <> uid THEN
    PERFORM public.log_admin(uid, 'investment_closed', p.user_id, 'active', val::text, _reason);
  END IF;
  RETURN p;
END;
$function$;
-- ======================================================================
-- PART: 10_kyc.sql
-- ======================================================================

do $$ begin
  if not exists (select 1 from pg_type where typname = 'kyc_status') then
    create type public.kyc_status as enum ('not_verified','pending','verified','declined');
  end if;
end $$;

create table if not exists public.kyc_verifications (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  country text not null,
  id_type text not null,
  document_path text not null,
  selfie_path text not null,
  status public.kyc_status not null default 'pending',
  rejection_reason text,
  submitted_at timestamptz not null default now(),
  reviewed_at timestamptz,
  reviewed_by uuid,
  created_at timestamptz not null default now()
);

create index if not exists kyc_verifications_user_idx on public.kyc_verifications(user_id);

grant select on public.kyc_verifications to authenticated;
grant all on public.kyc_verifications to service_role;

alter table public.kyc_verifications enable row level security;

drop policy if exists "own kyc" on public.kyc_verifications;
create policy "own kyc" on public.kyc_verifications for select to authenticated
  using ((user_id = auth.uid()) or public.has_role(auth.uid(),'admin'));

-- storage policies for private kyc bucket
drop policy if exists "kyc own read" on storage.objects;
create policy "kyc own read" on storage.objects for select to authenticated
  using (bucket_id = 'kyc' and ((storage.foldername(name))[1] = auth.uid()::text or public.has_role(auth.uid(),'admin')));

drop policy if exists "kyc own upload" on storage.objects;
create policy "kyc own upload" on storage.objects for insert to authenticated
  with check (bucket_id = 'kyc' and (storage.foldername(name))[1] = auth.uid()::text);

drop policy if exists "kyc own delete" on storage.objects;
create policy "kyc own delete" on storage.objects for delete to authenticated
  using (bucket_id = 'kyc' and ((storage.foldername(name))[1] = auth.uid()::text or public.has_role(auth.uid(),'admin')));

-- submit
create or replace function public.submit_kyc(_country text, _id_type text, _document_path text, _selfie_path text)
returns public.kyc_verifications
language plpgsql security definer set search_path to 'public'
as $$
declare uid uuid := auth.uid(); k public.kyc_verifications;
begin
  if uid is null then raise exception 'You must be signed in.'; end if;
  if coalesce(btrim(_country),'') = '' then raise exception 'Select your country.'; end if;
  if coalesce(btrim(_id_type),'') = '' then raise exception 'Select an ID type.'; end if;
  if coalesce(btrim(_document_path),'') = '' then raise exception 'Upload your ID document.'; end if;
  if coalesce(btrim(_selfie_path),'') = '' then raise exception 'Complete the face capture.'; end if;
  if split_part(_document_path,'/',1) <> uid::text or split_part(_selfie_path,'/',1) <> uid::text then
    raise exception 'Invalid upload location.';
  end if;

  perform pg_advisory_xact_lock(hashtext('submit_kyc:'||uid::text));

  if exists (select 1 from public.kyc_verifications where user_id = uid and status in ('pending','verified')) then
    raise exception 'You already have a verification in progress or approved.';
  end if;

  insert into public.kyc_verifications (user_id, country, id_type, document_path, selfie_path, status)
  values (uid, btrim(_country), btrim(_id_type), _document_path, _selfie_path, 'pending')
  returning * into k;

  insert into public.notifications (user_id, title, message, type)
  values (uid, 'KYC submitted', 'Your identity verification has been submitted and is pending review.', 'account');

  return k;
end;
$$;

-- admin list
create or replace function public.admin_kyc()
returns table(id uuid, user_id uuid, full_name text, email text, account_number text, country text, id_type text,
              document_path text, selfie_path text, status public.kyc_status, rejection_reason text,
              submitted_at timestamptz, reviewed_at timestamptz, reviewed_by uuid, reviewer_email text)
language plpgsql stable security definer set search_path to 'public'
as $$
declare adm uuid := public.assert_admin();
begin
  return query
  select k.id, k.user_id, p.full_name, p.email, p.account_number, k.country, k.id_type,
         k.document_path, k.selfie_path, k.status, k.rejection_reason,
         k.submitted_at, k.reviewed_at, k.reviewed_by, rp.email
  from public.kyc_verifications k
  left join public.profiles p on p.id = k.user_id
  left join public.profiles rp on rp.id = k.reviewed_by
  order by k.submitted_at desc;
end;
$$;

-- review
create or replace function public.admin_review_kyc(_id uuid, _status public.kyc_status, _reason text default null)
returns public.kyc_verifications
language plpgsql security definer set search_path to 'public'
as $$
declare adm uuid := public.assert_admin(); prev public.kyc_verifications; k public.kyc_verifications;
begin
  if _status not in ('verified','declined') then raise exception 'Choose approve or decline.'; end if;
  if _status = 'declined' and coalesce(btrim(_reason),'') = '' then raise exception 'A decline reason is required.'; end if;

  select * into prev from public.kyc_verifications where id = _id for update;
  if not found then raise exception 'Submission not found.'; end if;

  update public.kyc_verifications
     set status = _status,
         rejection_reason = case when _status = 'declined' then btrim(_reason) else null end,
         reviewed_at = now(), reviewed_by = adm
   where id = _id returning * into k;

  perform public.log_admin(adm, case when _status='verified' then 'kyc_approved' else 'kyc_declined' end,
                           k.user_id, prev.status::text, k.status::text, _reason);

  insert into public.notifications (user_id, title, message, type)
  values (k.user_id,
          case when _status='verified' then 'KYC verified' else 'KYC declined' end,
          case when _status='verified' then 'Your identity has been verified. Thank you.'
               else 'Your identity verification was declined. Reason: '||coalesce(btrim(_reason),'Not specified')||'. You may submit again.' end,
          'account');
  return k;
end;
$$;

-- delete
create or replace function public.admin_delete_kyc(_id uuid, _reason text default null)
returns void
language plpgsql security definer set search_path to 'public'
as $$
declare adm uuid := public.assert_admin(); k public.kyc_verifications;
begin
  delete from public.kyc_verifications where id = _id returning * into k;
  if not found then raise exception 'Submission not found.'; end if;
  perform public.log_admin(adm, 'kyc_deleted', k.user_id, k.status::text, 'deleted', _reason);
end;
$$;

revoke all on function public.submit_kyc(text,text,text,text) from public, anon;
revoke all on function public.admin_kyc() from public, anon;
revoke all on function public.admin_review_kyc(uuid, public.kyc_status, text) from public, anon;
revoke all on function public.admin_delete_kyc(uuid, text) from public, anon;
grant execute on function public.submit_kyc(text,text,text,text) to authenticated;
grant execute on function public.admin_kyc() to authenticated;
grant execute on function public.admin_review_kyc(uuid, public.kyc_status, text) to authenticated;
grant execute on function public.admin_delete_kyc(uuid, text) to authenticated;

-- ======================================================================
-- PART: 11_support_chat.sql
-- ======================================================================
CREATE TABLE public.support_conversations (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL UNIQUE,
  last_message_at timestamptz NOT NULL DEFAULT now(),
  created_at timestamptz NOT NULL DEFAULT now()
);
GRANT SELECT ON public.support_conversations TO authenticated;
GRANT ALL ON public.support_conversations TO service_role;
ALTER TABLE public.support_conversations ENABLE ROW LEVEL SECURITY;
CREATE POLICY "own conversation" ON public.support_conversations FOR SELECT TO authenticated
  USING (user_id = auth.uid() OR public.has_role(auth.uid(), 'admin'));

CREATE TABLE public.support_messages (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  conversation_id uuid NOT NULL REFERENCES public.support_conversations(id) ON DELETE CASCADE,
  sender_id uuid NOT NULL,
  sender_role text NOT NULL CHECK (sender_role IN ('user','admin')),
  message text NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  read_at timestamptz
);
CREATE INDEX support_messages_conv_idx ON public.support_messages(conversation_id, created_at);
GRANT SELECT ON public.support_messages TO authenticated;
GRANT ALL ON public.support_messages TO service_role;
ALTER TABLE public.support_messages ENABLE ROW LEVEL SECURITY;
CREATE POLICY "own messages" ON public.support_messages FOR SELECT TO authenticated
  USING (public.has_role(auth.uid(), 'admin') OR EXISTS (
    SELECT 1 FROM public.support_conversations c WHERE c.id = conversation_id AND c.user_id = auth.uid()));

CREATE OR REPLACE FUNCTION public.clean_support_message(_m text) RETURNS text
LANGUAGE plpgsql IMMUTABLE SET search_path = public AS $$
DECLARE v text;
BEGIN
  v := btrim(regexp_replace(coalesce(_m,''), '[\x00-\x08\x0B\x0C\x0E-\x1F\x7F]', '', 'g'));
  IF v = '' THEN RAISE EXCEPTION 'Message cannot be empty'; END IF;
  IF length(v) > 2000 THEN RAISE EXCEPTION 'Message is too long (max 2000 characters)'; END IF;
  RETURN v;
END $$;

CREATE OR REPLACE FUNCTION public.send_support_message(_message text) RETURNS public.support_messages
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE uid uuid := auth.uid(); cid uuid; r public.support_messages; v text;
BEGIN
  IF uid IS NULL THEN RAISE EXCEPTION 'Not authenticated'; END IF;
  v := public.clean_support_message(_message);
  INSERT INTO public.support_conversations(user_id) VALUES (uid)
    ON CONFLICT (user_id) DO UPDATE SET last_message_at = now() RETURNING id INTO cid;
  INSERT INTO public.support_messages(conversation_id, sender_id, sender_role, message)
    VALUES (cid, uid, 'user', v) RETURNING * INTO r;
  RETURN r;
END $$;

CREATE OR REPLACE FUNCTION public.admin_reply_support(_conversation uuid, _message text) RETURNS public.support_messages
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE aid uuid := public.assert_admin(); target uuid; r public.support_messages; v text;
BEGIN
  v := public.clean_support_message(_message);
  SELECT user_id INTO target FROM public.support_conversations WHERE id = _conversation;
  IF target IS NULL THEN RAISE EXCEPTION 'Conversation not found'; END IF;
  UPDATE public.support_conversations SET last_message_at = now() WHERE id = _conversation;
  INSERT INTO public.support_messages(conversation_id, sender_id, sender_role, message)
    VALUES (_conversation, aid, 'admin', v) RETURNING * INTO r;
  INSERT INTO public.notifications(user_id, title, message, type)
    VALUES (target, 'New support reply', left(v, 140), 'support');
  RETURN r;
END $$;

CREATE OR REPLACE FUNCTION public.mark_support_read(_conversation uuid) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE uid uuid := auth.uid(); owner uuid;
BEGIN
  IF uid IS NULL THEN RAISE EXCEPTION 'Not authenticated'; END IF;
  SELECT user_id INTO owner FROM public.support_conversations WHERE id = _conversation;
  IF owner IS NULL THEN RETURN; END IF;
  IF owner = uid THEN
    UPDATE public.support_messages SET read_at = now() WHERE conversation_id = _conversation AND sender_role = 'admin' AND read_at IS NULL;
  ELSIF public.has_role(uid, 'admin') THEN
    UPDATE public.support_messages SET read_at = now() WHERE conversation_id = _conversation AND sender_role = 'user' AND read_at IS NULL;
  ELSE RAISE EXCEPTION 'Not allowed'; END IF;
END $$;

CREATE OR REPLACE FUNCTION public.admin_support_conversations()
RETURNS TABLE(id uuid, user_id uuid, full_name text, email text, avatar_url text, last_message_at timestamptz, last_message text, last_sender text, unread bigint)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = public AS $$
BEGIN
  PERFORM public.assert_admin();
  RETURN QUERY
  SELECT c.id, c.user_id, p.full_name, p.email, p.avatar_url, c.last_message_at,
    (SELECT m.message FROM public.support_messages m WHERE m.conversation_id = c.id ORDER BY m.created_at DESC LIMIT 1),
    (SELECT m.sender_role FROM public.support_messages m WHERE m.conversation_id = c.id ORDER BY m.created_at DESC LIMIT 1),
    (SELECT count(*) FROM public.support_messages m WHERE m.conversation_id = c.id AND m.sender_role = 'user' AND m.read_at IS NULL)
  FROM public.support_conversations c LEFT JOIN public.profiles p ON p.id = c.user_id
  ORDER BY c.last_message_at DESC;
END $$;

REVOKE EXECUTE ON FUNCTION public.send_support_message(text), public.admin_reply_support(uuid, text), public.mark_support_read(uuid), public.admin_support_conversations() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.send_support_message(text), public.admin_reply_support(uuid, text), public.mark_support_read(uuid), public.admin_support_conversations() TO authenticated;

ALTER PUBLICATION supabase_realtime ADD TABLE public.support_messages;
-- ======================================================================
-- PART: 12_support_softdelete.sql
-- ======================================================================
ALTER TABLE public.support_messages ADD COLUMN IF NOT EXISTS deleted_at timestamptz, ADD COLUMN IF NOT EXISTS deleted_by uuid;

DROP POLICY IF EXISTS "own messages" ON public.support_messages;
CREATE POLICY "own messages" ON public.support_messages FOR SELECT TO authenticated
USING (public.has_role(auth.uid(), 'admin'::app_role) OR (deleted_at IS NULL AND EXISTS (SELECT 1 FROM public.support_conversations c WHERE c.id = support_messages.conversation_id AND c.user_id = auth.uid())));

CREATE OR REPLACE FUNCTION public.delete_support_message(_id uuid)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
DECLARE uid uuid := auth.uid(); m public.support_messages; owner uuid; is_admin boolean;
BEGIN
  IF uid IS NULL THEN RAISE EXCEPTION 'Not authenticated'; END IF;
  SELECT * INTO m FROM public.support_messages WHERE id = _id FOR UPDATE;
  IF m.id IS NULL OR m.deleted_at IS NOT NULL THEN RAISE EXCEPTION 'Message not found'; END IF;
  is_admin := public.has_role(uid, 'admin');
  IF NOT is_admin THEN
    SELECT user_id INTO owner FROM public.support_conversations WHERE id = m.conversation_id;
    IF owner IS DISTINCT FROM uid OR m.sender_id <> uid OR m.sender_role <> 'user' THEN
      RAISE EXCEPTION 'You can only delete your own messages';
    END IF;
  END IF;
  UPDATE public.support_messages SET deleted_at = now(), deleted_by = uid WHERE id = _id;
  IF is_admin THEN
    PERFORM public.log_admin(uid, 'support_message_deleted', (SELECT user_id FROM public.support_conversations WHERE id = m.conversation_id), left(m.message, 200), NULL, NULL);
  END IF;
END $$;
REVOKE ALL ON FUNCTION public.delete_support_message(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.delete_support_message(uuid) TO authenticated;

CREATE OR REPLACE FUNCTION public.admin_support_conversations()
 RETURNS TABLE(id uuid, user_id uuid, full_name text, email text, avatar_url text, last_message_at timestamp with time zone, last_message text, last_sender text, unread bigint)
 LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'public'
AS $function$
BEGIN
  PERFORM public.assert_admin();
  RETURN QUERY
  SELECT c.id, c.user_id, p.full_name, p.email, p.avatar_url, c.last_message_at,
    (SELECT m.message FROM public.support_messages m WHERE m.conversation_id = c.id AND m.deleted_at IS NULL ORDER BY m.created_at DESC LIMIT 1),
    (SELECT m.sender_role FROM public.support_messages m WHERE m.conversation_id = c.id AND m.deleted_at IS NULL ORDER BY m.created_at DESC LIMIT 1),
    (SELECT count(*) FROM public.support_messages m WHERE m.conversation_id = c.id AND m.sender_role = 'user' AND m.read_at IS NULL AND m.deleted_at IS NULL)
  FROM public.support_conversations c LEFT JOIN public.profiles p ON p.id = c.user_id
  ORDER BY c.last_message_at DESC;
END $function$;
-- ======================================================================
-- PART: 13_support_read.sql
-- ======================================================================
CREATE OR REPLACE FUNCTION public.mark_support_read(_conversation uuid)
 RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public'
AS $function$
DECLARE uid uuid := auth.uid(); owner uuid;
BEGIN
  IF uid IS NULL THEN RAISE EXCEPTION 'Not authenticated'; END IF;
  SELECT user_id INTO owner FROM public.support_conversations WHERE id = _conversation;
  IF owner IS NULL THEN RETURN; END IF;
  IF owner = uid THEN
    UPDATE public.support_messages SET read_at = now() WHERE conversation_id = _conversation AND sender_role = 'admin' AND read_at IS NULL;
    UPDATE public.notifications SET read = true WHERE user_id = uid AND type = 'support' AND read = false;
  ELSIF public.has_role(uid, 'admin') THEN
    UPDATE public.support_messages SET read_at = now() WHERE conversation_id = _conversation AND sender_role = 'user' AND read_at IS NULL;
  ELSE RAISE EXCEPTION 'Not allowed'; END IF;
END $function$;
-- ======================================================================
-- PART: 14_secure_admin.sql
-- ======================================================================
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
end;
$function$;

CREATE OR REPLACE FUNCTION public.active_admin_count(_exclude uuid DEFAULT NULL)
RETURNS integer LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public' AS $$
  select count(distinct r.user_id)::int from public.user_roles r
  join public.profiles p on p.id = r.user_id
  where r.role = 'admin' and p.status = 'active' and (_exclude is null or r.user_id <> _exclude)
$$;
REVOKE EXECUTE ON FUNCTION public.active_admin_count(uuid) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.guard_last_admin_role()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
begin
  if old.role = 'admin' and (tg_op = 'DELETE' or new.role <> 'admin') then
    if exists (select 1 from public.user_roles where role='admin')
       and public.active_admin_count(old.user_id) = 0 then
      raise exception 'At least one active administrator must remain.';
    end if;
  end if;
  return coalesce(new, old);
end $$;
DROP TRIGGER IF EXISTS guard_last_admin_role ON public.user_roles;
CREATE TRIGGER guard_last_admin_role BEFORE DELETE OR UPDATE ON public.user_roles
FOR EACH ROW EXECUTE FUNCTION public.guard_last_admin_role();

CREATE OR REPLACE FUNCTION public.guard_last_admin_status()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
begin
  if old.status = 'active' and new.status <> 'active'
     and public.has_role(new.id, 'admin')
     and public.active_admin_count(new.id) = 0 then
    raise exception 'You cannot disable the last active administrator.';
  end if;
  return new;
end $$;
DROP TRIGGER IF EXISTS guard_last_admin_status ON public.profiles;
CREATE TRIGGER guard_last_admin_status BEFORE UPDATE OF status ON public.profiles
FOR EACH ROW EXECUTE FUNCTION public.guard_last_admin_status();

CREATE OR REPLACE FUNCTION public.admin_setup_available()
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public' AS $$
  select not exists (select 1 from public.user_roles where role = 'admin')
$$;
GRANT EXECUTE ON FUNCTION public.admin_setup_available() TO anon, authenticated;

CREATE OR REPLACE FUNCTION public.claim_first_admin()
RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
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
end $$;
REVOKE EXECUTE ON FUNCTION public.claim_first_admin() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.claim_first_admin() TO authenticated;

CREATE OR REPLACE FUNCTION public.admin_set_role(_target uuid, _make_admin boolean, _reason text)
RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
declare adm uuid := public.assert_admin(); was boolean;
begin
  if not exists (select 1 from public.profiles where id = _target) then raise exception 'User not found.'; end if;
  was := public.has_role(_target, 'admin');
  if _make_admin then
    insert into public.user_roles (user_id, role) values (_target, 'admin') on conflict do nothing;
  else
    delete from public.user_roles where user_id = _target and role = 'admin';
  end if;
  perform public.log_admin(adm, case when _make_admin then 'admin_role_granted' else 'admin_role_revoked' end,
    _target, case when was then 'admin' else 'user' end, case when _make_admin then 'admin' else 'user' end, _reason);
  return _make_admin;
end $$;
REVOKE EXECUTE ON FUNCTION public.admin_set_role(uuid, boolean, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_set_role(uuid, boolean, text) TO authenticated;
-- ======================================================================
-- PART: 15_user_deletion.sql
-- ======================================================================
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
-- ======================================================================
-- PART: 16_deposit_methods.sql
-- ======================================================================
create table public.deposit_methods (
  id uuid primary key default gen_random_uuid(),
  asset text not null check (asset in ('btc','eth','trx','usdt')),
  network text not null,
  wallet_address text not null default ''::text,
  instructions text not null default ''::text,
  active boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (asset, network)
);

grant select on public.deposit_methods to authenticated;
grant all on public.deposit_methods to service_role;

alter table public.deposit_methods enable row level security;

create policy "Customers read active deposit methods"
  on public.deposit_methods for select
  to authenticated
  using (active = true or public.has_role(auth.uid(), 'admin'));

create or replace function public.admin_upsert_deposit_method(
  _id uuid,
  _asset text,
  _network text,
  _wallet_address text,
  _instructions text,
  _active boolean,
  _reason text
) returns public.deposit_methods
language plpgsql
security definer
set search_path = public
as $$
declare
  caller uuid;
  prev public.deposit_methods;
  row public.deposit_methods;
  v_addr text := coalesce(btrim(_wallet_address), '');
  v_instr text := coalesce(btrim(_instructions), '');
  v_net text := coalesce(btrim(_network), '');
  pattern text;
begin
  caller := public.assert_admin();

  if _asset not in ('btc','eth','trx','usdt') then
    raise exception 'Unsupported asset';
  end if;
  if v_net = '' then
    raise exception 'Network is required';
  end if;
  if _asset = 'btc' and v_net <> 'Bitcoin' then
    raise exception 'Bitcoin uses the Bitcoin network';
  end if;
  if _asset = 'eth' and v_net <> 'ERC20' then
    raise exception 'Ethereum uses the ERC20 network';
  end if;
  if _asset = 'trx' and v_net <> 'TRC20' then
    raise exception 'TRON uses the TRC20 network';
  end if;
  if _asset = 'usdt' and v_net not in ('TRC20','ERC20','BEP20') then
    raise exception 'USDT supports the TRC20, ERC20 or BEP20 networks';
  end if;

  if _asset = 'btc' then
    pattern := '^(bc1[a-z0-9]{11,71}|[13][a-km-zA-HJ-NP-Z1-9]{25,34})$';
  elsif _asset = 'trx' or v_net = 'TRC20' then
    pattern := '^T[1-9A-HJ-NP-Za-km-z]{33}$';
  else
    pattern := '^0x[a-fA-F0-9]{40}$';
  end if;

  if length(v_addr) > 200 then
    raise exception 'Wallet address is too long';
  end if;
  if length(v_instr) > 2000 then
    raise exception 'Instructions are too long (max 2000 characters)';
  end if;
  if _active and not (v_addr ~ pattern) then
    raise exception 'The wallet address is not a valid % address', v_net;
  end if;

  select * into prev from public.deposit_methods where id = _id;

  if _id is not null and prev.id is not null then
    update public.deposit_methods
      set asset = _asset,
          network = v_net,
          wallet_address = v_addr,
          instructions = v_instr,
          active = _active,
          updated_at = now()
      where id = _id
      returning * into row;
  else
    insert into public.deposit_methods (asset, network, wallet_address, instructions, active)
      values (_asset, v_net, v_addr, v_instr, _active)
      on conflict (asset, network) do update
        set wallet_address = excluded.wallet_address,
            instructions = excluded.instructions,
            active = excluded.active,
            updated_at = now()
      returning * into row;
  end if;

  perform public.log_admin(
    caller,
    case when prev.id is not null then 'deposit_method_updated' else 'deposit_method_created' end,
    row.id,
    case when prev.id is not null then to_jsonb(prev)::text else null end,
    to_jsonb(row)::text,
    _reason
  );

  return row;
end;
$$;

revoke execute on function public.admin_upsert_deposit_method(uuid, text, text, text, text, boolean, text) from public, anon;
grant execute on function public.admin_upsert_deposit_method(uuid, text, text, text, text, boolean, text) to authenticated;

create or replace function public.admin_delete_deposit_method(
  _id uuid,
  _reason text
) returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  caller uuid;
  prev public.deposit_methods;
begin
  caller := public.assert_admin();

  select * into prev from public.deposit_methods where id = _id;
  if prev.id is null then
    raise exception 'Deposit method not found';
  end if;

  delete from public.deposit_methods where id = _id;

  perform public.log_admin(caller, 'deposit_method_deleted', _id, to_jsonb(prev)::text, null, _reason);
end;
$$;

revoke execute on function public.admin_delete_deposit_method(uuid, text) from public, anon;
grant execute on function public.admin_delete_deposit_method(uuid, text) to authenticated;

-- ======================================================================
-- PART: 17_first_login_admin.sql
-- ======================================================================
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

-- ======================================================================
-- PART: 18_buckets.sql
-- ======================================================================
-- Private Storage buckets used by avatars and KYC uploads.
insert into storage.buckets (id, name, public) values ('avatars', 'avatars', false) on conflict (id) do nothing;
insert into storage.buckets (id, name, public) values ('kyc', 'kyc', false) on conflict (id) do nothing;

-- ======================================================================
-- PART: 19_harden_internal.sql
-- ======================================================================
-- Internal helpers must only be reachable through the guarded admin RPCs
-- (they run as their SECURITY DEFINER owner, which retains EXECUTE).
REVOKE ALL ON FUNCTION public.assert_admin() FROM anon, authenticated;
REVOKE ALL ON FUNCTION public.log_admin(uuid, text, uuid, text, text, text) FROM anon, authenticated;
REVOKE ALL ON FUNCTION public.active_admin_count(uuid) FROM anon, authenticated;
REVOKE ALL ON FUNCTION public.guard_last_admin_status() FROM anon, authenticated;
REVOKE ALL ON FUNCTION public.handle_new_user() FROM anon, authenticated;
REVOKE ALL ON FUNCTION public.available_balance(uuid) FROM anon, authenticated;
REVOKE ALL ON FUNCTION public.pending_withdrawal_total(uuid) FROM anon, authenticated;

