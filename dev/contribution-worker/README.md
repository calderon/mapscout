# MapScout contribution Worker

Receives what the contribution page (`docs/contribute/`, published at
https://calderon.github.io/mapscout/contribute/) sends and keeps it in this
repository: one file per submission on the `contributions` branch, under
`contributions/<year>/<month>/<day>-<random ID>.txt`. The weekly PR (#176)
brings them into the data generator.

Everything is on free plans: a Cloudflare Worker, Cloudflare Turnstile
against spam, and GitHub.

## What it checks

- The page's Turnstile check (`TURNSTILE_SECRET`); the player's IP address
  is never passed on.
- The text, with the page's own reader (`docs/contribute/decode.js`): marks,
  format version, cut or damaged parts, nothing to send.
- Size: at most `MAX_BYTES` (450,000).
- Submissions per minute, everyone together (`[[ratelimits]]` in
  `wrangler.toml`, 30 a minute): no IP address is kept.
- Only the contribution page may send (`ALLOWED_ORIGINS`).

What is kept is only the marked parts of the text, in a file named by the
day: no IP address, no time of day, nothing about who sent it.

Answers: `{ "ok": true }`, or `{ "ok": false, "error": "turnstile" | "invalid"
| "long" | "busy" | "server" }`.

## Setting it up from scratch

1. **Cloudflare account** (free): https://dash.cloudflare.com/sign-up.
2. **Turnstile**: in the Cloudflare dashboard, *Turnstile* → *Add widget*.
   Name it "MapScout contributions", hostnames `calderon.github.io` and
   `localhost`, mode *Managed*. It gives a **site key** (public) and a
   **secret key**.
3. **Cloudflare API token**: *My Profile* → *API Tokens* → *Create Token* →
   template *Edit Cloudflare Workers*, for this account. Note the **account
   ID** too (on the account's home page, or *Workers & Pages*, right side).
4. **GitHub token for the Worker**: GitHub → *Settings* → *Developer
   settings* → *Fine-grained tokens* → *Generate new token*. Repository
   access: only `calderon/mapscout`; permissions: *Contents: Read and
   write*, nothing else. Expiry: the longest it allows (write the date down:
   it must be renewed then, step 5 again).
5. **Repository secrets** (GitHub → this repository → *Settings* →
   *Secrets and variables* → *Actions*):
   `CLOUDFLARE_API_TOKEN`, `CLOUDFLARE_ACCOUNT_ID`, `TURNSTILE_SECRET` (the
   Turnstile secret key) and `CONTRIBUTIONS_TOKEN` (the GitHub token).
6. **The `contributions` branch**, empty, once:
   ```
   git switch --orphan contributions
   git commit --allow-empty -m "chore: start the contributions branch"
   git push origin contributions
   git switch main
   ```
7. **Deploy**: Actions → *Contribution Worker* → *Run workflow* (it also runs
   when the Worker changes on `main`). Its log shows the Worker's address,
   `https://mapscout-contributions.<your subdomain>.workers.dev`.
8. **The page**: in `docs/contribute/config.js` set `WORKER_URL` to that
   address and `TURNSTILE_SITE_KEY` to the Turnstile site key; the «Send»
   button turns on once it's on `main`.

## Tests

`npm run test:page` (Node; also in CI) runs the page's and the Worker's
tests, with Turnstile and GitHub faked (`spec/worker/`).
