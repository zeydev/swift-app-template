-- Copy this file to add a new synced table; rename items.
-- It is written to be safe to re-apply: `if not exists`, policy drops, and
-- `create or replace` mean a hand run does not fail on the second pass.
--
-- Example last-write-wins (LWW) sync table. Clients pull with keyset paging:
--   select * from items where user_id = auth.uid() and id > :cursor order by id limit 1000
-- and push only through public.upsert_items_lww(rows jsonb).
--
-- Fixes kept from the reference app:
-- * Client clocks above now() + 5 minutes are stored as now(). A device with a
--   future clock could otherwise write a row no correct clock can beat until
--   real time catches up. Clamping (not raising) keeps the rest of the batch writable.
-- * A row naming another account's user_id is refused (42501) before any write.
--   A push that started under one account can land after the app switched
--   accounts. user_id is always auth.uid(); rows are never re-owned.
-- * Deletes are tombstones (deleted_at set, row kept) so other devices learn of them.
-- * Equal clocks resolve the same way on every replica: a tombstone beats a live
--   row, then the larger serialized value wins.
-- * RLS uses the (select auth.uid()) initplan form so it runs once per query.

create table if not exists public.items (
  id text not null check (char_length(id) between 1 and 128),
  user_id uuid not null references auth.users (id) on delete cascade,
  payload jsonb not null default '{}',
  client_updated_at bigint not null default 0 check (client_updated_at >= 0),
  deleted_at bigint check (deleted_at is null or deleted_at >= 0),
  updated_at timestamptz not null default now(),
  primary key (user_id, id)
);

alter table public.items enable row level security;

drop policy if exists "items_select_own" on public.items;
create policy "items_select_own" on public.items for select to authenticated
  using ((select auth.uid()) = user_id and coalesce(((select auth.jwt()) ->> 'is_anonymous')::boolean, false) = false);
drop policy if exists "items_insert_own" on public.items;
create policy "items_insert_own" on public.items for insert to authenticated
  with check ((select auth.uid()) = user_id and coalesce(((select auth.jwt()) ->> 'is_anonymous')::boolean, false) = false);
drop policy if exists "items_update_own" on public.items;
create policy "items_update_own" on public.items for update to authenticated
  using ((select auth.uid()) = user_id and coalesce(((select auth.jwt()) ->> 'is_anonymous')::boolean, false) = false)
  with check ((select auth.uid()) = user_id and coalesce(((select auth.jwt()) ->> 'is_anonymous')::boolean, false) = false);

-- The RPC is security invoker, so it needs insert/update and the policies above still apply.
-- No delete grant: deletes are tombstones.
revoke all on table public.items from public, anon, authenticated;
grant select, insert, update on table public.items to authenticated;

drop trigger if exists items_touch_updated_at on public.items;
create trigger items_touch_updated_at before update on public.items
  for each row execute function public.touch_updated_at();

create or replace function public.upsert_items_lww(rows jsonb)
returns void
language plpgsql
security invoker
set search_path = ''
as $$
declare
  caller_id uuid := auth.uid();
  clock_now bigint := (pg_catalog.floor(extract(epoch from pg_catalog.now()) * 1000))::bigint;
  clock_ceiling constant bigint := clock_now + 300000;
begin
  if caller_id is null then
    raise exception 'authentication required' using errcode = '42501';
  end if;
  if rows is not null and jsonb_typeof(rows) <> 'array' then
    raise exception 'rows must be a json array' using errcode = '22023';
  end if;

  if exists (
    select 1
    from jsonb_array_elements(coalesce(rows, '[]'::jsonb)) as incoming_row
    where incoming_row ->> 'user_id' is not null
      and incoming_row ->> 'user_id' <> caller_id::text
  ) then
    raise exception 'sync rows belong to another account' using errcode = '42501';
  end if;

  insert into public.items (id, user_id, payload, client_updated_at, deleted_at)
  select
    incoming.id,
    caller_id,
    coalesce(incoming.payload, '{}'::jsonb),
    case
      when coalesce(incoming.client_updated_at, 0) > clock_ceiling then clock_now
      else greatest(coalesce(incoming.client_updated_at, 0), 0)
    end,
    case
      when incoming.deleted_at is null then null
      when incoming.deleted_at > clock_ceiling then clock_now
      else greatest(incoming.deleted_at, 0)
    end
  from jsonb_to_recordset(coalesce(rows, '[]'::jsonb)) as incoming(
    id text,
    payload jsonb,
    client_updated_at bigint,
    deleted_at bigint
  )
  -- Skip a row the table would reject, so one bad id cannot fail the whole batch
  -- and wedge syncing for every row behind it.
  where incoming.id is not null and char_length(incoming.id) between 1 and 128
  -- A fixed order avoids deadlocks between concurrent batches.
  order by incoming.id
  on conflict (user_id, id) do update set
    payload = excluded.payload,
    client_updated_at = excluded.client_updated_at,
    deleted_at = excluded.deleted_at
  where excluded.client_updated_at > public.items.client_updated_at
     or (
       excluded.client_updated_at = public.items.client_updated_at
       and excluded.deleted_at is not null
       and public.items.deleted_at is null
     )
     or (
       excluded.client_updated_at = public.items.client_updated_at
       and (excluded.deleted_at is null) = (public.items.deleted_at is null)
       and jsonb_build_array(excluded.payload, excluded.deleted_at)::text
         > jsonb_build_array(public.items.payload, public.items.deleted_at)::text
     );
end;
$$;

revoke execute on function public.upsert_items_lww(jsonb) from public, anon;
grant execute on function public.upsert_items_lww(jsonb) to authenticated;
