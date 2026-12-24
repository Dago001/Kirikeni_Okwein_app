// Netlify Function: initializes a Credo payment transaction.
// Automatically selects Sandbox (api.credodemo.com) for 0PUB... keys
// and Live (api.credocentral.com) for 1PUB... keys.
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

function credoBaseUrl(key) {
  if (process.env.CREDO_BASE_URL) {
    return process.env.CREDO_BASE_URL.replace(/\/+$/, '');
  }
  return key.startsWith('0PUB') || key.startsWith('0PRI')
    ? 'https://api.credodemo.com'
    : 'https://api.credocentral.com';
}

export async function handler(event) {
  if (event.httpMethod === 'OPTIONS') {
    return { statusCode: 204, headers: CORS_HEADERS, body: '' };
  }
  if (event.httpMethod !== 'POST') {
    return { statusCode: 405, headers: CORS_HEADERS, body: JSON.stringify({ error: 'Method not allowed' }) };
  }

  const publicKey = String(process.env.CREDO_PUBLIC_KEY || '').trim();
  if (!publicKey) {
    return {
      statusCode: 500,
      headers: CORS_HEADERS,
      body: JSON.stringify({
        error: 'CREDO_PUBLIC_KEY is not set in Netlify Environment Variables yet. Add your Credo Public Key (0PUB... for demo or 1PUB... for live) in Netlify.',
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
  const name = String(body.name || 'Kirikeni Learner').trim();
  const rawCallback = String(body.callbackUrl || 'https://language.wakirike.org').trim();
  const callbackUrl = rawCallback.includes('gateway=credo')
    ? rawCallback
    : `${rawCallback}${rawCallback.includes('?') ? '&' : '?'}gateway=credo`;

  if (!email) {
    return {
      statusCode: 400,
      headers: CORS_HEADERS,
      body: JSON.stringify({ error: 'Signed-in user email is required for Credo checkout.' }),
    };
  }

  const amount = PLAN_AMOUNTS_KOBO[plan];
  const reference = `KIRIKENI_CREDO_${plan.toUpperCase()}_${Date.now()}_${Math.random().toString(36).slice(2, 8)}`;
  const baseUrl = credoBaseUrl(publicKey);

  try {
    const res = await fetch(`${baseUrl}/transaction/initialize`, {
      method: 'POST',
      headers: {
        Authorization: publicKey,
        'Content-Type': 'application/json',
      },
      body: JSON.stringify({
        amount,
        email,
        currency: 'NGN',
        bearer: 0,
        channels: ['CARD', 'BANK'],
        initializeAccount: 0,
        reference,
        callbackUrl,
        customerFirstName: name.split(/\s+/)[0] || 'Kirikeni',
        customerLastName: name.split(/\s+/).slice(1).join(' ') || 'Learner',
        metadata: {
          uid,
          plan,
          email,
          app: 'kirikeni_okwein_2',
        },
      }),
    });

    const data = await res.json();
    const authUrl = data?.data?.authorizationUrl;
    if (!res.ok || !authUrl) {
      return {
        statusCode: res.status || 400,
        headers: CORS_HEADERS,
        body: JSON.stringify({ error: data?.message || data?.error || 'Credo could not initialize checkout.' }),
      };
    }

    return {
      statusCode: 200,
      headers: CORS_HEADERS,
      body: JSON.stringify({
        authorization_url: authUrl,
        reference: data.data.reference || reference,
        credoReference: data.data.credoReference || '',
        testMode: publicKey.startsWith('0PUB'),
      }),
    };
  } catch (err) {
    return {
      statusCode: 500,
      headers: CORS_HEADERS,
      body: JSON.stringify({ error: err.message || 'Credo request failed' }),
    };
  }
}
