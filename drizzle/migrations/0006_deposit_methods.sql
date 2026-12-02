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
