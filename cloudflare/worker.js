// Cloudflare Worker cho Karaoke Pro - DNT (SePay VietQR tự động + Quản trị VIP thủ công cho Chủ sở hữu)
// KV Binding: VIP_KV -> KARAOKE_VIP_KV
// Environment Variables / Secrets:
//   SEPAY_API_KEY = "KRDNT_SEPAY_2026_9f8a7b6c" (hoặc đặt trong Cloudflare Worker Settings -> Variables)

const OWNER_EMAIL = 'ngoctuk50@gmail.com';
const BANK_CODE = 'MB';
const ACCOUNT_NUMBER = '0345511996';
const ACCOUNT_NAME = 'DUONG NGOC TU';

const PLANS = {
  monthly: { label: 'VIP 1 Tháng', amount: 99000, days: 30 },
  yearly: { label: 'VIP 1 Năm', amount: 599000, days: 365 },
};

const CORS_HEADERS = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Methods': 'GET, POST, OPTIONS',
  'Access-Control-Allow-Headers': 'Content-Type, Authorization',
};

function json(data, status = 200) {
  return new Response(JSON.stringify(data), {
    status,
    headers: { 'Content-Type': 'application/json; charset=utf-8', ...CORS_HEADERS },
  });
}

function normalizeEmail(email) {
  return String(email || '').trim().toLowerCase();
}

function computeVipResponse(email, record) {
  const now = new Date();
  if (email === OWNER_EMAIL) {
    return {
      ok: true,
      isVip: true,
      isOwner: true,
      plan: 'owner',
      expiresAt: null,
      daysLeft: 9999,
      serverTime: now.toISOString(),
    };
  }
  if (!record || !record.expiresAt) {
    return {
      ok: true,
      isVip: false,
      isOwner: false,
      plan: 'free',
      expiresAt: null,
      daysLeft: 0,
      serverTime: now.toISOString(),
    };
  }
  const exp = new Date(record.expiresAt);
  const diffMs = exp.getTime() - now.getTime();
  const isVip = diffMs > 0;
  const daysLeft = isVip ? Math.max(1, Math.ceil(diffMs / 86400000)) : 0;
  return {
    ok: true,
    isVip,
    isOwner: false,
    plan: isVip ? (record.plan || 'monthly') : 'free',
    expiresAt: record.expiresAt,
    daysLeft,
    serverTime: now.toISOString(),
  };
}

async function grantVipDays(env, email, days, plan, mode = 'extend') {
  const key = `vip:${email}`;
  const existing = await env.VIP_KV.get(key, 'json');
  const now = new Date();
  let baseTime = now.getTime();
  if (mode === 'extend' && existing && existing.expiresAt) {
    const oldTime = new Date(existing.expiresAt).getTime();
    if (oldTime > baseTime) baseTime = oldTime;
  }
  const newExp = new Date(baseTime + days * 86400000);
  const record = {
    email,
    plan: plan || (days >= 300 ? 'yearly' : 'monthly'),
    expiresAt: newExp.toISOString(),
    updatedAt: now.toISOString(),
  };
  await env.VIP_KV.put(key, JSON.stringify(record));
  return computeVipResponse(email, record);
}

async function verifyOwnerGoogleToken(request) {
  const auth = request.headers.get('Authorization') || '';
  if (!auth.startsWith('Bearer ')) return { ok: false, error: 'Thiếu token xác thực Google.' };
  const token = auth.slice(7).trim();
  if (!token) return { ok: false, error: 'Token xác thực trống.' };

  const resp = await fetch('https://www.googleapis.com/oauth2/v3/userinfo', {
    headers: { Authorization: `Bearer ${token}` },
  });
  if (!resp.ok) {
    return { ok: false, error: 'Phiên đăng nhập Google không hợp lệ hoặc đã hết hạn.' };
  }
  const info = await resp.json();
  const email = normalizeEmail(info.email);
  if (email !== OWNER_EMAIL || info.email_verified !== true) {
    return { ok: false, error: 'Chỉ tài khoản Chủ sở hữu mới có quyền quản trị VIP.' };
  }
  return { ok: true, email };
}

function generateOrderCode() {
  const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  let suffix = '';
  for (let i = 0; i < 6; i++) {
    suffix += chars[Math.floor(Math.random() * chars.length)];
  }
  return `KRDNT${suffix}`;
}

