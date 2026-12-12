const express = require('express');
const db = require('../db');
const { requireAuth } = require('../middleware/auth');
const provisioner = require('../services/provisioner');
const billingAdapter = require('../services/billingAdapter');

const router = express.Router();

// 1. Unified Flutter App Bootstrap (RBAC profile, tenant, reseller branding, subscription & WebRTC)
router.get('/me', requireAuth, async (req, res) => {
  try {
    const userRes = await db.query(
      `SELECT id, tenant_code, full_name, email, phone, role, reseller_id,
              extension_number, fusionpbx_extension_uuid, is_active
       FROM users WHERE id = $1 LIMIT 1`,
      [req.user.sub]
    );
    if (userRes.rows.length === 0) {
      return res.status(404).json({ message: 'User account not found.' });
    }
    const profile = userRes.rows[0];

    let tenant = null;
    if (profile.tenant_code && profile.tenant_code !== 'techskoop_master') {
      const tRes = await db.query('SELECT * FROM tenants WHERE code = $1 LIMIT 1', [profile.tenant_code]);
      tenant = tRes.rows[0] || null;
    }

    let reseller = null;
    const targetResellerId = profile.reseller_id || (tenant && tenant.reseller_id);
    if (targetResellerId) {
      const rRes = await db.query('SELECT * FROM resellers WHERE id = $1 LIMIT 1', [targetResellerId]);
      reseller = rRes.rows[0] || null;
    }

    const subscription = tenant ? await billingAdapter.getTenantSubscription(tenant.code) : null;
    const webrtc = await provisioner.buildWebRtcConfig({
      sipDomain: tenant ? tenant.sip_domain : undefined,
      extensionNumber: profile.extension_number || 'admin',
    });

    return res.json({ profile, tenant, reseller, subscription, webrtc });
  } catch (err) {
    console.error('GET /v1/provision/me error:', err.message);
    return res.status(500).json({ message: 'Failed to load workspace profile.' });
  }
});

// 2. Dynamic WebRTC WSS + Time-Limited HMAC TURN Config (+ Extension SIP Auth for Staff)
router.get('/webrtc-config', requireAuth, async (req, res) => {
  try {
    const userRes = await db.query(
      'SELECT tenant_code, extension_number FROM users WHERE id = $1 LIMIT 1',
      [req.user.sub]
    );
    const u = userRes.rows[0] || {};
    let sipDomain = (req.query.sip_domain || '').trim();
    const extNum = (req.query.extension || u.extension_number || '').trim();

    if (!sipDomain && u.tenant_code && u.tenant_code !== 'techskoop_master') {
      const tRes = await db.query('SELECT sip_domain FROM tenants WHERE code = $1 LIMIT 1', [u.tenant_code]);
      sipDomain = tRes.rows[0]?.sip_domain || '';
    }

    const webrtc = await provisioner.buildWebRtcConfig({
      sipDomain: sipDomain || undefined,
      extensionNumber: extNum || 'guest',
    });

    let extensionCredentials = null;
    if (extNum && webrtc.sip_domain) {
      const extRes = await db.query(
        `SELECT extension_number, display_name, sip_password, outbound_caller_id, registration_status
         FROM pbx_extensions
         WHERE LOWER(sip_domain) = LOWER($1) AND extension_number = $2
         LIMIT 1`,
        [webrtc.sip_domain, extNum]
      );
      if (extRes.rows.length > 0) {
        extensionCredentials = extRes.rows[0];
      }
    }

    return res.json({ webrtc, extension: extensionCredentials });
  } catch (err) {
    console.error('GET /v1/provision/webrtc-config error:', err.message);
    return res.status(500).json({ message: 'Failed to build WebRTC configuration.' });
  }
});

// 3. Atomic Zero-Touch FusionPBX Tenant Provisioner (Super Admin or Reseller)
router.post('/tenant', requireAuth, async (req, res) => {
  try {
    const role = req.user.role;
    if (!['super_admin', 'reseller'].includes(role)) {
      return res.status(403).json({ message: 'Only super_admin or reseller accounts can provision tenants.' });
    }

    const payload = { ...(req.body || {}) };
    if (role === 'reseller') {
      const uRes = await db.query('SELECT reseller_id FROM users WHERE id = $1 LIMIT 1', [req.user.sub]);
      const resellerId = uRes.rows[0]?.reseller_id;
      if (!resellerId) {
        return res.status(403).json({ message: 'Reseller profile is not linked to an active partner.' });
      }
      payload.reseller_id = resellerId;
    }

    const provisioned = await provisioner.provisionTenant(payload);
    return res.status(201).json({ ok: true, ...provisioned });
  } catch (err) {
    console.error('POST /v1/provision/tenant error:', err.message);
    return res.status(400).json({ message: err.message });
  }
});

// 4. Active PBX Media Nodes Registry
router.get('/nodes', requireAuth, async (_req, res) => {
  try {
    const result = await db.query(
      'SELECT id, node_code, name, sip_domain, wss_url, stun_url, turn_url, turns_url, public_ip, max_tenants, is_active FROM pbx_nodes ORDER BY id ASC'
    );
    return res.json({ nodes: result.rows });
  } catch (err) {
    console.error('GET /v1/provision/nodes error:', err.message);
    return res.status(500).json({ message: 'Failed to load PBX nodes.' });
  }
});

module.exports = router;
