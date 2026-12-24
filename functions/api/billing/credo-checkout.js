// Cloudflare Pages Function: POST /api/billing/credo-checkout
// Auto-detects Sandbox (0PUB...) vs Live (1PUB...).
const PLAN_AMOUNTS_KOBO = {
  monthly: 2500 * 100, // ₦2,500
  annual: 20000 * 100, // ₦20,000
};

const CORS_HEADERS = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
  'Access-Control-Allow-Headers': 'Content-Type',
  'Content-Type': 'application/json; charset=utf-8',
};

function json(data, status = 200) {
  return new Response(JSON.stringify(data), { status, headers: CORS_HEADERS });
}

function credoBaseUrl(key, env) {
  if (env.CREDO_BASE_URL) return String(env.CREDO_BASE_URL).replace(/\/+$/, '');
  return key.startsWith('0PUB') || key.startsWith('0PRI')
    ? 'https://api.credodemo.com'
    : 'https://api.credocentral.com';
}

export async function onRequest({ request, env }) {
  if (request.method === 'OPTIONS') return new Response(null, { status: 204, headers: CORS_HEADERS });
  if (request.method !== 'POST') return json({ error: 'Method not allowed' }, 405);

  const publicKey = String(env.CREDO_PUBLIC_KEY || '').trim();
  if (!publicKey) {
    return json(
      { error: 'CREDO_PUBLIC_KEY is not set in Cloudflare Pages Variables yet. Add your Credo Public Key (0PUB... or 1PUB...).' },
      500,
    );
  }

  let body;
  try {
    body = await request.json();
  } catch {
    return json({ error: 'Invalid JSON body' }, 400);
  }

  const plan = body.plan === 'monthly' ? 'monthly' : 'annual';
  const email = String(body.email || '').trim();
  const uid = String(body.uid || '').trim();
  const name = String(body.name || 'Kirikeni Learner').trim();
  const rawCallback = String(body.callbackUrl || 'https://language.wakirike.org').trim();
  const callbackUrl = rawCallback.includes('gateway=credo')
    ? rawCallback
    : `${rawCallback}${rawCallback.includes('?') ? '&' : '?'}gateway=credo`;

  if (!email) return json({ error: 'Signed-in user email is required for Credo checkout.' }, 400);

  const amount = PLAN_AMOUNTS_KOBO[plan];
  const reference = `KIRIKENI_CREDO_${plan.toUpperCase()}_${Date.now()}_${Math.random().toString(36).slice(2, 8)}`;
  const baseUrl = credoBaseUrl(publicKey, env);

  try {
    const res = await fetch(`${baseUrl}/transaction/initialize`, {
      method: 'POST',
      headers: { Authorization: publicKey, 'Content-Type': 'application/json' },
      body: JSON.stringify({
        amount,
        email,
        currency: 'NGN',
        bearer: 0,
        channels: ['CARD', 'BANK'],
        initializeAccount: 0,
        reference,
        callbackUrl,
        customerFirstName: name.split(/\s+/)[0] || 'Kirikeni',
        customerLastName: name.split(/\s+/).slice(1).join(' ') || 'Learner',
        metadata: { uid, plan, email, app: 'kirikeni_okwein_2' },
      }),
    });

    const data = await res.json();
    const authUrl = data?.data?.authorizationUrl;
    if (!res.ok || !authUrl) {
      return json({ error: data?.message || data?.error || 'Credo could not initialize checkout.' }, res.status || 400);
    }

    return json({
      authorization_url: authUrl,
      reference: data.data.reference || reference,
      credoReference: data.data.credoReference || '',
      testMode: publicKey.startsWith('0PUB'),
    });
  } catch (err) {
    return json({ error: err.message || 'Credo request failed' }, 500);
  }
}
