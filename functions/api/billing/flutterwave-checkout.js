// Cloudflare Pages Function: POST /api/billing/flutterwave-checkout
const PLAN_AMOUNTS = {
  NGN: { monthly: 2500, annual: 20000 },
  USD: { monthly: 4.99, annual: 39.99 },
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

  const secretKey = String(env.FLUTTERWAVE_SECRET_KEY || '').trim();
  if (!secretKey) return json({ error: 'FLUTTERWAVE_SECRET_KEY is not set in Cloudflare Pages Variables.' }, 500);

  let body;
  try {
    body = await request.json();
  } catch {
    return json({ error: 'Invalid JSON body' }, 400);
  }

  const plan = body.plan === 'monthly' ? 'monthly' : 'annual';
  const currency = body.currency === 'USD' ? 'USD' : 'NGN';
  const email = String(body.email || '').trim();
  const name = String(body.name || 'Kirikeni Learner').trim() || 'Kirikeni Learner';
  const uid = String(body.uid || '').trim();
  const callbackUrl = String(body.callbackUrl || 'https://language.wakirike.org').trim();
  if (!email) return json({ error: 'Signed-in user email is required for Flutterwave checkout.' }, 400);

  const amount = PLAN_AMOUNTS[currency][plan];
  const txRef = `KIRIKENI_FLW_${plan.toUpperCase()}_${Date.now()}_${Math.random().toString(36).slice(2, 8)}`;

  try {
    const res = await fetch('https://api.flutterwave.com/v3/payments', {
      method: 'POST',
      headers: { Authorization: `Bearer ${secretKey}`, 'Content-Type': 'application/json' },
      body: JSON.stringify({
        tx_ref: txRef,
        amount,
        currency,
        redirect_url: `${callbackUrl.replace(/\/$/, '')}/?gateway=flutterwave`,
        customer: { email, name },
        meta: { uid, plan, app: 'kirikeni_okwein_2' },
        customizations: {
          title: 'Kirikeni Okwèin Plus',
          description: plan === 'annual' ? 'Annual Wakirike Language Subscription' : 'Monthly Wakirike Language Subscription',
        },
      }),
    });

    const data = await res.json();
    if (!res.ok || data.status !== 'success' || !data.data?.link) {
      return json({ error: data.message || 'Flutterwave could not initialize checkout.' }, res.status || 400);
    }

    return json({
      authorization_url: data.data.link,
      reference: txRef,
      testMode: secretKey.includes('_TEST'),
    });
  } catch (err) {
    return json({ error: err.message || 'Flutterwave request failed' }, 500);
  }
}
