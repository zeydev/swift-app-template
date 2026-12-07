# {{APP_NAME}} Privacy Policy

**Effective date:** {{EFFECTIVE_DATE}}
**Last updated:** {{EFFECTIVE_DATE}}

{{APP_NAME}} ("we," "us," or "our") is operated by {{COMPANY_LEGAL_NAME}}. This Privacy Policy explains what information the {{APP_NAME}} iOS app (the "App") and the {{WEBSITE}} website collect, how we use it, who we share it with, and the choices you have.

Where the EU or UK General Data Protection Regulation applies, {{COMPANY_LEGAL_NAME}} is the **data controller** for the personal data described below.

Questions or requests: **{{CONTACT_EMAIL}}**

**In short:** we process your email address and, if you use email and password sign-in, the password you give to our authentication provider. We store the content you create in the App so it syncs across your signed-in devices. Our backend provider receives your IP address and request information. App analytics is off until you turn it on, and you can turn it off in Settings. Apple processes purchases, and RevenueCat checks your subscription status. We do not sell your information or use it for third-party ads. You can delete your account in Settings. Section 4 describes what may remain after deletion.

---

## 1. Information We Collect

**Account information.** When you create an account, we collect your email address and an account identifier issued by Supabase Auth. If you sign up with email and password, you give both to Supabase Auth. If you use Sign in with Apple, we receive the email and identifier Apple shares, never your Apple password. Apple may share your name the first time you sign in; if it does, we store it on your profile.

**Using the App before you sign in.** You can use the App before signing in. Your content stays on your device until you sign in. When you sign in, it uploads to our backend and syncs across your signed-in devices.

