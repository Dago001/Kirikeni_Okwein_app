// Netlify Function: verifies a Flutterwave v3 transaction_id after redirect back to the app.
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

  const secretKey = process.env.FLUTTERWAVE_SECRET_KEY;
  if (!secretKey) {
    return {
      statusCode: 500,
      headers: CORS_HEADERS,
      body: JSON.stringify({ error: 'FLUTTERWAVE_SECRET_KEY is not configured in Netlify.' }),
    };
  }

  const txId = String(event.queryStringParameters?.transaction_id || '').trim();
  if (!txId) {
    return { statusCode: 400, headers: CORS_HEADERS, body: JSON.stringify({ error: 'transaction_id query parameter is required.' }) };
  }

  try {
    const res = await fetch(`https://api.flutterwave.com/v3/transactions/${encodeURIComponent(txId)}/verify`, {
      headers: { Authorization: `Bearer ${secretKey}` },
    });
    const payload = await res.json();
    if (!res.ok || payload.status !== 'success' || !payload.data) {
      return {
        statusCode: 400,
        headers: CORS_HEADERS,
        body: JSON.stringify({ verified: false, error: payload.message || 'Flutterwave verification failed' }),
      };
    }

    const tx = payload.data;
    if (tx.status !== 'successful') {
      return {
        statusCode: 200,
        headers: CORS_HEADERS,
        body: JSON.stringify({ verified: false, status: tx.status }),
      };
    }

    const metaPlan = tx.meta?.plan;
    const txRef = String(tx.tx_ref || '');
    const plan = metaPlan === 'monthly' || txRef.includes('MONTHLY') ? 'monthly' : 'annual';
    const capturedMs = tx.created_at ? Date.parse(tx.created_at) : Date.now();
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
        provider: 'flutterwave',
        willRenew: false,
        reference: txRef || String(tx.id),
        amount: Number(tx.amount || 0),
        currency: tx.currency || 'NGN',
        email: tx.customer?.email || '',
        uid: tx.meta?.uid || '',
      }),
    };
  } catch (err) {
    return {
      statusCode: 500,
      headers: CORS_HEADERS,
      body: JSON.stringify({ verified: false, error: err.message || 'Flutterwave verify error' }),
    };
  }
}
