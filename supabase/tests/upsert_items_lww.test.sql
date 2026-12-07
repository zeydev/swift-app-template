-- Run with: supabase test db
begin;
create extension if not exists pgtap with schema extensions;
select plan(7);

insert into auth.users (id, email, aud, role)
values
  ('11111111-1111-1111-1111-111111111111', 'a@example.com', 'authenticated', 'authenticated'),
  ('22222222-2222-2222-2222-222222222222', 'b@example.com', 'authenticated', 'authenticated');

-- Act as user A.
select set_config('request.jwt.claims',
  '{"sub":"11111111-1111-1111-1111-111111111111","role":"authenticated","is_anonymous":false}', true);
set local role authenticated;

select public.upsert_items_lww('[{"id":"x","payload":{"v":1},"client_updated_at":1000,"deleted_at":null}]');

-- Newer wins.
select public.upsert_items_lww('[{"id":"x","payload":{"v":2},"client_updated_at":2000,"deleted_at":null}]');
select is((select payload ->> 'v' from public.items where id = 'x'), '2', 'newer clock wins');

-- Older loses.
select public.upsert_items_lww('[{"id":"x","payload":{"v":0},"client_updated_at":1500,"deleted_at":null}]');
select is((select payload ->> 'v' from public.items where id = 'x'), '2', 'older clock loses');

-- Future clock is clamped to about now().
select public.upsert_items_lww('[{"id":"future","payload":{},"client_updated_at":9000000000000000,"deleted_at":null}]');
select ok(
  (select client_updated_at from public.items where id = 'future')
    <= (extract(epoch from now()) * 1000)::bigint + 1000,
  'clock above now() + 5 minutes is clamped'
);

-- Cross-account row is refused, and nothing in the batch is written.
select throws_ok(
  $$select public.upsert_items_lww('[{"id":"y","payload":{},"client_updated_at":1,"user_id":"22222222-2222-2222-2222-222222222222"},{"id":"z","payload":{},"client_updated_at":1}]')$$,
  '42501', 'sync rows belong to another account', 'row naming another account is refused'
);
select is((select count(*)::int from public.items where id in ('y', 'z')), 0, 'refused batch writes nothing');

-- Tombstone: newer delete keeps the row and sets deleted_at.
select public.upsert_items_lww('[{"id":"x","payload":{"v":2},"client_updated_at":3000,"deleted_at":3000}]');
select is((select deleted_at from public.items where id = 'x'), 3000::bigint, 'tombstone keeps the row with deleted_at');

-- User B cannot see A's rows.
select set_config('request.jwt.claims',
  '{"sub":"22222222-2222-2222-2222-222222222222","role":"authenticated","is_anonymous":false}', true);
select is((select count(*)::int from public.items), 0, 'other account sees no rows');

select * from finish();
rollback;
