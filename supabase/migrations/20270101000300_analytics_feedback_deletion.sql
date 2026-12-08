-- PostHog identity mapping: lets delete-account find the analytics person to purge.
create table if not exists public.posthog_identity_mappings (
  user_id uuid primary key references auth.users (id) on delete cascade,
  distinct_id text not null check (char_length(distinct_id) between 1 and 200)
);

alter table public.posthog_identity_mappings enable row level security;
revoke all on table public.posthog_identity_mappings from public, anon, authenticated;
-- Write-only for clients (an upsert needs insert and update). Only the service role reads.
grant insert (user_id, distinct_id), update (user_id, distinct_id)
  on table public.posthog_identity_mappings to authenticated;
grant select on table public.posthog_identity_mappings to service_role;

drop policy if exists "owners can register their analytics id" on public.posthog_identity_mappings;
create policy "owners can register their analytics id" on public.posthog_identity_mappings
  for insert to authenticated
  with check ((select auth.uid()) = user_id and coalesce(((select auth.jwt()) ->> 'is_anonymous')::boolean, false) = false);
drop policy if exists "owners can update their analytics id" on public.posthog_identity_mappings;
create policy "owners can update their analytics id" on public.posthog_identity_mappings
  for update to authenticated
  using ((select auth.uid()) = user_id and coalesce(((select auth.jwt()) ->> 'is_anonymous')::boolean, false) = false)
  with check ((select auth.uid()) = user_id and coalesce(((select auth.jwt()) ->> 'is_anonymous')::boolean, false) = false);

-- Feedback: insert-only for the signed-in owner. The check holds even when a
-- client skips the app's validator.
create table if not exists public.feedback (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users (id) on delete cascade,
  body text not null check (length(trim(body)) > 0 and char_length(body) <= 5000),
  created_at timestamptz not null default now()
);

alter table public.feedback enable row level security;
revoke all on table public.feedback from public, anon, authenticated;
grant insert (user_id, body) on table public.feedback to authenticated;

drop policy if exists "owners can submit feedback" on public.feedback;
create policy "owners can submit feedback" on public.feedback
  for insert to authenticated
  with check ((select auth.uid()) = user_id and coalesce(((select auth.jwt()) ->> 'is_anonymous')::boolean, false) = false);

-- Idempotency record for delete-account. No foreign key: the row must outlive the
-- user. Only confirmed outcomes are stored; unknown is re-derived on retry.
-- Only the service role touches it.
create table if not exists public.account_deletion_operations (
  operation_id uuid primary key,
  user_id uuid not null,
  outcome text not null check (outcome in ('deleted', 'not_deleted')),
  message text,
  created_at timestamptz not null default now()
);

alter table public.account_deletion_operations enable row level security;
revoke all on table public.account_deletion_operations from public, anon, authenticated;
grant select, insert on table public.account_deletion_operations to service_role;
