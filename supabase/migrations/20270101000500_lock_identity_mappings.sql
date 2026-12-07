-- Lock down the analytics mapping table.
--
-- No client may write it. delete-account purges only the account's own PostHog
-- person, and reads no mapping at all. A client-writable `distinct_id` used to
-- feed a service-role PostHog delete, so one signed-in user could aim that
-- delete at another person's analytics id.
--
-- If an app ever needs a distinct id other than the account id, write it from an
-- edge function with the service role, never from the client.

drop policy if exists "owners can register their analytics id" on public.posthog_identity_mappings;
drop policy if exists "owners can update their analytics id" on public.posthog_identity_mappings;

revoke insert (user_id, distinct_id), update (user_id, distinct_id)
  on table public.posthog_identity_mappings from authenticated;
revoke insert, update, delete on table public.posthog_identity_mappings from anon, authenticated;

grant select, insert, update, delete on table public.posthog_identity_mappings to service_role;

comment on table public.posthog_identity_mappings is
  'Service-role only. Maps an account to a non-account PostHog distinct id, if an app needs that.';
