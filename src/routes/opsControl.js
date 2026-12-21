const express = require('express');
const crypto = require('crypto');
const db = require('../db');
const { requireAuth, requireRole } = require('../middleware/auth');
const fusionBridge = require('../services/fusionpbx_bridge');
const billingAdapter = require('../services/billingAdapter');

const router = express.Router();

const PLAN_PRESETS = {
  starter: {
    label: 'Starter Cloud (1-5 Seats)',
    monthly_myr: 99.0,
    whitelist: {
      enable_hd_video: false,
      enable_call_park: true,
      enable_call_recording: false,
      enable_ai_architect: false,
      enable_wallboard: false,
      allow_custom_branding: false,
    },
  },
  growth_pro: {
    label: 'Growth Pro (6-25 Seats)',
    monthly_myr: 249.0,
    whitelist: {
      enable_hd_video: true,
      enable_call_park: true,
      enable_call_recording: true,
      enable_ai_architect: true,
      enable_wallboard: true,
      allow_custom_branding: true,
    },
  },
  enterprise: {
    label: 'Enterprise / White-Label (25+ Seats)',
    monthly_myr: 599.0,
    whitelist: {
      enable_hd_video: true,
      enable_call_park: true,
      enable_call_recording: true,
      enable_ai_architect: true,
      enable_wallboard: true,
      allow_custom_branding: true,
    },
  },
};

function buildMyInvoisPayload({ tenant, subscription, planPreset }) {
  const unitPrice = Number(planPreset?.monthly_myr || 99.0);
  const seats = Number(subscription?.seat_count || tenant?.extension_count || 5);
  const subtotal = Number(unitPrice.toFixed(2));
  const sstTax = Number((subtotal * 0.08).toFixed(2));
  const totalPayable = Number((subtotal + sstTax).toFixed(2));
  const invoiceUuid = crypto.randomUUID();
  const invoiceNumber = `TSK-INV-${new Date().getFullYear()}-${String(subscription?.id || 1).padStart(5, '0')}`;

  return {
    standard: 'LHDN_MYINVOIS_JSON_1.1',
    invoice_uuid: invoiceUuid,
    invoice_number: invoiceNumber,
    issue_date: new Date().toISOString(),
    currency: 'MYR',
    supplier: {
      name: 'TECHSKOOP SDN. BHD.',
      registration_no: '202501016216 (1617630-U)',
      tin: process.env.LHDN_SUPPLIER_TIN || 'C25849102000',
      msic_code: '62099',
      address: 'Kuala Lumpur / Selangor, Malaysia',
    },
    buyer: {
      tenant_code: tenant.code,
      name: tenant.company_name,
      email: tenant.contact_email,
      tin: tenant.metadata_json?.buyer_tin || 'EI00000000010',
    },
    line_items: [
      {
        classification_code: '022',
        description: `${planPreset?.label || 'Techskoop Cloud IP PBX'} (${seats} SIP Seats)`,
        quantity: 1,
        unit_price_myr: subtotal,
        tax_type: 'SST_8_PERCENT',
        tax_amount_myr: sstTax,
        total_myr: totalPayable,
      },
    ],
    totals: {
      subtotal_myr: subtotal,
      sst_8_percent_myr: sstTax,
      total_payable_myr: totalPayable,
    },
    validation_qr_url: `https://myinvois.hasil.gov.my/verify/${invoiceUuid}`,
  };
}

