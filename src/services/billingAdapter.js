const db = require('../db');

const ALLOWED_PROVIDERS = ['trial', 'manual', 'stripe', 'fpx'];

async function activateTenantSubscription({
  tenantCode,
  resellerId = null,
  provider = 'trial',
  planCode = 'cloud_pbx_starter',
  seatCount = 5,
  trialDays = 14,
}) {
  const safeProvider = ALLOWED_PROVIDERS.includes(provider) ? provider : 'trial';
  const isTrial = safeProvider === 'trial';
  const billingCycle = isTrial ? 'trial' : 'monthly';
  const status = isTrial ? 'trialing' : 'active';

  const existing = await db.query(
    'SELECT id FROM subscriptions WHERE tenant_code = $1 ORDER BY id DESC LIMIT 1',
    [tenantCode]
  );

  if (existing.rows.length > 0) {
    const updated = await db.query(
      `UPDATE subscriptions
       SET provider = $1,
           plan_code = $2,
           seat_count = $3,
           billing_cycle = $4,
           status = $5,
           trial_ends_at = CASE WHEN $6 THEN NOW() + ($7 || ' days')::interval ELSE trial_ends_at END,
           expires_at = NOW() + ($7 || ' days')::interval,
           updated_at = NOW()
       WHERE id = $8
       RETURNING *`,
      [safeProvider, planCode, seatCount, billingCycle, status, isTrial, String(trialDays), existing.rows[0].id]
    );
    return updated.rows[0];
  }

  const inserted = await db.query(
    `INSERT INTO subscriptions (
       tenant_code, reseller_id, provider, plan_code, seat_count,
       billing_cycle, status, trial_ends_at, expires_at
     )
     VALUES (
       $1, $2, $3, $4, $5, $6, $7,
       CASE WHEN $8 THEN NOW() + ($9 || ' days')::interval ELSE NULL END,
       NOW() + ($9 || ' days')::interval
     )
     RETURNING *`,
    [tenantCode, resellerId, safeProvider, planCode, seatCount, billingCycle, status, isTrial, String(trialDays)]
  );

  return inserted.rows[0];
}

async function getTenantSubscription(tenantCode) {
  const res = await db.query(
    'SELECT * FROM subscriptions WHERE tenant_code = $1 ORDER BY id DESC LIMIT 1',
    [tenantCode]
  );
  return res.rows[0] || null;
}

module.exports = {
  activateTenantSubscription,
  getTenantSubscription,
};
