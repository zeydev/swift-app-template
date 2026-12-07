// Deletes email sign-ups that never confirmed, PURGE_AFTER_DAYS (default 7) after sign-up.
//
// POST with header x-cron-secret: <CRON_SECRET>. Body {"dryRun": true} only counts.
// verify_jwt is off because a scheduler has no user JWT; the secret is the gate and
// fails closed when unset.
//
// Kept from the reference app:
// * Only accounts whose sole identity is email are candidates. An account that also has
//   Apple sign-in is never purged.
// * List rows can omit identities, so each candidate is re-read by id, and re-read again
//   right before delete, so a user who confirmed after the listing is kept.
// * Logs counts only, never emails or ids.
import 'jsr:@supabase/functions-js/edge-runtime.d.ts';
import { createClient } from 'npm:@supabase/supabase-js@2';
import { json, secretMatches } from '../_shared/http.ts';

const PAGE_SIZE = 100;
// The admin listing is newest first, so the scan stops as soon as it reaches a
// user inside the window. This ceiling only bounds a pathological project.
const MAX_PAGES = 500;
const BATCH_SIZE = 100;
const env = (name: string) => Deno.env.get(name);

type AuthUser = {
  id: string;
  created_at: string;
  email?: string | null;
  email_confirmed_at?: string | null;
  confirmed_at?: string | null;
  is_anonymous?: boolean | null;
  identities?: ReadonlyArray<{ provider: string }> | null;
};

function isCandidate(user: AuthUser, cutoffMs: number, requireIdentities: boolean): boolean {
  if (user.is_anonymous === true || !user.email) return false;
  // GoTrue omits unset fields, so only a truthy value counts as confirmed.
  if (user.email_confirmed_at || user.confirmed_at) return false;
  if (!(Date.parse(user.created_at) < cutoffMs)) return false;
  if (!requireIdentities) return true;
  // Missing identities keep the account: only a full row proves email is the sole sign-in method.
  const identities = user.identities;
  return !!identities && identities.length === 1 && identities[0].provider === 'email';
}

Deno.serve(async (request) => {
  if (!secretMatches(request.headers.get('x-cron-secret'), env('CRON_SECRET'))) {
    return json(401, { error: 'unauthorized' });
  }
  if (request.method !== 'POST') return json(405, { error: 'method not allowed' });

  const url = env('SUPABASE_URL');
  const serviceRoleKey = env('SUPABASE_SERVICE_ROLE_KEY');
  if (!url || !serviceRoleKey) return json(500, { error: 'not configured' });
  const days = Number(env('PURGE_AFTER_DAYS') ?? '7');
  if (!Number.isFinite(days) || days < 1) return json(500, { error: 'invalid PURGE_AFTER_DAYS' });
  const body = await request.json().catch(() => null) as { dryRun?: unknown } | null;
  const dryRun = body?.dryRun === true;

  const admin = createClient(url, serviceRoleKey, { auth: { autoRefreshToken: false, persistSession: false } });
  const cutoffMs = Date.now() - days * 24 * 60 * 60 * 1000;
  const fullCandidate = async (id: string) => {
    const { data, error } = await admin.auth.admin.getUserById(id);
    if (error || !data.user || !isCandidate(data.user as AuthUser, cutoffMs, true)) return false;
    // Never delete an account that holds a live subscription. An entitlement
    // granted out of band, or a purchase on an identity that never confirmed its
    // email, would otherwise leave the customer paying for nothing.
    const { data: entitled, error: entitlementError } = await admin
      .from('user_entitlements')
      .select('user_id')
      .eq('user_id', id)
      .eq('is_active', true)
      .gt('expires_at', new Date().toISOString())
      .limit(1);
    // Fail closed: if the check cannot run, skip this account rather than guess.
    if (entitlementError) return false;
    return !entitled || entitled.length === 0;
  };

  try {
    // Page the read-only listing first; deleting while paging would shift offsets.
    const batch: string[] = [];
    let scanned = 0;
    let reachedNewer = false;
    for (let page = 1; page <= MAX_PAGES && batch.length < BATCH_SIZE && !reachedNewer; page += 1) {
      const { data, error } = await admin.auth.admin.listUsers({ page, perPage: PAGE_SIZE });
      if (error) throw error;
      scanned += data.users.length;
      for (const user of data.users as AuthUser[]) {
        // Newest first: once a user is inside the window, every later page is too.
        if (!(Date.parse(user.created_at) < cutoffMs)) { reachedNewer = true; continue; }
        if (batch.length < BATCH_SIZE && isCandidate(user, cutoffMs, false) && await fullCandidate(user.id)) {
          batch.push(user.id);
        }
      }
      if (data.users.length < PAGE_SIZE) break;
    }

    const summary = {
      dryRun, scanned, candidates: batch.length, deleted: 0, skipped: 0, failed: 0, operationRowsPruned: 0,
    };
    if (!dryRun) {
      for (const id of batch) {
        try {
          if (!(await fullCandidate(id))) { summary.skipped += 1; continue; }
          const { error } = await admin.auth.admin.deleteUser(id);
          summary[error ? 'failed' : 'deleted'] += 1;
        } catch {
          summary.failed += 1;
        }
      }

      // Operation rows outlive the user, so they need their own expiry.
      const retentionDays = Number(env('DELETION_LOG_RETENTION_DAYS') ?? '30');
      if (Number.isFinite(retentionDays) && retentionDays >= 1) {
        const before = new Date(Date.now() - retentionDays * 86_400_000).toISOString();
        const { count } = await admin
          .from('account_deletion_operations')
          .delete({ count: 'exact' })
          .lt('created_at', before);
        summary.operationRowsPruned = count ?? 0;
      }
    }
    console.log('[purge-unverified-accounts]', JSON.stringify(summary));
    return json(200, summary);
  } catch {
    console.error('[purge-unverified-accounts] run failed');
    return json(500, { error: 'purge failed' });
  }
});
