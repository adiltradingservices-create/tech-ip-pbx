const { Pool } = require('pg');
const { execFile } = require('child_process');
const { promisify } = require('util');
const crypto = require('crypto');
const db = require('../db');

const execFileAsync = promisify(execFile);
let pbxPool = null;

function isConfigured() {
  const url = process.env.FUSIONPBX_DB_URL || '';
  return url.startsWith('postgres') && !url.includes('YOUR_FUSIONPBX_IP');
}

function getPbxPool() {
  if (!isConfigured()) return null;
  if (!pbxPool) {
    pbxPool = new Pool({
      connectionString: process.env.FUSIONPBX_DB_URL,
      connectionTimeoutMillis: 6000,
      idleTimeoutMillis: 15000,
      ssl: process.env.FUSIONPBX_SSL === 'true' ? { rejectUnauthorized: false } : false,
    });
    pbxPool.on('error', (err) => {
      console.error('FusionPBX pool warning:', err.message);
    });
  }
  return pbxPool;
}

async function runFreeSwitchCmd(remoteCmd) {
  const vpsIp = (process.env.FUSIONPBX_VPS_IP || '127.0.0.1').trim();
  const sshUser = (process.env.FUSIONPBX_SSH_USER || 'root').trim();
  const isLocal = vpsIp === '127.0.0.1' || vpsIp === 'localhost' || vpsIp === '217.15.162.79';

  if (isLocal) {
    const wrappedCmd = `if command -v fs_cli >/dev/null 2>&1; then ${remoteCmd}; else ${remoteCmd.replace(/fs_cli/g, "docker exec fusionpbx-freeswitch fs_cli")}; fi`;
    const { stdout } = await execFileAsync('bash', ['-c', wrappedCmd], {
      timeout: 10000,
      maxBuffer: 2 * 1024 * 1024,
    });
    return String(stdout || '');
  }

  const { stdout } = await execFileAsync(
    'ssh',
    [
      '-o', 'BatchMode=yes',
      '-o', 'ConnectTimeout=6',
      '-o', 'StrictHostKeyChecking=accept-new',
      `${sshUser}@${vpsIp}`,
      remoteCmd,
    ],
    { timeout: 12000, maxBuffer: 2 * 1024 * 1024 }
  );
  return String(stdout || '');
}

async function checkFusionPbxHealth() {
  if (!isConfigured()) {
    return {
      configured: false,
      connected: false,
      message: 'Set FUSIONPBX_DB_URL in techskoop_api/.env to connect live server.',
    };
  }
  try {
    const pool = getPbxPool();
    const res = await pool.query("SELECT COUNT(*)::int AS domain_count FROM v_domains WHERE domain_enabled = 'true'");
    return {
      configured: true,
      connected: true,
      vps_ip: process.env.FUSIONPBX_VPS_IP || '217.15.162.79',
      live_domains: res.rows[0]?.domain_count ?? 0,
      message: 'Connected to live FusionPBX PostgreSQL & FreeSWITCH.',
    };
  } catch (err) {
    return {
      configured: true,
      connected: false,
      message: `FusionPBX connection failed: ${err.message}`,
    };
  }
}

async function fetchLiveFreeSwitchRegistrations() {
  const remoteCmd = 'fs_cli -x "sofia status profile internal reg" 2>/dev/null; fs_cli -x "sofia status profile external reg" 2>/dev/null; fs_cli -x "show registrations" 2>/dev/null || true';
  const stdout = await runFreeSwitchCmd(remoteCmd);

  const registeredSet = new Set();
  const registeredUsersOnly = new Set();
  const userAgents = new Map();
  const blocks = stdout.split(/Call-ID:/i);

  for (const block of blocks) {
    const userMatch = block.match(/User:\s*([^\s@]+)@([^\s\r\n]+)/i);
    if (userMatch) {
      const extNum = userMatch[1].trim();
      const domain = userMatch[2].trim().toLowerCase();
      const key = `${extNum}@${domain}`;
      registeredSet.add(key);
      registeredUsersOnly.add(extNum);

      const agentMatch = block.match(/Agent:\s*([^\r\n]+)/i);
      if (agentMatch) {
        userAgents.set(key, agentMatch[1].trim());
      }
    }
  }

  for (const line of stdout.split(/\r?\n/)) {
    const parts = line.split(",");
    if (parts.length >= 4 && /^\d+$/.test(parts[0].trim())) {
      const extNum = parts[0].trim();
      const domain = parts[1].trim().toLowerCase();
      registeredSet.add(`${extNum}@${domain}`);
      registeredUsersOnly.add(extNum);
    }
  }

  return { registeredSet, registeredUsersOnly, userAgents, rawCount: registeredSet.size };
}