**Content you create.** Your account stores the items you create in the App and your preferences. [Describe each synced data type in plain words. List optional free-text fields and say they are optional.] When you delete an item, the App keeps a deletion record (the item's identifier and deletion time) so another device cannot restore it. Deletion records are removed when your account is deleted.

**Subscription data.** Premium is an optional auto-renewing subscription. Apple processes purchases and keeps its own purchase records. The App sends your account identifier to RevenueCat to check for an active subscription and load App Store prices. RevenueCat sends subscription events to our backend, and we store your entitlement status, its expiry time, and event identifiers on your account so Premium works on all your devices. RevenueCat's privacy notice describes the device and operating-system information it may receive.

**Analytics data.** App analytics through PostHog is off until you agree to it, and is processed on the basis of your consent. You can turn it off in Settings; turning it off stops collection. Analytics events use your account identifier as the analytics identifier. Events do not include your name, email, or any text you type. The events cover screens viewed and the actions listed in [link or appendix: your event list], plus technical information such as App version, operating-system version, device type, and a session identifier. We do not record your screen or use session replay. We keep analytics events for [RETENTION, for example one year]. When you delete your account, we ask PostHog to delete the analytics person and events linked to your identifier.

**Email.** We send account verification and password reset emails through Resend. Resend receives your email address and the message, which contains a time-limited link.

**Network information.** When the App connects to our backend, Supabase receives your IP address and the request information needed to handle the call, such as user agent and request path. Supabase keeps these logs for the period its documentation describes for our plan.

<!-- OPTIONAL: in-app feedback. Delete if unused. -->
**Feedback.** If you send feedback through the in-app form, we store your message, the time you sent it, and the account that sent it. We read it to answer you and improve the App. It is deleted when your account is deleted.

<!-- OPTIONAL: public feedback board. Delete if unused. -->
**Public feedback board.** The App can open a public feedback board hosted by [VENDOR] at [URL]. We do not send your account details or app content to it. If you post, vote, or comment, [VENDOR] receives that content and may collect your IP address, device and browser information, and cookies. Posts are public. Do not post personal or sensitive information. [VENDOR]'s privacy policy applies to its processing.

<!-- OPTIONAL: push notifications or Live Activities. Delete if unused. -->
**Push and Live Activity data.** If you allow it, the App registers a push token with our backend so we can [send notifications / update a Live Activity on your lock screen]. The stored record includes the token, your account identifier, the push environment, and [list fields]. We delete the record [WHEN].

Local reminders that the App schedules on your device stay on your device and are not sent to us.

**What we do not collect:** precise location, contacts, photos, microphone or camera data, health data, advertising identifiers, or browsing history. [Edit this list so every item is true for your app.]

---

## 2. How We Use Your Information

- Run your account and sync your content across your devices
- Send account verification and password reset emails
- Check your subscription status and unlock Premium
- Understand feature use and fix bugs, only if you turn analytics on
- Answer support and privacy requests sent to {{CONTACT_EMAIL}}
- Comply with legal obligations

We do not use your data for third-party ads, and we do not sell or rent your personal information. {{APP_NAME}} does not make decisions based only on automated processing that have legal or similarly significant effects on you.

---

## 3. Who We Share Data With

| Provider | Purpose | What they receive |
|---|---|---|
| **Supabase** | Authentication, database, backend functions | Email, password for email sign-in, account and content data, entitlement status, feedback, request IP and metadata |
| **Resend** | Account verification and password reset email | Your email address and a time-limited link |
| **Apple** | Sign in with Apple, App Store purchases[, push notifications] | Apple account information you share, purchase records[, push tokens and payloads] |
| **RevenueCat** | Subscription status and App Store prices | Your account identifier, purchase and entitlement information, device and operating-system information |
| **PostHog** | App analytics, only if you opt in | The events and technical information in Section 1, keyed to your account identifier |

Providers that process personal data for us do so under data processing terms and only for the purposes in this Policy. Apple processes the data it receives as an independent company under its own privacy policy.

We may disclose information if the law requires it, or to protect the rights, property, or safety of {{APP_NAME}}, our users, or others. If {{APP_NAME}} is involved in a merger, acquisition, or sale of assets, personal information may transfer to the successor, which must honor this Policy.

---

## 4. Data Retention and Deletion

**Account deletion.** You can delete your account in **Settings, Delete account**. If you signed in with Apple, we also ask Apple to revoke the App's Sign in with Apple authorization; if Apple does not confirm, deletion still completes. When deletion succeeds, we delete your account and its linked records from our active systems, and we ask PostHog to delete your analytics data. If the App cannot confirm whether deletion completed, it keeps your local data and tells you to contact {{CONTACT_EMAIL}} before trying again. Deletion cannot be undone.

**What deletion does not remove.** Deleting your account does not cancel an Apple subscription; cancel it in your Apple Account settings. We do not delete purchase records held by Apple or RevenueCat. You can email us to ask about deleting your RevenueCat record. Copies in provider backups and logs may remain for the periods the providers describe. PostHog processes deletion requests on its own schedule.

**Unverified accounts.** An email account that never confirms its email address may be deleted automatically after [N] days.

**Active accounts.** If you do not delete your account, we keep your data while your account is active.

---

## 5. Your Rights

Depending on where you live, you may have the right to access, correct, export, or delete your personal data, to object to or restrict processing, and to withdraw consent.

- **Delete your account:** Settings, Delete account.
- **Export your data:** [Settings, Export, if your app has it]. You can also email {{CONTACT_EMAIL}} to make an access or portability request. That request is free and does not require a subscription.
- **Other requests:** email {{CONTACT_EMAIL}}. We may ask for information to verify your identity. We will respond within the time the law requires. If we cannot grant a request, we will explain why and how to complain or appeal, unless the law prevents us. We will not discriminate against you for exercising your rights.
- **Withdraw consent:** turn analytics off in Settings, or email us. Withdrawal does not affect processing before it.

Reading this Policy or accepting the Terms is not consent to optional analytics.

**EU and UK users:** you may also lodge a complaint with your local data protection authority (in the UK, the Information Commissioner's Office). Our legal bases are:
- Account, content, sync, email, and subscription data: performance of our contract with you (Art. 6(1)(b)).
- Subscription records: contract and legal obligations (Art. 6(1)(b) and (c)).
- Network logs and security: our legitimate interest in operating and securing the service (Art. 6(1)(f)).
- Feedback: our legitimate interest in answering you and improving the App (Art. 6(1)(f)).
- App analytics: your consent, which you can withdraw in Settings (Art. 6(1)(a)).
- Answering privacy requests and keeping required records: legal obligations (Art. 6(1)(c)).

**California residents:** if the CCPA applies to us, you have the right to know, correct, and delete personal information, and to opt out of its sale or sharing. We do not sell or share personal information as California law defines those terms.

[Add any rights section your jurisdiction requires, such as a local data protection law, a data protection officer, or a breach notification clause.]

---

## 6. Security

We use account-level access rules that limit each account to its own records, and we encrypt data in transit. No system is fully secure, and we cannot guarantee absolute security.

---

## 7. Children's Privacy

{{APP_NAME}} is for people aged {{MIN_AGE}} or older. The App does not ask for your date of birth or verify your age. We do not knowingly collect personal information from anyone under {{MIN_AGE}}. If you believe a child under {{MIN_AGE}} has created an account, contact {{CONTACT_EMAIL}} and we will delete it.

---

## 8. International Data

{{APP_NAME}} is operated from [COUNTRY]. Our Supabase project is hosted in [REGION]. PostHog analytics data is hosted in [US or EU]. Our providers may process information in other countries. Supabase, PostHog, and RevenueCat publish data processing terms that describe safeguards for international transfers, including standard contractual clauses where they apply. Email {{CONTACT_EMAIL}} to ask about the safeguards for a transfer.

---

## 9. Changes to This Policy

We may update this Policy as the App changes. We will update the "Last updated" date. For material changes, we will tell you in the App or by email before they take effect. A notice, or your continued use, does not replace any separate consent the law requires for new processing.

---

## 10. Contact Us

{{COMPANY_LEGAL_NAME}}
**{{CONTACT_EMAIL}}**
