-- Server-side entitlement state. revenuecat-webhook (service role) is the only
-- writer. Clients may read their own row.
--
-- Webhooks arrive out of order and retry, so an event payload is never trusted
-- as current state. The webhook reserves a number from the sequence, then
-- fetches the subscriber's current state from RevenueCat, then writes only if
-- its reservation is newer than the stored one. A later fetch always wins.

create sequence if not exists public.revenuecat_snapshot_order_seq
  as bigint minvalue 1 maxvalue 9007199254740991 start with 1 increment by 1 cache 1 no cycle;

create table if not exists public.user_entitlements (
  user_id uuid not null references auth.users (id) on delete cascade,
  entitlement_id text not null check (entitlement_id = 'premium'),
  is_active boolean not null,
  expires_at timestamptz not null,
  event_timestamp_ms bigint not null check (event_timestamp_ms between 0 and 8640000000000000),
  snapshot_order bigint not null check (snapshot_order between 1 and 9007199254740991),
  last_event_id text not null check (char_length(last_event_id) between 1 and 128),
  updated_at timestamptz not null default now(),
  primary key (user_id, entitlement_id)
);

alter table public.user_entitlements enable row level security;
revoke all on table public.user_entitlements from public, anon, authenticated, service_role;
grant select on table public.user_entitlements to authenticated;
grant select, insert, update on table public.user_entitlements to service_role;

drop policy if exists "owners can read their own entitlements" on public.user_entitlements;
create policy "owners can read their own entitlements" on public.user_entitlements
  for select to authenticated
  using (
    (select auth.uid()) = user_id
    and coalesce(((select auth.jwt()) ->> 'is_anonymous')::boolean, false) = false
  );

-- expires_at is authoritative even if RevenueCat's EXPIRATION webhook is late.
create or replace view public.user_entitlements_active
with (security_invoker = true)
as
select
  user_id,
  entitlement_id,
  is_active and expires_at > statement_timestamp() as is_active,
  expires_at,
  updated_at
from public.user_entitlements;

revoke all on table public.user_entitlements_active from public, anon, authenticated, service_role;
grant select on table public.user_entitlements_active to authenticated, service_role;

revoke all on sequence public.revenuecat_snapshot_order_seq from public, anon, authenticated, service_role;
grant usage on sequence public.revenuecat_snapshot_order_seq to service_role;

create or replace function public.reserve_revenuecat_snapshot_order()
returns bigint language sql security invoker set search_path = '' as $$
  select pg_catalog.nextval('public.revenuecat_snapshot_order_seq'::regclass);
$$;

revoke all on function public.reserve_revenuecat_snapshot_order() from public, anon, authenticated, service_role;
grant execute on function public.reserve_revenuecat_snapshot_order() to service_role;

create or replace function public.record_revenuecat_entitlement_snapshot(
  p_user_id uuid,
  p_is_active boolean,
  p_expires_at timestamptz,
  p_event_timestamp_ms bigint,
  p_event_id text,
  p_snapshot_order bigint
)
returns boolean
language plpgsql
security invoker
set search_path = ''
as $$
declare
  affected integer;
begin
  if p_user_id is null or p_is_active is null or p_expires_at is null then
    raise exception 'invalid entitlement state' using errcode = '22023';
  end if;
  if p_event_timestamp_ms is null or p_event_timestamp_ms not between 0 and 8640000000000000 then
    raise exception 'invalid event timestamp' using errcode = '22023';
  end if;
  if p_event_id is null or char_length(p_event_id) not between 1 and 128 then
    raise exception 'invalid event id' using errcode = '22023';
  end if;
  if p_snapshot_order is null or p_snapshot_order not between 1 and 9007199254740991 then
    raise exception 'invalid snapshot order' using errcode = '22023';
  end if;

  insert into public.user_entitlements (
    user_id, entitlement_id, is_active, expires_at, event_timestamp_ms, snapshot_order, last_event_id, updated_at
  ) values (
    p_user_id, 'premium', p_is_active and p_expires_at > statement_timestamp(), p_expires_at,
    p_event_timestamp_ms, p_snapshot_order, p_event_id, statement_timestamp()
  )
  on conflict (user_id, entitlement_id) do update set
    is_active = excluded.is_active,
    expires_at = excluded.expires_at,
    event_timestamp_ms = excluded.event_timestamp_ms,
    snapshot_order = excluded.snapshot_order,
    last_event_id = excluded.last_event_id,
    updated_at = excluded.updated_at
  where excluded.snapshot_order > public.user_entitlements.snapshot_order;

  get diagnostics affected = row_count;
  return affected = 1;
end;
$$;

revoke all on function public.record_revenuecat_entitlement_snapshot(uuid, boolean, timestamptz, bigint, text, bigint)
  from public, anon, authenticated, service_role;
grant execute on function public.record_revenuecat_entitlement_snapshot(uuid, boolean, timestamptz, bigint, text, bigint)
  to service_role;
