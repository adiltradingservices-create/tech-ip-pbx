const express = require('express');
const crypto = require('crypto');
const bcrypt = require('bcryptjs');
const db = require('../db');
const { requireAuth } = require('../middleware/auth');

const router = express.Router();

// Public white-label theme lookup by custom portal hostname
router.get('/branding', async (req, res) => {
  try {
    const domain = String(req.query.domain || req.headers.host || '')
      .split(':')[0]
      .trim()
      .toLowerCase();

    if (domain && domain !== 'app.techskoop.my') {
      const rRes = await db.query(
        `SELECT id, reseller_code, company_name, custom_portal_domain, brand_logo_url, primary_color
         FROM resellers
         WHERE LOWER(custom_portal_domain) = $1 AND status = 'active'
         LIMIT 1`,
        [domain]
      );
      if (rRes.rows.length > 0) {
        return res.json({ white_label: true, brand: rRes.rows[0] });
      }
    }

    return res.json({
      white_label: false,
      brand: {
        company_name: 'Techskoop Cloud IP PBX',
        custom_portal_domain: 'app.techskoop.my',
        brand_logo_url: null,
        primary_color: '#2563EB',
      },
    });
  } catch (err) {
    console.error('GET /v1/resellers/branding error:', err.message);
    return res.status(500).json({ message: 'Failed to load portal branding.' });
  }
});

// List all white-label resellers (Super Admin only)
router.get('/', requireAuth, async (req, res) => {
  try {
    if (req.user.role !== 'super_admin') {
      return res.status(403).json({ message: 'Super admin access required.' });
    }
    const result = await db.query('SELECT * FROM resellers ORDER BY id DESC');
    return res.json({ resellers: result.rows });
  } catch (err) {
    console.error('GET /v1/resellers error:', err.message);
    return res.status(500).json({ message: 'Failed to load resellers.' });
  }
});

// Create white-label reseller + reseller login user (Super Admin only)
router.post('/', requireAuth, async (req, res) => {
  try {
    if (req.user.role !== 'super_admin') {
      return res.status(403).json({ message: 'Super admin access required.' });
    }
    const {
      company_name,
      contact_email,
      contact_phone,
      custom_portal_domain,
      brand_logo_url,
      primary_color,
      seat_quota,
      wholesale_plan,
      admin_password,
    } = req.body || {};

    if (!company_name || !contact_email) {
      return res.status(400).json({ message: 'company_name and contact_email are required.' });
    }

    const resellerCode = `RSL-${Date.now().toString().slice(-5)}`;
    const cleanDomain = custom_portal_domain ? custom_portal_domain.trim().toLowerCase() : null;

    const inserted = await db.query(
      `INSERT INTO resellers (
         reseller_code, company_name, contact_email, contact_phone,
         custom_portal_domain, brand_logo_url, primary_color, seat_quota, wholesale_plan
       ) VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9)
       RETURNING *`,
      [
        resellerCode,
        company_name.trim(),
        contact_email.trim().toLowerCase(),
        contact_phone || null,
        cleanDomain,
        brand_logo_url || null,
        primary_color || '#2563EB',
        Number(seat_quota) || 50,
        wholesale_plan || 'starter_partner',
      ]
    );
    const reseller = inserted.rows[0];

    const plainPass = (admin_password && admin_password.trim())
      ? admin_password.trim()
      : `TSkPartner#${crypto.randomInt(1000, 9999)}`;
    const hash = await bcrypt.hash(plainPass, 10);

    await db.query(
      `INSERT INTO users (tenant_code, full_name, email, password_hash, role, reseller_id, is_active)
       VALUES ($1, $2, $3, $4, 'reseller', $5, TRUE)
       ON CONFLICT (email) DO UPDATE SET
         role = 'reseller',
         reseller_id = EXCLUDED.reseller_id,
         updated_at = NOW()`,
      [resellerCode, `${company_name.trim()} Partner`, contact_email.trim().toLowerCase(), hash, reseller.id]
    );

    return res.status(201).json({
      ok: true,
      reseller,
      partner_login: {
        email: contact_email.trim().toLowerCase(),
        password: plainPass,
      },
    });
  } catch (err) {
    console.error('POST /v1/resellers error:', err.message);
    return res.status(400).json({ message: err.message });
  }
});

// Partner-scoped tenants list
router.get('/tenants', requireAuth, async (req, res) => {
  try {
    if (req.user.role === 'super_admin') {
      const all = await db.query('SELECT * FROM tenants ORDER BY id DESC');
      return res.json({ tenants: all.rows });
    }
    const uRes = await db.query('SELECT reseller_id FROM users WHERE id = $1 LIMIT 1', [req.user.sub]);
    const resellerId = uRes.rows[0]?.reseller_id;
    if (!resellerId) {
      return res.status(403).json({ message: 'Reseller scope not found.' });
    }
    const scoped = await db.query('SELECT * FROM tenants WHERE reseller_id = $1 ORDER BY id DESC', [resellerId]);
    return res.json({ tenants: scoped.rows });
  } catch (err) {
    console.error('GET /v1/resellers/tenants error:', err.message);
    return res.status(500).json({ message: 'Failed to load reseller tenants.' });
  }
});

module.exports = router;
