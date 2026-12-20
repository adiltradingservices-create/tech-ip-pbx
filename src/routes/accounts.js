const express = require('express');
const crypto = require('crypto');
const db = require('../db');
const { requireAuth, requireRole } = require('../middleware/auth');

const router = express.Router();

function genDocNo(prefix) {
  const d = new Date();
  const y = d.getFullYear();
  const m = String(d.getMonth() + 1).padStart(2, '0');
  const rand = crypto.randomInt(1000, 9999);
  return `${prefix}-${y}${m}-${rand}`;
}

function calcMyTotals(items, sstRegistered = false) {
  const list = Array.isArray(items) ? items : [];
  let subtotal = 0;
  let tax6 = 0;
  let tax8 = 0;

  for (const it of list) {
    const qty = Number(it.qty || it.quantity || 1);
    const price = Number(it.unit_price || it.price || 0);
    const lineTotal = qty * price;
    subtotal += lineTotal;

    if (sstRegistered) {
      const rate = Number(it.tax_rate ?? it.sst_rate ?? 0);
      if (rate === 6) tax6 += lineTotal * 0.06;
      else if (rate === 8) tax8 += lineTotal * 0.08;
    }
  }

  tax6 = Number(tax6.toFixed(2));
  tax8 = Number(tax8.toFixed(2));
  const totalTax = Number((tax6 + tax8).toFixed(2));
  const total = Number((subtotal + totalTax).toFixed(2));

  return {
    subtotal_myr: Number(subtotal.toFixed(2)),
    tax_6_myr: tax6,
    tax_8_myr: tax8,
    total_tax_myr: totalTax,
    total_myr: total,
  };
}

async function getCompanyProfile() {
  const { rows } = await db.query('SELECT * FROM billing_company_profile WHERE id = 1 LIMIT 1');
  return rows[0] || { legal_name: 'Techskoop SDN BHD', ssm_reg_no: '202501016216', sst_registered: false };
}

// ---------- COMPANY PROFILE (SSM / TIN / SST / Bank) ----------
router.get('/company-profile', requireAuth, async (_req, res) => {
  try {
    res.json({ profile: await getCompanyProfile() });
  } catch (err) {
    res.status(500).json({ error: err.message });
  }
});

router.put('/company-profile', requireAuth, requireRole(['super_admin']), async (req, res) => {
  try {
    const {
      legal_name, ssm_reg_no, old_reg_no, tin_no, sst_reg_no, sst_registered,
      msic_code, business_activity, email, phone, address_line1, city, state,
      postcode, bank_name, bank_account_no
    } = req.body;

    const { rows } = await db.query(
      `UPDATE billing_company_profile
       SET legal_name = COALESCE($1, legal_name),
           ssm_reg_no = COALESCE($2, ssm_reg_no),
           old_reg_no = COALESCE($3, old_reg_no),
           tin_no = COALESCE($4, tin_no),
           sst_reg_no = COALESCE($5, sst_reg_no),
           sst_registered = COALESCE($6, sst_registered),
           msic_code = COALESCE($7, msic_code),
           business_activity = COALESCE($8, business_activity),
           email = COALESCE($9, email),
           phone = COALESCE($10, phone),
           address_line1 = COALESCE($11, address_line1),
           city = COALESCE($12, city),
           state = COALESCE($13, state),
           postcode = COALESCE($14, postcode),
           bank_name = COALESCE($15, bank_name),
           bank_account_no = COALESCE($16, bank_account_no),
           updated_at = NOW()
       WHERE id = 1 RETURNING *`,
      [legal_name, ssm_reg_no, old_reg_no, tin_no, sst_reg_no, sst_registered,
       msic_code, business_activity, email, phone, address_line1, city, state,
       postcode, bank_name, bank_account_no]
    );
    res.json({ profile: rows[0] });
  } catch (err) {
    res.status(500).json({ error: err.message });
  }
});