async function syncLiveRegistrations() {
  const { registeredSet, registeredUsersOnly, userAgents, rawCount } = await fetchLiveFreeSwitchRegistrations();
  const localExts = await db.query(
    'SELECT id, extension_number, sip_domain, registration_status FROM pbx_extensions'
  );

  let onlineCount = 0;
  let offlineCount = 0;

  for (const row of localExts.rows) {
    const key = `${String(row.extension_number).trim()}@${String(row.sip_domain).trim().toLowerCase()}`;
    const voiceDomain = (process.env.VOICE_DOMAIN || process.env.SIP_DOMAIN || '').trim().toLowerCase();
    const isOnline = registeredSet.has(key);
    const nextStatus = isOnline ? 'Registered' : 'Offline';
    const agent = userAgents.get(key);

    if (isOnline) {
      onlineCount++;
    } else {
      offlineCount++;
    }

    if (agent) {
      await db.query(
        'UPDATE pbx_extensions SET registration_status = $1, device_type = $2 WHERE id = $3',
        [nextStatus, agent.slice(0, 60), row.id]
      );
    } else {
      await db.query(
        'UPDATE pbx_extensions SET registration_status = $1 WHERE id = $2',
        [nextStatus, row.id]
      );
    }
  }

  return {
    active_sip_registrations: rawCount,
    online_extensions: onlineCount,
    offline_extensions: offlineCount,
  };
}

async function fetchLiveActiveCalls() {
  const stdout = await runFreeSwitchCmd('fs_cli -x "show calls as json" 2>/dev/null || true');
  try {
    const trimmed = stdout.trim();
    if (!trimmed || !trimmed.startsWith('{')) {
      return { active_calls: 0, rows: [] };
    }
    const parsed = JSON.parse(trimmed);
    const rows = Array.isArray(parsed.rows) ? parsed.rows : [];
    return {
      active_calls: Number(parsed.row_count ?? rows.length) || 0,
      rows: rows.map((r) => ({
        uuid: r.uuid || '',
        direction: r.direction || 'inbound',
        created: r.created || '',
        caller_name: r.cid_name || r.initial_cid_name || 'Unknown',
        caller_number: r.cid_num || r.initial_cid_num || '',
        destination: r.dest || r.callee_num || '',
        state: r.callstate || r.state || 'ACTIVE',
      })),
    };
  } catch (err) {
    return { active_calls: 0, rows: [], warning: err.message };
  }
}

async function fetchFusionPbxCdr({ limit = 50, domain = '' } = {}) {
  const pool = getPbxPool();
  if (!pool) {
    throw new Error('FUSIONPBX_DB_URL is not configured.');
  }

  const safeLimit = Math.min(Math.max(Number(limit) || 50, 1), 200);
  const params = [safeLimit];
  let domainFilter = '';
  if (domain && domain.trim()) {
    params.push(domain.trim().toLowerCase());
    domainFilter = 'AND LOWER(d.domain_name) = $2';
  }

  const cdrRes = await pool.query(
    `SELECT
       c.xml_cdr_uuid AS id,
       COALESCE(d.domain_name, c.domain_name, '') AS sip_domain,
       COALESCE(NULLIF(c.caller_id_name, ''), 'Caller') AS caller_name,
       COALESCE(c.caller_id_number, '') AS caller_number,
       COALESCE(c.destination_number, '') AS destination_number,
       COALESCE(c.direction, 'local') AS direction,
       c.start_stamp,
       COALESCE(c.duration, 0)::int AS duration_sec,
       COALESCE(c.billsec, 0)::int AS billsec,
       COALESCE(c.hangup_cause, 'NORMAL_CLEARING') AS hangup_cause
     FROM v_xml_cdr c
     LEFT JOIN v_domains d ON d.domain_uuid = c.domain_uuid
     WHERE c.start_stamp IS NOT NULL
       ${domainFilter}
     ORDER BY c.start_stamp DESC
     LIMIT $1`,
    params
  );

  const statsRes = await pool.query(
    `SELECT
       COUNT(*)::int AS total_24h,
       COUNT(*) FILTER (WHERE COALESCE(billsec, 0) > 0)::int AS answered_24h,
       COALESCE(ROUND(AVG(NULLIF(billsec, 0)))::int, 0) AS avg_talk_sec
     FROM v_xml_cdr
     WHERE start_stamp >= NOW() - INTERVAL '24 hours'`
  );

  return {
    summary_24h: statsRes.rows[0] || { total_24h: 0, answered_24h: 0, avg_talk_sec: 0 },
    records: cdrRes.rows,
  };
}

