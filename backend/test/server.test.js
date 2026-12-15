import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import crypto from 'node:crypto';

import { createBackendServer } from '../src/server.js';

const ADMIN_KEY = 'test-secret-key';
const PAYSTACK_SECRET = 'sk_test_paystack_123';
const FLUTTERWAVE_HASH = 'flw_hash_secret_123';

let server;
let baseUrl;
let tmpDir;

test.before(async () => {
  tmpDir = fs.mkdtempSync(path.join(os.tmpdir(), 'kirikeni-backend-test-'));
  const created = createBackendServer({
    rootDir: tmpDir,
    adminKey: ADMIN_KEY,
    paystackSecret: PAYSTACK_SECRET,
    flutterwaveWebhookHash: FLUTTERWAVE_HASH,
  });
  server = created.server;
  await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
  const { port } = server.address();
  baseUrl = `http://127.0.0.1:${port}`;
});

test.after(async () => {
  await new Promise((resolve) => server.close(resolve));
  fs.rmSync(tmpDir, { recursive: true, force: true });
});

test('GET /api/health returns ok and counts', async () => {
  const res = await fetch(`${baseUrl}/api/health`);
  assert.equal(res.status, 200);
  const data = await res.json();
  assert.equal(data.ok, true);
  assert.equal(data.counts.videos, 0);
});

