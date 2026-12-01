# True Free Will Society operations setup

The website now has a production-oriented backend scaffold for card and Bitcoin donations, one-use poll invitations, anonymous vote storage, aggregate results, and consent-based email communications. It is not live until the services below are provisioned and configured. No credentials have been placed in the website files.

## Services

- **Supabase:** Postgres database, authentication, and Edge Functions. Supabase keeps privileged keys in server-side secrets and recommends Row Level Security for exposed data. See [Edge Functions security](https://supabase.com/docs/guides/functions/auth) and [database security](https://supabase.com/docs/guides/database/secure-data).
- **Stripe:** hosted USD card checkout. The site records a contribution only after a signed `checkout.session.completed` webhook reports it paid. See [Stripe Checkout](https://docs.stripe.com/payments/existing-customers?platform=web&ui=stripe-hosted).
- **BTCPay Server:** Bitcoin on-chain and Lightning checkout. The BTCPay store must have the Society’s Bitcoin wallet configured; the website never holds wallet private keys. See [BTCPay invoice integration](https://docs.btcpayserver.org/Development/ecommerce-integration-guide/) and [webhook verification](https://docs.btcpayserver.org/Developers/api/examples/).
- **Resend:** transactional invitation email and member updates. See [Resend email API](https://resend.com/features/email-api).

## 1. Create and configure Supabase

1. Create a Supabase project and install the Supabase CLI.
2. From the project root, link the project and apply the migration:

   ```sh
   supabase link --project-ref YOUR_PROJECT_REF
   supabase db push
   ```

3. Deploy the Edge Functions:

   ```sh
   supabase functions deploy
   ```

4. In Supabase Auth, create an administrator account and assign `app_metadata.role` the value `admin`. Only administrators with this server-verified role can issue invites or send member updates. Enable MFA for admin accounts.
5. In [site-config.js](site-config.js), set the Supabase project URL and its publishable (or legacy anon) key. Do not put a secret/service-role key in this file.

The schema keeps invitation email addresses in a restricted table. Vote rows contain only the poll identifier, selected choice, and submission time—no invitation ID, name, email, or user ID. The SQL function consumes each invitation and inserts its vote in one transaction.

## 2. Configure server-side secrets

Set these in Supabase **Project Settings → Edge Functions → Secrets** (or with `supabase secrets set`). Use the deployed website’s exact HTTPS origin for `SITE_ORIGIN`.

```text
SITE_ORIGIN=https://YOUR_PUBLIC_SITE
EMAIL_FROM=True Free Will Society <news@YOUR_VERIFIED_DOMAIN>
EMAIL_REPLY_TO=hello@YOUR_VERIFIED_DOMAIN
RESEND_API_KEY=...
UNSUBSCRIBE_SECRET=<random secret of at least 32 bytes>
STRIPE_SECRET_KEY=...
STRIPE_WEBHOOK_SECRET=...
BTCPAY_URL=https://YOUR_BTCPAY_SERVER
BTCPAY_STORE_ID=...
BTCPAY_API_KEY=...
BTCPAY_WEBHOOK_SECRET=...
```

Supabase supplies its own project URL and server-only key to Edge Functions. Never put Supabase secret keys, Stripe secret keys, Resend API keys, BTCPay API keys, or webhook secrets in `outputs/` or in browser code.

## 3. Enable card donations

1. Set up the Society’s Stripe account and enable the intended payment methods.
2. Add a Stripe webhook pointing to `https://YOUR_PROJECT_REF.supabase.co/functions/v1/stripe-webhook` for `checkout.session.completed`.
3. Copy the endpoint’s signing secret into `STRIPE_WEBHOOK_SECRET`.
4. The site creates one-time USD Checkout sessions from $5 to $5,000. Donor payment details are handled by Stripe; the Society database stores the session ID, settled amount, currency, campaign, and timestamp—not the donor’s name or email.

## 4. Enable Bitcoin and Lightning donations

1. Set up a BTCPay Server store and configure its Bitcoin wallet. Enable only **BTC on-chain** and **BTC Lightning** payment methods for this program.
2. Create a store-scoped API key with only `btcpay.store.cancreateinvoice` permission.
3. Register a BTCPay webhook at `https://YOUR_PROJECT_REF.supabase.co/functions/v1/btcpay-webhook` for `InvoiceProcessing`, `InvoiceSettled`, `InvoiceExpired`, and `InvoiceInvalid`. Set its secret in `BTCPAY_WEBHOOK_SECRET`.
4. Put the BTCPay URL, store ID, API key, and webhook secret into server-side secrets.

Checkout invoices are denominated in USD and paid in Bitcoin or Lightning through BTCPay. Only settled invoices contribute to the public aggregate. No direct wallet address or private key appears in the site. BTCPay’s webhook signature is verified before invoice status is changed.

The live contribution total reports settled invoice amounts in USD. The BTC quantities shown in the visual dashboard remain clearly labeled sample values; they are not a wallet balance or a live exchange-rate valuation.

## 5. Enable invitations and email updates

1. Verify the Society sending domain in Resend and set `EMAIL_FROM` and `RESEND_API_KEY`.
2. Open `admin.html`, sign in with the Supabase administrator account, and issue invitations. The application generates random single-use codes, stores only SHA-256 hashes, and expires codes after 14 days. Reissuing an unused invitation rotates the code; already-used invitations cannot be reissued for that poll.
3. The optional communications consent checkbox should be selected only for recipients who separately opted in to ongoing updates. Updates go individually to opted-in recipients who have not unsubscribed. Each email contains an unsubscribe link.
4. Invitations and updates are sent only after an administrator explicitly clicks the corresponding action. The email service must be configured before these actions can succeed.
5. Invitation codes contain 256 bits of random data. Before opening the endpoint broadly, configure request throttling at the hosting/API gateway; CORS is not an access-control mechanism.

## 6. Enable website email signup (Resend)

The homepage form uses double opt-in. A visitor submits an address, receives a confirmation link by email, and becomes an active subscriber only after confirming within 48 hours. Unsubscribing marks the address inactive; a later signup requires a fresh confirmation.

### 6a. Resend account and sending domain

1. Create the Society's Resend account and add the sending domain (for example `truefreewillsociety.org`) under **Domains → Add domain**. Resend shows DNS records (SPF `MX`/`TXT`, DKIM `TXT`). Add them at the domain's DNS provider and wait for **Verified**. Use a subdomain such as `news.` if the root domain already sends mail elsewhere.
2. Send yourself a test from the Resend dashboard to confirm delivery. Until the domain is verified, Resend only delivers to the account owner's own address.
3. Create an API key with **Sending access** only (**API Keys → Create API key**). A full-access key is not needed and must not be used.

### 6b. Supabase secrets

```sh
npx supabase link --project-ref rqwibzthjjlpqorauswt
npx supabase secrets set \
  RESEND_API_KEY=re_... \
  EMAIL_FROM="True Free Will Society <news@YOUR_VERIFIED_DOMAIN>" \
  EMAIL_REPLY_TO=hello@YOUR_VERIFIED_DOMAIN \
  SITE_ORIGIN=https://YOUR_PUBLIC_SITE \
  UNSUBSCRIBE_SECRET=<random secret of at least 32 bytes>
```

- `SITE_ORIGIN` must be the deployed site's exact HTTPS origin (no trailing slash). It is also the CORS origin for every browser call, so a mismatch shows up in the browser as a blocked request. To allow the Vercel preview and production domains at once, give a comma-separated list: `SITE_ORIGIN=https://www.example.org,https://example.vercel.app`. Confirmation and unsubscribe links always use the first origin.
- `UNSUBSCRIBE_SECRET` signs unsubscribe links. Generate one with `openssl rand -hex 32` and keep it stable: changing it invalidates links already sent.
- Never put the Resend key in `site-config.js` or any page in `outputs/`; only Edge Functions read it.

### 6c. Deploy

```sh
npx supabase db push          # creates email_subscribers and the other tables (first run only)
npx supabase functions deploy subscribe
npx supabase functions deploy confirm-subscription
npx supabase functions deploy issue-invitations
npx supabase functions deploy send-communications
```

`supabase/config.toml` already marks `subscribe`, `confirm-subscription` and `unsubscribe` as `verify_jwt = false`, because visitors are not signed in.

### 6d. Test the flow end to end

1. On the deployed homepage, submit an address you can open. Expect "Check your inbox for a confirmation link." within a few seconds and a Resend entry under **Emails** marked *Delivered*.
2. Open the link. `confirm-subscription.html` shows "Your email is confirmed…" and the welcome email arrives with an unsubscribe link.
3. Click unsubscribe; `unsubscribe.html` marks the address `unsubscribed`, and the next member update skips it.
4. Ask for a fresh confirmation on the same address within 10 minutes: the form answers the same generic message and sends nothing (the per-address resend window). A *pending* signup older than 10 minutes, or an *unsubscribed* one, gets a new confirmation link.
5. In `admin.html`, send a short test member update; it goes to confirmed subscribers only, one message per recipient, and the response reports `sent`/`failed` with the provider's reason for the first failures.

Emails sent: signup confirmation, welcome note after confirming, poll invitations, and member updates. Every non-transactional email carries an unsubscribe link; the confirmation itself is transactional and carries none.

### 6e. Troubleshooting

| Symptom | Cause | Fix |
| --- | --- | --- |
| Form says "Email signup is not configured yet" (HTTP 503) | `RESEND_API_KEY`, `EMAIL_FROM` or `SITE_ORIGIN` missing in Supabase secrets | Set the secrets in 6b and redeploy nothing — functions read secrets at run time |
| "We could not send a confirmation email" (HTTP 502) | Resend rejected the message: domain not verified, key lacks sending access, or invalid `EMAIL_FROM` | Check the function logs (`npx supabase functions logs subscribe`) for the Resend status and message |
| Browser shows a CORS error | `SITE_ORIGIN` does not match the page's origin exactly (scheme, `www.`, trailing slash) | Correct `SITE_ORIGIN`, or list several origins separated by commas |
| Link opens "This confirmation link is incomplete or expired" | Older than 48 hours, already used, or `#token=` dropped by a link shortener | Request a new signup |
| Unsubscribe says "Invalid unsubscribe link" | `UNSUBSCRIBE_SECRET` was changed after the email was sent | Restore the previous secret, or unsubscribe the address in the Supabase table |

## 7. Publish poll results

The public results endpoint returns aggregate counts only after the poll is closed (or `results_public` is enabled). Set the poll’s close time in the Supabase database after the voting window is decided. Until then, the voter dashboard retains its clearly labeled sample display.

## Files

- Public pages and admin UI are in `outputs/`.
- Database migration and Edge Functions are in `supabase/`.
- [site-config.js](site-config.js) contains only public browser configuration placeholders.