// ---------- CUSTOMERS (BRN / TIN / SST / Terms) ----------
router.get('/customers', requireAuth, requireRole(['super_admin', 'reseller']), async (_req, res) => {
  try {
    const { rows } = await db.query('SELECT * FROM billing_customers ORDER BY legal_name ASC');
    res.json({ customers: rows });
  } catch (err) {
    res.status(500).json({ error: err.message });
  }
});

router.post('/customers', requireAuth, requireRole(['super_admin', 'reseller']), async (req, res) => {
  try {
    const {
      tenant_code, legal_name, id_type = 'BRN', id_number = '',
      tin_no = 'EI00000000010', sst_reg_no = 'NA', email = null, phone = null,
      address_line1 = '', city = '', state = '', postcode = '', payment_terms_days = 14
    } = req.body;
    if (!tenant_code || !legal_name) {
      return res.status(400).json({ error: 'tenant_code and legal_name are required' });
    }
    const { rows } = await db.query(
      `INSERT INTO billing_customers
       (tenant_code, legal_name, id_type, id_number, tin_no, sst_reg_no, email, phone,
        address_line1, city, state, postcode, payment_terms_days)
       VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,$13)
       ON CONFLICT (tenant_code) DO UPDATE SET
         legal_name = EXCLUDED.legal_name,
         id_type = EXCLUDED.id_type,
         id_number = EXCLUDED.id_number,
         tin_no = EXCLUDED.tin_no,
         sst_reg_no = EXCLUDED.sst_reg_no,
         email = EXCLUDED.email,
         phone = EXCLUDED.phone,
         address_line1 = EXCLUDED.address_line1,
         city = EXCLUDED.city,
         state = EXCLUDED.state,
         postcode = EXCLUDED.postcode,
         payment_terms_days = EXCLUDED.payment_terms_days,
         updated_at = NOW()
       RETURNING *`,
      [tenant_code, legal_name, id_type, id_number, tin_no, sst_reg_no, email, phone,
       address_line1, city, state, postcode, payment_terms_days]
    );
    res.status(201).json({ customer: rows[0] });
  } catch (err) {
    res.status(500).json({ error: err.message });
  }
});

// ---------- QUOTATIONS ----------
router.get('/quotations', requireAuth, async (req, res) => {
  try {
    const isSuper = req.user.role === 'super_admin';
    const tenantCode = req.query.tenant_code || req.user.tenant_code;
    const { rows } = isSuper && !req.query.tenant_code
      ? await db.query('SELECT * FROM billing_quotations ORDER BY id DESC LIMIT 200')
      : await db.query('SELECT * FROM billing_quotations WHERE tenant_code = $1 ORDER BY id DESC LIMIT 200', [tenantCode]);
    res.json({ quotations: rows });
  } catch (err) {
    res.status(500).json({ error: err.message });
  }
});

router.post('/quotations', requireAuth, requireRole(['super_admin', 'reseller']), async (req, res) => {
  try {
    const { tenant_code = null, company_name, contact_email = null, items = [], valid_until = null, notes = null } = req.body;
    if (!company_name) return res.status(400).json({ error: 'company_name is required' });
    const company = await getCompanyProfile();
    const totals = calcMyTotals(items, company.sst_registered);
    const quote_no = genDocNo('QT');

    const { rows } = await db.query(
      `INSERT INTO billing_quotations
       (quote_no, tenant_code, company_name, contact_email, items_json,
        subtotal_myr, tax_6_myr, tax_8_myr, total_tax_myr, total_myr, status, valid_until, notes, created_by)
       VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,'Draft',$11,$12,$13) RETURNING *`,
      [quote_no, tenant_code, company_name, contact_email, JSON.stringify(items),
       totals.subtotal_myr, totals.tax_6_myr, totals.tax_8_myr, totals.total_tax_myr,
       totals.total_myr, valid_until, notes, req.user.email || req.user.id]
    );
    res.status(201).json({ quotation: rows[0] });
  } catch (err) {
    res.status(500).json({ error: err.message });
  }
});

