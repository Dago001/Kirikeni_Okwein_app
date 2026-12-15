import http from 'node:http';
import fs from 'node:fs';
import path from 'node:path';
import crypto from 'node:crypto';
import { fileURLToPath } from 'node:url';

import { ContentStore } from './storage.js';
import { parseMultipart } from './multipart.js';
import { parseCookies, signSessionToken, verifyPassword, verifySessionToken } from './auth.js';

const SESSION_COOKIE = 'kirikeni_admin_session';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const DEFAULT_ROOT = path.resolve(__dirname, '..');

const MIME_BY_EXT = {
  '.mp4': 'video/mp4',
  '.webm': 'video/webm',
  '.mov': 'video/quicktime',
  '.m4v': 'video/x-m4v',
  '.mp3': 'audio/mpeg',
  '.m4a': 'audio/mp4',
  '.wav': 'audio/wav',
  '.ogg': 'audio/ogg',
  '.jpg': 'image/jpeg',
  '.jpeg': 'image/jpeg',
  '.png': 'image/png',
  '.webp': 'image/webp',
  '.gif': 'image/gif',
  '.html': 'text/html; charset=utf-8',
  '.json': 'application/json; charset=utf-8',
};

export function createBackendServer(options = {}) {
  const rootDir = options.rootDir || DEFAULT_ROOT;
  const adminKey = options.adminKey || process.env.ADMIN_API_KEY || 'kirikeni-admin-dev';
  const sessionSecret = options.sessionSecret || process.env.ADMIN_SESSION_SECRET || `session_${adminKey}`;
  const defaultAdminEmail = options.defaultAdminEmail || process.env.ADMIN_EMAIL || 'admin@wakirike.org';
  const defaultAdminPassword = options.defaultAdminPassword || process.env.ADMIN_PASSWORD || 'KirikeniAdmin2026!';
  const paystackSecret = options.paystackSecret || process.env.PAYSTACK_SECRET_KEY || '';
  const flutterwaveWebhookHash = options.flutterwaveWebhookHash || process.env.FLUTTERWAVE_WEBHOOK_HASH || '';
  const stripeWebhookSecret = options.stripeWebhookSecret || process.env.STRIPE_WEBHOOK_SECRET || '';
  const revenuecatSecret = options.revenuecatSecret || process.env.REVENUECAT_WEBHOOK_SECRET || '';
  const maxUploadBytes = options.maxUploadBytes || 250 * 1024 * 1024; // 250 MB
  const store = new ContentStore(rootDir);
  store.ensureDefaultAdmin(defaultAdminEmail, defaultAdminPassword);
  const adminHtmlPath = path.join(DEFAULT_ROOT, 'public', 'admin.html');
  const bundledContentPath = options.bundledContentPath || path.resolve(DEFAULT_ROOT, '..', 'assets', 'content', 'content.json');
  const bundledAssetsRoot = path.resolve(DEFAULT_ROOT, '..', 'assets');
  const loginAttempts = new Map(); // ip -> { count, resetAt }

  const server = http.createServer(async (req, res) => {
    try {
      setSecurityAndCorsHeaders(res);
      if (req.method === 'OPTIONS') {
        res.writeHead(204);
        res.end();
        return;
      }

      const host = req.headers.host || 'localhost:8787';
      const proto = req.headers['x-forwarded-proto'] || 'http';
      const baseUrl = `${proto}://${host}`;
      const url = new URL(req.url || '/', baseUrl);
      const pathname = url.pathname;

      // ---- Admin CMS Web UI -------------------------------------------
      if (req.method === 'GET' && (pathname === '/' || pathname === '/admin')) {
        const html = fs.readFileSync(adminHtmlPath, 'utf8');
        res.writeHead(200, { 'Content-Type': 'text/html; charset=utf-8' });
        res.end(html);
        return;
      }

      // ---- Uploaded Media Streaming (supports HTTP 206 Range for video) --
      if (req.method === 'GET' && pathname.startsWith('/uploads/')) {
        serveMediaFile(store, pathname, req, res);
        return;
      }

      // ---- Bundled App Assets (for Admin CMS preview of existing audio/images) --
      if (req.method === 'GET' && pathname.startsWith('/bundled/')) {
        serveBundledAsset(bundledAssetsRoot, pathname, req, res);
        return;
      }

      // ---- Public Health & Content Feed -------------------------------
      if (req.method === 'GET' && pathname === '/api/health') {
        sendJson(res, 200, {
          ok: true,
          service: 'kirikeni-okwein-backend',
          counts: {
            topics: store.db.topics.length,
            lessons: store.db.lessons.length,
            items: store.db.items.length,
            videos: store.db.videos.length,
          },
          updatedAt: store.db.updatedAt,
        });
        return;
      }

      if (req.method === 'GET' && pathname === '/api/content') {
        sendJson(res, 200, store.exportPublicFeed(baseUrl));
        return;
      }

      // ---- Learner Registration & Progress Heartbeat (from App / Web) --
      if (req.method === 'POST' && pathname === '/api/learners/sync') {
        const body = await readJson(req);
        if (!body.uid) {
          sendJson(res, 400, { error: 'uid is required' });
          return;
        }
        const learner = store.upsertLearner(body);
        sendJson(res, 200, { learner, subscription: store.getSubscription(learner.uid) });
        return;
      }

      // ---- Billing & Subscription Endpoints ---------------------------
      if (req.method === 'GET' && pathname.startsWith('/api/billing/subscription/')) {
        const uid = decodeURIComponent(pathname.slice('/api/billing/subscription/'.length));
        sendJson(res, 200, store.getSubscription(uid));
        return;
      }

      if (req.method === 'GET' && pathname === '/api/billing/createCheckout') {
        const provider = url.searchParams.get('provider') || 'paystack';
        const plan = url.searchParams.get('plan') || 'annual';
        const uid = url.searchParams.get('uid') || '';
        const email = url.searchParams.get('email') || '';
        const returnUrl = url.searchParams.get('returnUrl') || 'https://okwein.wakirike.org/?checkout=success';
        if (!uid) {
          sendJson(res, 400, { error: 'uid is required' });
          return;
        }
        sendJson(res, 200, {
          provider,
          plan,
          uid,
          email,
          returnUrl,
          configured: Boolean(provider === 'paystack' ? paystackSecret : stripeWebhookSecret),
          message:
            'Attach PAYSTACK_SECRET_KEY or STRIPE_SECRET_KEY in backend environment variables to redirect directly to hosted checkout.',
        });
        return;
      }

      if (req.method === 'POST' && pathname === '/api/billing/webhooks/paystack') {
        const raw = await readBody(req, 2 * 1024 * 1024);
        if (paystackSecret) {
          const sig = String(req.headers['x-paystack-signature'] || '');
          const expected = crypto.createHmac('sha512', paystackSecret).update(raw).digest('hex');
          if (sig !== expected) {
            sendJson(res, 401, { error: 'Invalid Paystack signature' });
            return;
          }
        }
        const payload = JSON.parse(raw.toString('utf8'));
        const event = payload.event;
        const data = payload.data || {};
        const uid = data.metadata?.uid;
        const email = data.customer?.email || data.metadata?.email || '';
        const plan = data.metadata?.plan === 'annual' ? 'annual' : 'monthly';
        if (uid && (event === 'charge.success' || event === 'subscription.create')) {
          const days = plan === 'annual' ? 365 : 30;
          store.setSubscription(uid, {
            plan,
            active: true,
            expiresAt: Date.now() + days * 86400_000,
            provider: 'paystack',
            willRenew: true,
          });
          // Paystack amounts are in kobo (divide by 100 for NGN)
          const amountNgn = data.amount ? Number(data.amount) / 100 : (plan === 'annual' ? 20000 : 2500);
          store.recordPayment({
            reference: data.reference || `PS-${Date.now()}`,
            uid,
            email,
            learnerName: data.metadata?.name || '',
            amount: amountNgn,
            currency: (data.currency || 'NGN').toUpperCase(),
            plan,
            provider: 'paystack',
            status: 'succeeded',
          });
          store.logAudit({
            actor: 'webhook:paystack',
            action: 'payment_received',
            target: email || uid,
            details: `${plan} plan · ${amountNgn} ${(data.currency || 'NGN').toUpperCase()}`,
          });
        } else if (uid && event === 'subscription.disable') {
          const existing = store.getSubscription(uid);
          store.setSubscription(uid, { ...existing, willRenew: false });
          store.logAudit({ actor: 'webhook:paystack', action: 'subscription_cancelled', target: email || uid });
        }
        sendJson(res, 200, { received: true });
        return;
      }

      if (req.method === 'POST' && pathname === '/api/billing/webhooks/flutterwave') {
        if (flutterwaveWebhookHash && req.headers['verif-hash'] !== flutterwaveWebhookHash) {
          sendJson(res, 401, { error: 'Invalid Flutterwave webhook signature' });
          return;
        }
        const raw = await readBody(req, 2 * 1024 * 1024);
        const payload = JSON.parse(raw.toString('utf8'));
        const event = payload.event;
        const data = payload.data || {};
        const meta = payload.meta_data || data.meta || {};
        const uid = meta.uid;
        const email = data.customer?.email || '';
        const plan = meta.plan === 'monthly' ? 'monthly' : 'annual';
        if (uid && event === 'charge.completed' && data.status === 'successful') {
          const days = plan === 'annual' ? 365 : 30;
          store.setSubscription(uid, {
            plan,
            active: true,
            expiresAt: Date.now() + days * 86400_000,
            provider: 'flutterwave',
            willRenew: true,
          });
          const amount = Number(data.amount || (plan === 'annual' ? 20000 : 2500));
          const currency = String(data.currency || 'NGN').toUpperCase();
          store.recordPayment({
            reference: data.tx_ref || `FLW-${Date.now()}`,
            uid,
            email,
            learnerName: data.customer?.name || '',
            amount,
            currency,
            plan,
            provider: 'flutterwave',
            status: 'succeeded',
          });
          store.logAudit({
            actor: 'webhook:flutterwave',
            action: 'payment_received',
            target: email || uid,
            details: `${plan} plan · ${amount} ${currency}`,
          });
        }
        sendJson(res, 200, { received: true });
        return;
      }

      if (req.method === 'POST' && pathname === '/api/billing/webhooks/stripe') {
        const raw = await readBody(req, 2 * 1024 * 1024);
        const payload = JSON.parse(raw.toString('utf8'));
        const type = payload.type;
        const obj = payload.data?.object || {};
        const uid = obj.client_reference_id || obj.metadata?.uid;
        const email = obj.customer_details?.email || obj.customer_email || obj.metadata?.email || '';
        const plan = obj.metadata?.plan === 'annual' ? 'annual' : 'monthly';
        if (uid && (type === 'checkout.session.completed' || type === 'invoice.paid')) {
          const days = plan === 'annual' ? 365 : 30;
          store.setSubscription(uid, {
            plan,
            active: true,
            expiresAt: Date.now() + days * 86400_000,
            provider: 'stripe',
            willRenew: true,
          });
          const rawCents = obj.amount_total ?? obj.amount_paid;
          const amountUsd = rawCents ? Number(rawCents) / 100 : (plan === 'annual' ? 39.99 : 4.99);
          store.recordPayment({
            reference: obj.id || `ST-${Date.now()}`,
            uid,
            email,
            learnerName: obj.customer_details?.name || obj.metadata?.name || '',
            amount: amountUsd,
            currency: (obj.currency || 'USD').toUpperCase(),
            plan,
            provider: 'stripe',
            status: 'succeeded',
          });
          store.logAudit({
            actor: 'webhook:stripe',
            action: 'payment_received',
            target: email || uid,
            details: `${plan} plan · ${amountUsd} ${(obj.currency || 'USD').toUpperCase()}`,
          });
        } else if (uid && type === 'customer.subscription.deleted') {
          store.setSubscription(uid, {
            plan: 'free',
            active: false,
            expiresAt: Date.now(),
            provider: 'stripe',
            willRenew: false,
          });
          store.logAudit({ actor: 'webhook:stripe', action: 'subscription_expired', target: email || uid });
        }
        sendJson(res, 200, { received: true });
        return;
      }

      if (req.method === 'POST' && pathname === '/api/billing/webhooks/revenuecat') {
        if (revenuecatSecret && req.headers.authorization !== `Bearer ${revenuecatSecret}`) {
          sendJson(res, 401, { error: 'Unauthorized RevenueCat webhook' });
          return;
        }
        const raw = await readBody(req, 2 * 1024 * 1024);
        const payload = JSON.parse(raw.toString('utf8'));
        const ev = payload.event || {};
        const uid = ev.app_user_id;
        const productId = String(ev.product_id || '');
        const plan = productId.includes('annual') ? 'annual' : 'monthly';
        const provider = ev.store === 'APP_STORE' ? 'app_store' : 'google_play';
        if (uid) {
          if (['INITIAL_PURCHASE', 'RENEWAL', 'UNCANCELLATION'].includes(ev.type)) {
            store.setSubscription(uid, {
              plan,
              active: true,
              expiresAt: ev.expiration_at_ms || Date.now() + (plan === 'annual' ? 365 : 30) * 86400_000,
              provider,
              willRenew: true,
            });
            store.recordPayment({
              reference: ev.transaction_id || `RC-${Date.now()}`,
              uid,
              email: ev.subscriber_attributes?.$email?.value || '',
              amount: Number(ev.price || (plan === 'annual' ? 39.99 : 4.99)),
              currency: String(ev.currency || 'USD').toUpperCase(),
              plan,
              provider,
              status: 'succeeded',
            });
            store.logAudit({ actor: `webhook:${provider}`, action: ev.type.toLowerCase(), target: uid, details: `${plan} plan` });
          } else if (ev.type === 'EXPIRATION') {
            store.setSubscription(uid, {
              plan: 'free',
              active: false,
              expiresAt: ev.expiration_at_ms || Date.now(),
              provider,
              willRenew: false,
            });
            store.logAudit({ actor: `webhook:${provider}`, action: 'subscription_expired', target: uid });
          }
        }
        sendJson(res, 200, { received: true });
        return;
      }

      // ---- Admin Auth (Login / Logout with brute-force rate limit) ----
      if (req.method === 'POST' && pathname === '/api/admin/login') {
        const ip = String(req.headers['x-forwarded-for'] || req.socket.remoteAddress || 'unknown').split(',')[0].trim();
        const now = Date.now();
        const entry = loginAttempts.get(ip);
        if (entry && entry.resetAt > now && entry.count >= 15) {
          sendJson(res, 429, { error: 'Too many failed login attempts. Try again in 15 minutes.' });
          return;
        }
        const body = await readJson(req);
        const admin = store.findAdminByEmail(body.email);
        if (!admin || !verifyPassword(body.password, admin.passwordHash)) {
          const next = entry && entry.resetAt > now ? { count: entry.count + 1, resetAt: entry.resetAt } : { count: 1, resetAt: now + 15 * 60_000 };
          loginAttempts.set(ip, next);
          sendJson(res, 401, { error: 'Invalid email or password.' });
          return;
        }
        loginAttempts.delete(ip);
        const safe = { id: admin.id, email: admin.email, name: admin.name, role: admin.role };
        const token = signSessionToken(safe, sessionSecret);
        store.logAudit({ actor: admin.email, action: 'admin_login', target: `${admin.role}` });
        res.setHeader('Set-Cookie', `${SESSION_COOKIE}=${encodeURIComponent(token)}; HttpOnly; SameSite=Lax; Path=/; Max-Age=86400`);
        sendJson(res, 200, { token, admin: safe });
        return;
      }

      if (req.method === 'POST' && pathname === '/api/admin/logout') {
        res.setHeader('Set-Cookie', `${SESSION_COOKIE}=; HttpOnly; SameSite=Lax; Path=/; Max-Age=0`);
        sendJson(res, 200, { loggedOut: true });
        return;
      }

      // ---- Admin CMS Protected Endpoints ------------------------------
      if (pathname.startsWith('/api/admin/')) {
        const currentAdmin = authenticateAdmin(req, adminKey, sessionSecret, store);
        if (!currentAdmin) {
          sendJson(res, 401, { error: 'Unauthorized. Please sign in as an admin.' });
          return;
        }

        if (req.method === 'GET' && pathname === '/api/admin/me') {
          sendJson(res, 200, { admin: currentAdmin });
          return;
        }

        // ---- Super Admin ONLY endpoints (strict server-side RBAC) -----
        const isSuperAdmin = currentAdmin.role === 'superadmin';
        const requireSuperAdmin = () => {
          if (isSuperAdmin) return true;
          store.logAudit({ actor: currentAdmin.email, action: 'rbac_denied', target: `${req.method} ${pathname}` });
          sendJson(res, 403, { error: 'Forbidden. Super Admin permissions are required for this action.' });
          return false;
        };

        if (req.method === 'POST' && pathname === '/api/admin/sync-paystack') {
          if (!requireSuperAdmin()) return;
          if (!paystackSecret) {
            sendJson(res, 400, { error: 'PAYSTACK_SECRET_KEY is not set on this backend server.' });
            return;
          }
          const psRes = await fetch('https://api.paystack.co/transaction?status=success&perPage=50', {
            headers: { Authorization: `Bearer ${paystackSecret}` },
          });
          const psData = await psRes.json();
          if (!psRes.ok || !psData.status) {
            sendJson(res, psRes.status || 400, { error: psData.message || 'Could not fetch Paystack transactions.' });
            return;
          }
          let synced = 0;
          for (const tx of psData.data || []) {
            if (tx.status !== 'success') continue;
            const email = String(tx.customer?.email || '').trim().toLowerCase();
            const existingLearner = store.findLearnerByEmail(email);
            const uid = tx.metadata?.uid || existingLearner?.uid || (email ? `usr_${email.replace(/[^a-z0-9]/g, '_')}` : '');
            const metaPlan = tx.metadata?.plan;
            const plan = metaPlan === 'monthly' || Number(tx.amount || 0) < 1000000 ? 'monthly' : 'annual';
            const paidAt = tx.paid_at ? Date.parse(tx.paid_at) : Date.now();
            const paidMs = Number.isFinite(paidAt) ? paidAt : Date.now();
            const expDate = new Date(paidMs);
            if (plan === 'annual') expDate.setFullYear(expDate.getFullYear() + 1);
            else expDate.setMonth(expDate.getMonth() + 1);
            const expiresAt = expDate.getTime();
            const beforeCount = store.db.payments.length;
            store.recordPayment({
              reference: tx.reference,
              uid,
              email,
              learnerName: existingLearner?.name || [tx.customer?.first_name, tx.customer?.last_name].filter(Boolean).join(' '),
              amount: Number(tx.amount || 0) / 100,
              currency: (tx.currency || 'NGN').toUpperCase(),
              plan,
              provider: 'paystack',
              status: 'succeeded',
              createdAt: paidMs,
            });
            if (uid) {
              const curSub = store.getSubscription(uid);
              if (!curSub.expiresAt || expiresAt > curSub.expiresAt) {
                store.setSubscription(uid, {
                  plan,
                  active: expiresAt > Date.now(),
                  expiresAt,
                  provider: 'paystack',
                  willRenew: false,
                });
              }
            }
            if (store.db.payments.length > beforeCount) synced++;
          }
          store.logAudit({ actor: currentAdmin.email, action: 'paystack_synced', target: `${synced} new payment(s)` });
          sendJson(res, 200, { synced, totalPayments: store.db.payments.length });
          return;
        }

        if (req.method === 'GET' && pathname === '/api/admin/overview') {
          if (!requireSuperAdmin()) return;
          const bundled = loadBundledCatalog(bundledContentPath, baseUrl);
          const uploaded = store.exportPublicFeed(baseUrl);
          sendJson(res, 200, {
            analytics: store.getAnalytics(),
            learners: store.listLearners(),
            payments: store.listPayments(),
            auditLogs: store.db.auditLogs.slice(0, 100),
            contentTotals: {
              topics: bundled.topics.length + uploaded.topics.length,
              lessons: bundled.lessons.length + uploaded.lessons.length,
              items: bundled.items.length + uploaded.items.length,
              videos: bundled.videos.length + uploaded.videos.length,
            },
          });
          return;
        }

        if (req.method === 'POST' && pathname === '/api/admin/learners/grant') {
          if (!requireSuperAdmin()) return;
          const body = await readJson(req);
          const email = String(body.email || '').trim().toLowerCase();
          const uid = String(body.uid || '').trim() || (email ? `usr_${email.replace(/[^a-z0-9]/g, '_')}` : '');
          if (!uid) {
            sendJson(res, 400, { error: 'uid or email is required' });
            return;
          }
          const action = body.action === 'revoke' ? 'revoke' : 'grant';
          const plan = body.plan === 'annual' ? 'annual' : 'monthly';
          store.upsertLearner({ uid, email, name: body.name || '' });

          if (action === 'revoke') {
            store.setSubscription(uid, {
              plan: 'free',
              active: false,
              expiresAt: Date.now(),
              provider: 'manual',
              willRenew: false,
            });
            store.logAudit({ actor: currentAdmin.email, action: 'subscription_revoked', target: email || uid });
          } else {
            const days = Number(body.days || (plan === 'annual' ? 365 : 30));
            store.setSubscription(uid, {
              plan,
              active: true,
              expiresAt: Date.now() + days * 86400_000,
              provider: body.provider || 'manual',
              willRenew: false,
            });
            if (Number(body.amount || 0) > 0) {
              store.recordPayment({
                reference: body.reference || `MANUAL-${Date.now()}`,
                uid,
                email,
                learnerName: body.name || '',
                amount: Number(body.amount),
                currency: String(body.currency || 'NGN').toUpperCase(),
                plan,
                provider: body.provider || 'bank_transfer',
                status: 'succeeded',
                note: body.note || 'Recorded by admin',
              });
            }
            store.logAudit({
              actor: currentAdmin.email,
              action: 'subscription_granted',
              target: email || uid,
              details: `${plan} (${days}d)${body.amount ? ` · ${body.amount} ${body.currency || 'NGN'}` : ''}`,
            });
          }
          sendJson(res, 200, { uid, subscription: store.getSubscription(uid) });
          return;
        }

        if (req.method === 'GET' && pathname === '/api/admin/export/learners.csv') {
          if (!requireSuperAdmin()) return;
          const rows = [
            ['uid', 'name', 'email', 'platform', 'plan', 'active', 'provider', 'expiresAt', 'xp', 'lessons', 'words', 'streak', 'lastSeenAt'],
            ...store.listLearners().map((l) => [
              l.uid,
              l.name,
              l.email,
              l.platform,
              l.subscription.plan,
              l.subscription.entitled ? 'yes' : 'no',
              l.subscription.provider,
              l.subscription.expiresAt ? new Date(l.subscription.expiresAt).toISOString() : '',
              l.xp,
              l.completedLessonsCount,
              l.learnedWordsCount,
              l.streak,
              l.lastSeenAt ? new Date(l.lastSeenAt).toISOString() : '',
            ]),
          ];
          sendCsv(res, 'kirikeni-learners.csv', rows);
          return;
        }

        if (req.method === 'GET' && pathname === '/api/admin/export/payments.csv') {
          if (!requireSuperAdmin()) return;
          const rows = [
            ['id', 'date', 'reference', 'uid', 'email', 'name', 'plan', 'amount', 'currency', 'provider', 'status', 'note'],
            ...store.listPayments().map((p) => [
              p.id,
              new Date(p.createdAt).toISOString(),
              p.reference,
              p.uid,
              p.email,
              p.learnerName,
              p.plan,
              p.amount,
              p.currency,
              p.provider,
              p.status,
              p.note,
            ]),
          ];
          sendCsv(res, 'kirikeni-payments.csv', rows);
          return;
        }

        if (req.method === 'GET' && pathname === '/api/admin/catalog') {
          const bundled = loadBundledCatalog(bundledContentPath, baseUrl);
          const uploaded = store.exportPublicFeed(baseUrl);
          sendJson(res, 200, {
            bundled,
            uploaded,
            totals: {
              topics: bundled.topics.length + uploaded.topics.length,
              lessons: bundled.lessons.length + uploaded.lessons.length,
              items: bundled.items.length + uploaded.items.length,
              videos: bundled.videos.length + uploaded.videos.length,
            },
          });
          return;
        }

        if (req.method === 'GET' && pathname === '/api/admin/users') {
          if (!requireSuperAdmin()) return;
          sendJson(res, 200, { admins: store.listAdmins() });
          return;
        }

        if (req.method === 'POST' && pathname === '/api/admin/users') {
          if (!requireSuperAdmin()) return;
          const body = await readJson(req);
          const created = store.createAdmin(body);
          store.logAudit({ actor: currentAdmin.email, action: 'admin_created', target: created.email, details: created.role });
          sendJson(res, 201, { admin: created });
          return;
        }

        if (req.method === 'DELETE' && pathname.startsWith('/api/admin/users/')) {
          if (!requireSuperAdmin()) return;
          const id = decodeURIComponent(pathname.slice('/api/admin/users/'.length));
          if (id === currentAdmin.id) {
            sendJson(res, 400, { error: 'You cannot delete your own active admin account.' });
            return;
          }
          const deleted = store.deleteAdmin(id);
          if (deleted) store.logAudit({ actor: currentAdmin.email, action: 'admin_deleted', target: id });
          sendJson(res, deleted ? 200 : 404, { deleted, id });
          return;
        }

        if (req.method === 'POST' && pathname === '/api/admin/change-password') {
          const body = await readJson(req);
          if (!currentAdmin.id || currentAdmin.id === 'api-key') {
            sendJson(res, 400, { error: 'Sign in with an admin account to change password.' });
            return;
          }
          const full = store.findAdminById(currentAdmin.id);
          if (!full || !verifyPassword(body.currentPassword, full.passwordHash)) {
            sendJson(res, 401, { error: 'Current password is incorrect.' });
            return;
          }
          store.updateAdminPassword(full.id, body.newPassword);
          sendJson(res, 200, { updated: true });
          return;
        }

        if (req.method === 'POST' && pathname === '/api/admin/upload') {
          const raw = await readBody(req, maxUploadBytes);
          const { fields, files } = parseMultipart(raw, req.headers['content-type']);
          const file = files[0];
          if (!file || file.buffer.length === 0) {
            sendJson(res, 400, { error: 'No file uploaded' });
            return;
          }
          const kind = detectMediaKind(fields.kind, file.mimeType, file.filename);
          const saved = store.saveMedia(kind, file.filename, file.buffer);
          sendJson(res, 201, {
            kind,
            filename: saved.filename,
            path: saved.relPath,
            url: `${baseUrl}${saved.relPath}`,
            mimeType: file.mimeType,
            sizeBytes: saved.sizeBytes,
          });
          return;
        }

        if (req.method === 'POST' && pathname === '/api/admin/topics') {
          const body = await readJson(req);
          if (!body.title) {
            sendJson(res, 400, { error: 'title is required' });
            return;
          }
          sendJson(res, 201, store.addTopic(body));
          return;
        }

        if (req.method === 'DELETE' && pathname.startsWith('/api/admin/topics/')) {
          const id = decodeURIComponent(pathname.slice('/api/admin/topics/'.length));
          const deleted = store.deleteTopic(id);
          sendJson(res, deleted ? 200 : 404, { deleted, id });
          return;
        }

        if (req.method === 'POST' && pathname === '/api/admin/lessons') {
          const body = await readJson(req);
          const created = store.addLesson(body);
          sendJson(res, 201, created);
          return;
        }

        if (req.method === 'DELETE' && pathname.startsWith('/api/admin/lessons/')) {
          const id = decodeURIComponent(pathname.slice('/api/admin/lessons/'.length));
          const deleted = store.deleteLesson(id);
          sendJson(res, deleted ? 200 : 404, { deleted, id });
          return;
        }

        if (req.method === 'POST' && pathname === '/api/admin/videos') {
          const body = await readJson(req);
          const created = store.addVideo(body);
          sendJson(res, 201, created);
          return;
        }

        if (req.method === 'DELETE' && pathname.startsWith('/api/admin/videos/')) {
          const id = decodeURIComponent(pathname.slice('/api/admin/videos/'.length));
          const deleted = store.deleteVideo(id);
          sendJson(res, deleted ? 200 : 404, { deleted, id });
          return;
        }
      }

      sendJson(res, 404, { error: `Not found: ${req.method} ${pathname}` });
    } catch (err) {
      const status = err.statusCode || 500;
      sendJson(res, status, { error: err.message || 'Internal server error' });
    }
  });

  return { server, store };
}

