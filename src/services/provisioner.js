const { Pool } = require('pg');
const { execFile } = require('child_process');
const { promisify } = require('util');
const crypto = require('crypto');
const fs = require('fs');
const path = require('path');
const bcrypt = require('bcryptjs');
const db = require('../db');
const { getPbxConfig } = require('../config/pbxEnv');
const billingAdapter = require('./billingAdapter');

const execFileAsync = promisify(execFile);
let fusionPool = null;

function getFusionPool() {
  const url = (process.env.FUSIONPBX_DB_URL || '').trim();
  if (!url.startsWith('postgres')) {
    throw new Error('FUSIONPBX_DB_URL is not configured.');
  }
  if (!fusionPool) {
    fusionPool = new Pool({
      connectionString: url,
      connectionTimeoutMillis: 6000,
      idleTimeoutMillis: 15000,
    });
    fusionPool.on('error', (err) => {
      console.error('Provisioner FusionPBX pool warning:', err.message);
    });
  }
  return fusionPool;
}

function escapeXml(str) {
  return String(str || '')
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;')
    .replace(/'/g, '&apos;');
}

function generateTurnCredentials(identityLabel, ttlSeconds = 86400) {
  const cfg = getPbxConfig();
  const expiresAt = Math.floor(Date.now() / 1000) + ttlSeconds;
  const username = `${expiresAt}:${identityLabel}`;
  const credential = cfg.turnSecret
    ? crypto.createHmac('sha1', cfg.turnSecret).update(username).digest('base64')
    : '';
  return { username, credential, ttl_seconds: ttlSeconds };
}

async function buildWebRtcConfig({ sipDomain, extensionNumber = 'guest' }) {
  const cfg = getPbxConfig();
  const nodeRes = await db.query(
    'SELECT * FROM pbx_nodes WHERE is_active = TRUE ORDER BY id ASC LIMIT 1'
  );
  const node = nodeRes.rows[0] || {};
  const realm = (sipDomain || node.sip_domain || cfg.pbxDomain).trim();
  const turnAuth = generateTurnCredentials(`${extensionNumber}@${realm}`);

  return {
    sip_domain: realm,
    wss_url: node.wss_url || cfg.wssUrl,
    transport: 'wss',
    ice_servers: [
      { urls: [node.stun_url || cfg.stunUrl] },
      {
        urls: [
          node.turn_url || cfg.turnUrl,
          `${(node.turn_url || cfg.turnUrl).split("?")[0]}?transport=tcp`,
          node.turns_url || cfg.turnsUrl,
        ],
        username: turnAuth.username,
        credential: turnAuth.credential,
      },
    ],
    turn_ttl_seconds: turnAuth.ttl_seconds,
  };
}

async function reloadFreeSwitchXml() {
  const cfg = getPbxConfig();
  try {
    if (fs.existsSync(cfg.cacheDir)) {
      for (const entry of fs.readdirSync(cfg.cacheDir)) {
        const full = path.join(cfg.cacheDir, entry);
        if (fs.statSync(full).isFile()) {
          fs.unlinkSync(full);
        }
      }
    }
  } catch (err) {
    console.warn('Cache cleanup notice:', err.message);
  }

  const { stdout } = await execFileAsync(
    'docker',
    [
      'exec',
      cfg.fsContainer,
      'fs_cli',
      '-H',
      cfg.eslHost,
      '-P',
      String(cfg.eslPort),
      '-p',
      cfg.eslPassword,
      '-x',
      'reloadxml',
    ],
    { timeout: 10000 }
  );
  return String(stdout || '').trim();
}

async function cloneBaseDialplans(client, targetDomainUuid, targetSipDomain) {
  const baseRes = await client.query(
    `SELECT d.domain_uuid, d.domain_name, dp.app_uuid, dp.dialplan_name,
            dp.dialplan_number, dp.dialplan_destination, dp.dialplan_continue,
            dp.dialplan_xml, dp.dialplan_order, dp.dialplan_description
     FROM v_dialplans dp
     JOIN v_domains d ON d.domain_uuid = dp.domain_uuid
     WHERE dp.dialplan_name IN ('user_exists', 'local_extension')
       AND dp.dialplan_enabled = true
     ORDER BY dp.dialplan_order ASC`
  );

  const seen = new Set();
  for (const row of baseRes.rows) {
    if (seen.has(row.dialplan_name)) continue;
    seen.add(row.dialplan_name);

    const existing = await client.query(
      'SELECT dialplan_uuid FROM v_dialplans WHERE domain_uuid = $1 AND dialplan_name = $2 LIMIT 1',
      [targetDomainUuid, row.dialplan_name]
    );
    if (existing.rows.length > 0) continue;

    const newDpUuid = crypto.randomUUID();
    const updatedXml = String(row.dialplan_xml || '')
      .replace(/uuid="[0-9a-f-]{36}"/i, `uuid="${newDpUuid}"`)
      .split(row.domain_name)
      .join(targetSipDomain);

    await client.query(
      `INSERT INTO v_dialplans (
        domain_uuid, dialplan_uuid, app_uuid, dialplan_context, dialplan_name,
        dialplan_number, dialplan_destination, dialplan_continue, dialplan_xml,
        dialplan_order, dialplan_enabled, dialplan_description, insert_date
      ) VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, true, $11, NOW())`,
      [
        targetDomainUuid,
        newDpUuid,
        row.app_uuid,
        targetSipDomain,
        row.dialplan_name,
        row.dialplan_number,
        row.dialplan_destination,
        row.dialplan_continue,
        updatedXml,
        row.dialplan_order || 100,
        row.dialplan_description || row.dialplan_name,
      ]
    );
  }
}

async function provisionTenant(payload = {}) {
  const {
    company_name,
    contact_email,
    admin_password,
    sip_domain,
    reseller_id = null,
    timezone = 'Asia/Kuala_Lumpur',
    caller_id_number = '+603-3250-8800',
    billing_provider = 'trial',
    plan_code = 'cloud_pbx_starter',
    extensions = [],
    ring_groups = [],
    ivr_menus = [],
  } = payload;

  if (!company_name || !contact_email) {
    throw new Error('company_name and contact_email are required.');
  }

  const cfg = getPbxConfig();
  const nodeRes = await db.query(
    'SELECT * FROM pbx_nodes WHERE is_active = TRUE ORDER BY id ASC LIMIT 1'
  );
  if (nodeRes.rows.length === 0) {
    throw new Error('No active PBX node available in pbx_nodes.');
  }
  const node = nodeRes.rows[0];

  const slug = company_name.toLowerCase().replace(/[^a-z0-9]/g, '').slice(0, 14) || 'tenant';
  const targetDomain = (sip_domain && sip_domain.trim())
    ? sip_domain.trim().toLowerCase()
    : `${slug}.${node.sip_domain || cfg.pbxDomain}`;
  const tenantCode = `TEN-${Date.now().toString().slice(-5)}`;

  const extList = Array.isArray(extensions) && extensions.length > 0
    ? extensions
    : [
        { extension: '101', display_name: 'Reception', email: contact_email.trim() },
        { extension: '102', display_name: 'Support Desk' },
      ];

  const pool = getFusionPool();
  const client = await pool.connect();
  let domainUuid;
  const provisionedExts = [];
  const provisionedRingGroups = [];
  const provisionedIvrs = [];

  try {
    await client.query('BEGIN');

    const domCheck = await client.query(
      'SELECT domain_uuid FROM v_domains WHERE LOWER(domain_name) = $1 LIMIT 1',
      [targetDomain]
    );
    if (domCheck.rows.length > 0) {
      domainUuid = domCheck.rows[0].domain_uuid;
      await client.query(
        'UPDATE v_domains SET domain_enabled = true, domain_description = $1, update_date = NOW() WHERE domain_uuid = $2',
        [company_name.trim(), domainUuid]
      );
    } else {
      domainUuid = crypto.randomUUID();
      await client.query(
        `INSERT INTO v_domains (domain_uuid, domain_name, domain_enabled, domain_description, insert_date)
         VALUES ($1, $2, true, $3, NOW())`,
        [domainUuid, targetDomain, company_name.trim()]
      );
    }

    await cloneBaseDialplans(client, domainUuid, targetDomain);

    for (const item of extList) {
      const extNum = String(item.extension || item.extension_number || '').trim();
      if (!extNum) continue;
      const displayName = (item.display_name || `Extension ${extNum}`).trim();
      const sipPassword = (item.sip_password && item.sip_password.trim())
        ? item.sip_password.trim()
        : `TSk#${crypto.randomInt(1000, 9999)}Web`;
      const outCid = (item.outbound_caller_id || caller_id_number).trim();

      const extCheck = await client.query(
        'SELECT extension_uuid FROM v_extensions WHERE domain_uuid = $1 AND extension = $2 LIMIT 1',
        [domainUuid, extNum]
      );
      let extUuid;
      if (extCheck.rows.length > 0) {
        extUuid = extCheck.rows[0].extension_uuid;
        await client.query(
          `UPDATE v_extensions
           SET password = $1, effective_caller_id_name = $2, outbound_caller_id_number = $3,
               user_context = $4, enabled = true, update_date = NOW()
           WHERE extension_uuid = $5`,
          [sipPassword, displayName, outCid, targetDomain, extUuid]
        );
      } else {
        extUuid = crypto.randomUUID();
        await client.query(
          `INSERT INTO v_extensions (
            extension_uuid, domain_uuid, extension, password,
            effective_caller_id_name, outbound_caller_id_number,
            directory_first_name, directory_visible, directory_exten_visible,
            call_timeout, user_context, enabled, description, insert_date
          ) VALUES ($1, $2, $3, $4, $5, $6, $7, true, true, 30, $8, true, $9, NOW())`,
          [extUuid, domainUuid, extNum, sipPassword, displayName, outCid, displayName, targetDomain, `Techskoop: ${displayName}`]
        );
      }

      provisionedExts.push({
        extension_uuid: extUuid,
        extension_number: extNum,
        display_name: displayName,
        sip_password: sipPassword,
        outbound_caller_id: outCid,
        email: item.email || null,
      });
    }

    for (const rg of (Array.isArray(ring_groups) ? ring_groups : [])) {
      const rgExt = String(rg.extension || '').trim();
      const rgName = (rg.name || `Ring Group ${rgExt}`).trim();
      if (!rgExt) continue;

      const rgUuid = crypto.randomUUID();
      const dpUuid = crypto.randomUUID();
      const strategy = rg.strategy || 'simultaneous';
      const timeout = Number(rg.timeout) || 25;

      const dpXml = [
        `<extension name="${escapeXml(rgName)}" continue="false" uuid="${dpUuid}">`,
        `  <condition field="destination_number" expression="^${escapeXml(rgExt)}$">`,
        `    <action application="ring_ready" data=""/>`,
        `    <action application="set" data="ring_group_uuid=${rgUuid}"/>`,
        `    <action application="lua" data="app.lua ring_groups"/>`,
        `  </condition>`,
        `</extension>`,
      ].join('\n');

      await client.query(
        `INSERT INTO v_dialplans (
          domain_uuid, dialplan_uuid, app_uuid, dialplan_context, dialplan_name,
          dialplan_number, dialplan_destination, dialplan_continue, dialplan_xml,
          dialplan_order, dialplan_enabled, dialplan_description, insert_date
        ) VALUES ($1, $2, '1d61fb65-1eec-bc73-a6ee-a6203b4fe6f2', $3, $4, $5, true, false, $6, 101, true, $7, NOW())`,
        [domainUuid, dpUuid, targetDomain, rgName, rgExt, dpXml, rgName]
      );

      await client.query(
        `INSERT INTO v_ring_groups (
          domain_uuid, ring_group_uuid, dialplan_uuid, ring_group_name,
          ring_group_extension, ring_group_call_timeout, ring_group_strategy,
          ring_group_ringback, ring_group_context, ring_group_enabled, ring_group_description, insert_date
        ) VALUES ($1, $2, $3, $4, $5, $6, $7, '\${us-ring}', $8, true, $9, NOW())`,
        [domainUuid, rgUuid, dpUuid, rgName, rgExt, timeout, strategy, targetDomain, rgName]
      );

      for (const dest of (Array.isArray(rg.members) ? rg.members : [])) {
        await client.query(
          `INSERT INTO v_ring_group_destinations (
            ring_group_destination_uuid, domain_uuid, ring_group_uuid,
            destination_number, destination_delay, destination_timeout, destination_enabled, insert_date
          ) VALUES ($1, $2, $3, $4, 0, $5, true, NOW())`,
          [crypto.randomUUID(), domainUuid, rgUuid, String(dest).trim(), timeout]
        );
      }
      provisionedRingGroups.push({ ring_group_uuid: rgUuid, name: rgName, extension: rgExt });
    }

    for (const ivr of (Array.isArray(ivr_menus) ? ivr_menus : [])) {
      const ivrExt = String(ivr.extension || '').trim();
      const ivrName = (ivr.name || `IVR ${ivrExt}`).trim();
      if (!ivrExt) continue;

      const ivrUuid = crypto.randomUUID();
      const dpUuid = crypto.randomUUID();
      const greetLong = ivr.greet_long || 'ivr/ivr-welcome_to_freeswitch.wav';

      const dpXml = [
        `<extension name="${escapeXml(ivrName)}" continue="false" uuid="${dpUuid}">`,
        `  <condition field="destination_number" expression="^${escapeXml(ivrExt)}$">`,
        `    <action application="ring_ready" data=""/>`,
        `    <action application="answer" data=""/>`,
        `    <action application="sleep" data="1000"/>`,
        `    <action application="ivr" data="${ivrUuid}"/>`,
        `  </condition>`,
        `</extension>`,
      ].join('\n');

      await client.query(
        `INSERT INTO v_dialplans (
          domain_uuid, dialplan_uuid, app_uuid, dialplan_context, dialplan_name,
          dialplan_number, dialplan_destination, dialplan_continue, dialplan_xml,
          dialplan_order, dialplan_enabled, dialplan_description, insert_date
        ) VALUES ($1, $2, 'a5788e9b-58bc-bd1b-df59-fff5d51253ab', $3, $4, $5, true, false, $6, 102, true, $7, NOW())`,
        [domainUuid, dpUuid, targetDomain, ivrName, ivrExt, dpXml, ivrName]
      );

      await client.query(
        `INSERT INTO v_ivr_menus (
          ivr_menu_uuid, domain_uuid, dialplan_uuid, ivr_menu_name, ivr_menu_extension,
          ivr_menu_greet_long, ivr_menu_timeout, ivr_menu_inter_digit_timeout,
          ivr_menu_max_failures, ivr_menu_max_timeouts, ivr_menu_digit_len,
          ivr_menu_direct_dial, ivr_menu_context, ivr_menu_enabled, ivr_menu_description, insert_date
        ) VALUES ($1, $2, $3, $4, $5, $6, 10000, 2000, 3, 3, 4, true, $7, true, $8, NOW())`,
        [ivrUuid, domainUuid, dpUuid, ivrName, ivrExt, greetLong, targetDomain, ivrName]
      );

      let order = 1;
      for (const opt of (Array.isArray(ivr.options) ? ivr.options : [])) {
        await client.query(
          `INSERT INTO v_ivr_menu_options (
            ivr_menu_option_uuid, ivr_menu_uuid, domain_uuid, ivr_menu_option_digits,
            ivr_menu_option_action, ivr_menu_option_param, ivr_menu_option_order,
            ivr_menu_option_description, ivr_menu_option_enabled, insert_date
          ) VALUES ($1, $2, $3, $4, 'menu-exec-app', $5, $6, $7, true, NOW())`,
          [
            crypto.randomUUID(),
            ivrUuid,
            domainUuid,
            String(opt.digit).trim(),
            `transfer ${String(opt.destination).trim()} XML ${targetDomain}`,
            order++,
            opt.description || `Option ${opt.digit}`,
          ]
        );
      }
      provisionedIvrs.push({ ivr_menu_uuid: ivrUuid, name: ivrName, extension: ivrExt });
    }

    await client.query('COMMIT');
  } catch (err) {
    await client.query('ROLLBACK');
    throw err;
  } finally {
    client.release();
  }

  const tenantRes = await db.query(
    `INSERT INTO tenants (
      code, company_name, contact_email, platforms, status, brand_color,
      sip_domain, extension_count, did_count, voice_channels, trunk_status,
      reseller_id, pbx_node_id, fusionpbx_domain_uuid, timezone
    ) VALUES ($1, $2, $3, $4, 'Live', '#2563EB', $5, $6, 2, 10, 'Registered', $7, $8, $9, $10)
    ON CONFLICT (sip_domain) DO UPDATE SET
      company_name = EXCLUDED.company_name,
      extension_count = EXCLUDED.extension_count,
      fusionpbx_domain_uuid = EXCLUDED.fusionpbx_domain_uuid,
      pbx_node_id = EXCLUDED.pbx_node_id,
      status = 'Live',
      trunk_status = 'Registered',
      updated_at = NOW()
    RETURNING *`,
    [
      tenantCode,
      company_name.trim(),
      contact_email.trim(),
      ['Android', 'iOS', 'Windows', 'Web'],
      targetDomain,
      provisionedExts.length,
      reseller_id,
      node.id,
      domainUuid,
      timezone,
    ]
  );
  const tenant = tenantRes.rows[0];

  const plainAdminPass = (admin_password && admin_password.trim())
    ? admin_password.trim()
    : `TSkAdmin#${crypto.randomInt(1000, 9999)}`;
  const adminHash = await bcrypt.hash(plainAdminPass, 10);

  await db.query(
    `INSERT INTO users (tenant_code, full_name, email, password_hash, role, reseller_id, is_active)
     VALUES ($1, $2, $3, $4, 'tenant_admin', $5, TRUE)
     ON CONFLICT (email) DO UPDATE SET
       tenant_code = EXCLUDED.tenant_code,
       role = 'tenant_admin',
       updated_at = NOW()`,
    [tenant.code, `${company_name.trim()} Admin`, contact_email.trim().toLowerCase(), adminHash, reseller_id]
  );

  for (const ext of provisionedExts) {
    const existingExt = await db.query(
      'SELECT id FROM pbx_extensions WHERE sip_domain = $1 AND extension_number = $2 LIMIT 1',
      [targetDomain, ext.extension_number]
    );
    if (existingExt.rows.length > 0) {
      await db.query(
        `UPDATE pbx_extensions
         SET tenant_code = $1, tenant_name = $2, display_name = $3,
             sip_password = $4, outbound_caller_id = $5, fusionpbx_extension_uuid = $6
         WHERE id = $7`,
        [tenant.code, tenant.company_name, ext.display_name, ext.sip_password, ext.outbound_caller_id, ext.extension_uuid, existingExt.rows[0].id]
      );
    } else {
      await db.query(
        `INSERT INTO pbx_extensions (
          tenant_code, tenant_name, sip_domain, extension_number, display_name,
          sip_password, outbound_caller_id, device_type, registration_status, fusionpbx_extension_uuid
        ) VALUES ($1, $2, $3, $4, $5, $6, $7, 'Techskoop Unified App', 'Offline', $8)`,
        [tenant.code, tenant.company_name, targetDomain, ext.extension_number, ext.display_name, ext.sip_password, ext.outbound_caller_id, ext.extension_uuid]
      );
    }

    const staffEmail = (ext.email || `ext${ext.extension_number}@${targetDomain}`).toLowerCase();
    const staffHash = await bcrypt.hash(ext.sip_password, 10);
    await db.query(
      `INSERT INTO users (
        tenant_code, full_name, email, password_hash, role,
        extension_number, fusionpbx_extension_uuid, is_active
      ) VALUES ($1, $2, $3, $4, 'extension_user', $5, $6, TRUE)
      ON CONFLICT (email) DO NOTHING`,
      [tenant.code, ext.display_name, staffEmail, staffHash, ext.extension_number, ext.extension_uuid]
    );
  }

  const subscription = await billingAdapter.activateTenantSubscription({
    tenantCode: tenant.code,
    resellerId: reseller_id,
    provider: billing_provider,
    planCode: plan_code,
    seatCount: Math.max(provisionedExts.length, 5),
  });

  const reloadResult = await reloadFreeSwitchXml();
  const webrtc = await buildWebRtcConfig({ sipDomain: targetDomain, extensionNumber: provisionedExts[0]?.extension_number || '101' });

  return {
    tenant,
    fusionpbx_domain_uuid: domainUuid,
    portal_login: {
      url: `https://${cfg.portalDomain}`,
      admin_email: contact_email.trim().toLowerCase(),
      admin_password: plainAdminPass,
    },
    extensions: provisionedExts,
    ring_groups: provisionedRingGroups,
    ivr_menus: provisionedIvrs,
    subscription,
    webrtc,
    freeswitch_reload: reloadResult,
  };
}

module.exports = {
  buildWebRtcConfig,
  reloadFreeSwitchXml,
  provisionTenant,
};