router.post('/quotations/:id/convert', requireAuth, requireRole(['super_admin', 'reseller']), async (req, res) => {
  try {
    const qRes = await db.query('SELECT * FROM billing_quotations WHERE id = $1 LIMIT 1', [req.params.id]);
    if (!qRes.rows.length) return res.status(404).json({ error: 'Quotation not found' });
    const q = qRes.rows[0];
    const tenantCode = req.body.tenant_code || q.tenant_code || 'pending';
    const dueDate = req.body.due_date || new Date(Date.now() + 14 * 86400000).toISOString().slice(0, 10);
    const invoice_no = genDocNo('INV');

    const invRes = await db.query(
      `INSERT INTO billing_invoices
       (invoice_no, myinvois_type_code, quote_id, tenant_code, company_name, invoice_type, items_json,
        subtotal_myr, tax_6_myr, tax_8_myr, total_tax_myr, total_myr, paid_myr, credited_myr, debited_myr, balance_due_myr, status, due_date)
       VALUES ($1,'01',$2,$3,$4,'TaxInvoice',$5,$6,$7,$8,$9,$10,0,0,0,$10,'Unpaid',$11) RETURNING *`,
      [invoice_no, q.id, tenantCode, q.company_name, JSON.stringify(q.items_json || []),
       q.subtotal_myr, q.tax_6_myr, q.tax_8_myr, q.total_tax_myr, q.total_myr, dueDate]
    );
    await db.query(`UPDATE billing_quotations SET status = 'Converted', updated_at = NOW() WHERE id = $1`, [q.id]);
    res.status(201).json({ invoice: invRes.rows[0] });
  } catch (err) {
    res.status(500).json({ error: err.message });
  }
});

// ---------- INVOICES (01) ----------
router.get('/invoices', requireAuth, async (req, res) => {
  try {
    const isSuper = req.user.role === 'super_admin';
    const tenantCode = req.query.tenant_code || req.user.tenant_code;
    const { rows } = isSuper && !req.query.tenant_code
      ? await db.query('SELECT * FROM billing_invoices ORDER BY id DESC LIMIT 200')
      : await db.query('SELECT * FROM billing_invoices WHERE tenant_code = $1 ORDER BY id DESC LIMIT 200', [tenantCode]);
    res.json({ invoices: rows });
  } catch (err) {
    res.status(500).json({ error: err.message });
  }
});

router.post('/invoices', requireAuth, requireRole(['super_admin', 'reseller']), async (req, res) => {
  try {
    const { tenant_code, company_name, invoice_type = 'TaxInvoice', items = [], due_date = null } = req.body;
    if (!tenant_code || !company_name) {
      return res.status(400).json({ error: 'tenant_code and company_name are required' });
    }
    const company = await getCompanyProfile();
    const totals = calcMyTotals(items, company.sst_registered);
    const invoice_no = genDocNo('INV');
    const due = due_date || new Date(Date.now() + 14 * 86400000).toISOString().slice(0, 10);

    const { rows } = await db.query(
      `INSERT INTO billing_invoices
       (invoice_no, myinvois_type_code, tenant_code, company_name, invoice_type, items_json,
        subtotal_myr, tax_6_myr, tax_8_myr, total_tax_myr, total_myr, paid_myr, credited_myr, debited_myr, balance_due_myr, status, due_date)
       VALUES ($1,'01',$2,$3,$4,$5,$6,$7,$8,$9,$10,0,0,0,$10,'Unpaid',$11) RETURNING *`,
      [invoice_no, tenant_code, company_name, invoice_type, JSON.stringify(items),
       totals.subtotal_myr, totals.tax_6_myr, totals.tax_8_myr, totals.total_tax_myr, totals.total_myr, due]
    );
    res.status(201).json({ invoice: rows[0] });
  } catch (err) {
    res.status(500).json({ error: err.message });
  }
});

// ---------- ADJUSTMENTS: CREDIT (02), DEBIT (03), REFUND (04) ----------
router.get('/adjustments', requireAuth, async (req, res) => {
  try {
    const isSuper = req.user.role === 'super_admin';
    const tenantCode = req.query.tenant_code || req.user.tenant_code;
    const { rows } = isSuper && !req.query.tenant_code
      ? await db.query('SELECT * FROM billing_adjustments ORDER BY id DESC LIMIT 200')
      : await db.query('SELECT * FROM billing_adjustments WHERE tenant_code = $1 ORDER BY id DESC LIMIT 200', [tenantCode]);
    res.json({ adjustments: rows });
  } catch (err) {
    res.status(500).json({ error: err.message });
  }
});