async function syncFromLiveFusionPbx() {
  const pool = getPbxPool();
  if (!pool) {
    throw new Error('FUSIONPBX_DB_URL is not configured yet in techskoop_api/.env.');
  }

  const domainsRes = await pool.query(`
    SELECT
      d.domain_uuid,
      d.domain_name,
      COALESCE(d.domain_description, d.domain_name) AS company_label,
      (SELECT COUNT(*)::int FROM v_extensions e WHERE e.domain_uuid = d.domain_uuid AND e.enabled = 'true') AS ext_count,
      (SELECT COUNT(*)::int FROM v_destinations dest WHERE dest.domain_uuid = d.domain_uuid AND dest.destination_enabled = 'true') AS did_count
    FROM v_domains d
    WHERE d.domain_enabled = 'true'
    ORDER BY d.domain_name ASC
  `);

  let syncedTenants = 0;
  const domainCodeMap = new Map();

  for (let i = 0; i < domainsRes.rows.length; i++) {
    const row = domainsRes.rows[i];
    const code = `FPBX-${String(i + 1).padStart(3, '0')}`;
    domainCodeMap.set(row.domain_uuid, {
      code,
      companyName: row.company_label || row.domain_name,
      domainName: row.domain_name,
    });

    const existing = await db.query('SELECT id FROM tenants WHERE sip_domain = $1', [row.domain_name]);
    if (existing.rows.length > 0) {
      await db.query(
        `UPDATE tenants
         SET company_name = $1,
             extension_count = $2,
             did_count = $3,
             status = 'Live',
             trunk_status = 'Registered'
         WHERE sip_domain = $4`,
        [row.company_label || row.domain_name, row.ext_count || 0, row.did_count || 0, row.domain_name]
      );
    } else {
      await db.query(
        `INSERT INTO tenants (
          code, company_name, contact_email, platforms, status, brand_color,
          sip_domain, extension_count, did_count, voice_channels, trunk_status
         )
         VALUES ($1, $2, $3, $4, 'Live', '#2563EB', $5, $6, $7, 10, 'Registered')`,
        [
          code,
          row.company_label || row.domain_name,
          `admin@${row.domain_name}`,
          ['Android', 'iOS', 'Windows', 'Web'],
          row.domain_name,
          row.ext_count || 0,
          row.did_count || 0,
        ]
      );
    }
    syncedTenants++;
  }

  const extRes = await pool.query(`
    SELECT
      e.extension_uuid,
      e.domain_uuid,
      d.domain_name,
      e.extension,
      e.password,
      COALESCE(NULLIF(e.effective_caller_id_name, ''), NULLIF(e.description, ''), 'Extension ' || e.extension) AS display_name,
      COALESCE(NULLIF(e.outbound_caller_id_number, ''), NULLIF(e.effective_caller_id_number, ''), '+603-3250-8800') AS outbound_cid,
      e.enabled
    FROM v_extensions e
    JOIN v_domains d ON d.domain_uuid = e.domain_uuid
    WHERE d.domain_enabled = 'true'
    ORDER BY d.domain_name ASC, e.extension ASC
  `);

  let syncedExtensions = 0;
  for (const ext of extRes.rows) {
    const meta = domainCodeMap.get(ext.domain_uuid) || {
      code: 'FPBX-001',
      companyName: ext.domain_name || 'Techskoop PBX',
      domainName: ext.domain_name || 'pbx.techskoop.my',
    };
    const safeTenantName = String(meta.companyName || meta.domainName || 'Techskoop PBX').trim() || 'Techskoop PBX';
    const safeSipPassword = String(ext.password || '').trim() || ('TSk#' + String(ext.extension || '000').replace(/[^0-9A-Za-z]/g, '') + 'Live');
    const defaultStatus = ext.enabled === 'true' ? 'Offline' : 'Suspended';

    const existingExt = await db.query(
      'SELECT id FROM pbx_extensions WHERE sip_domain = $1 AND extension_number = $2',
      [ext.domain_name, String(ext.extension)]
    );

    if (existingExt.rows.length > 0) {
      await db.query(
        `UPDATE pbx_extensions
         SET tenant_code = $1,
             tenant_name = $2,
             display_name = $3,
             sip_password = $4,
             outbound_caller_id = $5,
             registration_status = CASE WHEN $6 = 'Suspended' THEN 'Offline' ELSE registration_status END
         WHERE id = $7`,
        [
          meta.code,
          safeTenantName,
          ext.display_name,
          safeSipPassword,
          ext.outbound_cid,
          defaultStatus,
          existingExt.rows[0].id,
        ]
      );
    } else {
      await db.query(
        `INSERT INTO pbx_extensions (
          tenant_code, tenant_name, sip_domain, extension_number, display_name,
          sip_password, outbound_caller_id, device_type, registration_status
         )
         VALUES ($1, $2, $3, $4, $5, $6, $7, 'FusionPBX Endpoint', $8)`,
        [
          meta.code,
          safeTenantName,
          ext.domain_name,
          String(ext.extension),
          ext.display_name,
          safeSipPassword,
          ext.outbound_cid,
          defaultStatus,
        ]
      );
    }
    syncedExtensions++;
  }

  let regSummary = { online_extensions: 0, offline_extensions: syncedExtensions };
  try {
    regSummary = await syncLiveRegistrations();
  } catch (err) {
    console.warn('FreeSWITCH fs_cli check skipped during sync:', err.message);
  }

  return {
    syncedTenants,
    syncedExtensions,
    ...regSummary,
  };
}