function setSecurityAndCorsHeaders(res) {
  res.setHeader('Access-Control-Allow-Origin', '*');
  res.setHeader('Access-Control-Allow-Methods', 'GET, POST, DELETE, OPTIONS');
  res.setHeader('Access-Control-Allow-Headers', 'Content-Type, Authorization, X-Admin-Key');
  res.setHeader('X-Content-Type-Options', 'nosniff');
  res.setHeader('X-Frame-Options', 'DENY');
  res.setHeader('Referrer-Policy', 'no-referrer');
}

function authenticateAdmin(req, adminKey, sessionSecret, store) {
  const headerKey = req.headers['x-admin-key'];
  const bearer = String(req.headers.authorization || '').replace(/^Bearer\s+/i, '').trim();
  if (headerKey === adminKey || bearer === adminKey) {
    return { id: 'api-key', email: 'api-key@wakirike.org', name: 'API Key', role: 'superadmin' };
  }
  const cookies = parseCookies(req.headers.cookie);
  const token = bearer || cookies[SESSION_COOKIE] || '';
  const payload = verifySessionToken(token, sessionSecret);
  if (!payload || !payload.id) return null;
  const full = store.findAdminById(payload.id);
  if (!full) return null;
  return { id: full.id, email: full.email, name: full.name, role: full.role };
}

