// Cloudflare Pages Function: GET /api/billing/subscription-status
// Checks Paystack, Flutterwave, and Credo (by saved refs) for an active Monthly/Annual subscription.
const CORS_HEADERS = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Methods': 'GET, OPTIONS',
  'Access-Control-Allow-Headers': 'Content-Type',
  'Content-Type': 'application/json; charset=utf-8',
};

function json(data, status = 200) {
  return new Response(JSON.stringify(data), { status, headers: CORS_HEADERS });
}

function computeExpiryFromCapture(paidAtMs, plan) {
  const d = new Date(paidAtMs);
  if (plan === 'annual') d.setFullYear(d.getFullYear() + 1);
  else d.setMonth(d.getMonth() + 1);
  return d.getTime();
}

export async function onRequest({ request, env }) {
  if (request.method === 'OPTIONS') return new Response(null, { status: 204, headers: CORS_HEADERS });

  const url = new URL(request.url);
  const email = String(url.searchParams.get('email') || '').trim().toLowerCase();
  const uid = String(url.searchParams.get('uid') || '').trim();
  const credoRefsRaw = String(url.searchParams.get('credoRefs') || '').trim();
  if (!email && !uid) return json({ error: 'email or uid is required' }, 400);

  const now = Date.now();
  let best = null;

  // 1. Paystack
  const paystackKey = String(env.PAYSTACK_SECRET_KEY || '').trim();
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
            metaPlan === 'annual' || ref.includes('ANNUAL') || Number(tx.amount || 0) >= 1000000 ? 'annual' : 'monthly';
          const capturedAt = tx.paid_at ? Date.parse(tx.paid_at) : tx.created_at ? Date.parse(tx.created_at) : now;
          const paidAtMs = Number.isFinite(capturedAt) ? capturedAt : now;
          const expiresAt = computeExpiryFromCapture(paidAtMs, plan);

          if (!best || expiresAt > best.expiresAt) {
            best = { plan, active: expiresAt > now, paidAt: paidAtMs, expiresAt, provider: 'paystack', willRenew: false, reference: ref };
          }
        }
      }
    } catch {}
  }

  // 2. Flutterwave
  const flwKey = String(env.FLUTTERWAVE_SECRET_KEY || '').trim();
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
            best = { plan, active: expiresAt > now, paidAt: paidAtMs, expiresAt, provider: 'flutterwave', willRenew: false, reference: ref };
          }
        }
      }
    } catch {}
  }

  // 3. Credo (verified by saved refs)
  const credoKey = String(env.CREDO_SECRET_KEY || '').trim();
  if (credoKey && credoRefsRaw) {
    const credoBase = env.CREDO_BASE_URL
      ? String(env.CREDO_BASE_URL).replace(/\/+$/, '')
      : credoKey.startsWith('0PRI') || credoKey.startsWith('0PUB')
        ? 'https://api.credodemo.com'
        : 'https://api.credocentral.com';
    const refs = credoRefsRaw.split(',').map((r) => r.trim()).filter(Boolean).slice(-10);
    for (const ref of refs) {
      try {
        const res = await fetch(`${credoBase}/transaction/${encodeURIComponent(ref)}/verify`, {
          headers: { Authorization: credoKey, 'Content-Type': 'application/json' },
        });
        const payload = await res.json();
        const tx = payload?.data;
        if (!res.ok || !tx) continue;
        const succeeded =
          tx.status === 0 ||
          String(tx.status).toLowerCase() === 'successful' ||
          String(tx.status).toLowerCase() === 'success';
        if (!succeeded) continue;

        const txEmail = String(
          tx.metadata?.email || tx.customer?.customerEmail || tx.customer?.email || tx.customerEmail || '',
        ).trim().toLowerCase();
        const txUid = String(tx.metadata?.uid || '').trim();
        if ((uid && txUid && txUid !== uid) || (email && txEmail && txEmail !== email)) continue;

        const combinedRef = `${tx.businessRef || ''} ${tx.transRef || ''} ${ref}`.toUpperCase();
        const metaPlan = tx.metadata?.plan;
        const rawAmount = Number(tx.transAmount ?? tx.debitedAmount ?? 0);
        const plan =
          metaPlan === 'annual' || combinedRef.includes('ANNUAL') || rawAmount >= 1000000 || (rawAmount >= 10000 && rawAmount < 100000)
            ? 'annual'
            : 'monthly';
        const capturedAt = tx.transactionDate ? Date.parse(tx.transactionDate) : now;
        const paidAtMs = Number.isFinite(capturedAt) ? capturedAt : now;
        const expiresAt = computeExpiryFromCapture(paidAtMs, plan);

        if (!best || expiresAt > best.expiresAt) {
          best = { plan, active: expiresAt > now, paidAt: paidAtMs, expiresAt, provider: 'credo', willRenew: false, reference: tx.transRef || ref };
        }
      } catch {}
    }
  }

  if (!best || !best.active) {
    return json({ plan: 'free', active: false, expiresAt: best?.expiresAt ?? null, provider: 'none', willRenew: false });
  }

  return json(best);
}
