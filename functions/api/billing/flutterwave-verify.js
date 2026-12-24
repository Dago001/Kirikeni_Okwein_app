// Cloudflare Pages Function: GET /api/billing/flutterwave-verify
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

  const secretKey = String(env.FLUTTERWAVE_SECRET_KEY || '').trim();
  if (!secretKey) return json({ error: 'FLUTTERWAVE_SECRET_KEY is not configured in Cloudflare Pages.' }, 500);

  const txId = String(new URL(request.url).searchParams.get('transaction_id') || '').trim();
  if (!txId) return json({ error: 'transaction_id query parameter is required.' }, 400);

  try {
    const res = await fetch(`https://api.flutterwave.com/v3/transactions/${encodeURIComponent(txId)}/verify`, {
      headers: { Authorization: `Bearer ${secretKey}` },
    });
    const payload = await res.json();
    if (!res.ok || payload.status !== 'success' || !payload.data) {
      return json({ verified: false, error: payload.message || 'Flutterwave verification failed' }, 400);
    }

    const tx = payload.data;
    if (tx.status !== 'successful') return json({ verified: false, status: tx.status });

    const metaPlan = tx.meta?.plan;
    const txRef = String(tx.tx_ref || '');
    const plan = metaPlan === 'monthly' || txRef.includes('MONTHLY') ? 'monthly' : 'annual';
    const capturedMs = tx.created_at ? Date.parse(tx.created_at) : Date.now();
    const expDate = new Date(Number.isFinite(capturedMs) ? capturedMs : Date.now());
    if (plan === 'annual') expDate.setFullYear(expDate.getFullYear() + 1);
    else expDate.setMonth(expDate.getMonth() + 1);
    const expiresAt = expDate.getTime();

    return json({
      verified: true,
      plan,
      active: expiresAt > Date.now(),
      expiresAt,
      provider: 'flutterwave',
      willRenew: false,
      reference: txRef || String(tx.id),
      amount: Number(tx.amount || 0),
      currency: tx.currency || 'NGN',
      email: tx.customer?.email || '',
      uid: tx.meta?.uid || '',
    });
  } catch (err) {
    return json({ verified: false, error: err.message || 'Flutterwave verify error' }, 500);
  }
}