function detectMediaKind(explicitKind, mimeType, filename) {
  if (['video', 'audio', 'image'].includes(explicitKind)) return explicitKind;
  if (mimeType.startsWith('video/')) return 'video';
  if (mimeType.startsWith('audio/')) return 'audio';
  if (mimeType.startsWith('image/')) return 'image';
  const ext = path.extname(filename || '').toLowerCase();
  if (['.mp4', '.webm', '.mov', '.m4v'].includes(ext)) return 'video';
  if (['.mp3', '.m4a', '.wav', '.ogg'].includes(ext)) return 'audio';
  return 'image';
}

function serveMediaFile(store, pathname, req, res) {
  const fullPath = store.resolveUploadPath(pathname);
  if (!fullPath || !fs.existsSync(fullPath)) {
    sendJson(res, 404, { error: 'Media file not found' });
    return;
  }
  streamFile(fullPath, req, res);
}

function serveBundledAsset(assetsRoot, pathname, req, res) {
  const rel = pathname.replace(/^\/bundled\/(?:assets\/)?/, '');
  const clean = path.normalize(rel);
  if (clean.startsWith('..') || path.isAbsolute(clean)) {
    sendJson(res, 404, { error: 'Asset not found' });
    return;
  }
  const fullPath = path.join(assetsRoot, clean);
  if (!fullPath.startsWith(assetsRoot) || !fs.existsSync(fullPath)) {
    sendJson(res, 404, { error: 'Asset not found' });
    return;
  }
  streamFile(fullPath, req, res);
}

