const express = require('express');
const crypto = require('crypto');
const db = require('../db');
const { requireAuth, requireRole } = require('../middleware/auth');

const router = express.Router();

const INTEGRATION_KEYS = [
  'GEMINI_API_KEY',
  'GEMINI_MODEL',
  'WHATSAPP_TOKEN',
  'WHATSAPP_PHONE_NUMBER_ID',
  'WHATSAPP_BUSINESS_ACCOUNT_ID',
  'META_VERIFY_TOKEN',
  'SMTP_HOST',
  'SMTP_PORT',
  'SMTP_USER',
  'SMTP_PASS',
  'SMTP_FROM',
  'TOYYIB_SECRET_KEY',
  'TOYYIB_CATEGORY_CODE',
  'STRIPE_SECRET_KEY',
  'STRIPE_WEBHOOK_SECRET',
];

function maskValue(key, val) {
  if (!val) return '';
  const isSecret = /KEY|TOKEN|PASS|SECRET/.test(key);
  if (!isSecret || val.length <= 8) return val;
  return `${val.slice(0, 4)}••••${val.slice(-4)}`;
}

// Load saved keys from PostgreSQL into process.env on module load
(async () => {
  try {
    const { rows } = await db.query('SELECT key_name, key_value FROM system_integrations');
    for (const r of rows) {
      if (r.key_value && INTEGRATION_KEYS.includes(r.key_name) && !process.env[r.key_name]) {
        process.env[r.key_name] = r.key_value;
      }
    }
  } catch (e) {
    console.warn('system_integrations load skipped:', e.message);
  }
})();

function genDocNo(prefix) {
  const d = new Date();
  const y = d.getFullYear();
  const m = String(d.getMonth() + 1).padStart(2, '0');
  return `${prefix}-${y}${m}-${crypto.randomInt(1000, 9999)}`;
}

async function recommendTier(seatCount = 5) {
  const seats = Number(seatCount) || 5;
  try {
    const { rows } = await db.query(
      "SELECT code, name, monthly_price_myr, setup_fee_myr, tax_rate, seat_limit FROM billing_packages WHERE active = TRUE ORDER BY seat_limit ASC"
    );
    if (rows.length) {
      const match = rows.find((r) => seats <= Number(r.seat_limit)) || rows[rows.length - 1];
      return {
        tier: match.code,
        name: match.name,
        price: Number(match.monthly_price_myr),
        setup_fee: Number(match.setup_fee_myr || 0),
        tax_rate: Number(match.tax_rate || 8),
      };
    }
  } catch (e) {
    console.warn("billing_packages lookup fallback:", e.message);
  }
  if (seats > 25) return { tier: 'enterprise', name: 'Enterprise White-Label Cloud PBX', price: 599.0, setup_fee: 0, tax_rate: 8 };
  if (seats > 8) return { tier: 'growth_pro', name: 'Growth Pro Cloud PBX', price: 249.0, setup_fee: 0, tax_rate: 8 };
  return { tier: 'starter', name: 'Starter Cloud PBX', price: 99.0, setup_fee: 0, tax_rate: 8 };
}

async function getCompanyProfile() {
  const { rows } = await db.query('SELECT * FROM billing_company_profile WHERE id = 1 LIMIT 1');
  return rows[0] || { legal_name: 'Techskoop SDN BHD', sst_registered: false };
}

function calcMyTotals(items, sstRegistered = false) {
  let subtotal = 0, tax6 = 0, tax8 = 0;
  for (const it of items) {
    const line = Number(it.qty || 1) * Number(it.unit_price || 0);
    subtotal += line;
    if (sstRegistered) {
      if (Number(it.tax_rate) === 6) tax6 += line * 0.06;
      if (Number(it.tax_rate) === 8) tax8 += line * 0.08;
    }
  }
  tax6 = Number(tax6.toFixed(2));
  tax8 = Number(tax8.toFixed(2));
  const totalTax = Number((tax6 + tax8).toFixed(2));
  return {
    subtotal_myr: Number(subtotal.toFixed(2)),
    tax_6_myr: tax6,
    tax_8_myr: tax8,
    total_tax_myr: totalTax,
    total_myr: Number((subtotal + totalTax).toFixed(2)),
  };
}

