// Deletes the caller's own account.
//
// POST, Authorization: Bearer <user JWT>
// Body:     {"operationId": "<uuid>", "appleAuthorizationCode": "<optional>"}
// Response: {"outcome": "deleted" | "not_deleted" | "unknown", "message"?: string}
//
// deleted     = the auth user is confirmed gone.
// not_deleted = the auth user is confirmed to still exist.
// unknown     = a destructive step may have happened; the client keeps local data and retries
//               with the same operationId, which re-derives the outcome from whether the user exists.
//
// Order: PostHog person purge (if configured), Apple token revocation (best effort, never
// blocks), then auth.admin.deleteUser, then storage under <userId>/ in the buckets named by
// DELETION_BUCKETS (best effort, after the account is gone). All app tables cascade from
// auth.users.
//
// The gateway verifies the JWT (verify_jwt = true in config.toml). getUser() is still the
// first check because it also proves the account exists. A retry after a successful delete
// fails getUser, so the replay path decodes the same gateway-verified token and requires a
// fresh `exp` plus an operation id already recorded for that account.
import 'jsr:@supabase/functions-js/edge-runtime.d.ts';
import { createClient, type SupabaseClient } from 'npm:@supabase/supabase-js@2';
import { json, UUID_PATTERN } from '../_shared/http.ts';

type Outcome = 'deleted' | 'not_deleted' | 'unknown';
const HTTP_TIMEOUT_MS = 15_000;
const env = (name: string) => Deno.env.get(name);

function reply(outcome: Outcome, message?: string, status = 200): Response {
  return json(status, message ? { outcome, message } : { outcome });
}

Deno.serve(async (request) => {
  if (request.method !== 'POST') return json(405, { error: 'method not allowed' });

  const url = env('SUPABASE_URL');
  // VERIFY: projects on the new API keys may expose SUPABASE_SECRET_KEYS instead.
  const serviceRoleKey = env('SUPABASE_SERVICE_ROLE_KEY');
  if (!url || !serviceRoleKey) return reply('not_deleted', 'server not configured', 500);
  const admin = createClient(url, serviceRoleKey, { auth: { autoRefreshToken: false, persistSession: false } });

  // Authenticate before trusting anything else. A replayed deletion can only use
  // the decoded sub when the requested operation id belongs to that same account.
  const body = await request.json().catch(() => null) as
    { operationId?: unknown; appleAuthorizationCode?: unknown } | null;
  const operationId = typeof body?.operationId === 'string' && UUID_PATTERN.test(body.operationId)
    ? body.operationId.toLowerCase()
    : null;

  const callerId = await authenticatedCaller(admin, request.headers.get('Authorization'), operationId);
  if (!callerId) return reply('not_deleted', 'missing or invalid session', 401);
  if (!operationId) return reply('not_deleted', 'operationId must be a UUID', 400);

  // Idempotency: a stored outcome for this operation wins.
  const { data: previous, error: previousError } = await admin
    .from('account_deletion_operations')
    .select('user_id, outcome, message')
    .eq('operation_id', operationId)
    .maybeSingle();
  if (previousError) return reply('unknown', 'could not read operation state', 503);
  if (previous) {
    if (previous.user_id !== callerId) return reply('not_deleted', 'operation belongs to another account', 409);
    return reply(previous.outcome as Outcome, previous.message ?? undefined);
  }

  const record = async (outcome: 'deleted' | 'not_deleted', message?: string, status = 200) => {
    const { error } = await admin.from('account_deletion_operations').upsert(
      { operation_id: operationId, user_id: callerId, outcome, message: message ?? null },
      { onConflict: 'operation_id', ignoreDuplicates: true },
    );
    // ponytail: a failed record only loses replay; a retry re-derives deleted from the missing user.
    if (error) console.error('[delete-account] could not record outcome');
    return reply(outcome, message, status);
  };

  let deleteAttempted = false;
  try {
    const { data: userData, error: userError } = await admin.auth.admin.getUserById(callerId);
    if (userError || !userData?.user) {
      // A 404 proves the user is gone (an earlier attempt finished). Anything else proves nothing.
      // VERIFY: AuthApiError exposes `status` in supabase-js v2.
      if ((userError as { status?: number } | null)?.status === 404 || (!userError && !userData?.user)) {
        return await record('deleted');
      }
      return reply('unknown', 'could not read account', 503);
    }
    const user = userData.user;

    // Analytics must never block a deletion the user is entitled to. Log and continue.
    const posthogFailure = await purgePostHogPerson(user.id);
    if (posthogFailure) console.error('[delete-account] analytics purge skipped:', posthogFailure);

    // Best effort. Apple allows deletion when revocation cannot run.
    const appleStage = await revokeApple(user.identities ?? [], body?.appleAuthorizationCode);
    if (appleStage) console.error('[delete-account] Apple revocation skipped at', appleStage);

    deleteAttempted = true;
    const { error: deleteError } = await admin.auth.admin.deleteUser(user.id);
    // An error reply does not prove the delete did not happen, so it is not recorded.
    if (deleteError) return reply('unknown', 'deletion could not be confirmed', 500);
    // The account is gone, so files left in storage would outlive it. Best effort:
    // deletion is already complete and must not be reported as failed.
    const storageFailure = await purgeStorage(admin, user.id);
    if (storageFailure) console.error('[delete-account] storage purge skipped:', storageFailure);
    return await record('deleted');
  } catch {
    return deleteAttempted
      ? reply('unknown', 'deletion could not be confirmed', 500)
      : await record('not_deleted', 'unexpected error', 500);
  }
});

