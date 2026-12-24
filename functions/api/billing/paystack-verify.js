// Cloudflare Pages Function: GET /api/billing/paystack-verify
const CORS_HEADERS = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Methods': 'GET, OPTIONS',
  'Access-Control-Allow-Headers': 'Content-Type',
  'Content-Type': 'application/json; charset=utf-8',
};

function json(data, status = 200) {
  return new Response(JSON.stringify(data), { status, headers: CORS_HEADERS });
}

export async function onRequest({ request, env }) {
  if (request.method === 'OPTIONS') return new Response(null, { status: 204, headers: CORS_HEADERS });

  const secretKey = String(env.PAYSTACK_SECRET_KEY || '').trim();
  if (!secretKey) return json({ error: 'PAYSTACK_SECRET_KEY is not configured in Cloudflare Pages.' }, 500);

  const reference = String(new URL(request.url).searchParams.get('reference') || '').trim();
  if (!reference) return json({ error: 'reference query parameter is required.' }, 400);

  try {
    const res = await fetch(`https://api.paystack.co/transaction/verify/${encodeURIComponent(reference)}`, {
      headers: { Authorization: `Bearer ${secretKey}` },
    });
    const payload = await res.json();
    if (!res.ok || !payload.status || !payload.data) {
      return json({ verified: false, error: payload.message || 'Verification failed' }, 400);
    }

    const tx = payload.data;
    if (tx.status !== 'success') return json({ verified: false, status: tx.status });

    const metaPlan = tx.metadata?.plan;
    const plan = metaPlan === 'monthly' || tx.amount < 1000000 ? 'monthly' : 'annual';
    const capturedMs = tx.paid_at ? Date.parse(tx.paid_at) : Date.now();
    const expDate = new Date(Number.isFinite(capturedMs) ? capturedMs : Date.now());
    if (plan === 'annual') expDate.setFullYear(expDate.getFullYear() + 1);
    else expDate.setMonth(expDate.getMonth() + 1);
    const expiresAt = expDate.getTime();

    return json({
      verified: true,
      plan,
      active: expiresAt > Date.now(),
      expiresAt,
      provider: 'paystack',
      willRenew: false,
      reference: tx.reference,
      amount: tx.amount / 100,
      currency: tx.currency || 'NGN',
      email: tx.customer?.email || '',
      uid: tx.metadata?.uid || '',
    });
  } catch (err) {
    return json({ verified: false, error: err.message || 'Paystack verify error' }, 500);
  }
}
