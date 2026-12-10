# Site sweep — unfinished and placeholder content
**True Free Will Society · https://freedom-of-free-will.vercel.app · swept 10 December 2026**

All 10 pages checked: index, poll, voter-dashboard, fundraising, programs, policies,
order-of-free-will, retro-arcade, confirm-subscription, unsubscribe.

## Fixed during the sweep

| # | Page | What was wrong | Status |
|---|------|----------------|--------|
| 1 | retro-arcade.html | The Pixel Pairs game had a broken `if/else` (no braces around the `else`), so the whole arcade script failed to parse — **none of the five games opened**. Fixed and checked in a browser: Pixel Pairs opens with 16 tiles, no console errors. | Fixed, live (commit 10b9bf7) |

## Still unfinished — needs a decision or an account

| # | Page | What | Why it matters |
|---|------|------|----------------|
| 2 | index.html (Your next step) | "Email signups are paused while the Society finishes setting up its mailing service." | The mailing service is connected in the backend, but its Resend sender/domain is not verified: a test signup returns HTTP 502 "could not send a confirmation email". There is also **no signup form on the site** — the sentence refers to nothing visitors can use. Either verify the domain and add the form, or reword the line. |
| 3 | voter-dashboard.html (About these results) | Text still reads "In a live service, results should update… Keep an auditable count and publish the close date…" — planning notes, not visitor copy. | It describes the site as not built yet. Should be replaced with plain wording about how results are counted. |
| 4 | programs.html (Communications program) | A draft-composer form (audience, subject, message) with buttons that only jump to other pages; nothing sends or saves. | Reads like a working tool but does nothing. Either wire it to the email service or label it as a preview. |
| 5 | programs.html (top of page) | Nothing at all wrong found — figures now all come from the live backend. Listed here only so the count is complete. | — |
| 6 | index.html (Gatherings) | The three gatherings are described as "Monthly", "Seasonal" and "Ongoing" with no dates, times or places; "See all gatherings" and every arrow just jump to the join section. | Visitors cannot tell when anything actually happens. Needs real dates or an events source (e.g. Google Calendar). |
| 7 | operations-setup.md (in the repo, not the site) | Still has `YOUR_PROJECT_REF`, `YOUR_PUBLIC_SITE`, `YOUR_VERIFIED_DOMAIN`, `YOUR_BTCPAY_SERVER` placeholders, and says the dashboard "retains its clearly labeled sample display" — that sample display has since been removed. | Only affects whoever sets the backend up, but it is out of date. |

## Checked and clean

- No sample/illustrative figures left on any page (poll tracker and Bitcoin treasury on the programs page now read the live records).
- Every internal link and in-page anchor resolves; all 10 pages return HTTP 200.
- All page scripts parse (the arcade was the only broken one).
- The poll, voter overview and fundraising pages read real data and show honest empty states ("No votes yet", "—") until responses and payments exist.

## Live backend figures at the time of the sweep

- Votes recorded: 0 · Settled card donations: $0.00 · Settled Bitcoin: $0.00 (both payment methods report as configured).
