# Kirikeni Okwèin 2.0 — Production Launch Checklist

## 1. Web Frontend (Already Live & Auto-Deploying)
- **GitHub Repo:** `https://github.com/Dago001/Kirikeni_Okwein_app` (`main` branch)
- **Live Staging URL:** `https://kirikeni-okwein.netlify.app`
- **Custom Domain (`https://okwein.wakirike.org`):**
  1. In Netlify → **Domain management → Add custom domain** → enter `okwein.wakirike.org`.
  2. In your `wakirike.org` DNS settings, add a `CNAME` record:
     - Host: `okwein`
     - Target: `kirikeni-okwein.netlify.app`
  3. In **Firebase Console (`kirikeni-okwein-be866`) → Authentication → Settings → Authorized domains**, ensure both `kirikeni-okwein.netlify.app` and `okwein.wakirike.org` are listed.

## 2. Payments (Paystack & Flutterwave — Demo to Live)
Both gateways are already wired via Netlify Functions (`netlify/functions/paystack-*.mjs` and `flutterwave-*.mjs`).

In **Netlify → Environment variables**:
| Variable | Demo / Test Mode | Live Production |
|---|---|---|
| `PAYSTACK_SECRET_KEY` | `rk_test_...` / `sk_test_...` | `rk_live_...` / `sk_live_...` |
| `FLUTTERWAVE_SECRET_KEY` | `FLWSECK_TEST-...` | `FLWSECK-...` |

After changing environment variables in Netlify, trigger a redeploy so Netlify Functions pick up the updated keys.

## 3. Hosting the Admin CMS & Video Upload Backend (`backend/`)
Deploy `backend/` from GitHub using `backend/Dockerfile` on **Railway**, **Render**, or **Fly.io** (e.g. `https://api.okwein.wakirike.org`):
- **Required Environment Variables:**
  - `PORT=8787`
  - `ADMIN_EMAIL` (your production super-admin email)
  - `ADMIN_PASSWORD` (strong production password)
  - `ADMIN_SESSION_SECRET` (random 32+ char string)
  - `PAYSTACK_SECRET_KEY` (for Paystack webhooks at `/api/billing/webhooks/paystack`)
  - `FLUTTERWAVE_WEBHOOK_HASH` (for Flutterwave webhooks at `/api/billing/webhooks/flutterwave`)
  - `REVENUECAT_WEBHOOK_SECRET` (for Google Play / App Store webhooks at `/api/billing/webhooks/revenuecat`)
- Mount a persistent volume at `/app/backend/data` and `/app/backend/uploads` so uploaded videos, audio, and database records persist across restarts.
- Once hosted, set `--dart-define=CONTENT_API_URL=https://api.okwein.wakirike.org` in your Netlify build command and mobile release builds.

## 4. Google Play & Apple App Store
- Connect **RevenueCat** with products `kirikeni_monthly` and `kirikeni_annual` and point its webhook to `https://api.okwein.wakirike.org/api/billing/webhooks/revenuecat`.
- Build release bundles:
  - Android: `flutter build appbundle --release --dart-define=CONTENT_API_URL=https://api.okwein.wakirike.org`
  - iOS: `flutter build ipa --release --dart-define=CONTENT_API_URL=https://api.okwein.wakirike.org`