// 1. Unified Super Admin Switch & SaaS Telemetry
router.get('/telemetry', requireAuth, requireRole('super_admin'), async (_req, res) => {
  try {
    const [pbxHealth, activeCalls, tenantsRes, extsRes, subsRes, ticketsRes] = await Promise.all([
      fusionBridge.checkFusionPbxHealth(),
      fusionBridge.fetchLiveActiveCalls().catch(() => ({ active_calls: 0, rows: [] })),
      db.query('SELECT id, code, company_name, sip_domain, status, trunk_status, extension_count, metadata_json FROM tenants ORDER BY id DESC'),
      db.query('SELECT registration_status, COUNT(*)::int AS cnt FROM pbx_extensions GROUP BY registration_status'),
      db.query('SELECT status, COUNT(*)::int AS cnt FROM subscriptions GROUP BY status'),
      db.query("SELECT COUNT(*)::int AS open_cnt FROM tickets WHERE status != 'Resolved'"),
    ]);

    const extCounts = { Registered: 0, Offline: 0, Suspended: 0 };
    for (const r of extsRes.rows) {
      extCounts[r.registration_status] = r.cnt;
    }

    const subCounts = {};
    for (const r of subsRes.rows) {
      subCounts[r.status] = r.cnt;
    }

    return res.json({
      ok: true,
      timestamp: new Date().toISOString(),
      switch_health: pbxHealth,
      active_calls: activeCalls.active_calls || 0,
      live_call_rows: activeCalls.rows || [],
      tenants_total: tenantsRes.rows.length,
      tenants: tenantsRes.rows,
      extensions: extCounts,
      subscriptions: subCounts,
      open_ops_jobs: ticketsRes.rows[0]?.open_cnt || 0,
      plan_presets: PLAN_PRESETS,
    });
  } catch (err) {
    console.error('GET /v1/ops/telemetry error:', err.message);
    return res.status(500).json({ message: 'Failed to load switch telemetry.' });
  }
});

// 2. Autonomous Self-Healing & Dunning Sweep
router.post('/self-heal', requireAuth, requireRole('super_admin'), async (_req, res) => {
  const actions = [];
  try {
    // A. Reconcile live FreeSWITCH Sofia registrations
    try {
      const reg = await fusionBridge.syncLiveRegistrations();
      actions.push(`Reconciled FreeSWITCH Sofia registrations: ${reg.online_extensions} online, ${reg.offline_extensions} offline.`);
    } catch (e) {
      actions.push(`Sofia registration check skipped: ${e.message}`);
    }

    // B. Auto-suspend expired trials / past-due subscriptions (data preserved, outbound paused)
    const expiredSubs = await db.query(
      `UPDATE subscriptions
       SET status = 'past_due', updated_at = NOW()
       WHERE status IN ('trialing', 'active') AND expires_at IS NOT NULL AND expires_at < NOW()
       RETURNING tenant_code`
    );

    for (const row of expiredSubs.rows) {
      if (!row.tenant_code) continue;
      await db.query(
        "UPDATE tenants SET status = 'Suspended', trunk_status = 'Suspended', updated_at = NOW() WHERE code = $1",
        [row.tenant_code]
      );
      await db.query(
        `INSERT INTO tickets (ticket_code, client_name, title, platform, priority, status)
         VALUES ($1, $2, $3, 'Autonomous Billing', 'High', 'Open')`,
        [
          `DUN-${Date.now().toString().slice(-4)}`,
          row.tenant_code,
          `Auto-suspended unpaid/expired subscription for ${row.tenant_code}`,
        ]
      );
      actions.push(`Auto-suspended expired tenant ${row.tenant_code} (data preserved).`);
    }

    if (actions.length === 1) {
      actions.push('All active tenant subscriptions within valid billing window.');
    }

    return res.json({
      ok: true,
      healed_at: new Date().toISOString(),
      actions,
    });
  } catch (err) {
    console.error('POST /v1/ops/self-heal error:', err.message);
    return res.status(500).json({ message: 'Self-healing sweep failed.' });
  }
});

// 3. Activate / Upgrade Tenant Plan + Unlock Whitelist + Generate LHDN MyInvois E-Invoice
router.post('/subscriptions/activate', requireAuth, requireRole('super_admin'), async (req, res) => {
  try {
    const {
      tenant_code,
      plan_tier = 'growth_pro',
      provider = 'fpx',
      seat_count = 10,
      duration_days = 30,
    } = req.body || {};

    if (!tenant_code) {
      return res.status(400).json({ message: 'tenant_code is required.' });
    }

    const tRes = await db.query('SELECT * FROM tenants WHERE code = $1 LIMIT 1', [tenant_code.trim()]);
    if (tRes.rows.length === 0) {
      return res.status(404).json({ message: 'Tenant not found.' });
    }
    const tenant = tRes.rows[0];
    const preset = PLAN_PRESETS[plan_tier] || PLAN_PRESETS.growth_pro;

    const sub = await billingAdapter.activateTenantSubscription({
      tenantCode: tenant.code,
      resellerId: tenant.reseller_id || null,
      provider,
      planCode: `cloud_pbx_${plan_tier}`,
      seatCount: Number(seat_count) || tenant.extension_count || 10,
      trialDays: Number(duration_days) || 30,
    });

    const currentMeta = (tenant.metadata_json && typeof tenant.metadata_json === 'object') ? tenant.metadata_json : {};
    const nextMeta = {
      ...currentMeta,
      plan_tier,
      plan_whitelist: preset.whitelist,
    };

    const updatedTenant = await db.query(
      `UPDATE tenants
       SET status = 'Live',
           trunk_status = 'Registered',
           extension_count = $1,
           metadata_json = $2::jsonb,
           updated_at = NOW()
       WHERE id = $3
       RETURNING *`,
      [Number(seat_count) || tenant.extension_count || 10, JSON.stringify(nextMeta), tenant.id]
    );

    const myInvois = buildMyInvoisPayload({
      tenant: updatedTenant.rows[0],
      subscription: sub,
      planPreset: preset,
    });

    return res.status(201).json({
      ok: true,
      tenant: updatedTenant.rows[0],
      subscription: sub,
      myinvois: myInvois,
    });
  } catch (err) {
    console.error('POST /v1/ops/subscriptions/activate error:', err.message);
    return res.status(500).json({ message: 'Failed to activate tenant subscription.' });
  }
});