/**
 * Resolves the caller from the bearer token against this project.
 *
 * The gateway verifies the signature (verify_jwt = true). `getUser` is still the
 * first check because it also proves the account exists. The decoded-payload
 * fallback exists only for a retry after the account is already deleted, when
 * `getUser` can no longer resolve it: the token must not be expired, and the sub
 * is accepted only when the requested operation id is already recorded for that
 * account. That path returns a stored outcome without changing anything. Never
 * move a destructive step onto the fallback path.
 */
async function authenticatedCaller(
  admin: SupabaseClient, authorization: string | null, operationId: string | null,
): Promise<string | null> {
  const token = authorization?.startsWith('Bearer ') ? authorization.slice(7) : '';
  if (!token) return null;
  const { data, error } = await admin.auth.getUser(token);
  if (!error && data?.user?.id) return data.user.id.toLowerCase();
  const payload = decodeJwtPayload(token);
  const sub = payload?.sub;
  if (typeof sub !== 'string' || !UUID_PATTERN.test(sub) || !operationId) return null;
  // The gateway checked the signature. This rejects a replayed expired token, which
  // getUser would have rejected if the account still existed.
  const exp = payload?.exp;
  if (typeof exp !== 'number' || exp * 1000 <= Date.now()) return null;
  const { data: prior } = await admin
    .from('account_deletion_operations')
    .select('user_id')
    .eq('user_id', sub.toLowerCase())
    .eq('operation_id', operationId)
    .maybeSingle();
  return prior ? sub.toLowerCase() : null;
}

// ---------- PostHog ----------