test('Admin email/password login, session token, team creation, and logout', async () => {
  // Wrong password rejected
  const bad = await fetch(`${baseUrl}/api/admin/login`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ email: 'admin@wakirike.org', password: 'wrongpassword' }),
  });
  assert.equal(bad.status, 401);

  // Valid default admin login succeeds and sets HttpOnly session cookie + token
  const ok = await fetch(`${baseUrl}/api/admin/login`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ email: 'admin@wakirike.org', password: 'KirikeniAdmin2026!' }),
  });
  assert.equal(ok.status, 200);
  const cookie = ok.headers.get('set-cookie') || '';
  assert.ok(cookie.includes('kirikeni_admin_session='));
  assert.ok(cookie.includes('HttpOnly'));
  const { token, admin } = await ok.json();
  assert.equal(admin.email, 'admin@wakirike.org');
  assert.ok(token.length > 20);

  // Session works on /api/admin/me and creating a teacher admin
  const me = await fetch(`${baseUrl}/api/admin/me`, {
    headers: { Authorization: `Bearer ${token}` },
  });
  assert.equal(me.status, 200);

  const createTeacher = await fetch(`${baseUrl}/api/admin/users`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${token}` },
    body: JSON.stringify({ name: 'Teacher Gift', email: 'teacher@wakirike.org', password: 'TeacherPass123!', role: 'editor' }),
  });
  assert.equal(createTeacher.status, 201);

  // Teacher can log in with their own credentials
  const teacherLogin = await fetch(`${baseUrl}/api/admin/login`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ email: 'teacher@wakirike.org', password: 'TeacherPass123!' }),
  });
  assert.equal(teacherLogin.status, 200);
  const teacherData = await teacherLogin.json();
  assert.equal(teacherData.admin.role, 'editor');

  // RBAC: Teacher/Editor is strictly forbidden (403) from Super Admin endpoints
  for (const [method, endpoint] of [
    ['GET', '/api/admin/overview'],
    ['GET', '/api/admin/users'],
    ['POST', '/api/admin/users'],
    ['POST', '/api/admin/learners/grant'],
    ['GET', '/api/admin/export/learners.csv'],
    ['GET', '/api/admin/export/payments.csv'],
  ]) {
    const r = await fetch(`${baseUrl}${endpoint}`, {
      method,
      headers: {
        Authorization: `Bearer ${teacherData.token}`,
        ...(method === 'POST' ? { 'Content-Type': 'application/json' } : {}),
      },
      ...(method === 'POST' ? { body: JSON.stringify({}) } : {}),
    });
    assert.equal(r.status, 403, `Expected 403 for editor on ${method} ${endpoint}`);
  }

  // RBAC: Teacher/Editor CAN access content catalog & publish content
  const catRes = await fetch(`${baseUrl}/api/admin/catalog`, {
    headers: { Authorization: `Bearer ${teacherData.token}` },
  });
  assert.equal(catRes.status, 200);

  // Security: Super Admin cannot delete their own active account
  const selfDelete = await fetch(`${baseUrl}/api/admin/users/${admin.id}`, {
    method: 'DELETE',
    headers: { Authorization: `Bearer ${token}` },
  });
  assert.equal(selfDelete.status, 400);
});

test('Admin endpoints reject missing/invalid admin key', async () => {
  const res = await fetch(`${baseUrl}/api/admin/lessons`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ topicId: 'greetings', title: 'Unauthorized' }),
  });
  assert.equal(res.status, 401);
});

test('Upload video file, stream with HTTP 206 Range, and publish video lesson', async () => {
  const fakeMp4 = Buffer.from('00000018ftypmp4200000000mp42isom_TEST_VIDEO_PAYLOAD_1234567890');
  const fd = new FormData();
  fd.append('kind', 'video');
  fd.append('file', new Blob([fakeMp4], { type: 'video/mp4' }), 'lesson15.mp4');

  const upRes = await fetch(`${baseUrl}/api/admin/upload`, {
    method: 'POST',
    headers: { 'X-Admin-Key': ADMIN_KEY },
    body: fd,
  });
  assert.equal(upRes.status, 201);
  const uploaded = await upRes.json();
  assert.equal(uploaded.kind, 'video');
  assert.equal(uploaded.sizeBytes, fakeMp4.length);

  // Verify HTTP 206 Byte-Range streaming for mobile/web video players
  const rangeRes = await fetch(uploaded.url, { headers: { Range: 'bytes=0-15' } });
  assert.equal(rangeRes.status, 206);
  assert.equal(rangeRes.headers.get('content-type'), 'video/mp4');
  assert.equal(rangeRes.headers.get('content-range'), `bytes 0-15/${fakeMp4.length}`);
  const chunk = Buffer.from(await rangeRes.arrayBuffer());
  assert.deepEqual(chunk, fakeMp4.subarray(0, 16));

  // Publish video lesson
  const pubRes = await fetch(`${baseUrl}/api/admin/videos`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', 'X-Admin-Key': ADMIN_KEY },
    body: JSON.stringify({
      title: 'Lesson 15: Market Greetings',
      topicId: 'greetings',
      videoUrl: uploaded.path,
      mimeType: 'video/mp4',
      sizeBytes: uploaded.sizeBytes,
    }),
  });
  assert.equal(pubRes.status, 201);

  // Confirm it appears in public /api/content feed
  const feedRes = await fetch(`${baseUrl}/api/content`);
  const feed = await feedRes.json();
  assert.equal(feed.videos.length, 1);
  assert.equal(feed.videos[0].title, 'Lesson 15: Market Greetings');
  assert.equal(feed.videos[0].isUploaded, true);
  assert.equal(feed.videos[0].videoUrl, uploaded.url);
});

test('Upload audio & publish a new lesson into an existing topic', async () => {
  const fakeMp3 = Buffer.from('ID3_FAKE_AUDIO_BYTES_WAKIRIKE');
  const fd = new FormData();
  fd.append('kind', 'audio');
  fd.append('file', new Blob([fakeMp3], { type: 'audio/mpeg' }), 'ibi_gose.mp3');

  const upRes = await fetch(`${baseUrl}/api/admin/upload`, {
    method: 'POST',
    headers: { 'X-Admin-Key': ADMIN_KEY },
    body: fd,
  });
  assert.equal(upRes.status, 201);
  const audio = await upRes.json();

  const lessonRes = await fetch(`${baseUrl}/api/admin/lessons`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', 'X-Admin-Key': ADMIN_KEY },
    body: JSON.stringify({
      topicId: 'greetings',
      title: 'Lesson 3: Community Greetings',
      items: [
        {
          english: 'Peace to the town',
          kirikeni: 'Ama ibi gose',
          audio: audio.path,
          type: 'phrase',
        },
      ],
    }),
  });
  assert.equal(lessonRes.status, 201);

  const feed = await (await fetch(`${baseUrl}/api/content`)).json();
  assert.equal(feed.lessons.length, 1);
  assert.equal(feed.items.length, 1);
  assert.equal(feed.items[0].kirikeni, 'Ama ibi gose');
  assert.equal(feed.items[0].audio, audio.url);
});

test('GET /api/admin/catalog returns existing bundled app content + uploaded counts', async () => {
  const res = await fetch(`${baseUrl}/api/admin/catalog`, {
    headers: { 'X-Admin-Key': ADMIN_KEY },
  });
  assert.equal(res.status, 200);
  const data = await res.json();
  assert.equal(data.bundled.topics.length, 29);
  assert.equal(data.bundled.lessons.length, 129);
  assert.equal(data.bundled.items.length, 1047);
  assert.equal(data.bundled.videos.length, 14);
  assert.ok(data.totals.lessons >= 129);
  assert.ok(data.totals.items >= 1047);
});

test('Paystack webhook verifies HMAC-SHA512 and activates user subscription', async () => {
  const body = JSON.stringify({
    event: 'charge.success',
    data: { metadata: { uid: 'user_okrika_1', plan: 'annual' } },
  });
  const sig = crypto.createHmac('sha512', PAYSTACK_SECRET).update(body).digest('hex');

  const badRes = await fetch(`${baseUrl}/api/billing/webhooks/paystack`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', 'x-paystack-signature': 'invalid' },
    body,
  });
  assert.equal(badRes.status, 401);

  const okRes = await fetch(`${baseUrl}/api/billing/webhooks/paystack`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', 'x-paystack-signature': sig },
    body,
  });
  assert.equal(okRes.status, 200);

  const sub = await (await fetch(`${baseUrl}/api/billing/subscription/user_okrika_1`)).json();
  assert.equal(sub.active, true);
  assert.equal(sub.plan, 'annual');
  assert.equal(sub.provider, 'paystack');
});

test('Flutterwave webhook verifies verif-hash and activates user subscription + payment ledger', async () => {
  const payload = JSON.stringify({
    event: 'charge.completed',
    meta_data: { uid: 'user_flw_1', plan: 'monthly' },
    data: {
      status: 'successful',
      amount: 2500,
      currency: 'NGN',
      tx_ref: 'FLW-TEST-REF-001',
      customer: { email: 'flw@wakirike.org', name: 'Tamuno' },
    },
  });

  const badRes = await fetch(`${baseUrl}/api/billing/webhooks/flutterwave`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', 'verif-hash': 'wrong' },
    body: payload,
  });
  assert.equal(badRes.status, 401);

  const okRes = await fetch(`${baseUrl}/api/billing/webhooks/flutterwave`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', 'verif-hash': FLUTTERWAVE_HASH },
    body: payload,
  });
  assert.equal(okRes.status, 200);

  const sub = await (await fetch(`${baseUrl}/api/billing/subscription/user_flw_1`)).json();
  assert.equal(sub.active, true);
  assert.equal(sub.plan, 'monthly');
  assert.equal(sub.provider, 'flutterwave');
});

test('Learner sync, manual bank-transfer payment, overview analytics, and CSV exports', async () => {
  // 1. App reports a registered learner
  const syncRes = await fetch(`${baseUrl}/api/learners/sync`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({
      uid: 'uid_learner_2',
      email: 'ada@wakirike.org',
      name: 'Ada Okrika',
      platform: 'android',
      xp: 120,
      completedLessonsCount: 4,
      learnedWordsCount: 32,
      streak: 5,
    }),
  });
  assert.equal(syncRes.status, 200);

  // 2. Admin records an offline bank-transfer payment & grants monthly plan
  const grantRes = await fetch(`${baseUrl}/api/admin/learners/grant`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', 'X-Admin-Key': ADMIN_KEY },
    body: JSON.stringify({
      uid: 'uid_learner_2',
      email: 'ada@wakirike.org',
      name: 'Ada Okrika',
      plan: 'monthly',
      amount: 2500,
      currency: 'NGN',
      reference: 'GTB-2026-001',
      provider: 'bank_transfer',
    }),
  });
  assert.equal(grantRes.status, 200);

  // 3. Overview analytics shows total users, paid users, revenue, payments, and audit logs
  const ovRes = await fetch(`${baseUrl}/api/admin/overview`, {
    headers: { 'X-Admin-Key': ADMIN_KEY },
  });
  assert.equal(ovRes.status, 200);
  const ov = await ovRes.json();
  assert.ok(ov.analytics.totalUsers >= 2);
  assert.ok(ov.analytics.paidUsers >= 2);
  assert.ok(ov.analytics.revenueNgn >= 22500);
  assert.ok(ov.payments.length >= 2);
  assert.ok(ov.auditLogs.length >= 1);

  // 4. CSV exports return valid downloadable CSV
  const usersCsv = await fetch(`${baseUrl}/api/admin/export/learners.csv`, {
    headers: { 'X-Admin-Key': ADMIN_KEY },
  });
  assert.equal(usersCsv.status, 200);
  assert.ok((await usersCsv.text()).includes('ada@wakirike.org'));

  const payCsv = await fetch(`${baseUrl}/api/admin/export/payments.csv`, {
    headers: { 'X-Admin-Key': ADMIN_KEY },
  });
  assert.equal(payCsv.status, 200);
  assert.ok((await payCsv.text()).includes('GTB-2026-001'));
});