async function callGemini(prompt, fallbackText) {
  const apiKey = process.env.GEMINI_API_KEY;
  const model = process.env.GEMINI_MODEL || 'gemini-3.8-flash';
  if (!apiKey) return fallbackText;
  try {
    const res = await fetch(
      `https://generativelanguage.googleapis.com/v1beta/models/${model}:generateContent`,
      {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        signal: AbortSignal.timeout(15000),
        body: JSON.stringify({
          contents: [{ parts: [{ text: prompt }] }],
        }),
      }
    );
    if (!res.ok) return fallbackText;
    const data = await res.json();
    const text = data?.candidates?.[0]?.content?.parts?.[0]?.text?.trim();
    return text || fallbackText;
  } catch {
    return fallbackText;
  }
}

// ---------- AUTOPILOT STATUS ----------
router.get('/status', requireAuth, requireRole('super_admin'), async (_req, res) => {
  try {
    const [openQuotes, unpaidInv, overdueInv] = await Promise.all([
      db.query(`SELECT COUNT(*)::int AS cnt FROM billing_quotations WHERE status IN ('Draft','Sent','Approved')`),
      db.query(`SELECT COUNT(*)::int AS cnt, COALESCE(SUM(balance_due_myr),0)::numeric(12,2) AS amt FROM billing_invoices WHERE status IN ('Unpaid','Partial')`),
      db.query(`SELECT COUNT(*)::int AS cnt FROM billing_invoices WHERE status IN ('Unpaid','Partial') AND due_date < CURRENT_DATE`),
    ]);

    res.json({
      mode: process.env.GEMINI_API_KEY || process.env.OPENAI_API_KEY ? 'ai-llm-live' : 'autonomous-rules',
      model: process.env.GEMINI_MODEL || 'gemini-3.8-flash',
      integrations: {
        llm_configured: Boolean(process.env.GEMINI_API_KEY || process.env.OPENAI_API_KEY),
        whatsapp_configured: Boolean(process.env.WHATSAPP_TOKEN),
        smtp_configured: Boolean(process.env.SMTP_HOST),
        payment_gateway_configured: Boolean(process.env.STRIPE_SECRET_KEY || process.env.TOYYIB_SECRET_KEY),
      },
      queue: {
        open_quotes: openQuotes.rows[0].cnt,
        unpaid_invoices: unpaidInv.rows[0].cnt,
        unpaid_balance_myr: unpaidInv.rows[0].amt,
        overdue_invoices: overdueInv.rows[0].cnt,
      },
    });
  } catch (err) {
    res.status(500).json({ error: err.message });
  }
});

// ---------- GET MASKED INTEGRATION SETTINGS ----------
router.get('/integrations', requireAuth, requireRole('super_admin'), async (_req, res) => {
  try {
    const { rows } = await db.query('SELECT key_name, key_value, updated_at FROM system_integrations');
    const dbMap = Object.fromEntries(rows.map((r) => [r.key_name, r.key_value]));
    const result = {};
    for (const k of INTEGRATION_KEYS) {
      const raw = dbMap[k] || process.env[k] || '';
      result[k] = {
        configured: Boolean(raw),
        masked: maskValue(k, raw),
      };
    }
    res.json({ integrations: result });
  } catch (err) {
    res.status(500).json({ error: err.message });
  }
});

// ---------- SAVE INTEGRATION SETTINGS ----------
router.post('/integrations', requireAuth, requireRole('super_admin'), async (req, res) => {
  try {
    const updates = req.body || {};
    const saved = [];
    for (const [k, v] of Object.entries(updates)) {
      if (!INTEGRATION_KEYS.includes(k)) continue;
      if (typeof v !== 'string' || !v.trim()) continue;
      const val = v.trim();
      await db.query(
        `INSERT INTO system_integrations (key_name, key_value, updated_at)
         VALUES ($1, $2, NOW())
         ON CONFLICT (key_name) DO UPDATE SET key_value = EXCLUDED.key_value, updated_at = NOW()`,
        [k, val]
      );
      process.env[k] = val;
      saved.push(k);
    }
    res.json({ saved, count: saved.length });
  } catch (err) {
    res.status(500).json({ error: err.message });
  }
});