// 4. Generate LHDN MyInvois JSON Invoice for Existing Tenant
router.get('/invoices/:tenantCode', requireAuth, requireRole('super_admin', 'tenant_admin'), async (req, res) => {
  try {
    const targetCode = req.role === 'super_admin'
      ? req.params.tenantCode.trim()
      : req.tenantCode;

    const tRes = await db.query('SELECT * FROM tenants WHERE code = $1 LIMIT 1', [targetCode]);
    if (tRes.rows.length === 0) {
      return res.status(404).json({ message: 'Tenant not found.' });
    }
    const tenant = tRes.rows[0];
    const sub = await billingAdapter.getTenantSubscription(tenant.code);
    const tier = tenant.metadata_json?.plan_tier || 'growth_pro';
    const preset = PLAN_PRESETS[tier] || PLAN_PRESETS.growth_pro;

    return res.json({
      ok: true,
      myinvois: buildMyInvoisPayload({ tenant, subscription: sub, planPreset: preset }),
    });
  } catch (err) {
    console.error('GET /v1/ops/invoices/:tenantCode error:', err.message);
    return res.status(500).json({ message: 'Failed to generate LHDN MyInvois document.' });
  }
});


// ---------- PER-TENANT FULL ACCOUNT TELEMETRY ----------
router.get("/tenants/:code/telemetry", requireAuth, async (req, res) => {
  try {
    const requestedCode = String(req.params.code || "").trim().toUpperCase();
    if (req.role !== "super_admin" && requestedCode !== String(req.tenantCode || "").trim().toUpperCase()) {
      return res.status(403).json({ error: "Tenant access denied." });
    }
    const code = requestedCode;
    const [tenantRes, extRes, didRes, invRes] = await Promise.all([
      db.query("SELECT * FROM tenants WHERE UPPER(code) = $1 LIMIT 1", [code]),
      db.query(
        "SELECT id, extension_number, display_name, sip_domain, registration_status, device_type, updated_at FROM pbx_extensions WHERE UPPER(tenant_code) = $1 ORDER BY extension_number",
        [code]
      ),
      db.query(
        "SELECT id, did_number, provider, route_target, monthly_rate_myr, status FROM pbx_dids WHERE UPPER(tenant_code) = $1 ORDER BY did_number",
        [code]
      ),
      db.query(
        "SELECT id, invoice_no, total_myr, status, due_date, created_at FROM billing_invoices WHERE UPPER(tenant_code) = $1 ORDER BY created_at DESC LIMIT 10",
        [code]
      ).catch(() => ({ rows: [] }))
    ]);

    if (!tenantRes.rows.length) {
      return res.status(404).json({ error: "Tenant not found" });
    }

    const exts = extRes.rows;
    const online = exts.filter((e) => e.registration_status === "Registered").length;

    res.json({
      tenant: tenantRes.rows[0],
      telemetry: {
        total_extensions: exts.length,
        online_extensions: online,
        offline_extensions: exts.length - online,
        active_dids: didRes.rows.length,
      },
      extensions: exts,
      dids: didRes.rows,
      invoices: invRes.rows,
    });
  } catch (err) {
    res.status(500).json({ error: err.message });
  }
});

module.exports = router;