# Resend setup (auth emails)

Supabase's built-in email sender is for testing and has a small hourly limit. Resend sends the confirm and password reset emails through custom SMTP.

## 1. Verify your domain

1. Create an account at https://resend.com.
2. Open Domains, then Add Domain. Use a subdomain such as `mail.example.com` so your main domain's mail setup stays separate.
3. Resend shows DNS records. Add each one at your DNS provider exactly as shown:
   - MX record on `send.<your domain>` (bounce handling)
   - TXT record on `send.<your domain>` with an SPF value (`v=spf1 include:amazonses.com ~all` at the time of writing)
   - TXT record on `resend._domainkey.<your domain>` with the DKIM public key
   - Optional: a DMARC TXT record on `_dmarc.<your domain>`, for example `v=DMARC1; p=none;`
4. Click Verify. DNS can take from minutes to a few hours. Wait for the status Verified.

Copy record names and values from the Resend dashboard, not from this file. Resend may change them.

## 2. Create an API key

1. Open API Keys, then Create API Key.
2. Permission: Sending access. Domain: the domain from step 1.
3. Copy the key (starts with `re_`). Resend shows it once.

## 3. Point Supabase at Resend

In Supabase: Authentication, then Emails (or Settings, then SMTP Settings), turn on Enable custom SMTP.

| Field | Value |
|---|---|
| Sender email | `no-reply@mail.example.com` (must be on the verified domain) |
| Sender name | Your app name |
| Host | `smtp.resend.com` |
| Port | `465` (implicit TLS). Use `587` (STARTTLS) if 465 is blocked. |
| Username | `resend` |
| Password | The `re_` API key |

Save. Then under Authentication, then Rate Limits, raise the email limit to fit your expected sign-ups.

The key lives only in Supabase. It does not go in `Config.xcconfig` or in function secrets.

## 4. Email templates

Under Authentication, then Emails, then Templates, edit:

Confirm signup:

```html
<h2>Confirm your email</h2>
<p>Tap to finish creating your account:</p>
<p><a href="{{ .ConfirmationURL }}">Confirm email</a></p>
```

Reset password:

```html
<h2>Reset your password</h2>
<p>Tap to choose a new password. The link expires soon.</p>
<p><a href="{{ .ConfirmationURL }}">Reset password</a></p>
```

`{{ .ConfirmationURL }}` uses the `redirectTo` the app sends: `myapp://auth/callback` for sign-up and `myapp://reset-password` for reset. Both must be in the Redirect URLs list (`supabase.md` step 3). Some mail apps block custom schemes in links. If users report dead links, host a small https page that forwards to the scheme, or use Universal Links (`apple.md`).

## Verify

1. Sign up in the app with an inbox you control.
2. The email arrives from your sender address, not from Supabase.
3. In Resend, Emails shows the message as Delivered.
4. Tap the link. The app opens on the callback and the user is signed in.
5. Repeat with Forgot password. The app opens the reset screen.
