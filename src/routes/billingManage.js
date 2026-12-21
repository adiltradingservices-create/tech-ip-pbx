const express = require('express');
const PDFDocument = require('pdfkit');
const db = require('../db');
const { requireAuth, requireRole } = require('../middleware/auth');

const router = express.Router();

function calcTotals(items, sstRegistered = false) {
  let subtotal = 0, tax6 = 0, tax8 = 0;
  for (const it of items) {
    const qty = Number(it.qty || 1);
    const unit = Number(it.unit_price || 0);
    const line = qty * unit;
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

async function getCompanyProfile() {
  const { rows } = await db.query('SELECT * FROM billing_company_profile WHERE id = 1 LIMIT 1');
  return rows[0] || {
    legal_name: 'Techskoop SDN BHD',
    registration_no: '202501016216 (1617630-U)',
    address: 'Kuala Lumpur, Malaysia',
    sst_registered: false,
  };
}

// ---------- PACKAGES & RATES CRUD ----------
router.get('/packages', requireAuth, async (_req, res) => {
  try {
    const { rows } = await db.query('SELECT * FROM billing_packages ORDER BY monthly_price_myr ASC');
    res.json({ packages: rows });
  } catch (err) {
    res.status(500).json({ error: err.message });
  }
});

router.post('/packages', requireAuth, requireRole('super_admin'), async (req, res) => {
  try {
    const { code, name, description = '', seat_limit = 5, monthly_price_myr = 99, setup_fee_myr = 0, tax_rate = 8, active = true } = req.body;
    if (!code || !name) return res.status(400).json({ error: 'code and name are required' });
    const { rows } = await db.query(
      `INSERT INTO billing_packages (code, name, description, seat_limit, monthly_price_myr, setup_fee_myr, tax_rate, active, updated_at)
       VALUES ($1,$2,$3,$4,$5,$6,$7,$8,NOW())
       ON CONFLICT (code) DO UPDATE SET
         name=EXCLUDED.name, description=EXCLUDED.description, seat_limit=EXCLUDED.seat_limit,
         monthly_price_myr=EXCLUDED.monthly_price_myr, setup_fee_myr=EXCLUDED.setup_fee_myr,
         tax_rate=EXCLUDED.tax_rate, active=EXCLUDED.active, updated_at=NOW()
       RETURNING *`,
      [code.trim().toLowerCase(), name.trim(), description, Number(seat_limit), Number(monthly_price_myr), Number(setup_fee_myr), Number(tax_rate), Boolean(active)]
    );
    res.json({ package: rows[0] });
  } catch (err) {
    res.status(500).json({ error: err.message });
  }
});

router.delete('/packages/:id', requireAuth, requireRole('super_admin'), async (req, res) => {
  try {
    await db.query('DELETE FROM billing_packages WHERE id = $1', [req.params.id]);
    res.json({ deleted: true });
  } catch (err) {
    res.status(500).json({ error: err.message });
  }
});

// ---------- EDIT QUOTATION ----------
router.put('/quotations/:id', requireAuth, requireRole('super_admin', 'reseller'), async (req, res) => {
  try {
    const { company_name, contact_email, items_json, valid_until, status, notes } = req.body;
    const company = await getCompanyProfile();
    const items = Array.isArray(items_json) ? items_json : [];
    const totals = calcTotals(items, company.sst_registered);

    const { rows } = await db.query(
      `UPDATE billing_quotations
       SET company_name = COALESCE($2, company_name),
           contact_email = COALESCE($3, contact_email),
           items_json = $4,
           subtotal_myr = $5, tax_6_myr = $6, tax_8_myr = $7, total_tax_myr = $8, total_myr = $9,
           valid_until = COALESCE($10, valid_until),
           status = COALESCE($11, status),
           notes = COALESCE($12, notes),
           updated_at = NOW()
       WHERE id = $1
       RETURNING *`,
      [req.params.id, company_name, contact_email, JSON.stringify(items),
       totals.subtotal_myr, totals.tax_6_myr, totals.tax_8_myr, totals.total_tax_myr, totals.total_myr,
       valid_until, status, notes]
    );
    if (!rows.length) return res.status(404).json({ error: 'Quotation not found' });
    res.json({ quotation: rows[0] });
  } catch (err) {
    res.status(500).json({ error: err.message });
  }
});

// ---------- EDIT INVOICE ----------
router.put('/invoices/:id', requireAuth, requireRole('super_admin', 'reseller'), async (req, res) => {
  try {
    const { company_name, items_json, due_date, status, paid_myr } = req.body;
    const company = await getCompanyProfile();
    const items = Array.isArray(items_json) ? items_json : [];
    const totals = calcTotals(items, company.sst_registered);
    const paid = paid_myr !== undefined ? Number(paid_myr) : null;

    const { rows } = await db.query(
      `UPDATE billing_invoices
       SET company_name = COALESCE($2, company_name),
           items_json = $3,
           subtotal_myr = $4, tax_6_myr = $5, tax_8_myr = $6, total_tax_myr = $7, total_myr = $8,
           paid_myr = COALESCE($9, paid_myr),
           balance_due_myr = GREATEST(0, $8 - COALESCE($9, paid_myr)),
           due_date = COALESCE($10, due_date),
           status = COALESCE($11, status)
       WHERE id = $1
       RETURNING *`,
      [req.params.id, company_name, JSON.stringify(items),
       totals.subtotal_myr, totals.tax_6_myr, totals.tax_8_myr, totals.total_tax_myr, totals.total_myr,
       paid, due_date, status]
    );
    if (!rows.length) return res.status(404).json({ error: 'Invoice not found' });
    res.json({ invoice: rows[0] });
  } catch (err) {
    res.status(500).json({ error: err.message });
  }
});

// ---------- PDF GENERATOR (SHARED) ----------
function streamDocPdf(res, { title, docNo, docDate, dueLabel, dueDate, company, clientName, clientEmail, items, totals, status, notes }) {
  res.setHeader('Content-Type', 'application/pdf');
  res.setHeader('Content-Disposition', `attachment; filename="${docNo}.pdf"`);

  const doc = new PDFDocument({ margin: 50, size: 'A4' });
  doc.pipe(res);

  doc.fontSize(20).fillColor('#0F172A').text(company.legal_name || 'Techskoop SDN BHD', 50, 50);
  doc.fontSize(9).fillColor('#475569').text(company.registration_no || '', 50, 75);
  doc.text(company.address || 'Kuala Lumpur, Malaysia', 50, 88);

  doc.fontSize(22).fillColor('#1D4ED8').text(title, 350, 50, { align: 'right' });
  doc.fontSize(10).fillColor('#334155').text(`No: ${docNo}`, 350, 78, { align: 'right' });
  doc.text(`Date: ${docDate}`, 350, 92, { align: 'right' });
  if (dueDate) doc.text(`${dueLabel}: ${dueDate}`, 350, 106, { align: 'right' });
  doc.text(`Status: ${status}`, 350, 120, { align: 'right' });

  doc.moveTo(50, 145).lineTo(545, 145).strokeColor('#CBD5E1').stroke();

  doc.fontSize(11).fillColor('#0F172A').text('Bill To:', 50, 160);
  doc.fontSize(10).fillColor('#334155').text(clientName || '-', 50, 176);
  if (clientEmail) doc.text(clientEmail, 50, 190);

  let y = 225;
  doc.rect(50, y, 495, 22).fill('#F1F5F9');
  doc.fillColor('#0F172A').fontSize(9).text('Description', 58, y + 7);
  doc.text('Qty', 320, y + 7, { width: 40, align: 'right' });
  doc.text('Unit (RM)', 370, y + 7, { width: 70, align: 'right' });
  doc.text('Total (RM)', 450, y + 7, { width: 85, align: 'right' });
  y += 28;

  for (const it of items) {
    const qty = Number(it.qty || 1);
    const unit = Number(it.unit_price || 0);
    const line = (qty * unit).toFixed(2);
    doc.fillColor('#1E293B').fontSize(9).text(String(it.desc || ''), 58, y, { width: 255 });
    doc.text(String(qty), 320, y, { width: 40, align: 'right' });
    doc.text(unit.toFixed(2), 370, y, { width: 70, align: 'right' });
    doc.text(line, 450, y, { width: 85, align: 'right' });
    y += 22;
  }

  y += 10;
  doc.moveTo(340, y).lineTo(545, y).strokeColor('#CBD5E1').stroke();
  y += 10;
  doc.fontSize(9).fillColor('#334155').text('Subtotal:', 350, y, { width: 90, align: 'right' });
  doc.text(`RM ${Number(totals.subtotal_myr || 0).toFixed(2)}`, 450, y, { width: 85, align: 'right' });
  y += 16;
  doc.text('SST / Tax:', 350, y, { width: 90, align: 'right' });
  doc.text(`RM ${Number(totals.total_tax_myr || 0).toFixed(2)}`, 450, y, { width: 85, align: 'right' });
  y += 18;
  doc.fontSize(11).fillColor('#0F172A').text('Total:', 350, y, { width: 90, align: 'right' });
  doc.text(`RM ${Number(totals.total_myr || 0).toFixed(2)}`, 450, y, { width: 85, align: 'right' });

  if (notes) {
    y += 40;
    doc.fontSize(9).fillColor('#475569').text('Notes:', 50, y);
    doc.text(String(notes), 50, y + 14, { width: 495 });
  }

  doc.end();
}

router.get('/quotations/:id/pdf', requireAuth, async (req, res) => {
  try {
    const { rows } = await db.query('SELECT * FROM billing_quotations WHERE id = $1 LIMIT 1', [req.params.id]);
    if (!rows.length) return res.status(404).json({ error: 'Quotation not found' });
    const q = rows[0];
    const company = await getCompanyProfile();
    streamDocPdf(res, {
      title: 'QUOTATION',
      docNo: q.quote_no,
      docDate: new Date(q.created_at).toISOString().slice(0, 10),
      dueLabel: 'Valid Until',
      dueDate: q.valid_until ? new Date(q.valid_until).toISOString().slice(0, 10) : '',
      company,
      clientName: q.company_name,
      clientEmail: q.contact_email,
      items: q.items_json || [],
      totals: q,
      status: q.status,
      notes: q.notes,
    });
  } catch (err) {
    res.status(500).json({ error: err.message });
  }
});

router.get('/invoices/:id/pdf', requireAuth, async (req, res) => {
  try {
    const { rows } = await db.query('SELECT * FROM billing_invoices WHERE id = $1 LIMIT 1', [req.params.id]);
    if (!rows.length) return res.status(404).json({ error: 'Invoice not found' });
    const inv = rows[0];
    const company = await getCompanyProfile();
    streamDocPdf(res, {
      title: 'TAX INVOICE',
      docNo: inv.invoice_no,
      docDate: new Date(inv.created_at).toISOString().slice(0, 10),
      dueLabel: 'Due Date',
      dueDate: inv.due_date ? new Date(inv.due_date).toISOString().slice(0, 10) : '',
      company,
      clientName: inv.company_name,
      clientEmail: '',
      items: inv.items_json || [],
      totals: inv,
      status: inv.status,
      notes: '',
    });
  } catch (err) {
    res.status(500).json({ error: err.message });
  }
});

// ---------- WHATSAPP SHARE LINK (MANUAL, NEVER AUTO-SENDS) ----------
router.get('/whatsapp-link/:type/:id', requireAuth, async (req, res) => {
  try {
    const { type, id } = req.params;
    const phone = String(req.query.phone || '').replace(/[^\d]/g, '');
    const isQuote = type === 'quotation';
    const { rows } = await db.query(
      isQuote ? 'SELECT * FROM billing_quotations WHERE id = $1 LIMIT 1' : 'SELECT * FROM billing_invoices WHERE id = $1 LIMIT 1',
      [id]
    );
    if (!rows.length) return res.status(404).json({ error: 'Document not found' });
    const doc = rows[0];
    const docNo = isQuote ? doc.quote_no : doc.invoice_no;
    const pdfUrl = `https://app.techskoop.my/v1/billing-manage/${isQuote ? 'quotations' : 'invoices'}/${id}/pdf`;
    const message = isQuote
      ? `Hi ${doc.company_name}, your quotation ${docNo} (RM ${doc.total_myr}) from Techskoop SDN BHD is ready.\nDownload PDF: ${pdfUrl}`
      : `Hi ${doc.company_name}, your invoice ${docNo} (RM ${doc.total_myr}, Balance: RM ${doc.balance_due_myr}) from Techskoop SDN BHD is ready.\nDownload PDF: ${pdfUrl}`;
    const url = phone
      ? `https://wa.me/${phone}?text=${encodeURIComponent(message)}`
      : `https://wa.me/?text=${encodeURIComponent(message)}`;
    res.json({ url, pdf_url: pdfUrl, message });
  } catch (err) {
    res.status(500).json({ error: err.message });
  }
});

module.exports = router;
