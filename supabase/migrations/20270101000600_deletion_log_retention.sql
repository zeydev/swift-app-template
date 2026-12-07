-- account_deletion_operations has no foreign key on purpose: the row must outlive
-- the deleted user. That means it needs its own expiry, so give the service role
-- delete access and index the column the cleanup filters on.
--
-- purge-unverified-accounts prunes rows older than DELETION_LOG_RETENTION_DAYS
-- (default 30) on every run, after it deletes accounts.

create index if not exists account_deletion_operations_created_at_idx
  on public.account_deletion_operations (created_at);

grant delete on table public.account_deletion_operations to service_role;
