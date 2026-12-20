const express = require('express');
const crypto = require('crypto');
const pool = require('../db'); // your pg Pool from /opt/techskoop-api/src/db.js

const router = express.Router();

// AES-256-GCM encryption for Meta System User Access Tokens
// Set CONFIG_ENC_KEY in /opt/techskoop-api/.env (64 hex chars = 32 bytes)
function getEncKey() {
  const hex = process.env.CONFIG_ENC_KEY || '';
  if (hex.length === 64) return Buffer.from(hex, 'hex');
  // Fallback derived from JWT_SECRET so it works immediately until CONFIG_ENC_KEY is set
  return crypto.createHash('sha256').update(process.env.JWT_SECRET || 'change-me').digest();
}

function encryptSecret(plain) {
  const iv = crypto.randomBytes(12);
  const cipher = crypto.createCipheriv('aes-256-gcm', getEncKey(), iv);
  const encrypted = Buffer.concat([cipher.update(String(plain), 'utf8'), cipher.final()]);
  const tag = cipher.getAuthTag();
  return `${iv.toString('hex')}:${tag.toString('hex')}:${encrypted.toString('hex')}`;
}

function sha256(val) {
  return crypto.createHash('sha256').update(String(val)).digest('hex');
}

function requireRole(...allowedRoles) {
  return (req, res, next) => {
    const role = (req.user?.role || '').toLowerCase();
    if (!req.user || !allowedRoles.includes(role)) {
      return res.status(403).json({ error: 'Forbidden: insufficient permissions' });
    }
    next();
  };
}

function resolveTargetTenant(req) {
  const role = (req.user?.role || '').toLowerCase();
  if (role === 'super_admin') {
    return req.query.tenant_id || req.body?.tenant_id || null;
  }
  return req.user.tenant_id || null;
}

// GET /v1/whatsapp/config
// - extension_user: 403 Forbidden
// - tenant_admin: returns ONLY their own tenant_id config (token never returned)
// - super_admin: pass ?scope=global OR ?tenant_id=XYZ
router.get(
  '/config',
  requireRole('tenant_admin', 'admin', 'super_admin'),
  async (req, res) => {
    try {
      const isSuper = (req.user.role || '').toLowerCase() === 'super_admin';
      const scope = isSuper && req.query.scope === 'global' ? 'global' : 'tenant';
      const tenantId = scope === 'global' ? null : resolveTargetTenant(req);

      if (scope === 'tenant' && !tenantId) {
        return res.status(400).json({ error: 'tenant_id is required for tenant scope' });
      }

      const { rows } = await pool.query(
        `SELECT id, scope, tenant_id, waba_id, phone_number_id,
                auto_missed_call_text_back, missed_call_template, is_active, updated_at
           FROM whatsapp_configs
          WHERE scope = $1 AND (tenant_id IS NOT DISTINCT FROM $2)
          LIMIT 1`,
        [scope, tenantId]
      );

      if (!rows.length) {
        return res.json({ configured: false, scope, tenant_id: tenantId });
      }

      return res.json({
        configured: true,
        ...rows[0],
        has_access_token: true,
      });
    } catch (err) {
      console.error('[GET /v1/whatsapp/config]', err);
      return res.status(500).json({ error: 'Database error' });
    }
  }
);

// PUT /v1/whatsapp/config
router.put(
  '/config',
  requireRole('tenant_admin', 'admin', 'super_admin'),
  async (req, res) => {
    try {
      const isSuper = (req.user.role || '').toLowerCase() === 'super_admin';
      const scope = isSuper && req.body.scope === 'global' ? 'global' : 'tenant';
      const tenantId = scope === 'global' ? null : resolveTargetTenant(req);

      const {
        waba_id,
        phone_number_id,
        access_token,
        verify_token,
        auto_missed_call_text_back = false,
        missed_call_template = '',
      } = req.body;

      if (!waba_id || !phone_number_id) {
        return res.status(400).json({ error: 'waba_id and phone_number_id are required' });
      }
      if (scope === 'tenant' && !tenantId) {
        return res.status(400).json({ error: 'tenant_id is required for tenant scope' });
      }

      const tokenEnc = access_token ? encryptSecret(access_token) : null;
      const verifyHash = verify_token ? sha256(verify_token) : null;
      const updatedBy = String(req.user.id || req.user.email || 'system');

      // Check existing row for this scope/tenant
      const existing = await pool.query(
        `SELECT id FROM whatsapp_configs
          WHERE scope = $1 AND (tenant_id IS NOT DISTINCT FROM $2)
          LIMIT 1`,
        [scope, tenantId]
      );

      if (existing.rows.length) {
        await pool.query(
          `UPDATE whatsapp_configs
              SET waba_id = $1,
                  phone_number_id = $2,
                  verify_token_hash = COALESCE($3, verify_token_hash),
                  access_token_enc = COALESCE($4, access_token_enc),
                  auto_missed_call_text_back = $5,
                  missed_call_template = $6,
                  updated_by = $7,
                  updated_at = NOW()
            WHERE id = $8`,
          [
            waba_id.trim(),
            phone_number_id.trim(),
            verifyHash,
            tokenEnc,
            Boolean(auto_missed_call_text_back),
            missed_call_template,
            updatedBy,
            existing.rows[0].id,
          ]
        );
      } else {
        await pool.query(
          `INSERT INTO whatsapp_configs
            (scope, tenant_id, waba_id, phone_number_id, verify_token_hash,
             access_token_enc, auto_missed_call_text_back, missed_call_template, updated_by)
           VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9)`,
          [
            scope,
            tenantId,
            waba_id.trim(),
            phone_number_id.trim(),
            verifyHash || sha256(crypto.randomBytes(16).toString('hex')),
            tokenEnc || '',
            Boolean(auto_missed_call_text_back),
            missed_call_template,
            updatedBy,
          ]
        );
      }

      return res.json({ ok: true, scope, tenant_id: tenantId });
    } catch (err) {
      if (err.code === '23505') {
        return res.status(409).json({
          error: 'This phone_number_id is already assigned to another tenant or global config.',
        });
      }
      console.error('[PUT /v1/whatsapp/config]', err);
      return res.status(500).json({ error: 'Database error' });
    }
  }
);

module.exports = router;