async function pushExtensionToFusionPbx({
  sipDomain,
  extensionNumber,
  displayName,
  sipPassword,
  outboundCallerId,
}) {
  const pool = getPbxPool();
  if (!pool) return { pushed: false, reason: 'FusionPBX not configured' };

  const domRes = await pool.query('SELECT domain_uuid FROM v_domains WHERE domain_name = $1 LIMIT 1', [sipDomain]);
  if (domRes.rows.length === 0) {
    return { pushed: false, reason: `Domain ${sipDomain} not found on FusionPBX` };
  }

  const domainUuid = domRes.rows[0].domain_uuid;
  const dupCheck = await pool.query(
    'SELECT extension_uuid FROM v_extensions WHERE domain_uuid = $1 AND extension = $2 LIMIT 1',
    [domainUuid, String(extensionNumber)]
  );
  if (dupCheck.rows.length > 0) {
    return { pushed: false, reason: `Extension ${extensionNumber} already exists on ${sipDomain}` };
  }

  const extUuid = crypto.randomUUID();
  await pool.query(
    `INSERT INTO v_extensions (
      extension_uuid, domain_uuid, extension, password,
      effective_caller_id_name, outbound_caller_id_number,
      user_context, enabled, description
     )
     VALUES ($1, $2, $3, $4, $5, $6, $7, 'true', $8)`,
    [
      extUuid,
      domainUuid,
      String(extensionNumber),
      sipPassword,
      displayName,
      outboundCallerId,
      sipDomain,
      `Provisioned via Techskoop (${displayName})`,
    ]
  );

  return { pushed: true, extension_uuid: extUuid };
}

module.exports = {
  checkFusionPbxHealth,
  syncLiveRegistrations,
  fetchLiveActiveCalls,
  fetchFusionPbxCdr,
  syncFromLiveFusionPbx,
  pushExtensionToFusionPbx,
};