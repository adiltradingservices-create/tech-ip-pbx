const express = require('express');
const db = require('../db');
const { requireAuth, requireRole } = require('../middleware/auth');
const provisioner = require('../services/provisioner');
const billingAdapter = require('../services/billingAdapter');

const router = express.Router();

// 1. Unified Flutter App Bootstrap (RBAC profile, tenant, reseller branding, subscription & WebRTC)
router.get('/me', requireAuth, async (req, res) => {
  try {
    let profile = null;

    if (req.role === 'extension_user' && String(req.user.sub || '').startsWith('ext_')) {
      const extId = String(req.user.sub).replace('ext_', '');
      const extRes = await db.query(
        `SELECT id, tenant_code, display_name AS full_name, extension_number, sip_domain
         FROM pbx_extensions WHERE id = $1 LIMIT 1`,
        [extId]
      );
      if (extRes.rows.length === 0) {
        return res.status(404).json({ message: 'Extension account not found.' });
      }
      const extRow = extRes.rows[0];
      profile = {
        id: extRow.id,
        tenant_code: extRow.tenant_code,
        full_name: extRow.full_name,
        email: `${extRow.extension_number}@${extRow.sip_domain}`,
        role: 'extension_user',
        extension_number: extRow.extension_number,
        is_active: true,
      };
    } else {
      const userRes = await db.query(
        `SELECT id, tenant_code, full_name, email, phone, role, reseller_id,
                extension_number, fusionpbx_extension_uuid, is_active
         FROM users WHERE id = $1 LIMIT 1`,
        [req.user.sub]
      );
      if (userRes.rows.length === 0) {
        return res.status(404).json({ message: 'User account not found.' });
      }
      profile = { ...userRes.rows[0], role: req.role };
    }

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
      sipDomain: tenant ? tenant.sip_domain : req.sipDomain || undefined,
      extensionNumber: profile.extension_number || 'admin',
    });

    const branding = tenant?.metadata_json?.branding || null;
    const planWhitelist = tenant?.metadata_json?.plan_whitelist || null;

    return res.json({ profile, tenant, reseller, subscription, webrtc, branding, plan_whitelist: planWhitelist });
  } catch (err) {
    console.error('GET /v1/provision/me error:', err.message);
    return res.status(500).json({ message: 'Failed to load workspace profile.' });
  }
});

// 2. Dynamic WebRTC WSS + Time-Limited HMAC TURN Config (+ Strictly Scoped Extension SIP Auth)
router.get('/webrtc-config', requireAuth, async (req, res) => {
  try {
    let sipDomain = '';
    let extNum = '';

    if (req.role === 'extension_user') {
      extNum = req.extensionNumber || '';
      sipDomain = req.sipDomain || '';
      if (!sipDomain && req.tenantCode && req.tenantCode !== 'techskoop_master') {
        const tRes = await db.query('SELECT sip_domain FROM tenants WHERE code = $1 LIMIT 1', [req.tenantCode]);
        sipDomain = tRes.rows[0]?.sip_domain || '';
      }
    } else if (req.role === 'tenant_admin') {
      const tRes = await db.query('SELECT sip_domain FROM tenants WHERE code = $1 LIMIT 1', [req.tenantCode]);
      sipDomain = tRes.rows[0]?.sip_domain || '';
      extNum = String(req.query.extension || '').trim();
    } else {
      sipDomain = String(req.query.sip_domain || '').trim();
      extNum = String(req.query.extension || '').trim();
    }

    const webrtc = await provisioner.buildWebRtcConfig({
      sipDomain: sipDomain || undefined,
      extensionNumber: extNum || 'guest',
    });

    let extensionCredentials = null;
    if (extNum && webrtc.sip_domain) {
      const extRes = req.role === 'super_admin'
        ? await db.query(
            `SELECT extension_number, display_name, sip_password, outbound_caller_id, registration_status, sip_domain
             FROM pbx_extensions
             WHERE LOWER(sip_domain) = LOWER($1) AND extension_number = $2
             LIMIT 1`,
            [webrtc.sip_domain, extNum]
          )
        : await db.query(
            `SELECT extension_number, display_name, sip_password, outbound_caller_id, registration_status, sip_domain
             FROM pbx_extensions
             WHERE tenant_code = $1 AND extension_number = $2
             LIMIT 1`,
            [req.tenantCode, extNum]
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

// 3. Atomic Zero-Touch FusionPBX Tenant Provisioner (Super Admin only)
router.post('/tenant', requireAuth, requireRole('super_admin'), async (req, res) => {
  try {
    const provisioned = await provisioner.provisionTenant(req.body || {});
    return res.status(201).json({ ok: true, ...provisioned });
  } catch (err) {
    console.error('POST /v1/provision/tenant error:', err.message);
    return res.status(400).json({ message: err.message });
  }
});

// 4. Active PBX Media Nodes Registry (Super Admin only)
router.get('/nodes', requireAuth, requireRole('super_admin'), async (_req, res) => {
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