// Netlify Function: initializes a real Paystack transaction (works with sk_test_... or sk_live_...).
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

export async function handler(event) {
  if (event.httpMethod === 'OPTIONS') {
    return { statusCode: 204, headers: CORS_HEADERS, body: '' };
  }
  if (event.httpMethod !== 'POST') {
    return { statusCode: 405, headers: CORS_HEADERS, body: JSON.stringify({ error: 'Method not allowed' }) };
  }

  const secretKey = process.env.PAYSTACK_SECRET_KEY;
  if (!secretKey) {
    return {
      statusCode: 500,
      headers: CORS_HEADERS,
      body: JSON.stringify({
        error: 'PAYSTACK_SECRET_KEY is not set in Netlify Environment Variables yet. Add your Paystack Test Secret Key (sk_test_...) in Netlify.',
      }),
    };
  }

  let body;
  try {
    body = JSON.parse(event.body || '{}');
  } catch {
    return { statusCode: 400, headers: CORS_HEADERS, body: JSON.stringify({ error: 'Invalid JSON body' }) };
  }

  const plan = body.plan === 'monthly' ? 'monthly' : 'annual';
  const email = String(body.email || '').trim();
  const uid = String(body.uid || '').trim();
  const callbackUrl = String(body.callbackUrl || 'https://kirikeni-okwein.netlify.app').trim();

  if (!email) {
    return { statusCode: 400, headers: CORS_HEADERS, body: JSON.stringify({ error: 'Signed-in user email is required for Paystack checkout.' }) };
  }

  const amount = PLAN_AMOUNTS_KOBO[plan];
  const reference = `KIRIKENI_${plan.toUpperCase()}_${Date.now()}_${Math.random().toString(36).slice(2, 8)}`;

  try {
    const res = await fetch('https://api.paystack.co/transaction/initialize', {
      method: 'POST',
      headers: {
        Authorization: `Bearer ${secretKey}`,
        'Content-Type': 'application/json',
      },
      body: JSON.stringify({
        email,
        amount,
        currency: 'NGN',
        reference,
        callback_url: callbackUrl,
        metadata: {
          uid,
          plan,
          app: 'kirikeni_okwein_2',
        },
      }),
    });

    const data = await res.json();
    if (!res.ok || !data.status) {
      return {
        statusCode: res.status || 400,
        headers: CORS_HEADERS,
        body: JSON.stringify({ error: data.message || 'Paystack could not initialize checkout.' }),
      };
    }

    return {
      statusCode: 200,
      headers: CORS_HEADERS,
      body: JSON.stringify({
        authorization_url: data.data.authorization_url,
        access_code: data.data.access_code,
        reference: data.data.reference,
        testMode: secretKey.startsWith('sk_test_') || secretKey.startsWith('rk_test_'),
      }),
    };
  } catch (err) {
    return {
      statusCode: 500,
      headers: CORS_HEADERS,
      body: JSON.stringify({ error: err.message || 'Paystack request failed' }),
    };
  }
}