/** Returns null on success or when PostHog is not configured, else a failure message. */
async function purgePostHogPerson(userId: string): Promise<string | null> {
  const apiKey = env('POSTHOG_PERSONAL_API_KEY');
  const projectId = env('POSTHOG_PROJECT_ID');
  if (!apiKey) return null;
  if (!projectId || !/^\d+$/.test(projectId)) return 'analytics not configured';
  // Private API host, not the ingestion host: https://us.posthog.com or https://eu.posthog.com.
  const host = (env('POSTHOG_HOST') ?? 'https://us.posthog.com').replace(/\/+$/, '');

  // Only the account's own id. A client-written mapping would let any signed-in
  // user aim this service-role purge at another person's distinct id.
  const distinctIds = [userId];

  try {
    const response = await fetch(`${host}/api/projects/${projectId}/persons/bulk_delete/`, {
      method: 'POST',
      headers: { Authorization: `Bearer ${apiKey}`, 'Content-Type': 'application/json' },
      signal: AbortSignal.timeout(HTTP_TIMEOUT_MS),
      body: JSON.stringify({ distinct_ids: distinctIds, delete_events: true, delete_recordings: true }),
    });
    if (!response.ok) return 'analytics deletion failed';
    // VERIFY: bulk_delete reports per-person failures in deletion_errors.
    const result = await response.json().catch(() => null) as { deletion_errors?: unknown } | null;
    if (!result || (Array.isArray(result.deletion_errors) && result.deletion_errors.length > 0)) {
      return 'analytics deletion failed';
    }
    return null;
  } catch {
    return 'analytics deletion failed';
  }
}

// ---------- Storage ----------
// Storage objects have no foreign key to auth.users, so deleting the account does
// not remove them. DELETION_BUCKETS lists the buckets to purge, and every object
// must live under "<userId>/". Unset means the app has no storage, which is the
// template default.

/** Returns null on success or when no bucket is configured, else a failure message. */
async function purgeStorage(admin: SupabaseClient, userId: string): Promise<string | null> {
  const buckets = (env('DELETION_BUCKETS') ?? '')
    .split(',')
    .map((name) => name.trim())
    .filter(Boolean);
  for (const bucket of buckets) {
    const failure = await purgeBucket(admin, bucket, userId.toLowerCase());
    if (failure) return `${bucket}: ${failure}`;
  }
  return null;
}

async function purgeBucket(
  admin: SupabaseClient, bucket: string, prefix: string,
): Promise<string | null> {
  try {
    // Remove in passes: a large account can exceed one list page, and removing
    // objects is not transactional.
    for (let pass = 0; pass < 20; pass += 1) {
      const paths = await storagePaths(admin, bucket, prefix);
      if (paths.length === 0) return null;
      const { error } = await admin.storage.from(bucket).remove(paths);
      if (error) return 'remove failed';
    }
    return 'too many objects';
  } catch {
    return 'list failed';
  }
}

/** Every object path under `prefix`. Supabase lists a folder as an entry with a null id. */
async function storagePaths(
  admin: SupabaseClient, bucket: string, prefix: string,
): Promise<string[]> {
  const found: string[] = [];
  const walk = async (path: string, depth: number): Promise<void> => {
    if (depth > 8) return;
    for (let offset = 0; offset < 10_000; offset += 100) {
      const { data, error } = await admin.storage.from(bucket).list(path, { limit: 100, offset });
      if (error) throw new Error(error.message);
      if (!data || data.length === 0) return;
      for (const entry of data) {
        const full = path ? `${path}/${entry.name}` : entry.name;
        if (entry.id) found.push(full);
        else await walk(full, depth + 1);
      }
      if (data.length < 100) return;
    }
  };
  await walk(prefix, 0);
  return found;
}

// ---------- Sign in with Apple revocation ----------
// Apple REST API: client_secret is an ES256 JWT (kid header; iss = team id, aud =
// https://appleid.apple.com, sub = client id). Exchange the one-time authorization code for
// a refresh token, check it belongs to this user's Apple identity, then revoke it.
// Native sign-in has no redirect_uri, so none is sent.

const APPLE_ISSUER = 'https://appleid.apple.com';