function loadBundledCatalog(contentPath, baseUrl) {
  if (!contentPath || !fs.existsSync(contentPath)) {
    return { groups: [], topics: [], lessons: [], items: [], videos: [] };
  }
  try {
    const raw = JSON.parse(fs.readFileSync(contentPath, 'utf8'));
    const assetUrl = (p) => (p ? `${baseUrl}/bundled/${p.replace(/^\/+/, '')}` : '');
    const topics = [];
    const lessons = [];
    for (const t of raw.topics || []) {
      topics.push({
        id: t.id,
        title: t.title,
        subtitle: t.subtitle || '',
        group: t.group || '',
        icon: assetUrl(t.icon),
        lessonCount: (t.lessons || []).length,
        bundled: true,
      });
      for (const l of t.lessons || []) {
        lessons.push({
          id: l.id,
          topicId: t.id,
          topicTitle: t.title,
          title: l.title,
          items: l.items || [],
          bundled: true,
        });
      }
    }
    const items = (raw.items || []).map((i) => ({
      id: i.id,
      topic: i.topic,
      type: i.type,
      english: i.english,
      kirikeni: i.kirikeni || '',
      audio: assetUrl(i.audio),
      image: assetUrl(i.image),
      bundled: true,
    }));
    const videos = (raw.videos || []).map((v) => ({
      id: v.id,
      title: v.title,
      topic: v.topic || null,
      videoUrl: `https://www.youtube.com/watch?v=${v.id}`,
      isUploaded: false,
      bundled: true,
    }));
    return { groups: raw.groups || [], topics, lessons, items, videos };
  } catch {
    return { groups: [], topics: [], lessons: [], items: [], videos: [] };
  }
}

