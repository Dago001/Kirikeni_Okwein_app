// Netlify Function: verifies a Credo transaction reference after redirect back to the app.
// Automatically selects Sandbox (api.credodemo.com) for 0PRI... keys
// and Live (api.credocentral.com) for 1PRI... keys.
const CORS_HEADERS = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Methods': 'GET, OPTIONS',
  'Access-Control-Allow-Headers': 'Content-Type',
  'Content-Type': 'application/json; charset=utf-8',
};

function credoBaseUrl(key) {
  if (process.env.CREDO_BASE_URL) {
    return process.env.CREDO_BASE_URL.replace(/\/+$/, '');
  }
  return key.startsWith('0PRI') || key.startsWith('0PUB')
    ? 'https://api.credodemo.com'
    : 'https://api.credocentral.com';
}

export async function handler(event) {
  if (event.httpMethod === 'OPTIONS') {
    return { statusCode: 204, headers: CORS_HEADERS, body: '' };
  }

  const secretKey = String(process.env.CREDO_SECRET_KEY || '').trim();
  if (!secretKey) {
    return {
      statusCode: 500,
      headers: CORS_HEADERS,
      body: JSON.stringify({ error: 'CREDO_SECRET_KEY is not configured in Netlify.' }),
    };
  }

  const reference = String(
    event.queryStringParameters?.transRef ||
      event.queryStringParameters?.reference ||
      event.queryStringParameters?.credoReference ||
      '',
  ).trim();
  if (!reference) {
    return {
      statusCode: 400,
      headers: CORS_HEADERS,
      body: JSON.stringify({ error: 'transRef or reference query parameter is required.' }),
    };
  }

  const baseUrl = credoBaseUrl(secretKey);

  try {
    const res = await fetch(`${baseUrl}/transaction/${encodeURIComponent(reference)}/verify`, {
      headers: {
        Authorization: secretKey,
        'Content-Type': 'application/json',
      },
    });
    const payload = await res.json();
    const tx = payload?.data;
    if (!res.ok || !tx) {
      return {
        statusCode: 400,
        headers: CORS_HEADERS,
        body: JSON.stringify({ verified: false, error: payload?.message || 'Credo verification failed' }),
      };
    }

    // In Credo's API, data.status === 0 means successful payment.
    const succeeded = tx.status === 0 || String(tx.status).toLowerCase() === 'successful' || String(tx.status).toLowerCase() === 'success';
    if (!succeeded) {
      return {
        statusCode: 200,
        headers: CORS_HEADERS,
        body: JSON.stringify({ verified: false, status: tx.status }),
      };
    }

    const combinedRef = `${tx.businessRef || ''} ${tx.transRef || ''} ${reference}`.toUpperCase();
    const metaPlan = tx.metadata?.plan;
    const rawAmount = Number(tx.transAmount ?? tx.debitedAmount ?? 0);
    // Credo returns transAmount in kobo (e.g. 250000 for ₦2,500, 2000000 for ₦20,000) or occasionally naira.
    const isAnnual =
      metaPlan === 'annual' ||
      combinedRef.includes('ANNUAL') ||
      rawAmount >= 1000000 ||
      (rawAmount >= 10000 && rawAmount < 100000);
    const plan = isAnnual ? 'annual' : 'monthly';

    const capturedMs = tx.transactionDate ? Date.parse(tx.transactionDate) : Date.now();
    const expDate = new Date(Number.isFinite(capturedMs) ? capturedMs : Date.now());
    if (plan === 'annual') {
      expDate.setFullYear(expDate.getFullYear() + 1);
    } else {
      expDate.setMonth(expDate.getMonth() + 1);
    }
    const expiresAt = expDate.getTime();

    const email = String(
      tx.metadata?.email || tx.customer?.customerEmail || tx.customer?.email || tx.customerEmail || '',
    ).trim();

    return {
      statusCode: 200,
      headers: CORS_HEADERS,
      body: JSON.stringify({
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
      }),
    };
  } catch (err) {
    return {
      statusCode: 500,
      headers: CORS_HEADERS,
      body: JSON.stringify({ verified: false, error: err.message || 'Credo verify error' }),
    };
  }
}