// ---------- 1. LEAD -> AUTO-QUOTATION (AI-POWERED) ----------
router.post('/lead-to-quote', async (req, res) => {
  try {
    const { company_name, contact_email = null, phone = null, seat_count = 10, tenant_code = null } = req.body;
    if (!company_name) return res.status(400).json({ error: 'company_name is required' });

    const plan = await recommendTier(seat_count);
    const items = [
      { desc: `${plan.name} (${seat_count} SIP seats)`, qty: 1, unit_price: plan.price, tax_rate: plan.tax_rate ?? 8 },
      { desc: 'SIP Trunk & Malaysian DID Monthly Rental', qty: 1, unit_price: 50.0, tax_rate: 6 },
    ];
    const company = await getCompanyProfile();
    const totals = calcMyTotals(items, company.sst_registered);
    const quote_no = genDocNo('QT');
    const validUntil = new Date(Date.now() + 14 * 86400000).toISOString().slice(0, 10);

    const { rows } = await db.query(
      `INSERT INTO billing_quotations
       (quote_no, tenant_code, company_name, contact_email, items_json,
        subtotal_myr, tax_6_myr, tax_8_myr, total_tax_myr, total_myr, status, valid_until, notes, created_by)
       VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,'Sent',$11,$12,'ai-autopilot')
       RETURNING *`,
      [
        quote_no, tenant_code, company_name, contact_email, JSON.stringify(items),
        totals.subtotal_myr, totals.tax_6_myr, totals.tax_8_myr, totals.total_tax_myr,
        totals.total_myr, validUntil,
        `Auto-generated by Techskoop AI Sales Agent (${process.env.GEMINI_MODEL || 'gemini-3.8-flash'}) for ${company_name}${phone ? ' (' + phone + ')' : ''}. Recommended tier: ${plan.tier}.`,
      ]
    );

    const fallbackMsg = `Hi ${company_name}, your Cloud IP PBX quotation ${quote_no} (RM ${totals.total_myr}/mo, ${seat_count} seats) is ready and valid until ${validUntil}. Reply APPROVED to activate instantly.`;
    const follow_up_message = await callGemini(
      `Write a concise, polite Malaysian B2B WhatsApp follow-up message (max 3 sentences, plain text, no markdown) from Techskoop SDN BHD to ${company_name}. Mention quotation ${quote_no}, plan ${plan.name} for ${seat_count} SIP seats, total RM ${totals.total_myr}/month, valid until ${validUntil}, and ask them to reply APPROVED to activate immediately.`,
      fallbackMsg
    );

    res.status(201).json({
      recommended_tier: plan.tier,
      ai_powered: Boolean(process.env.GEMINI_API_KEY),
      quotation: rows[0],
      follow_up_message,
    });
  } catch (err) {
    res.status(500).json({ error: err.message });
  }
});