router.post('/adjustments', requireAuth, requireRole(['super_admin']), async (req, res) => {
  try {
    const {
      myinvois_type_code = '02', // 02=Credit Note, 03=Debit Note, 04=Refund Note
      invoice_id = null,
      original_invoice_no = null,
      tenant_code,
      reason,
      subtotal_myr,
      tax_myr = 0,
    } = req.body;
    if (!tenant_code || !reason || subtotal_myr == null) {
      return res.status(400).json({ error: 'tenant_code, reason, and subtotal_myr are required' });
    }
    const prefix = myinvois_type_code === '03' ? 'DN' : myinvois_type_code === '04' ? 'RN' : 'CN';
    const doc_no = genDocNo(prefix);
    const sub = Number(subtotal_myr);
    const tax = Number(tax_myr);
    const total = Number((sub + tax).toFixed(2));

    const { rows } = await db.query(
      `INSERT INTO billing_adjustments
       (doc_no, myinvois_type_code, invoice_id, original_invoice_no, tenant_code, reason, subtotal_myr, tax_myr, total_myr, status, created_by)
       VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,'Applied',$10) RETURNING *`,
      [doc_no, myinvois_type_code, invoice_id, original_invoice_no, tenant_code, reason, sub, tax, total, req.user.email || req.user.id]
    );

    if (invoice_id && myinvois_type_code === '02') {
      await db.query(
        `UPDATE billing_invoices
         SET credited_myr = credited_myr + $1,
             balance_due_myr = GREATEST(total_myr + debited_myr - paid_myr - (credited_myr + $1), 0),
             status = CASE WHEN total_myr + debited_myr - paid_myr - (credited_myr + $1) <= 0 THEN 'Paid' ELSE status END,
             updated_at = NOW()
         WHERE id = $2`,
        [total, invoice_id]
      );
    } else if (invoice_id && myinvois_type_code === '03') {
      await db.query(
        `UPDATE billing_invoices
         SET debited_myr = debited_myr + $1,
             balance_due_myr = GREATEST(total_myr + (debited_myr + $1) - paid_myr - credited_myr, 0),
             status = CASE WHEN status = 'Paid' THEN 'Partial' ELSE status END,
             updated_at = NOW()
         WHERE id = $2`,
        [total, invoice_id]
      );
    }
    res.status(201).json({ adjustment: rows[0] });
  } catch (err) {
    res.status(500).json({ error: err.message });
  }
});

// ---------- PAYMENTS ----------
router.get('/payments', requireAuth, async (req, res) => {
  try {
    const isSuper = req.user.role === 'super_admin';
    const tenantCode = req.query.tenant_code || req.user.tenant_code;
    const { rows } = isSuper && !req.query.tenant_code
      ? await db.query('SELECT * FROM billing_payments ORDER BY id DESC LIMIT 200')
      : await db.query('SELECT * FROM billing_payments WHERE tenant_code = $1 ORDER BY id DESC LIMIT 200', [tenantCode]);
    res.json({ payments: rows });
  } catch (err) {
    res.status(500).json({ error: err.message });
  }
});

