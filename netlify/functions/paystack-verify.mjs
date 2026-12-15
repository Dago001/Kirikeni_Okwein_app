// Netlify Function: verifies a Paystack transaction reference after redirect back to the app.
const CORS_HEADERS = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Methods': 'GET, OPTIONS',
  'Access-Control-Allow-Headers': 'Content-Type',
  'Content-Type': 'application/json; charset=utf-8',
};

export async function handler(event) {
  if (event.httpMethod === 'OPTIONS') {
    return { statusCode: 204, headers: CORS_HEADERS, body: '' };
  }

  const secretKey = process.env.PAYSTACK_SECRET_KEY;
  if (!secretKey) {
    return {
      statusCode: 500,
      headers: CORS_HEADERS,
      body: JSON.stringify({ error: 'PAYSTACK_SECRET_KEY is not configured in Netlify.' }),
    };
  }

  const reference = String(event.queryStringParameters?.reference || '').trim();
  if (!reference) {
    return { statusCode: 400, headers: CORS_HEADERS, body: JSON.stringify({ error: 'reference query parameter is required.' }) };
  }

  try {
    const res = await fetch(`https://api.paystack.co/transaction/verify/${encodeURIComponent(reference)}`, {
      headers: { Authorization: `Bearer ${secretKey}` },
    });
    const payload = await res.json();
    if (!res.ok || !payload.status || !payload.data) {
      return {
        statusCode: 400,
        headers: CORS_HEADERS,
        body: JSON.stringify({ verified: false, error: payload.message || 'Verification failed' }),
      };
    }

    const tx = payload.data;
    if (tx.status !== 'success') {
      return {
        statusCode: 200,
        headers: CORS_HEADERS,
        body: JSON.stringify({ verified: false, status: tx.status }),
      };
    }

    const metaPlan = tx.metadata?.plan;
    const plan = metaPlan === 'monthly' || tx.amount < 1000000 ? 'monthly' : 'annual';
    const capturedMs = tx.paid_at ? Date.parse(tx.paid_at) : Date.now();
    const expDate = new Date(Number.isFinite(capturedMs) ? capturedMs : Date.now());
    if (plan === 'annual') {
      expDate.setFullYear(expDate.getFullYear() + 1);
    } else {
      expDate.setMonth(expDate.getMonth() + 1);
    }
    const expiresAt = expDate.getTime();

    return {
      statusCode: 200,
      headers: CORS_HEADERS,
      body: JSON.stringify({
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
      }),
    };
  } catch (err) {
    return {
      statusCode: 500,
      headers: CORS_HEADERS,
      body: JSON.stringify({ verified: false, error: err.message || 'Paystack verify error' }),
    };
  }
}