/** Returns null when revoked or not applicable, else a short log stage (never a token). */
async function revokeApple(
  identities: ReadonlyArray<{ provider: string; identity_data?: Record<string, unknown> | null }>,
  authorizationCode: unknown,
): Promise<string | null> {
  const apple = identities.find((identity) => identity.provider === 'apple');
  if (!apple) return null;
  if (typeof authorizationCode !== 'string' || !authorizationCode) return 'no_code';

  const teamId = env('APPLE_TEAM_ID');
  const keyId = env('APPLE_KEY_ID');
  const privateKey = env('APPLE_PRIVATE_KEY');
  const clientId = env('APPLE_CLIENT_ID');
  if (!teamId || !keyId || !privateKey || !clientId) return 'config';

  let clientSecret: string;
  try {
    clientSecret = await appleClientSecret({ teamId, keyId, privateKey, clientId });
  } catch {
    return 'config';
  }

  const tokens = await postForm(`${APPLE_ISSUER}/auth/token`, {
    client_id: clientId, client_secret: clientSecret, code: authorizationCode, grant_type: 'authorization_code',
  }) as { id_token?: unknown; refresh_token?: unknown } | null;
  if (typeof tokens?.id_token !== 'string' || typeof tokens.refresh_token !== 'string') return 'exchange';

  // Checked before revoking: the code may belong to a different Apple account.
  // Reading claims without the signature is safe here: the token came straight from Apple over TLS.
  const claims = decodeJwtPayload(tokens.id_token);
  const subject = apple.identity_data?.sub;
  if (!claims || claims.iss !== APPLE_ISSUER || claims.aud !== clientId
    || typeof subject !== 'string' || claims.sub !== subject) return 'subject';

  const revoked = await postForm(`${APPLE_ISSUER}/auth/revoke`, {
    client_id: clientId, client_secret: clientSecret, token: tokens.refresh_token, token_type_hint: 'refresh_token',
  });
  return revoked ? null : 'revoke';
}

/** POSTs a form; resolves to the parsed body (or {}) on 2xx, null otherwise. */
async function postForm(url: string, params: Record<string, string>): Promise<unknown> {
  try {
    const response = await fetch(url, {
      method: 'POST',
      headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
      body: new URLSearchParams(params).toString(),
      signal: AbortSignal.timeout(HTTP_TIMEOUT_MS),
    });
    if (!response.ok) return null;
    return await response.json().catch(() => ({}));
  } catch {
    return null;
  }
}

/** WebCrypto returns raw r||s, which is already the JWS ES256 signature form. */
async function appleClientSecret(c: { teamId: string; keyId: string; privateKey: string; clientId: string }) {
  // Env vars often hold the .p8 PEM with literal \n sequences.
  const base64 = c.privateKey.replace(/\\n/g, '\n').replace(/-----[^-]+-----/g, '').replace(/\s+/g, '');
  const der = Uint8Array.from(atob(base64), (ch) => ch.charCodeAt(0));
  const key = await crypto.subtle.importKey('pkcs8', der, { name: 'ECDSA', namedCurve: 'P-256' }, false, ['sign']);
  const now = Math.floor(Date.now() / 1000);
  const input = [
    b64url(new TextEncoder().encode(JSON.stringify({ alg: 'ES256', kid: c.keyId }))),
    b64url(new TextEncoder().encode(JSON.stringify({ iss: c.teamId, iat: now, exp: now + 300, aud: APPLE_ISSUER, sub: c.clientId }))),
  ].join('.');
  const signature = await crypto.subtle.sign({ name: 'ECDSA', hash: 'SHA-256' }, key, new TextEncoder().encode(input));
  return `${input}.${b64url(new Uint8Array(signature))}`;
}

function decodeJwtPayload(jwt: string): Record<string, unknown> | null {
  const parts = jwt.split('.');
  if (parts.length !== 3) return null;
  try {
    const base64 = parts[1].replace(/-/g, '+').replace(/_/g, '/').padEnd(Math.ceil(parts[1].length / 4) * 4, '=');
    const claims: unknown = JSON.parse(new TextDecoder().decode(Uint8Array.from(atob(base64), (ch) => ch.charCodeAt(0))));
    return typeof claims === 'object' && claims !== null ? claims as Record<string, unknown> : null;
  } catch {
    return null;
  }
}

function b64url(bytes: Uint8Array): string {
  let binary = '';
  for (const byte of bytes) binary += String.fromCharCode(byte);
  return btoa(binary).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
}