function streamFile(fullPath, req, res) {
  const stat = fs.statSync(fullPath);
  const ext = path.extname(fullPath).toLowerCase();
  const contentType = MIME_BY_EXT[ext] || 'application/octet-stream';
  const range = req.headers.range;

  if (range) {
    const match = /bytes=(\d*)-(\d*)/.exec(range);
    const start = match && match[1] ? parseInt(match[1], 10) : 0;
    const end = match && match[2] ? Math.min(parseInt(match[2], 10), stat.size - 1) : stat.size - 1;
    if (start >= stat.size || start > end) {
      res.writeHead(416, { 'Content-Range': `bytes */${stat.size}` });
      res.end();
      return;
    }
    res.writeHead(206, {
      'Content-Range': `bytes ${start}-${end}/${stat.size}`,
      'Accept-Ranges': 'bytes',
      'Content-Length': end - start + 1,
      'Content-Type': contentType,
      'Cache-Control': 'public, max-age=86400',
    });
    fs.createReadStream(fullPath, { start, end }).pipe(res);
    return;
  }

  res.writeHead(200, {
    'Content-Length': stat.size,
    'Content-Type': contentType,
    'Accept-Ranges': 'bytes',
    'Cache-Control': 'public, max-age=86400',
  });
  fs.createReadStream(fullPath).pipe(res);
}

