const express = require('express');
const crypto = require('crypto');
const db = require('../db');
const { requireAuth, requireRole } = require('../middleware/auth');

const router = express.Router();

// ---------- GET ALL EXTENSIONS ----------
router.get('/extensions', requireAuth, async (req, res) => {
  try {
    const targetTenant = req.role === 'super_admin' ? req.query.tenant_code : req.tenantCode;
    const { rows } = targetTenant
      ? await db.query('SELECT * FROM pbx_extensions WHERE tenant_code = $1 ORDER BY extension_number ASC', [targetTenant])
      : await db.query('SELECT * FROM pbx_extensions ORDER BY tenant_code ASC, extension_number ASC');
    res.json({ extensions: rows });
  } catch (err) {
    res.status(500).json({ error: err.message });
  }
});

// ---------- CREATE / UPDATE EXTENSION ----------
router.post('/extensions', requireAuth, requireRole('super_admin', 'reseller'), async (req, res) => {
  try {
    const { tenant_code, extension_number, display_name = '', sip_domain = 'pbx.techskoop.my', device_type = 'softphone', monthly_rate_myr = null, status = 'active' } = req.body;
    if (!tenant_code || !extension_number) return res.status(400).json({ error: 'tenant_code and extension_number are required' });

    const { rows } = await db.query(
      `INSERT INTO pbx_extensions (tenant_code, extension_number, display_name, sip_domain, device_type, monthly_rate_myr, status, updated_at)
       VALUES ($1,$2,$3,$4,$5,$6,$7,NOW())
       ON CONFLICT (tenant_code, extension_number) DO UPDATE SET
         display_name=EXCLUDED.display_name, sip_domain=EXCLUDED.sip_domain,
         device_type=EXCLUDED.device_type, monthly_rate_myr=EXCLUDED.monthly_rate_myr,
         status=EXCLUDED.status, updated_at=NOW()
       RETURNING *`,
      [tenant_code.trim(), String(extension_number).trim(), display_name, sip_domain, device_type, monthly_rate_myr === '' ? null : monthly_rate_myr, status]
    );
    res.json({ extension: rows[0] });
  } catch (err) {
    res.status(500).json({ error: err.message });
  }
});

// ---------- DELETE EXTENSION ----------
router.delete('/extensions/:id', requireAuth, requireRole('super_admin', 'reseller'), async (req, res) => {
  try {
    await db.query('DELETE FROM pbx_extensions WHERE id = $1', [req.params.id]);
    res.json({ deleted: true });
  } catch (err) {
    res.status(500).json({ error: err.message });
  }
});

// ---------- GET ALL DIDS ----------
router.get('/dids', requireAuth, async (req, res) => {
  try {
    const targetTenant = req.role === 'super_admin' ? req.query.tenant_code : req.tenantCode;
    const { rows } = targetTenant
      ? await db.query('SELECT * FROM pbx_dids WHERE tenant_code = $1 ORDER BY did_number ASC', [targetTenant])
      : await db.query('SELECT * FROM pbx_dids ORDER BY tenant_code ASC, did_number ASC');
    res.json({ dids: rows });
  } catch (err) {
    res.status(500).json({ error: err.message });
  }
});

// ---------- CREATE / UPDATE DID ----------
router.post('/dids', requireAuth, requireRole('super_admin', 'reseller'), async (req, res) => {
  try {
    const { tenant_code, did_number, provider = 'SIP Trunk', route_target = 'ivr_main', monthly_rate_myr = 50, setup_fee_myr = 0, status = 'active' } = req.body;
    if (!tenant_code || !did_number) return res.status(400).json({ error: 'tenant_code and did_number are required' });

    const { rows } = await db.query(
      `INSERT INTO pbx_dids (tenant_code, did_number, provider, route_target, monthly_rate_myr, setup_fee_myr, status, updated_at)
       VALUES ($1,$2,$3,$4,$5,$6,$7,NOW())
       ON CONFLICT (did_number) DO UPDATE SET
         tenant_code=EXCLUDED.tenant_code, provider=EXCLUDED.provider, route_target=EXCLUDED.route_target,
         monthly_rate_myr=EXCLUDED.monthly_rate_myr, setup_fee_myr=EXCLUDED.setup_fee_myr,
         status=EXCLUDED.status, updated_at=NOW()
       RETURNING *`,
      [tenant_code.trim(), String(did_number).trim(), provider, route_target, Number(monthly_rate_myr), Number(setup_fee_myr), status]
    );
    res.json({ did: rows[0] });
  } catch (err) {
    res.status(500).json({ error: err.message });
  }
});

// ---------- DELETE DID ----------
router.delete('/dids/:id', requireAuth, requireRole('super_admin', 'reseller'), async (req, res) => {
  try {
    await db.query('DELETE FROM pbx_dids WHERE id = $1', [req.params.id]);
    res.json({ deleted: true });
  } catch (err) {
    res.status(500).json({ error: err.message });
  }
});

// ---------- REAL-TIME BILLING SYNC SUMMARY ----------
router.get('/billing-summary', requireAuth, async (_req, res) => {
  try {
    const { rows } = await db.query('SELECT * FROM v_tenant_billing_sync ORDER BY tenant_code ASC');
    res.json({ summary: rows });
  } catch (err) {
    res.status(500).json({ error: err.message });
  }
});