router.post('/payments', requireAuth, requireRole(['super_admin', 'reseller']), async (req, res) => {
  try {
    const { invoice_id = null, tenant_code, method, reference_no = null, amount_myr, notes = null } = req.body;
    if (!tenant_code || !method || !amount_myr) {
      return res.status(400).json({ error: 'tenant_code, method, and amount_myr are required' });
    }
    const amt = Number(amount_myr);
    const payment_no = genDocNo('PAY');

    const { rows } = await db.query(
      `INSERT INTO billing_payments
       (payment_no, invoice_id, tenant_code, method, reference_no, amount_myr, verified_by, notes)
       VALUES ($1,$2,$3,$4,$5,$6,$7,$8) RETURNING *`,
      [payment_no, invoice_id, tenant_code, method, reference_no, amt, req.user.email || req.user.id, notes]
    );

    if (invoice_id) {
      await db.query(
        `UPDATE billing_invoices
         SET paid_myr = paid_myr + $1,
             balance_due_myr = GREATEST(total_myr + debited_myr - (paid_myr + $1) - credited_myr, 0),
             status = CASE WHEN total_myr + debited_myr - (paid_myr + $1) - credited_myr <= 0 THEN 'Paid' ELSE 'Partial' END,
             updated_at = NOW()
         WHERE id = $2`,
        [amt, invoice_id]
      );
    }
    res.status(201).json({ payment: rows[0] });
  } catch (err) {
    res.status(500).json({ error: err.message });
  }
});

// ---------- REPORTS (SST-02 + AR SUMMARY) & SOA ----------
router.get('/reports/summary', requireAuth, requireRole(['super_admin']), async (_req, res) => {
  try {
    const [inv, pay, adj, qt] = await Promise.all([
      db.query(`
        SELECT
          COUNT(*)::int AS total_invoices,
          COALESCE(SUM(subtotal_myr), 0)::numeric(12,2) AS total_subtotal_myr,
          COALESCE(SUM(tax_6_myr), 0)::numeric(12,2) AS total_sst_6_myr,
          COALESCE(SUM(tax_8_myr), 0)::numeric(12,2) AS total_sst_8_myr,
          COALESCE(SUM(total_tax_myr), 0)::numeric(12,2) AS total_sst_myr,
          COALESCE(SUM(total_myr), 0)::numeric(12,2) AS total_billed_myr,
          COALESCE(SUM(balance_due_myr), 0)::numeric(12,2) AS total_receivable_myr
        FROM billing_invoices WHERE status <> 'Void'
      `),
      db.query(`SELECT COALESCE(SUM(amount_myr), 0)::numeric(12,2) AS total_collected_myr FROM billing_payments`),
      db.query(`
        SELECT
          COALESCE(SUM(CASE WHEN myinvois_type_code = '02' THEN total_myr ELSE 0 END), 0)::numeric(12,2) AS total_credit_notes_myr,
          COALESCE(SUM(CASE WHEN myinvois_type_code = '03' THEN total_myr ELSE 0 END), 0)::numeric(12,2) AS total_debit_notes_myr,
          COALESCE(SUM(CASE WHEN myinvois_type_code = '04' THEN total_myr ELSE 0 END), 0)::numeric(12,2) AS total_refund_notes_myr
        FROM billing_adjustments WHERE status <> 'Void'
      `),
      db.query(`SELECT COUNT(*)::int AS open_quotes FROM billing_quotations WHERE status IN ('Draft','Sent','Approved')`),
    ]);

    res.json({
      ...inv.rows[0],
      total_collected_myr: pay.rows[0].total_collected_myr,
      ...adj.rows[0],
      open_quotes: qt.rows[0].open_quotes,
    });
  } catch (err) {
    res.status(500).json({ error: err.message });
  }
});

router.get('/soa/:tenantCode', requireAuth, async (req, res) => {
  try {
    const code = req.params.tenantCode;
    const [customer, invoices, payments, adjustments] = await Promise.all([
      db.query('SELECT * FROM billing_customers WHERE tenant_code = $1 LIMIT 1', [code]),
      db.query('SELECT * FROM billing_invoices WHERE tenant_code = $1 ORDER BY created_at DESC', [code]),
      db.query('SELECT * FROM billing_payments WHERE tenant_code = $1 ORDER BY paid_at DESC', [code]),
      db.query('SELECT * FROM billing_adjustments WHERE tenant_code = $1 ORDER BY created_at DESC', [code]),
    ]);
    res.json({
      tenant_code: code,
      customer: customer.rows[0] || null,
      invoices: invoices.rows,
      payments: payments.rows,
      adjustments: adjustments.rows,
    });
  } catch (err) {
    res.status(500).json({ error: err.message });
  }
});

module.exports = router;
