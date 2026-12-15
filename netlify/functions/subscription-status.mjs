// Netlify Function: checks Paystack (and Flutterwave if configured) for an active
// Monthly (1 month from capture) or Annual (1 year from capture) subscription for a user.
const CORS_HEADERS = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Methods': 'GET, OPTIONS',
  'Access-Control-Allow-Headers': 'Content-Type',
  'Content-Type': 'application/json; charset=utf-8',
};

function computeExpiryFromCapture(paidAtMs, plan) {
  const d = new Date(paidAtMs);
  if (plan === 'annual') {
    d.setFullYear(d.getFullYear() + 1);
  } else {
    d.setMonth(d.getMonth() + 1);
  }
  return d.getTime();
}

export async function handler(event) {
  if (event.httpMethod === 'OPTIONS') {
    return { statusCode: 204, headers: CORS_HEADERS, body: '' };
  }

  const email = String(event.queryStringParameters?.email || '').trim().toLowerCase();
  const uid = String(event.queryStringParameters?.uid || '').trim();
  if (!email && !uid) {
    return { statusCode: 400, headers: CORS_HEADERS, body: JSON.stringify({ error: 'email or uid is required' }) };
  }

  const now = Date.now();
  let best = null; // Keep the subscription with the furthest active expiresAt

  // 1. Check Paystack transactions
  const paystackKey = process.env.PAYSTACK_SECRET_KEY;
  if (paystackKey) {
    try {
      const res = await fetch('https://api.paystack.co/transaction?status=success&perPage=100', {
        headers: { Authorization: `Bearer ${paystackKey}` },
      });
      const data = await res.json();
      if (res.ok && data.status && Array.isArray(data.data)) {
        for (const tx of data.data) {
          if (tx.status !== 'success') continue;
          const txEmail = String(tx.customer?.email || '').trim().toLowerCase();
          const txUid = String(tx.metadata?.uid || '').trim();
          const matches = (uid && txUid && txUid === uid) || (email && txEmail && txEmail === email);
          if (!matches) continue;

          const ref = String(tx.reference || '');
          const metaPlan = tx.metadata?.plan;
          const plan =
            metaPlan === 'annual' || ref.includes('ANNUAL') || Number(tx.amount || 0) >= 1000000
              ? 'annual'
              : 'monthly';
          const capturedAt = tx.paid_at ? Date.parse(tx.paid_at) : (tx.created_at ? Date.parse(tx.created_at) : now);
          const paidAtMs = Number.isFinite(capturedAt) ? capturedAt : now;
          const expiresAt = computeExpiryFromCapture(paidAtMs, plan);

          if (!best || expiresAt > best.expiresAt) {
            best = {
              plan,
              active: expiresAt > now,
              paidAt: paidAtMs,
              expiresAt,
              provider: 'paystack',
              willRenew: false,
              reference: ref,
            };
          }
        }
      }
    } catch {
      // Ignore transient provider error and continue checking other providers
    }
  }

  // 2. Check Flutterwave transactions (if configured)
  const flwKey = process.env.FLUTTERWAVE_SECRET_KEY;
  if (flwKey && email) {
    try {
      const res = await fetch(
        `https://api.flutterwave.com/v3/transactions?status=successful&customer_email=${encodeURIComponent(email)}`,
        { headers: { Authorization: `Bearer ${flwKey}` } },
      );
      const data = await res.json();
      if (res.ok && data.status === 'success' && Array.isArray(data.data)) {
        for (const tx of data.data) {
          if (tx.status !== 'successful') continue;
          const ref = String(tx.tx_ref || '');
          const plan = ref.includes('ANNUAL') || Number(tx.amount || 0) >= 10000 ? 'annual' : 'monthly';
          const capturedAt = tx.created_at ? Date.parse(tx.created_at) : now;
          const paidAtMs = Number.isFinite(capturedAt) ? capturedAt : now;
          const expiresAt = computeExpiryFromCapture(paidAtMs, plan);

          if (!best || expiresAt > best.expiresAt) {
            best = {
              plan,
              active: expiresAt > now,
              paidAt: paidAtMs,
              expiresAt,
              provider: 'flutterwave',
              willRenew: false,
              reference: ref,
            };
          }
        }
      }
    } catch {
      // Ignore transient error
    }
  }

  if (!best || !best.active) {
    return {
      statusCode: 200,
      headers: CORS_HEADERS,
      body: JSON.stringify({
        plan: 'free',
        active: false,
        expiresAt: best?.expiresAt ?? null,
        provider: 'none',
        willRenew: false,
      }),
    };
  }

  return {
    statusCode: 200,
    headers: CORS_HEADERS,
    body: JSON.stringify(best),
  };
}