// ---------- SYNC TENANT LIVE EXTENSIONS & DIDS -> NEW QUOTATION ----------
router.post('/sync-to-quote', requireAuth, requireRole('super_admin', 'reseller'), async (req, res) => {
  try {
    const { tenant_code, company_name, contact_email = null } = req.body;
    if (!tenant_code) return res.status(400).json({ error: 'tenant_code is required' });

    const [extRes, didRes, pkgRes, compRes] = await Promise.all([
      db.query(`SELECT COUNT(*)::int AS cnt FROM pbx_extensions WHERE tenant_code = $1 AND status = 'active'`, [tenant_code]),
      db.query(`SELECT did_number, monthly_rate_myr FROM pbx_dids WHERE tenant_code = $1 AND status = 'active'`, [tenant_code]),
      db.query(`SELECT * FROM billing_packages WHERE active = TRUE ORDER BY seat_limit ASC`),
      db.query(`SELECT * FROM billing_company_profile WHERE id = 1 LIMIT 1`),
    ]);

    const seatCount = extRes.rows[0].cnt || 1;
    const pkgs = pkgRes.rows;
    const plan = pkgs.find((p) => seatCount <= Number(p.seat_limit)) || pkgs[pkgs.length - 1] || {
      name: 'Starter Cloud PBX',
      monthly_price_myr: 99,
      tax_rate: 8,
    };

    const items = [
      { desc: `${plan.name} (${seatCount} active SIP extensions)`, qty: 1, unit_price: Number(plan.monthly_price_myr), tax_rate: Number(plan.tax_rate || 8) },
    ];
    for (const d of didRes.rows) {
      items.push({ desc: `DID Number Rental: ${d.did_number}`, qty: 1, unit_price: Number(d.monthly_rate_myr), tax_rate: 6 });
    }

    const sst = Boolean(compRes.rows[0]?.sst_registered);
    let subtotal = 0, tax6 = 0, tax8 = 0;
    for (const it of items) {
      const line = it.qty * it.unit_price;
      subtotal += line;
      if (sst && it.tax_rate === 6) tax6 += line * 0.06;
      if (sst && it.tax_rate === 8) tax8 += line * 0.08;
    }
    const totalTax = Number((tax6 + tax8).toFixed(2));
    const total = Number((subtotal + totalTax).toFixed(2));

    const d = new Date();
    const quote_no = `QT-${d.getFullYear()}${String(d.getMonth() + 1).padStart(2, '0')}-${crypto.randomInt(1000, 9999)}`;
    const validUntil = new Date(Date.now() + 14 * 86400000).toISOString().slice(0, 10);

    const { rows } = await db.query(
      `INSERT INTO billing_quotations
       (quote_no, tenant_code, company_name, contact_email, items_json,
        subtotal_myr, tax_6_myr, tax_8_myr, total_tax_myr, total_myr, status, valid_until, notes, created_by)
       VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,'Draft',$11,$12,'billing-sync')
       RETURNING *`,
      [quote_no, tenant_code, company_name || tenant_code, contact_email, JSON.stringify(items),
       subtotal.toFixed(2), tax6.toFixed(2), tax8.toFixed(2), totalTax, total, validUntil,
       `Synced live from Extensions & DID Management Centre (${seatCount} ext, ${didRes.rows.length} DID).`]
    );

    res.status(201).json({ quotation: rows[0], synced_extensions: seatCount, synced_dids: didRes.rows.length });
  } catch (err) {
    res.status(500).json({ error: err.message });
  }
});


// ---------- GET DISTINCT TENANTS FOR DROPDOWNS ----------
router.get('/tenants', requireAuth, async (_req, res) => {
  try {
    const { rows } = await db.query(`
      SELECT DISTINCT tenant_code,
             COALESCE(MAX(tenant_name), tenant_code) AS tenant_name,
             COALESCE(MAX(sip_domain), 'pbx.techskoop.my') AS sip_domain
      FROM pbx_extensions
      GROUP BY tenant_code
      ORDER BY tenant_code ASC
    `);
    res.json({ tenants: rows });
  } catch (err) {
    res.status(500).json({ error: err.message });
  }
});


// ---------- REAL-TIME FREESWITCH REGISTRATION SYNC ----------
const { execFile } = require("child_process");

function fetchLiveFsRegistrations() {
  return new Promise((resolve) => {
    execFile("docker", ["exec", "fusionpbx-freeswitch", "fs_cli", "-x", "show registrations as json"], { timeout: 5000 }, (err, stdout) => {
      if (err || !stdout) return resolve([]);
      try {
        const parsed = JSON.parse(stdout.trim());
        resolve(Array.isArray(parsed.rows) ? parsed.rows : []);
      } catch {
        resolve([]);
      }
    });
  });
}

router.post("/sync-registrations", requireAuth, async (_req, res) => {
  try {
    const liveRegs = await fetchLiveFsRegistrations();
    const onlineSet = new Set(
      liveRegs.map((r) => `${r.reg_user}@${r.realm}`.toLowerCase())
    );
    const { rows: exts } = await db.query(
      "SELECT id, extension_number, sip_domain FROM pbx_extensions"
    );

    let onlineCount = 0;
    for (const ext of exts) {
      const key = `${ext.extension_number}@${ext.sip_domain}`.toLowerCase();
      const isOnline = onlineSet.has(key);
      if (isOnline) onlineCount++;
      await db.query(
        "UPDATE pbx_extensions SET registration_status = $1, updated_at = NOW() WHERE id = $2",
        [isOnline ? "Registered" : "Offline", ext.id]
      );
    }

    res.json({
      ok: true,
      total: exts.length,
      online: onlineCount,
      offline: exts.length - onlineCount,
      live_rows: liveRegs.length
    });
  } catch (err) {
    res.status(500).json({ error: err.message });
  }
});

module.exports = router;
