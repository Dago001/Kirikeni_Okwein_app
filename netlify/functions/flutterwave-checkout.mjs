// Netlify Function: initializes a real Flutterwave v3 payment
// Works identically with FLWSECK_TEST-... (Demo/Test Mode) and FLWSECK-... (Live Mode).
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

export async function handler(event) {
  if (event.httpMethod === 'OPTIONS') {
    return { statusCode: 204, headers: CORS_HEADERS, body: '' };
  }
  if (event.httpMethod !== 'POST') {
    return { statusCode: 405, headers: CORS_HEADERS, body: JSON.stringify({ error: 'Method not allowed' }) };
  }

  const secretKey = process.env.FLUTTERWAVE_SECRET_KEY;
  if (!secretKey) {
    return {
      statusCode: 500,
      headers: CORS_HEADERS,
      body: JSON.stringify({
        error: 'FLUTTERWAVE_SECRET_KEY is not set in Netlify Environment Variables yet. Add your Flutterwave Test Secret Key (FLWSECK_TEST-...) in Netlify.',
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
  const currency = body.currency === 'USD' ? 'USD' : 'NGN';
  const email = String(body.email || '').trim();
  const name = String(body.name || 'Kirikeni Learner').trim() || 'Kirikeni Learner';
  const uid = String(body.uid || '').trim();
  const callbackUrl = String(body.callbackUrl || 'https://kirikeni-okwein.netlify.app').trim();

  if (!email) {
    return { statusCode: 400, headers: CORS_HEADERS, body: JSON.stringify({ error: 'Signed-in user email is required for Flutterwave checkout.' }) };
  }

  const amount = PLAN_AMOUNTS[currency][plan];
  const txRef = `KIRIKENI_FLW_${plan.toUpperCase()}_${Date.now()}_${Math.random().toString(36).slice(2, 8)}`;

  try {
    const res = await fetch('https://api.flutterwave.com/v3/payments', {
      method: 'POST',
      headers: {
        Authorization: `Bearer ${secretKey}`,
        'Content-Type': 'application/json',
      },
      body: JSON.stringify({
        tx_ref: txRef,
        amount,
        currency,
        redirect_url: `${callbackUrl.replace(/\/$/, '')}/?gateway=flutterwave`,
        customer: { email, name },
        meta: {
          uid,
          plan,
          app: 'kirikeni_okwein_2',
        },
        customizations: {
          title: 'Kirikeni Okwèin Plus',
          description: plan === 'annual' ? 'Annual Wakirike Language Subscription' : 'Monthly Wakirike Language Subscription',
        },
      }),
    });

    const data = await res.json();
    if (!res.ok || data.status !== 'success' || !data.data?.link) {
      return {
        statusCode: res.status || 400,
        headers: CORS_HEADERS,
        body: JSON.stringify({ error: data.message || 'Flutterwave could not initialize checkout.' }),
      };
    }

    return {
      statusCode: 200,
      headers: CORS_HEADERS,
      body: JSON.stringify({
        authorization_url: data.data.link,
        reference: txRef,
        testMode: secretKey.includes('_TEST'),
      }),
    };
  } catch (err) {
    return {
      statusCode: 500,
      headers: CORS_HEADERS,
      body: JSON.stringify({ error: err.message || 'Flutterwave request failed' }),
    };
  }
}
