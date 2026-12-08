# Referral pattern

The template ships the surface, not a reward economy.

`SettingsScreen` has a share row when `APP_STORE_URL` is set: a `ShareLink` that sends the App Store link with a short message. That is the honest level a template can support without guessing what an app rewards, who pays for it, and how a fake invite is prevented.

A referral program is not a button. It is attribution plus a ledger. Do not show "invite a friend and get X" in the app until the backend can confirm both halves, or the app promises something it cannot pay.

## What a real referral needs

1. An invite identity. A stable code derived from the signed-in user, not a random string stored only on the device.
2. A link that survives install. The App Store strips query strings, so use Universal Links or a vendor (Branch, AppsFlyer, Adjust) that resolves the click after install.
3. A server record of the redeem. The server, not the app, decides whether the code is valid, unused, and belongs to a different account.
4. A reward rule that is idempotent. Retrying the same redeem must not pay twice.
5. A visible state. "Invite sent", "Friend joined", "Reward applied" are different, and only the server can say which is true.

## Minimal backend shape

```sql
create table public.referral_codes (
  user_id uuid primary key references auth.users on delete cascade,
  code text not null unique,
  created_at timestamptz not null default now()
);

create table public.referral_redemptions (
  id uuid primary key default gen_random_uuid(),
  code text not null references public.referral_codes (code),
  invited_user_id uuid not null unique references auth.users on delete cascade,
  inviter_user_id uuid not null references auth.users on delete cascade,
  status text not null default 'pending' check (status in ('pending', 'qualified', 'paid', 'rejected')),
  created_at timestamptz not null default now(),
  paid_at timestamptz,
  constraint no_self_referral check (invited_user_id <> inviter_user_id)
);
```

Rules:

- RLS: a user reads their own code and their own redemptions, and nothing else. Writes go through a `security definer` RPC, never a direct insert.
- `invited_user_id` is unique, so one install can redeem once. The code lookup and insert run in one transaction.
- The reward moves from `pending` to `qualified` on a server event the app cannot fake, for example the first subscription webhook, not on a tap in the app.
- Pay the reward from a server job with an idempotency key. Never let the client grant premium or credit.

## Client side

- Show the code and a share link only after `AccountService.userId` exists.
- On first launch after install, read the deferred link once and call the redeem RPC. A failure must not block onboarding.
- Put the invite entry point in Settings and, if it matters to activation, once in onboarding. Do not repeat it on every screen.
- Deep link shape: `<scheme>://invite?code=ABC123`. Add the host to `Router` next to `library` and `paywall`.

## Measure

`referral_link_shared`, `referral_link_opened`, `referral_redeem_started`, `referral_redeem_result` (`pending`, `rejected`, `error`), and the server-side qualification event. Never send the code or the invited user id to analytics; send a boolean result.

## What this template does not include

- A Universal Links file, an AASA host, or a vendor SDK.
- A reward rule, because the right one depends on the product and the margin.
- A referral table in the shipped migrations, because an unused table with a reward column invites a half-built feature.
