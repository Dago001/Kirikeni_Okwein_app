// Cloudflare Pages Function: GET /api/billing/credo-verify
const CORS_HEADERS = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Methods': 'GET, OPTIONS',
  'Access-Control-Allow-Headers': 'Content-Type',
  'Content-Type': 'application/json; charset=utf-8',
};

function json(data, status = 200) {
  return new Response(JSON.stringify(data), { status, headers: CORS_HEADERS });
}

function credoBaseUrl(key, env) {
  if (env.CREDO_BASE_URL) return String(env.CREDO_BASE_URL).replace(/\/+$/, '');
  return key.startsWith('0PRI') || key.startsWith('0PUB')
    ? 'https://api.credodemo.com'
    : 'https://api.credocentral.com';
}

export async function onRequest({ request, env }) {
  if (request.method === 'OPTIONS') return new Response(null, { status: 204, headers: CORS_HEADERS });

  const secretKey = String(env.CREDO_SECRET_KEY || '').trim();
  if (!secretKey) return json({ error: 'CREDO_SECRET_KEY is not configured in Cloudflare Pages.' }, 500);

  const url = new URL(request.url);
  const reference = String(
    url.searchParams.get('transRef') || url.searchParams.get('reference') || url.searchParams.get('credoReference') || '',
  ).trim();
  if (!reference) return json({ error: 'transRef or reference query parameter is required.' }, 400);

  const baseUrl = credoBaseUrl(secretKey, env);

  try {
    const res = await fetch(`${baseUrl}/transaction/${encodeURIComponent(reference)}/verify`, {
      headers: { Authorization: secretKey, 'Content-Type': 'application/json' },
    });
    const payload = await res.json();
    const tx = payload?.data;
    if (!res.ok || !tx) {
      return json({ verified: false, error: payload?.message || 'Credo verification failed' }, 400);
    }

    const succeeded =
      tx.status === 0 ||
      String(tx.status).toLowerCase() === 'successful' ||
      String(tx.status).toLowerCase() === 'success';
    if (!succeeded) return json({ verified: false, status: tx.status });

    const combinedRef = `${tx.businessRef || ''} ${tx.transRef || ''} ${reference}`.toUpperCase();
    const metaPlan = tx.metadata?.plan;
    const rawAmount = Number(tx.transAmount ?? tx.debitedAmount ?? 0);
    const isAnnual =
      metaPlan === 'annual' ||
      combinedRef.includes('ANNUAL') ||
      rawAmount >= 1000000 ||
      (rawAmount >= 10000 && rawAmount < 100000);
    const plan = isAnnual ? 'annual' : 'monthly';

    const capturedMs = tx.transactionDate ? Date.parse(tx.transactionDate) : Date.now();
    const expDate = new Date(Number.isFinite(capturedMs) ? capturedMs : Date.now());
    if (plan === 'annual') expDate.setFullYear(expDate.getFullYear() + 1);
    else expDate.setMonth(expDate.getMonth() + 1);
    const expiresAt = expDate.getTime();

    const email = String(
      tx.metadata?.email || tx.customer?.customerEmail || tx.customer?.email || tx.customerEmail || '',
    ).trim();

    return json({
      verified: true,
      plan,
      active: expiresAt > Date.now(),
      expiresAt,
      provider: 'credo',
      willRenew: false,
      reference: tx.transRef || reference,
      businessRef: tx.businessRef || '',
      amount: rawAmount >= 100000 ? rawAmount / 100 : rawAmount,
      currency: tx.currencyCode || 'NGN',
      email,
      uid: String(tx.metadata?.uid || '').trim(),
    });
  } catch (err) {
    return json({ verified: false, error: err.message || 'Credo verify error' }, 500);
  }
}