export default {
  async fetch(request, env) {
    if (request.method === 'OPTIONS') {
      return new Response(null, { status: 204, headers: CORS_HEADERS });
    }

    const url = new URL(request.url);
    const path = url.pathname;

    // 1. Kiểm tra trạng thái VIP: GET /api/vip?email=...
    if (request.method === 'GET' && path === '/api/vip') {
      const email = normalizeEmail(url.searchParams.get('email'));
      if (!email) return json({ ok: false, error: 'Thiếu email.' }, 400);
      const record = await env.VIP_KV.get(`vip:${email}`, 'json');
      return json(computeVipResponse(email, record));
    }

    // 2. Tạo đơn thanh toán VietQR: POST /api/order
    if (request.method === 'POST' && path === '/api/order') {
      const body = await request.json().catch(() => ({}));
      const email = normalizeEmail(body.email);
      const planKey = body.plan === 'yearly' ? 'yearly' : 'monthly';
      if (!email) return json({ ok: false, error: 'Thiếu email.' }, 400);

      const plan = PLANS[planKey];
      const code = generateOrderCode();
      const order = {
        code,
        email,
        plan: planKey,
        planLabel: plan.label,
        amount: plan.amount,
        days: plan.days,
        status: 'pending',
        createdAt: new Date().toISOString(),
      };
      await env.VIP_KV.put(`order:${code}`, JSON.stringify(order), { expirationTtl: 86400 * 3 });

      const qrUrl =
        `https://qr.sepay.vn/img?acc=${encodeURIComponent(ACCOUNT_NUMBER)}` +
        `&bank=${encodeURIComponent(BANK_CODE)}` +
        `&amount=${plan.amount}` +
        `&des=${encodeURIComponent(code)}`;

      return json({
        ok: true,
        code,
        plan: planKey,
        planLabel: plan.label,
        amount: plan.amount,
        days: plan.days,
        bankCode: BANK_CODE,
        accountNumber: ACCOUNT_NUMBER,
        accountName: ACCOUNT_NAME,
        qrUrl,
      });
    }

    // 3. Kiểm tra trạng thái đơn hàng: GET /api/order?code=...
    if (request.method === 'GET' && path === '/api/order') {
      const code = String(url.searchParams.get('code') || '').trim().toUpperCase();
      if (!code) return json({ ok: false, error: 'Thiếu mã đơn.' }, 400);
      const order = await env.VIP_KV.get(`order:${code}`, 'json');
      if (!order) return json({ ok: false, error: 'Không tìm thấy đơn hàng.' }, 404);
      return json({ ok: true, status: order.status, code: order.code });
    }

    // 4. Webhook SePay tự động kích hoạt VIP: POST /webhook/sepay
    if (request.method === 'POST' && path === '/webhook/sepay') {
      const expectedKey = env.SEPAY_API_KEY || 'KRDNT_SEPAY_2026_9f8a7b6c';
      const authHeader = request.headers.get('Authorization') || '';
      if (expectedKey && authHeader !== `Apikey ${expectedKey}`) {
        return json({ ok: false, error: 'Unauthorized' }, 401);
      }

      const payload = await request.json().catch(() => ({}));
      const content = String(payload.content || payload.description || '').toUpperCase();
      const amount = Number(payload.transferAmount || payload.amount || 0);
      const transferType = String(payload.transferType || 'in').toLowerCase();

      if (transferType !== 'in' || amount <= 0) {
        return json({ ok: true, ignored: true });
      }

      const txId = payload.id ? String(payload.id) : '';
      if (txId) {
        const seenTx = await env.VIP_KV.get(`sepay_tx:${txId}`);
        if (seenTx) {
          return json({ ok: true, duplicateTx: true });
        }
      }

      const match = content.match(/KRDNT[A-Z0-9]{6}/);
      if (!match) {
        return json({ ok: true, matched: false });
      }

      const code = match[0];
      const orderKey = `order:${code}`;
      const order = await env.VIP_KV.get(orderKey, 'json');
      if (!order) {
        return json({ ok: true, matched: false, reason: 'order_not_found' });
      }
      if (order.status === 'paid') {
        return json({ ok: true, alreadyPaid: true });
      }
      if (amount < order.amount) {
        return json({ ok: true, matched: false, reason: 'insufficient_amount' });
      }

      await grantVipDays(env, order.email, order.days, order.plan, 'extend');
      order.status = 'paid';
      order.paidAt = new Date().toISOString();
      order.sepayId = payload.id || null;
      await env.VIP_KV.put(orderKey, JSON.stringify(order), { expirationTtl: 86400 * 30 });
      if (txId) {
        await env.VIP_KV.put(`sepay_tx:${txId}`, code, { expirationTtl: 86400 * 90 });
      }

      return json({ ok: true, activated: true, email: order.email, code });
    }

    // 5. Quản trị VIP thủ công (Chỉ Chủ sở hữu - xác thực bằng Google OAuth Bearer Token)
    if (request.method === 'POST' && path === '/api/admin/vip') {
      const authCheck = await verifyOwnerGoogleToken(request);
      if (!authCheck.ok) {
        return json({ ok: false, error: authCheck.error }, 403);
      }

      const body = await request.json().catch(() => ({}));
      const action = String(body.action || '').trim().toLowerCase();
      const targetEmail = normalizeEmail(body.email);

      if (!targetEmail || !targetEmail.includes('@')) {
        return json({ ok: false, error: 'Vui lòng nhập địa chỉ Gmail hợp lệ.' }, 400);
      }

      if (action === 'check') {
        const record = await env.VIP_KV.get(`vip:${targetEmail}`, 'json');
        return json(computeVipResponse(targetEmail, record));
      }

      if (action === 'grant') {
        if (targetEmail === OWNER_EMAIL) {
          return json({ ok: false, error: 'Tài khoản Chủ sở hữu đã là VIP vĩnh viễn.' }, 400);
        }
        const days = Math.min(3650, Math.max(1, Math.round(Number(body.days || 30))));
        const mode = body.mode === 'set' ? 'set' : 'extend';
        const plan = body.plan || (days >= 300 ? 'yearly' : 'monthly');
        const updated = await grantVipDays(env, targetEmail, days, plan, mode);
        return json({ ...updated, action: 'grant', addedDays: days, mode });
      }

      if (action === 'revoke') {
        if (targetEmail === OWNER_EMAIL) {
          return json({ ok: false, error: 'Không thể xóa VIP của tài khoản Chủ sở hữu.' }, 400);
        }
        await env.VIP_KV.delete(`vip:${targetEmail}`);
        return json({
          ...computeVipResponse(targetEmail, null),
          action: 'revoke',
          revoked: true,
        });
      }

      return json({ ok: false, error: 'Hành động không hợp lệ (chỉ hỗ trợ check / grant / revoke).' }, 400);
    }

    return json({ ok: false, error: 'Not Found' }, 404);
  },
};
