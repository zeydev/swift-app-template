// RevenueCat webhook -> public.user_entitlements (entitlement id "premium").
//
// Webhooks arrive out of order and are retried, so the event body is only a trigger.
// For each affected user: reserve a snapshot order from the database sequence, then read
// the subscriber's current state from RevenueCat, then write. The write applies only if
// its order is newer than the stored one, so the latest read always wins.
//
// Returns 503 on any failure so RevenueCat retries (5 retries over about 155 minutes).
// ponytail: no durable queue; add one if outages can outlast RevenueCat's retry window.
import 'jsr:@supabase/functions-js/edge-runtime.d.ts';
import { createClient } from 'npm:@supabase/supabase-js@2';
import { json, secretMatches, UUID_PATTERN } from '../_shared/http.ts';

const ENTITLEMENT_ID = 'premium';
const MAX_BODY_BYTES = 64 * 1024;
const MAX_USERS_PER_EVENT = 20;
const env = (name: string) => Deno.env.get(name);

Deno.serve(async (request) => {
  // RevenueCat sends the configured Authorization header value verbatim.
  const secret = env('REVENUECAT_WEBHOOK_SECRET');
  const header = request.headers.get('Authorization');
  if (!secretMatches(header, secret) && !secretMatches(header, secret ? `Bearer ${secret}` : undefined)) {
    return json(401, { error: 'unauthorized' });
  }
  if (request.method !== 'POST') return json(405, { error: 'method not allowed' });

  const text = await request.text().catch(() => null);
  if (text === null || new TextEncoder().encode(text).length > MAX_BODY_BYTES) {
    return json(413, { error: 'payload too large' });
  }
  let event: Record<string, unknown>;
  try {
    const parsed = JSON.parse(text) as { event?: unknown };
    if (typeof parsed?.event !== 'object' || parsed.event === null) throw new Error();
    event = parsed.event as Record<string, unknown>;
  } catch {
    return json(400, { error: 'invalid payload' });
  }

  const eventId = event.id;
  const eventTimestampMs = event.event_timestamp_ms;
  if (typeof eventId !== 'string' || !eventId || eventId.length > 128
    || typeof eventTimestampMs !== 'number' || !Number.isSafeInteger(eventTimestampMs) || eventTimestampMs < 0) {
    return json(400, { error: 'invalid event' });
  }
  // Sandbox purchases never write production entitlement state.
  if (event.environment === 'SANDBOX') return json(200, { status: 'ignored', reason: 'sandbox' });

  // TRANSFER moves purchases between app user ids; reconcile both sides.
  const candidates = event.type === 'TRANSFER'
    ? [...asStrings(event.transferred_from), ...asStrings(event.transferred_to)]
    : [event.app_user_id];
  // Anonymous RevenueCat ids ($RCAnonymousID:...) are not Supabase users; ignore them.
  const userIds = [...new Set(candidates
    .filter((id): id is string => typeof id === 'string' && UUID_PATTERN.test(id))
    .map((id) => id.toLowerCase()))];
  if (userIds.length === 0) return json(200, { status: 'ignored', reason: 'no_uuid_user' });
  if (userIds.length > MAX_USERS_PER_EVENT) return json(400, { error: 'too many users' });

  const url = env('SUPABASE_URL');
  const serviceRoleKey = env('SUPABASE_SERVICE_ROLE_KEY');
  const apiKey = env('REVENUECAT_SECRET_API_KEY');
  if (!url || !serviceRoleKey || !apiKey) return json(503, { error: 'not configured' });
  const admin = createClient(url, serviceRoleKey, { auth: { autoRefreshToken: false, persistSession: false } });

  let applied = false;
  try {
    for (const userId of userIds) {
      // Reserve the order before reading, so a read that started later always outranks this one.
      const { data: order, error: orderError } = await admin.rpc('reserve_revenuecat_snapshot_order');
      if (orderError || typeof order !== 'number' || !Number.isSafeInteger(order) || order <= 0) {
        throw new Error('order');
      }
      const snapshot = await readEntitlement(apiKey, userId);
      const { data, error } = await admin.rpc('record_revenuecat_entitlement_snapshot', {
        p_user_id: userId,
        p_is_active: snapshot.isActive,
        // Inactive snapshots have no expiry; use the event time rather than inventing one.
        p_expires_at: new Date(snapshot.expiresAtMs ?? eventTimestampMs).toISOString(),
        p_event_timestamp_ms: eventTimestampMs,
        p_event_id: eventId,
        p_snapshot_order: order,
      });
      // A foreign key error means the user was deleted; nothing to grant.
      if (error?.code === '23503') continue;
      if (error || typeof data !== 'boolean') throw new Error('write');
      applied = data || applied;
    }
  } catch {
    console.error('[revenuecat-webhook] reconciliation failed');
    return json(503, { error: 'webhook unavailable' });
  }
  return json(200, { status: applied ? 'applied' : 'stale' });
});

function asStrings(value: unknown): unknown[] {
  return Array.isArray(value) ? value : [];
}

// Lifetime purchases have no expiry; store a far-future one so expires_at stays authoritative.
const LIFETIME_EXPIRY_MS = Date.UTC(9999, 0, 1);

/**
 * Current production state of the "premium" entitlement from RevenueCat REST v1.
 * VERIFY: GET /v1/subscribers/{app_user_id} shape (subscriber.entitlements[id].expires_date,
 * grace_period_expires_date, product_identifier; subscriber.subscriptions[product].is_sandbox).
 * Note: GET creates the subscriber if it does not exist, which is harmless for a UUID we already saw.
 */
async function readEntitlement(apiKey: string, userId: string): Promise<{ isActive: boolean; expiresAtMs: number | null }> {
  const response = await fetch(`https://api.revenuecat.com/v1/subscribers/${encodeURIComponent(userId)}`, {
    headers: { Authorization: `Bearer ${apiKey}`, Accept: 'application/json' },
    redirect: 'error',
    signal: AbortSignal.timeout(5_000),
  });
  if (response.status !== 200) throw new Error('revenuecat');
  const body = await response.json() as {
    subscriber?: {
      entitlements?: Record<string, { expires_date?: string | null; grace_period_expires_date?: string | null; product_identifier?: string }>;
      subscriptions?: Record<string, { is_sandbox?: boolean }>;
    };
  };
  if (!body?.subscriber) throw new Error('revenuecat');
  const entitlement = body.subscriber.entitlements?.[ENTITLEMENT_ID];
  if (!entitlement) return { isActive: false, expiresAtMs: null };
  const product = entitlement.product_identifier ? body.subscriber.subscriptions?.[entitlement.product_identifier] : undefined;
  if (product?.is_sandbox === true) return { isActive: false, expiresAtMs: null };

  if (entitlement.expires_date == null) return { isActive: true, expiresAtMs: LIFETIME_EXPIRY_MS };
  const expiries = [entitlement.expires_date, entitlement.grace_period_expires_date]
    .map((value) => (value ? Date.parse(value) : NaN))
    .filter(Number.isFinite);
  if (expiries.length === 0) throw new Error('revenuecat');
  const expiresAtMs = Math.max(...expiries);
  return expiresAtMs > Date.now() ? { isActive: true, expiresAtMs } : { isActive: false, expiresAtMs };
}
