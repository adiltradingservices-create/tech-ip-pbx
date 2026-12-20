const express = require('express');
const router = express.Router();
const { handleMissedCallAutoTextBack } = require('../services/whatsappMissedCall');
const db = require('../db');
const { requireAuth } = require('../middleware/auth');

const WAHA_URL = process.env.WAHA_URL || 'http://127.0.0.1:3000';

// ---------- MODULE 2: MISSED-CALL -> WHATSAPP AUTO-REPLY ----------
router.get('/missed-call-rules', requireAuth, async (_req, res) => {
  try {
    const { rows } = await db.query(
      'SELECT * FROM whatsapp_missed_call_rules ORDER BY tenant_code'
    );
    res.json({ rules: rows });
  } catch (err) {
    res.status(500).json({ error: err.message });
  }
});

router.post('/missed-call-rules', requireAuth, async (req, res) => {
  try {
    const { tenant_code, enabled, waha_session, message_template, cooldown_minutes } = req.body;
    const { rows } = await db.query(
      `INSERT INTO whatsapp_missed_call_rules (tenant_code, enabled, waha_session, message_template, cooldown_minutes, updated_at)
       VALUES ($1, $2, $3, $4, $5, NOW())
       ON CONFLICT (tenant_code) DO UPDATE SET
         enabled = EXCLUDED.enabled,
         waha_session = EXCLUDED.waha_session,
         message_template = EXCLUDED.message_template,
         cooldown_minutes = EXCLUDED.cooldown_minutes,
         updated_at = NOW()
       RETURNING *`,
      [
        String(tenant_code).toUpperCase(),
        enabled !== false,
        waha_session || 'default',
        message_template || 'Sorry we missed your call at {{company_name}}. Reply here for assistance.',
        Number(cooldown_minutes) || 30,
      ]
    );
    res.json({ rule: rows[0] });
  } catch (err) {
    res.status(500).json({ error: err.message });
  }
});

router.post('/missed-call-trigger', requireAuth, async (req, res) => {
  try {
    const role = String(req.user?.role || '').toLowerCase();
    const requestedTenant = String(req.body?.tenant_code || req.body?.tenant_id || '').trim();
    const userTenant = String(req.user?.tenant_id || req.user?.tenant_code || '').trim();
    const code = (role === 'super_admin' ? (requestedTenant || userTenant) : userTenant).toUpperCase();

    if (!code) {
      return res.status(400).json({ error: 'Tenant identifier is required' });
    }
    if (role !== 'super_admin' && requestedTenant && requestedTenant.toUpperCase() !== code) {
      return res.status(403).json({ error: 'Forbidden: cross-tenant access denied' });
    }

    const { caller_number, company_name, extension_number, called_extension, hangup_cause } = req.body || {};
    const { rows: rules } = await db.query(
      'SELECT * FROM whatsapp_missed_call_rules WHERE UPPER(tenant_code) = $1 AND enabled = true LIMIT 1',
      [code]
    );

    const extNum = extension_number || called_extension || null;
    const cause = hangup_cause || 'NO_ANSWER';
    const cooldownMin = Number(rules[0]?.cooldown_minutes) || 15;

    const waResult = await handleMissedCallAutoTextBack({
      tenantId: code,
      extensionNumber: extNum,
      callerNumber: caller_number,
      hangupCause: cause,
      cooldownMinutes: cooldownMin,
    });

    if (!waResult.sent) {
      return res.json({
        ok: false,
        skipped: true,
        reason: waResult.reason || (rules.length ? 'Not eligible for auto text-back' : 'Rule disabled or not configured'),
      });
    }

    const text = (rules[0]?.message_template || 'Sorry we missed your call at {{company_name}}.')
      .replace('{{company_name}}', company_name || code);

    res.json({ ok: true, status: 'sent', message: text, whatsapp: waResult });
  } catch (err) {
    res.status(500).json({ error: err.message });
  }
});

// ---------- MODULE 3: AUTO-INVOICE GENERATION ----------
router.post('/auto-invoice/generate', requireAuth, async (req, res) => {
  try {
    const { tenant_code, sst_rate } = req.body;
    const code = String(tenant_code || '').toUpperCase();
    const rate = Number.isFinite(Number(sst_rate)) ? Number(sst_rate) : 8;

    const [tRes, extRes] = await Promise.all([
      db.query('SELECT * FROM tenants WHERE UPPER(code) = $1 LIMIT 1', [code]),
      db.query('SELECT COUNT(*)::int AS seats FROM pbx_extensions WHERE UPPER(tenant_code) = $1', [code]),
    ]);
    if (!tRes.rows.length) return res.status(404).json({ error: 'Tenant not found' });

    const seats = Math.max(extRes.rows[0].seats || 1, 1);
    const unitPrice = 25; // fallback per-seat RM rate if package not joined
    const subtotal = seats * unitPrice;
    const tax = Number(((subtotal * rate) / 100).toFixed(2));
    const total = Number((subtotal + tax).toFixed(2));
    const invNo = `INV-${code}-${new Date().toISOString().slice(0, 7).replace('-', '')}-${Math.floor(100 + Math.random() * 900)}`;

    res.json({
      ok: true,
      invoice: {
        invoice_no: invNo,
        tenant_code: code,
        company_name: tRes.rows[0].company_name,
        seats,
        unit_price_myr: unitPrice,
        subtotal_myr: subtotal,
        sst_rate_pct: rate,
        tax_myr: tax,
        total_myr: total,
        status: 'Unpaid',
        generated_at: new Date().toISOString(),
      },
    });
  } catch (err) {
    res.status(500).json({ error: err.message });
  }
});

// ---------- MODULE 4: AI CALL SUMMARIES ----------
router.get('/ai-summaries', requireAuth, async (_req, res) => {
  try {
    const { rows } = await db.query(
      'SELECT * FROM ai_call_summaries ORDER BY created_at DESC LIMIT 50'
    );
    res.json({ summaries: rows });
  } catch (err) {
    res.status(500).json({ error: err.message });
  }
});

router.post('/ai-summaries', requireAuth, async (req, res) => {
  try {
    const { tenant_code, call_uuid, caller_number, duration_sec, sentiment, summary_text, action_items, transcript } = req.body;
    const { rows } = await db.query(
      `INSERT INTO ai_call_summaries (tenant_code, call_uuid, caller_number, duration_sec, sentiment, summary_text, action_items, transcript)
       VALUES ($1, $2, $3, $4, $5, $6, $7, $8)
       ON CONFLICT (call_uuid) DO UPDATE SET
         sentiment = EXCLUDED.sentiment,
         summary_text = EXCLUDED.summary_text,
         action_items = EXCLUDED.action_items,
         transcript = EXCLUDED.transcript
       RETURNING *`,
      [
        String(tenant_code || 'TSK-PBX').toUpperCase(),
        call_uuid || `call-${Date.now()}`,
        caller_number || '-',
        Number(duration_sec) || 0,
        sentiment || 'Neutral',
        summary_text || '',
        action_items || '',
        transcript || '',
      ]
    );
    res.json({ summary: rows[0] });
  } catch (err) {
    res.status(500).json({ error: err.message });
  }
});

module.exports = router;
