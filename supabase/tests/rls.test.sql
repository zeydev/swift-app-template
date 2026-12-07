-- RLS across every table, not just the sync RPC. Run with: supabase test db
begin;
create extension if not exists pgtap with schema extensions;
select plan(18);

insert into auth.users (id, email, aud, role)
values
  ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', 'a@example.com', 'authenticated', 'authenticated'),
  ('bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb', 'b@example.com', 'authenticated', 'authenticated');

-- Seeded as the superuser, which bypasses RLS.
insert into public.items (id, user_id, payload, client_updated_at)
values ('b-row', 'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb', '{"owner":"b"}', 10);

insert into public.user_entitlements
  (user_id, entitlement_id, is_active, expires_at, event_timestamp_ms, snapshot_order, last_event_id)
values
  ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', 'premium', true, now() + interval '30 days', 1, 1, 'evt-a'),
  ('bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb', 'premium', true, now() + interval '30 days', 2, 2, 'evt-b');

-- The signup trigger created one profile per user.
select is((select count(*)::int from public.profiles), 2, 'signup trigger creates a profile per user');

-- Act as user A.
select set_config('request.jwt.claims',
  '{"sub":"aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa","role":"authenticated","is_anonymous":false}', true);
set local role authenticated;

select is((select count(*)::int from public.profiles), 1, 'profiles are caller-scoped');
select is((select id::text from public.profiles), 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', 'A reads only their own profile');

select is((select count(*)::int from public.user_entitlements_active), 1, 'entitlement view is caller-scoped');
select is((select user_id::text from public.user_entitlements_active), 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', 'entitlement view returns the caller row');

-- A direct insert for yourself is allowed; another user's id is refused before any write.
insert into public.items (id, user_id) values ('self-row', 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa');
select is((select count(*)::int from public.items), 1, 'A sees only their own items');
select throws_ok(
  $$insert into public.items (id, user_id) values ('spoof', 'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb')$$,
  '42501', null, 'inserting an item for another user is refused'
);

-- RLS filters an update rather than raising, so assert it changed nothing.
update public.items set payload = '{"owner":"hacked"}' where id = 'b-row';

-- Feedback: insert as yourself works, another user's id is refused, reads are not granted.
insert into public.feedback (body) values ('first impressions');
select throws_ok(
  $$insert into public.feedback (user_id, body) values ('bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb', 'spoof')$$,
  '42501', null, 'feedback for another user is refused'
);
select throws_ok($$select count(*) from public.feedback$$, '42501', null, 'feedback has no client read grant');

-- RLS filters an update rather than raising, so assert below that nothing changed.
update public.profiles set display_name = 'renamed' where id = 'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb';

-- Back to the superuser for the direct checks.
reset role;

select is(
  (select payload ->> 'owner' from public.items where id = 'b-row'), 'b',
  'another user row was not modified'
);
select isnt(
  (select display_name from public.profiles where id = 'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb'), 'renamed',
  'another user profile was not renamed'
);
select is((select count(*)::int from public.feedback), 1, 'exactly one feedback row was stored');

select is(has_table_privilege('anon', 'public.items', 'SELECT'), false, 'anon cannot read items');
select is(has_table_privilege('anon', 'public.profiles', 'SELECT'), false, 'anon cannot read profiles');
select is(has_table_privilege('anon', 'public.user_entitlements', 'SELECT'), false, 'anon cannot read entitlements');
select is(has_table_privilege('authenticated', 'public.user_entitlements', 'INSERT'), false, 'clients cannot write entitlements');
select is(has_table_privilege('authenticated', 'public.posthog_identity_mappings', 'INSERT'), false, 'clients cannot write analytics mappings');
select is(has_function_privilege('anon', 'public.upsert_items_lww(jsonb)', 'EXECUTE'), false, 'anon cannot call the sync RPC');

select * from finish();
rollback;
