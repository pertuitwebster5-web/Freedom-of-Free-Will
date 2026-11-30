# True Free Will Society operations setup

The website now has a production-oriented backend scaffold for card and Bitcoin donations, one-use poll invitations, anonymous vote storage, aggregate results, and consent-based email communications. It is not live until the services below are provisioned and configured. No credentials have been placed in the website files.

## Services

- **Supabase:** Postgres database, authentication, and Edge Functions. Supabase keeps privileged keys in server-side secrets and recommends Row Level Security for exposed data. See [Edge Functions security](https://supabase.com/docs/guides/functions/auth) and [database security](https://supabase.com/docs/guides/database/secure-data).
- **Stripe:** hosted USD card checkout. The site records a contribution only after a signed `checkout.session.completed` webhook reports it paid. See [Stripe Checkout](https://docs.stripe.com/payments/existing-customers?platform=web&ui=stripe-hosted).
- **BTCPay Server:** Bitcoin on-chain and Lightning checkout. The BTCPay store must have the Society’s Bitcoin wallet configured; the website never holds wallet private keys. See [BTCPay invoice integration](https://docs.btcpayserver.org/Development/ecommerce-integration-guide/) and [webhook verification](https://docs.btcpayserver.org/Developers/api/examples/).
- **Resend:** transactional invitation email and member updates. See [Resend email API](https://resend.com/features/email-api).

## Security controls

- **Function access:** public poll, signup, unsubscribe, donation, summary, and signed-webhook routes are explicitly unauthenticated at the Supabase gateway. Invitation issuing and member mail keep JWT verification enabled and also require a verified Supabase user whose trusted `app_metadata.role` is `admin`. Do not assign that role through user-editable metadata.
- **CORS:** Edge Function responses allow only the configured `SITE_ORIGIN`. Set this to the website’s exact HTTPS origin (scheme and host, no path) before deploying. CORS controls browser access; it is not authentication or abuse protection.
- **Request limits:** JSON endpoints reject oversized bodies, webhook payloads are capped at 1 MiB, and external provider requests time out. Secrets remain server-side. Never deploy a service-role/secret API key in browser files.
- **Database:** all application tables have RLS enabled, no anon/authenticated policies, and explicit revokes; the security migration also revokes default grants for new public tables and sequences. Privileged `SECURITY DEFINER` functions use a restricted search path, schema-qualified table names, and execute grants only for `service_role`. Public results are calculated as aggregates in a database routine; raw vote rows are not returned by the public endpoint.
- **Abuse controls:** the functions use a sliding-window Upstash Redis limiter and fail closed if the limiter is unavailable. Anonymous requests are keyed by SHA-256 of the `cf-connecting-ip` set by Supabase’s edge proxy; admin operations are keyed by verified user ID. Per-IP limits per 60 seconds: vote/validate 30, signup 5, confirmation 20, unsubscribe 10, card/Bitcoin checkout 10, public results/fundraising summary 60. Admin limits: invitation issuance 5 per minute; member email sending 3 per 10 minutes. CORS alone does not stop direct API calls. See [Supabase rate-limiting guidance](https://supabase.com/docs/guides/functions/examples/rate-limiting).
- **Operations:** enable MFA for admin accounts, keep admin membership small, review Supabase Auth and Edge Function logs, rotate provider secrets if exposed, and periodically review RLS, function grants, and database security advisories.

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
6. Set `SITE_ORIGIN` to the deployed site’s exact HTTPS origin in Edge Function secrets before deploying. Browser calls are blocked when this is missing or does not match the site origin.

The schema keeps invitation email addresses in a restricted table. Vote rows contain only the poll identifier, selected choice, and submission time—no invitation ID, name, email, or user ID. The SQL function consumes each invitation and inserts its vote in one transaction.

## 2. Configure server-side secrets

Set these in Supabase **Project Settings → Edge Functions → Secrets** (or with `supabase secrets set`). Use the deployed website’s exact HTTPS origin for `SITE_ORIGIN`.

```text
SITE_ORIGIN=https://freedom-of-free-will.vercel.app
EMAIL_FROM=True Free Will Society <polls@YOUR_VERIFIED_DOMAIN>
RESEND_API_KEY=...
UNSUBSCRIBE_SECRET=<random secret of at least 32 bytes>
STRIPE_SECRET_KEY=...
STRIPE_WEBHOOK_SECRET=...
BTCPAY_URL=https://YOUR_BTCPAY_SERVER
BTCPAY_STORE_ID=...
BTCPAY_API_KEY=...
BTCPAY_WEBHOOK_SECRET=...
UPSTASH_REDIS_REST_URL=https://YOUR_REDIS_INSTANCE.upstash.io
UPSTASH_REDIS_REST_TOKEN=...
```

Supabase supplies its own project URL and server-only key to Edge Functions. Never put Supabase secret keys, Stripe secret keys, Resend API keys, BTCPay API keys, or webhook secrets in `outputs/` or in browser code.

## 3. Enable card donations

1. Set up the Society’s Stripe account and enable the intended payment methods.
2. Add a Stripe webhook pointing to `https://YOUR_PROJECT_REF.supabase.co/functions/v1/stripe-webhook` for `checkout.session.completed`.
3. Copy the endpoint’s signing secret into `STRIPE_WEBHOOK_SECRET`.
4. The site creates one-time USD Checkout sessions from $5 to $5,000. Donor payment details are handled by Stripe; the Society database stores the session ID, settled amount, currency, campaign, and timestamp—not the donor’s name or email.

Checkout sessions are created server-side and the browser is redirected to Stripe’s hosted checkout page. The webhook verifies Stripe’s timestamped signature against the raw request body, accepts any matching `v1` signature, rejects timestamps older than five minutes, and uses the event ID to prevent duplicate recording. A return to the success page is not treated as proof of payment.

## 4. Enable Bitcoin and Lightning donations

1. Set up a BTCPay Server store and configure its Bitcoin wallet. Enable only **BTC on-chain** and **BTC Lightning** payment methods for this program.
2. Create a store-scoped API key with only `btcpay.store.cancreateinvoice` permission.
3. Register a BTCPay webhook at `https://YOUR_PROJECT_REF.supabase.co/functions/v1/btcpay-webhook` for `InvoiceProcessing`, `InvoiceSettled`, `InvoiceExpired`, and `InvoiceInvalid`. Set its secret in `BTCPAY_WEBHOOK_SECRET`.
4. Put the BTCPay URL, store ID, API key, and webhook secret into server-side secrets.

Checkout invoices are denominated in USD and paid in Bitcoin or Lightning through BTCPay. The invoice ID is stored and matched to later webhook events; the browser is redirected only to the checkout URL returned by the configured BTCPay server. Only settled invoices contribute to the public aggregate. No direct wallet address or private key appears in the site. BTCPay’s `BTCPay-Sig` HMAC-SHA256 signature is checked against the exact raw request bytes before the JSON is processed. Delivery IDs are idempotent, unknown invoices can be retried, and delayed non-settlement events cannot downgrade a settled invoice. Reconcile late, partial, or overpaid invoices in BTCPay before counting them as settled.

The live contribution total reports settled invoice amounts in USD. The BTC quantities shown in the visual dashboard remain clearly labeled sample values; they are not a wallet balance or a live exchange-rate valuation.

## 5. Enable invitations and email updates

1. Verify the Society sending domain in Resend and set `EMAIL_FROM` and `RESEND_API_KEY`.
2. Open `admin.html`, sign in with the Supabase administrator account, and issue invitations. The application generates random single-use codes, stores only SHA-256 hashes, and expires codes after 14 days. Reissuing an unused invitation rotates the code; already-used invitations cannot be reissued for that poll.
3. The optional communications consent checkbox should be selected only for recipients who separately opted in to ongoing updates. Updates go individually to opted-in recipients who have not unsubscribed. Each email contains an unsubscribe link.
4. Invitations and updates are sent only after an administrator explicitly clicks the corresponding action. The email service must be configured before these actions can succeed.
5. Invitation codes contain 256 bits of random data. Keep the Upstash credentials configured so the API limiter stays active; CORS is not an access-control mechanism.

## 6. Enable website email signup

The homepage form uses double opt-in. A visitor submits an address, receives a confirmation link, and becomes an active subscriber only after confirming within 48 hours. The database stores pending/active status and a hash of the confirmation token. Unsubscribing marks the address inactive; a later signup requires a fresh confirmation.

The same Resend sender configuration above is used. Deploy the `subscribe` and `confirm-subscription` functions with the rest of the functions. `send-communications` includes confirmed website subscribers and separately opted-in poll invitees, sends each email separately, and provides a one-click unsubscribe page.

## 7. Publish poll results

The public results endpoint returns aggregate counts only after the poll is closed (or `results_public` is enabled). Set the poll’s close time in the Supabase database after the voting window is decided. Until then, the voter dashboard retains its clearly labeled sample display.

## Files

- Public pages and admin UI are in `outputs/`.
- Database migration and Edge Functions are in `supabase/`.
- [site-config.js](site-config.js) contains only public browser configuration placeholders.