function readBody(req, maxBytes) {
  return new Promise((resolve, reject) => {
    const chunks = [];
    let total = 0;
    req.on('data', (chunk) => {
      total += chunk.length;
      if (total > maxBytes) {
        const err = new Error('Upload exceeds size limit');
        err.statusCode = 413;
        reject(err);
        req.destroy();
        return;
      }
      chunks.push(chunk);
    });
    req.on('end', () => resolve(Buffer.concat(chunks)));
    req.on('error', reject);
  });
}

async function readJson(req) {
  const raw = await readBody(req, 5 * 1024 * 1024);
  if (!raw.length) return {};
  try {
    return JSON.parse(raw.toString('utf8'));
  } catch {
    const err = new Error('Invalid JSON body');
    err.statusCode = 400;
    throw err;
  }
}

function sendJson(res, status, data) {
  const body = JSON.stringify(data);
  res.writeHead(status, {
    'Content-Type': 'application/json; charset=utf-8',
    'Content-Length': Buffer.byteLength(body),
  });
  res.end(body);
}

function sendCsv(res, filename, rows) {
  const esc = (v) => {
    const s = String(v ?? '');
    return /[",\r\n]/.test(s) ? `"${s.replace(/"/g, '""')}"` : s;
  };
  const csv = rows.map((r) => r.map(esc).join(',')).join('\r\n');
  res.writeHead(200, {
    'Content-Type': 'text/csv; charset=utf-8',
    'Content-Disposition': `attachment; filename="${filename}"`,
    'Content-Length': Buffer.byteLength(csv),
  });
  res.end(csv);
}

// Start server directly when run via `node src/server.js`
if (process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  const port = Number(process.env.PORT || 8787);
  const { server } = createBackendServer();
  server.listen(port, () => {
    console.log(`Kirikeni Okwèin Backend & Admin CMS running on http://localhost:${port}`);
    console.log(`  Admin Login: http://localhost:${port}/admin`);
    console.log(`  Content API: http://localhost:${port}/api/content`);
    console.log(`  Default Admin: ${process.env.ADMIN_EMAIL || 'admin@wakirike.org'} / ${process.env.ADMIN_PASSWORD ? '(from env)' : 'KirikeniAdmin2026!'}`);
  });
}
