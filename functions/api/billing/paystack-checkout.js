// Cloudflare Pages Function: POST /api/billing/paystack-checkout
const PLAN_AMOUNTS_KOBO = {
  monthly: 2500 * 100,
  annual: 20000 * 100,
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

export async function onRequest({ request, env }) {
  if (request.method === 'OPTIONS') return new Response(null, { status: 204, headers: CORS_HEADERS });
  if (request.method !== 'POST') return json({ error: 'Method not allowed' }, 405);

  const secretKey = String(env.PAYSTACK_SECRET_KEY || '').trim();
  if (!secretKey) return json({ error: 'PAYSTACK_SECRET_KEY is not set in Cloudflare Pages Variables.' }, 500);

  let body;
  try {
    body = await request.json();
  } catch {
    return json({ error: 'Invalid JSON body' }, 400);
  }

  const plan = body.plan === 'monthly' ? 'monthly' : 'annual';
  const email = String(body.email || '').trim();
  const uid = String(body.uid || '').trim();
  const callbackUrl = String(body.callbackUrl || 'https://language.wakirike.org').trim();
  if (!email) return json({ error: 'Signed-in user email is required for Paystack checkout.' }, 400);

  const amount = PLAN_AMOUNTS_KOBO[plan];
  const reference = `KIRIKENI_${plan.toUpperCase()}_${Date.now()}_${Math.random().toString(36).slice(2, 8)}`;

  try {
    const res = await fetch('https://api.paystack.co/transaction/initialize', {
      method: 'POST',
      headers: { Authorization: `Bearer ${secretKey}`, 'Content-Type': 'application/json' },
      body: JSON.stringify({
        email,
        amount,
        currency: 'NGN',
        reference,
        callback_url: callbackUrl,
        metadata: { uid, plan, app: 'kirikeni_okwein_2' },
      }),
    });

    const data = await res.json();
    if (!res.ok || !data.status) {
      return json({ error: data.message || 'Paystack could not initialize checkout.' }, res.status || 400);
    }

    return json({
      authorization_url: data.data.authorization_url,
      access_code: data.data.access_code,
      reference: data.data.reference,
      testMode: secretKey.startsWith('sk_test_') || secretKey.startsWith('rk_test_'),
    });
  } catch (err) {
    return json({ error: err.message || 'Paystack request failed' }, 500);
  }
}