// ---------- 2. APPROVE QUOTE -> AUTO-INVOICE & PAYMENT ----------
router.post('/close-deal', requireAuth, requireRole('super_admin', 'reseller'), async (req, res) => {
  try {
    const { quote_id, tenant_code, method = 'FPX', reference_no = null } = req.body;
    if (!quote_id || !tenant_code) return res.status(400).json({ error: 'quote_id and tenant_code are required' });

    const qRes = await db.query('SELECT * FROM billing_quotations WHERE id = $1 LIMIT 1', [quote_id]);
    if (!qRes.rows.length) return res.status(404).json({ error: 'Quotation not found' });
    const q = qRes.rows[0];

    const invoice_no = genDocNo('INV');
    const dueDate = new Date().toISOString().slice(0, 10);
    const invRes = await db.query(
      `INSERT INTO billing_invoices
       (invoice_no, myinvois_type_code, quote_id, tenant_code, company_name, invoice_type, items_json,
        subtotal_myr, tax_6_myr, tax_8_myr, total_tax_myr, total_myr, paid_myr, credited_myr, debited_myr, balance_due_myr, status, due_date)
       VALUES ($1,'01',$2,$3,$4,'TaxInvoice',$5,$6,$7,$8,$9,$10,$10,0,0,0,'Paid',$11)
       RETURNING *`,
      [invoice_no, q.id, tenant_code, q.company_name, JSON.stringify(q.items_json || []),
       q.subtotal_myr, q.tax_6_myr, q.tax_8_myr, q.total_tax_myr, q.total_myr, dueDate]
    );

    const payment_no = genDocNo('PAY');
    await db.query(
      `INSERT INTO billing_payments (payment_no, invoice_id, tenant_code, method, reference_no, amount_myr, verified_by, notes)
       VALUES ($1,$2,$3,$4,$5,$6,'ai-autopilot','Auto-closed via Autopilot')`,
      [payment_no, invRes.rows[0].id, tenant_code, method, reference_no || `AUTO-${Date.now()}`, q.total_myr]
    );

    await db.query(`UPDATE billing_quotations SET status = 'Converted', tenant_code = $2, updated_at = NOW() WHERE id = $1`, [q.id, tenant_code]);

    res.status(201).json({
      invoice: invRes.rows[0],
      payment_no,
      next_step: 'Trigger /v1/ops/subscriptions/activate or /v1/ai/provision to activate SIP domain & extensions.',
    });
  } catch (err) {
    res.status(500).json({ error: err.message });
  }
});

// ---------- 3. RUN AUTONOMOUS DAILY CYCLE (AI-POWERED) ----------
router.post('/run-cycle', requireAuth, requireRole('super_admin'), async (_req, res) => {
  try {
    const [followUps, dunning] = await Promise.all([
      db.query(`
        SELECT quote_no, company_name, contact_email, total_myr, valid_until
        FROM billing_quotations
        WHERE status IN ('Draft','Sent') AND created_at < NOW() - INTERVAL '24 hours'
        ORDER BY created_at ASC LIMIT 20
      `),
      db.query(`
        SELECT invoice_no, tenant_code, company_name, balance_due_myr, due_date,
               (CURRENT_DATE - due_date) AS days_overdue
        FROM billing_invoices
        WHERE status IN ('Unpaid','Partial') AND due_date <= CURRENT_DATE + INTERVAL '3 days'
        ORDER BY due_date ASC LIMIT 50
      `),
    ]);

    const actions = [];
    for (const q of followUps.rows) {
      actions.push(`Follow-up queued for ${q.quote_no} (${q.company_name}) — RM ${q.total_myr}`);
    }
    for (const inv of dunning.rows) {
      const stage = inv.days_overdue >= 14 ? 'SUSPEND_WARNING' : inv.days_overdue > 0 ? `OVERDUE_${inv.days_overdue}D` : 'DUE_SOON';
      actions.push(`[${stage}] ${inv.invoice_no} (${inv.company_name}) — Balance RM ${inv.balance_due_myr}`);
    }

    const fallbackCaption = 'Upgrade your office phone system to Techskoop Cloud IP PBX — live in 5 minutes with AI Receptionist, mobile softphone & Malaysia-compliant billing from RM 99/mo. Visit app.techskoop.my';
    const caption = await callGemini(
      'Write 1 short, high-converting B2B social post (max 2 sentences, plain text, no hashtags spam) promoting Techskoop Cloud IP PBX in Malaysia starting at RM 99/mo with AI Receptionist, mobile/desktop softphone, and LHDN MyInvois-ready billing at app.techskoop.my.',
      fallbackCaption
    );

    res.json({
      executed_at: new Date().toISOString(),
      ai_powered: Boolean(process.env.GEMINI_API_KEY),
      follow_up_quotes: followUps.rows,
      dunning_invoices: dunning.rows,
      actions,
      marketing_draft: {
        channel: 'WhatsApp / LinkedIn / TikTok',
        caption,
      },
    });
  } catch (err) {
    res.status(500).json({ error: err.message });
  }
});

module.exports = router;
