require('dotenv').config();
const express = require('express');
const cors = require('cors');
const helmet = require('helmet');
const bcrypt = require('bcryptjs');
const jwt = require('jsonwebtoken');
const db = require('./db');
const { requireAuth, requireRole, normalizeRole } = require('./middleware/auth');
const fusionBridge = require('./services/fusionpbx_bridge');
const provisionRoutes = require('./routes/provision');
const aiRoutes = require('./routes/ai');
const resellerRoutes = require('./routes/resellers');
const saasHookRoutes = require('./routes/saasHooks');
const phase2SoftphoneRoutes = require('./routes/phase2_softphone');
const livekitRoutes = require('./routes/livekit');
const opsControlRoutes = require('./routes/opsControl');
const realtimeRoutes = require('./routes/realtime');
const autonomousGrowthRoutes = require('./routes/autonomousGrowth');
const accountsRoutes = require('./routes/accounts');
const autopilotRoutes = require('./routes/autopilot');
const extensionsDidRoutes = require('./routes/extensionsDid');
const billingManageRoutes = require('./routes/billingManage');
const whatsappConfigRoutes = require('./routes/whatsappConfig');
const compatRoutes = require('./routes/compat');
const whatsappWebhookRoutes = require('./routes/whatsappWebhook');

const app = express();
app.use(helmet());
app.use(cors({ origin: process.env.CORS_ORIGIN || '*' }));
app.use(express.json({
  verify: (req, _res, buf) => {
    req.rawBody = buf;
  }
}));

async function ensureDefaultAdmin() {
  try {
    const hash = await bcrypt.hash('Techskoop@2026', 10);
    await db.query(
      `INSERT INTO users (tenant_code, email, password_hash, role)
       VALUES ($1, $2, $3, $4)
       ON CONFLICT (email) DO NOTHING`,
      ['techskoop_master', 'admin@techskoop.my', hash, 'super_admin']
    );
  } catch (err) {
    console.warn('Database not yet initialized:', err.message);
  }
}

async function resolveTenantDomain(tenantCode) {
  if (!tenantCode || tenantCode === 'techskoop_master') return null;
  const res = await db.query('SELECT sip_domain FROM tenants WHERE code = $1 LIMIT 1', [tenantCode]);
  return res.rows[0]?.sip_domain || null;
}

app.get('/v1/health', async (_req, res) => {
  try {
    await db.query('SELECT 1');
    const pbx = await fusionBridge.checkFusionPbxHealth();
    res.json({
      status: 'ok',
      service: 'techskoop-api',
      mode: 'cloud-ip-pbx',
      db: 'connected',
      fusionpbx: pbx,
    });
  } catch (err) {
    res.status(503).json({ status: 'degraded', db: err.message });
  }
});

app.get('/v1/bootstrap', (_req, res) => {
  const sipDomain = (process.env.FUSIONPBX_DOMAIN || process.env.DEFAULT_SIP_DOMAIN || 'pbx.techskoop.my').trim();
  const wssUrl = (process.env.WEBRTC_WSS_URL || `wss://${sipDomain}:7443`).trim();
  const stunUrl = (process.env.TURN_STUN_URL || `stun:${sipDomain}:3478`).trim();
  const turnUrl = (process.env.TURN_SERVER_URL || `turn:${sipDomain}:3478`).trim();
  const iceServers = [
    { urls: [stunUrl] },
    ...(process.env.TURN_USERNAME && process.env.TURN_CREDENTIAL
      ? [{
          urls: [turnUrl],
          username: process.env.TURN_USERNAME,
          credential: process.env.TURN_CREDENTIAL,
        }]
      : [{ urls: [turnUrl] }]),
  ];

  res.json({
    status: 'ok',
    service: 'techskoop-api',
    sip_domain: sipDomain,
    wss_url: wssUrl,
    livekit_url: (process.env.LIVEKIT_URL || 'wss://livekit.techskoop.my').trim(),
    ice_servers: iceServers,
    app_version: {
      latest: process.env.LATEST_APP_VERSION || '1.0.0',
      min_supported: process.env.MIN_APP_VERSION || '1.0.0',
      force_update: process.env.FORCE_APP_UPDATE === 'true',
    },
    features: {
      video: process.env.FEATURE_VIDEO === 'true',
      whatsapp: process.env.FEATURE_WHATSAPP !== 'false',
      ai_voicemail: process.env.FEATURE_AI_VOICEMAIL !== 'false',
    },
  });
});

// Admin / Portal Login (super_admin & tenant_admin)
app.post('/v1/auth/login', async (req, res) => {
  try {
    const { email, password } = req.body || {};
    if (!email || !password) {
      return res.status(400).json({ message: 'Email and password are required.' });
    }

    const result = await db.query(
      'SELECT id, tenant_code, email, password_hash, role, extension_number, is_active FROM users WHERE LOWER(email) = LOWER($1)',
      [email.trim()]
    );

    if (result.rows.length === 0) {
      return res.status(401).json({ message: 'Invalid email or password.' });
    }

    const user = result.rows[0];
    if (user.is_active === false) {
      return res.status(403).json({ message: 'Account is suspended. Contact your administrator.' });
    }

    const valid = await bcrypt.compare(password, user.password_hash);
    if (!valid) {
      return res.status(401).json({ message: 'Invalid email or password.' });
    }

    const normalizedRole = normalizeRole(user.role);
    const token = jwt.sign(
      {
        sub: user.id,
        email: user.email,
        tenant_code: user.tenant_code,
        role: normalizedRole,
        extension_number: user.extension_number || null,
      },
      process.env.JWT_SECRET,
      { expiresIn: '7d' }
    );

    return res.json({
      token,
      user: {
        id: user.id,
        email: user.email,
        tenant_code: user.tenant_code,
        role: normalizedRole,
        extension_number: user.extension_number || null,
      },
    });
  } catch (err) {
    console.error('Login error:', err);
    return res.status(500).json({ message: 'Server error during login.' });
  }
});

// Direct Extension User Login (extension_number + sip_password + sip_domain)
app.post('/v1/auth/extension-login', async (req, res) => {
  try {
    const { sip_domain, extension_number, sip_password } = req.body || {};
    const cleanExt = String(extension_number || '').trim();
    const cleanPass = String(sip_password || '').trim();
    const cleanDomain = String(sip_domain || process.env.FUSIONPBX_DOMAIN || 'pbx.techskoop.my').trim().toLowerCase();

    if (!cleanExt || !cleanPass) {
      return res.status(400).json({ message: 'Extension number and SIP password are required.' });
    }

    const extRes = await db.query(
      `SELECT id, tenant_code, tenant_name, sip_domain, extension_number, display_name, sip_password, registration_status
       FROM pbx_extensions
       WHERE LOWER(sip_domain) = $1 AND extension_number = $2
       LIMIT 1`,
      [cleanDomain, cleanExt]
    );

    if (extRes.rows.length === 0 || extRes.rows[0].sip_password !== cleanPass) {
      return res.status(401).json({ message: 'Invalid extension, domain, or SIP password.' });
    }

    const ext = extRes.rows[0];
    if (String(ext.registration_status || '').toLowerCase() === 'suspended') {
      return res.status(403).json({ message: 'This extension is currently suspended.' });
    }

    const token = jwt.sign(
      {
        sub: `ext_${ext.id}`,
        email: `${ext.extension_number}@${ext.sip_domain}`,
        tenant_code: ext.tenant_code,
        sip_domain: ext.sip_domain,
        role: 'extension_user',
        extension_number: ext.extension_number,
      },
      process.env.JWT_SECRET,
      { expiresIn: '30d' }
    );

    return res.json({
      token,
      user: {
        id: ext.id,
        email: `${ext.extension_number}@${ext.sip_domain}`,
        full_name: ext.display_name,
        tenant_code: ext.tenant_code,
        sip_domain: ext.sip_domain,
        role: 'extension_user',
        extension_number: ext.extension_number,
      },
    });
  } catch (err) {
    console.error('Extension login error:', err);
    return res.status(500).json({ message: 'Server error during extension login.' });
  }
});

// --- LIVE FUSIONPBX & FREESWITCH ENDPOINTS ---
app.get('/v1/fusionpbx/status', requireAuth, async (_req, res) => {
  const status = await fusionBridge.checkFusionPbxHealth();
  res.json(status);
});

app.get('/v1/fusionpbx/calls', requireAuth, requireRole('super_admin', 'tenant_admin'), async (req, res) => {
  try {
    const calls = await fusionBridge.fetchLiveActiveCalls();
    if (req.role === 'super_admin') {
      return res.json(calls);
    }
    const tenantDomain = await resolveTenantDomain(req.tenantCode);
    const list = Array.isArray(calls?.calls) ? calls.calls : (Array.isArray(calls) ? calls : []);
    const filtered = tenantDomain
      ? list.filter((c) => JSON.stringify(c).toLowerCase().includes(tenantDomain.toLowerCase()))
      : [];
    return res.json(Array.isArray(calls) ? filtered : { ...calls, calls: filtered, active_calls: filtered.length });
  } catch (err) {
    console.error('Active calls error:', err.message);
    res.status(502).json({ message: err.message });
  }
});

app.get('/v1/fusionpbx/cdr', requireAuth, async (req, res) => {
  try {
    const tenantDomain = req.role === 'super_admin'
      ? req.query.domain
      : await resolveTenantDomain(req.tenantCode);

    const data = await fusionBridge.fetchFusionPbxCdr({
      limit: req.query.limit,
      domain: tenantDomain,
    });

    if (req.role === 'extension_user' && req.extensionNumber) {
      const rows = Array.isArray(data?.cdr) ? data.cdr : (Array.isArray(data) ? data : []);
      const ownRows = rows.filter(
        (r) => String(r.caller_id_number || '') === req.extensionNumber ||
               String(r.destination_number || '') === req.extensionNumber
      );
      return res.json(Array.isArray(data) ? ownRows : { ...data, cdr: ownRows });
    }

    return res.json(data);
  } catch (err) {
    console.error('CDR query error:', err.message);
    res.status(400).json({ message: err.message });
  }
});

app.post('/v1/fusionpbx/registrations', requireAuth, requireRole('super_admin', 'tenant_admin'), async (_req, res) => {
  try {
    const summary = await fusionBridge.syncLiveRegistrations();
    res.json({
      ok: true,
      message: `Live SIP check: ${summary.online_extensions} Registered, ${summary.offline_extensions} Offline.`,
      ...summary,
    });
  } catch (err) {
    console.error('FreeSWITCH fs_cli check error:', err.message);
    res.status(502).json({ message: `FreeSWITCH fs_cli check failed: ${err.message}` });
  }
});

app.post('/v1/fusionpbx/sync', requireAuth, requireRole('super_admin'), async (_req, res) => {
  try {
    const summary = await fusionBridge.syncFromLiveFusionPbx();
    res.json({
      ok: true,
      message: `Synced ${summary.syncedTenants} domains & ${summary.syncedExtensions} live extensions (${summary.online_extensions} Registered).`,
      ...summary,
    });
  } catch (err) {
    console.error('FusionPBX sync error:', err.message);
    res.status(400).json({ message: err.message });
  }
});

// --- CLOUD IP PBX TENANTS CRUD (Strictly Role-Isolated) ---
app.get('/v1/tenants', requireAuth, requireRole('super_admin', 'tenant_admin'), async (req, res) => {
  try {
    if (req.role === 'super_admin') {
      const result = await db.query('SELECT * FROM tenants ORDER BY id DESC');
      return res.json({ tenants: result.rows });
    }
    const result = await db.query('SELECT * FROM tenants WHERE code = $1 ORDER BY id DESC', [req.tenantCode]);
    return res.json({ tenants: result.rows });
  } catch (err) {
    console.error('GET /tenants error:', err);
    res.status(500).json({ message: 'Failed to load PBX tenants.' });
  }
});

app.post('/v1/tenants', requireAuth, requireRole('super_admin'), async (req, res) => {
  try {
    const {
      code,
      company_name,
      contact_email,
      platforms,
      brand_color,
      sip_domain,
      extension_count,
      did_count,
      voice_channels,
    } = req.body || {};

    if (!company_name || !contact_email) {
      return res.status(400).json({ message: 'company_name and contact_email are required.' });
    }

    const tenantCode = code || `TEN-${Date.now().toString().slice(-4)}`;
    const cleanSlug = company_name.toLowerCase().replace(/[^a-z0-9]/g, '').slice(0, 14) || 'client';
    const domain = (sip_domain && sip_domain.trim()) ? sip_domain.trim() : `${cleanSlug}.pbx.techskoop.my`;

    const result = await db.query(
      `INSERT INTO tenants (
        code, company_name, contact_email, platforms, status, brand_color,
        sip_domain, extension_count, did_count, voice_channels, trunk_status
       )
       VALUES ($1, $2, $3, $4, 'Setup', $5, $6, $7, $8, $9, 'Provisioning')
       RETURNING *`,
      [
        tenantCode,
        company_name.trim(),
        contact_email.trim(),
        Array.isArray(platforms) && platforms.length ? platforms : ['Android', 'iOS', 'Windows', 'Web'],
        brand_color || '#2563EB',
        domain,
        Number(extension_count) || 10,
        Number(did_count) || 2,
        Number(voice_channels) || 4,
      ]
    );

    res.status(201).json({ tenant: result.rows[0] });
  } catch (err) {
    console.error('POST /tenants error:', err);
    res.status(500).json({ message: 'Failed to provision PBX tenant.' });
  }
});

// Tenant Admin or Super Admin White-Label Branding Persistence
app.patch('/v1/tenants/:id/branding', requireAuth, requireRole('super_admin', 'tenant_admin'), async (req, res) => {
  try {
    const existingRes = await db.query('SELECT * FROM tenants WHERE id = $1 LIMIT 1', [req.params.id]);
    if (existingRes.rows.length === 0) {
      return res.status(404).json({ message: 'PBX tenant not found.' });
    }
    const tenant = existingRes.rows[0];
    if (req.role === 'tenant_admin' && tenant.code !== req.tenantCode) {
      return res.status(403).json({ message: 'You can only update branding for your own tenant.' });
    }

    const currentMeta = (tenant.metadata_json && typeof tenant.metadata_json === 'object') ? tenant.metadata_json : {};
    const currentWhitelist = currentMeta.plan_whitelist || {};
    const incomingBrand = req.body?.branding || req.body || {};

    const nextFlags = { ...(incomingBrand.feature_flags || {}) };
    if (req.role === 'tenant_admin') {
      for (const [k, allowed] of Object.entries(currentWhitelist)) {
        if (allowed === false) nextFlags[k] = false;
      }
    }

    const nextMeta = {
      ...currentMeta,
      branding: {
        ...incomingBrand,
        feature_flags: nextFlags,
      },
    };

    const nextColor = incomingBrand.primary_color || tenant.brand_color || '#2563EB';
    const updated = await db.query(
      'UPDATE tenants SET brand_color = $1, metadata_json = $2::jsonb, updated_at = NOW() WHERE id = $3 RETURNING *',
      [nextColor, JSON.stringify(nextMeta), tenant.id]
    );

    return res.json({ ok: true, tenant: updated.rows[0] });
  } catch (err) {
    console.error('PATCH /tenants/:id/branding error:', err);
    return res.status(500).json({ message: 'Failed to save tenant white-label branding.' });
  }
});

// Super Admin Plan & Feature Whitelist Ceiling Control
app.patch('/v1/tenants/:id/whitelist', requireAuth, requireRole('super_admin'), async (req, res) => {
  try {
    const existingRes = await db.query('SELECT * FROM tenants WHERE id = $1 LIMIT 1', [req.params.id]);
    if (existingRes.rows.length === 0) {
      return res.status(404).json({ message: 'PBX tenant not found.' });
    }
    const tenant = existingRes.rows[0];
    const currentMeta = (tenant.metadata_json && typeof tenant.metadata_json === 'object') ? tenant.metadata_json : {};
    const nextMeta = {
      ...currentMeta,
      plan_tier: req.body?.plan_tier || currentMeta.plan_tier || 'growth_pro',
      plan_whitelist: req.body?.plan_whitelist || {},
    };

    const updated = await db.query(
      'UPDATE tenants SET metadata_json = $1::jsonb, updated_at = NOW() WHERE id = $2 RETURNING *',
      [JSON.stringify(nextMeta), tenant.id]
    );
    return res.json({ ok: true, tenant: updated.rows[0] });
  } catch (err) {
    console.error('PATCH /tenants/:id/whitelist error:', err);
    return res.status(500).json({ message: 'Failed to update tenant feature whitelist.' });
  }
});

app.patch('/v1/tenants/:id', requireAuth, requireRole('super_admin'), async (req, res) => {
  try {
    const { status, trunk_status } = req.body || {};
    if (status) {
      const allowedStatus = ['Setup', 'Staging', 'Live', 'Suspended'];
      if (!allowedStatus.includes(status)) {
        return res.status(400).json({ message: 'Invalid deployment status.' });
      }
      const trunkMap = { Setup: 'Provisioning', Staging: 'Testing', Live: 'Registered', Suspended: 'Suspended' };
      const nextTrunk = trunk_status || trunkMap[status];
      const result = await db.query(
        'UPDATE tenants SET status = $1, trunk_status = $2 WHERE id = $3 RETURNING *',
        [status, nextTrunk, req.params.id]
      );
      if (result.rows.length === 0) {
        return res.status(404).json({ message: 'PBX tenant not found.' });
      }
      return res.json({ tenant: result.rows[0] });
    }
    return res.status(400).json({ message: 'No updatable fields provided.' });
  } catch (err) {
    console.error('PATCH /tenants/:id error:', err);
    res.status(500).json({ message: 'Failed to update PBX tenant.' });
  }
});

app.delete('/v1/tenants/:id', requireAuth, requireRole('super_admin'), async (req, res) => {
  try {
    await db.query('DELETE FROM tenants WHERE id = $1', [req.params.id]);
    res.json({ deleted: true });
  } catch (err) {
    console.error('DELETE /tenants/:id error:', err);
    res.status(500).json({ message: 'Failed to delete PBX tenant.' });
  }
});

// --- SIP EXTENSIONS & CREDENTIALS CRUD (Strictly Tenant & Extension Scoped) ---
let lastRegSyncMs = 0;

// --- CALL RECORDINGS VAULT & RANGE STREAMING (Dedicated Voice Domain Scoped) ---
const fsPromises = require("fs").promises;
const pathMod = require("path");

async function scanVoiceRecordings(baseDir, targetDomain) {
  const results = [];
  const cleanDomain = (targetDomain || "").trim().toLowerCase();
  const candidateRoots = [];

  if (cleanDomain) {
    candidateRoots.push(pathMod.join(baseDir, cleanDomain));
  }
  candidateRoots.push(baseDir);

  const visited = new Set();

  async function walk(dir, depth) {
    if (depth > 4 || results.length >= 200) return;
    let entries;
    try {
      entries = await fsPromises.readdir(dir, { withFileTypes: true });
    } catch (_) {
      return;
    }
    for (const entry of entries) {
      if (results.length >= 200) break;
      const fullPath = pathMod.join(dir, entry.name);
      if (visited.has(fullPath)) continue;
      visited.add(fullPath);

      if (entry.isDirectory()) {
        await walk(fullPath, depth + 1);
      } else if (/\.(wav|mp3|ogg)$/i.test(entry.name)) {
        try {
          const stat = await fsPromises.stat(fullPath);
          if (stat.size < 1024) continue;
          const relPath = pathMod.relative(baseDir, fullPath);
          const parts = entry.name.replace(/\.(wav|mp3|ogg)$/i, "").split(/[_-]+/);
          results.push({
            id: Buffer.from(relPath).toString("base64url"),
            file_name: entry.name,
            domain: cleanDomain || (relPath.includes(pathMod.sep) ? relPath.split(pathMod.sep)[0] : "default"),
            caller_id_number: parts[0] || "Extension",
            destination_number: parts[1] || "",
            direction: "recorded",
            duration: Math.max(1, Math.round(stat.size / 16000)),
            size_bytes: stat.size,
            created_at: stat.mtime.toISOString(),
            recording_url: `/v1/recordings/stream?file=${encodeURIComponent(relPath)}`,
          });
        } catch (_) {}
      }
    }
  }

  for (const root of candidateRoots) {
    await walk(root, 0);
  }

  results.sort((a, b) => new Date(b.created_at) - new Date(a.created_at));
  return results;
}

app.get('/v1/recordings', requireAuth, async (req, res) => {
  try {
    const baseDir = (process.env.FS_RECORDINGS_DIR || "/var/lib/freeswitch/recordings").trim();
    const voiceDomain = (
      req.query.domain ||
      process.env.VOICE_DOMAIN ||
      process.env.SIP_DOMAIN ||
      (req.role === "super_admin" ? "" : await resolveTenantDomain(req.tenantCode))
    ).toString().trim();

    let recordings = await scanVoiceRecordings(baseDir, voiceDomain);

    if (req.role === "extension_user" && req.extensionNumber) {
      recordings = recordings.filter(
        (r) => r.file_name.includes(req.extensionNumber) ||
               String(r.caller_id_number) === req.extensionNumber ||
               String(r.destination_number) === req.extensionNumber
      );
    }

    return res.json({ recordings, voice_domain: voiceDomain });
  } catch (err) {
    console.error("GET /v1/recordings error:", err.message);
    return res.status(500).json({ message: "Failed to load call recordings." });
  }
});

app.get('/v1/recordings/stream', requireAuth, async (req, res) => {
  try {
    const baseDir = pathMod.resolve((process.env.FS_RECORDINGS_DIR || "/var/lib/freeswitch/recordings").trim());
    const relFile = String(req.query.file || "").trim();
    if (!relFile) return res.status(400).json({ message: "Missing file parameter." });

    const resolved = pathMod.resolve(baseDir, relFile);
    if (!resolved.startsWith(baseDir + pathMod.sep)) {
      return res.status(403).json({ message: "Invalid recording path." });
    }

    const stat = await fsPromises.stat(resolved);
    const ext = pathMod.extname(resolved).toLowerCase();
    const mime = ext === ".mp3" ? "audio/mpeg" : (ext === ".ogg" ? "audio/ogg" : "audio/wav");
    const range = req.headers.range;

    if (range) {
      const [startStr, endStr] = range.replace(/bytes=/, "").split("-");
      const start = parseInt(startStr, 10);
      const end = endStr ? parseInt(endStr, 10) : stat.size - 1;
      res.writeHead(206, {
        "Content-Range": `bytes ${start}-${end}/${stat.size}`,
        "Accept-Ranges": "bytes",
        "Content-Length": end - start + 1,
        "Content-Type": mime,
      });
      return require("fs").createReadStream(resolved, { start, end }).pipe(res);
    }

    res.writeHead(200, {
      "Content-Length": stat.size,
      "Content-Type": mime,
      "Accept-Ranges": "bytes",
    });
    return require("fs").createReadStream(resolved).pipe(res);
  } catch (err) {
    return res.status(404).json({ message: "Recording file not found." });
  }
});


// --- VISUAL IVR / QUEUES & ZERO-TOUCH IP PHONE PROVISIONING (RPS) ---
async function ensureIvrAndDeviceTables() {
  await db.query(`
    CREATE TABLE IF NOT EXISTS pbx_ivrs (
      id SERIAL PRIMARY KEY,
      tenant_code VARCHAR(64),
      sip_domain VARCHAR(180) NOT NULL,
      name VARCHAR(120) NOT NULL,
      extension VARCHAR(32) NOT NULL,
      greeting_text TEXT,
      ring_strategy VARCHAR(40) DEFAULT 'simultaneous',
      dtmf_routes JSONB DEFAULT '{}'::jsonb,
      created_at TIMESTAMPTZ DEFAULT NOW()
    );
    CREATE TABLE IF NOT EXISTS pbx_devices (
      id SERIAL PRIMARY KEY,
      tenant_code VARCHAR(64),
      sip_domain VARCHAR(180) NOT NULL,
      mac_address VARCHAR(24) UNIQUE NOT NULL,
      vendor VARCHAR(40) DEFAULT 'yealink',
      extension_number VARCHAR(32) NOT NULL,
      label VARCHAR(120),
      created_at TIMESTAMPTZ DEFAULT NOW()
    );
  `);
}

app.get('/v1/ivr', requireAuth, requireRole('super_admin', 'tenant_admin'), async (req, res) => {
  try {
    await ensureIvrAndDeviceTables();
    const domain = (req.query.domain || await resolveTenantDomain(req.tenantCode) || "").toString().trim();
    const r = domain
      ? await db.query("SELECT * FROM pbx_ivrs WHERE sip_domain = $1 ORDER BY id DESC", [domain])
      : await db.query("SELECT * FROM pbx_ivrs ORDER BY id DESC");
    return res.json({ ivrs: r.rows });
  } catch (err) {
    return res.status(500).json({ message: err.message });
  }
});

app.post('/v1/ivr', requireAuth, requireRole('super_admin', 'tenant_admin'), async (req, res) => {
  try {
    await ensureIvrAndDeviceTables();
    const { domain, name, extension, greeting_text, ring_strategy, dtmf_routes } = req.body || {};
    const sipDomain = (domain || await resolveTenantDomain(req.tenantCode) || "pbx.techskoop.my").toString().trim();
    const ins = await db.query(
      `INSERT INTO pbx_ivrs (tenant_code, sip_domain, name, extension, greeting_text, ring_strategy, dtmf_routes)
       VALUES ($1, $2, $3, $4, $5, $6, $7::jsonb) RETURNING *`,
      [req.tenantCode || "DEFAULT", sipDomain, name || "Main IVR", extension || "5000", greeting_text || "", ring_strategy || "simultaneous", JSON.stringify(dtmf_routes || {})]
    );
    return res.json({ ok: true, ivr: ins.rows[0] });
  } catch (err) {
    return res.status(400).json({ message: err.message });
  }
});

app.get('/v1/devices', requireAuth, requireRole('super_admin', 'tenant_admin'), async (req, res) => {
  try {
    await ensureIvrAndDeviceTables();
    const domain = (req.query.domain || await resolveTenantDomain(req.tenantCode) || "").toString().trim();
    const r = domain
      ? await db.query("SELECT * FROM pbx_devices WHERE sip_domain = $1 ORDER BY id DESC", [domain])
      : await db.query("SELECT * FROM pbx_devices ORDER BY id DESC");
    return res.json({ devices: r.rows });
  } catch (err) {
    return res.status(500).json({ message: err.message });
  }
});

app.post('/v1/devices', requireAuth, requireRole('super_admin', 'tenant_admin'), async (req, res) => {
  try {
    await ensureIvrAndDeviceTables();
    const { domain, mac_address, vendor, extension_number, label } = req.body || {};
    const cleanMac = String(mac_address || "").replace(/[^0-9a-fA-F]/g, "").toLowerCase();
    if (cleanMac.length !== 12) return res.status(400).json({ message: "Invalid 12-char MAC address." });
    const sipDomain = (domain || await resolveTenantDomain(req.tenantCode) || "pbx.techskoop.my").toString().trim();
    const up = await db.query(
      `INSERT INTO pbx_devices (tenant_code, sip_domain, mac_address, vendor, extension_number, label)
       VALUES ($1, $2, $3, $4, $5, $6)
       ON CONFLICT (mac_address) DO UPDATE SET sip_domain = EXCLUDED.sip_domain, vendor = EXCLUDED.vendor, extension_number = EXCLUDED.extension_number, label = EXCLUDED.label
       RETURNING *`,
      [req.tenantCode || "DEFAULT", sipDomain, cleanMac, vendor || "yealink", String(extension_number || "101"), label || ""]
    );
    return res.json({ ok: true, device: up.rows[0] });
  } catch (err) {
    return res.status(400).json({ message: err.message });
  }
});

app.get('/v1/provision/:macFile', async (req, res, next) => {
  if (req.params.macFile === 'me' || req.params.macFile === 'webrtc-config') return next();
  try {
    await ensureIvrAndDeviceTables();
    const cleanMac = String(req.params.macFile || "").replace(/\.cfg$|\.xml$/i, "").replace(/[^0-9a-fA-F]/g, "").toLowerCase();
    const devRes = await db.query("SELECT * FROM pbx_devices WHERE mac_address = $1 LIMIT 1", [cleanMac]);
    if (devRes.rows.length === 0) return res.status(404).send("# MAC not provisioned");
    const dev = devRes.rows[0];
    const extRes = await db.query("SELECT * FROM pbx_extensions WHERE LOWER(sip_domain) = LOWER($1) AND extension_number = $2 LIMIT 1", [dev.sip_domain, dev.extension_number]);
    const ext = extRes.rows[0] || {};
    const sipHost = (process.env.VOICE_DOMAIN || dev.sip_domain || "pbx.techskoop.my").trim();

    res.type("text/plain").send([
      "#!version:1.0.0.1",
      `# Techskoop Cloud PBX Auto-Provisioning (${dev.vendor.toUpperCase()})`,
      "account.1.enable = 1",
      `account.1.label = ${dev.label || dev.extension_number}`,
      `account.1.display_name = ${ext.display_name || dev.extension_number}`,
      `account.1.auth_name = ${dev.extension_number}`,
      `account.1.user_name = ${dev.extension_number}`,
      `account.1.password = ${ext.sip_password || ""}`,
      `account.1.sip_server.1.address = ${sipHost}`,
      "account.1.sip_server.1.port = 5060",
      "account.1.sip_server.1.transport_type = 0",
    ].join("\n"));
  } catch (err) {
    return res.status(500).send("# Provisioning error");
  }
});


// --- WHATSAPP BUSINESS OMNICHANNEL & 24/7 AI VOICEBOT RECEPTIONIST ---
async function ensureWaAndVoicebotTables() {
  await db.query(`
    CREATE TABLE IF NOT EXISTS pbx_whatsapp_configs (
      sip_domain VARCHAR(180) PRIMARY KEY,
      tenant_code VARCHAR(64),
      phone_number_id VARCHAR(80),
      access_token TEXT,
      missed_call_template TEXT,
      auto_missed_call BOOLEAN DEFAULT TRUE,
      updated_at TIMESTAMPTZ DEFAULT NOW()
    );
    CREATE TABLE IF NOT EXISTS pbx_whatsapp_threads (
      id SERIAL PRIMARY KEY,
      sip_domain VARCHAR(180) NOT NULL,
      customer_phone VARCHAR(40) NOT NULL,
      last_message TEXT,
      updated_at TIMESTAMPTZ DEFAULT NOW()
    );
    CREATE TABLE IF NOT EXISTS pbx_voicebots (
      sip_domain VARCHAR(180) PRIMARY KEY,
      tenant_code VARCHAR(64),
      bot_extension VARCHAR(32) DEFAULT '7000',
      handoff_extension VARCHAR(32) DEFAULT '101',
      voice_profile VARCHAR(80) DEFAULT 'en-MY-Neural-Female',
      system_prompt TEXT,
      knowledge_base TEXT,
      enabled BOOLEAN DEFAULT TRUE,
      updated_at TIMESTAMPTZ DEFAULT NOW()
    );
  `);
}

app.get('/v1/whatsapp/config', requireAuth, async (req, res) => {
  try {
    await ensureWaAndVoicebotTables();
    const domain = (req.query.domain || await resolveTenantDomain(req.tenantCode) || "pbx.techskoop.my").toString().trim();
    const cfg = await db.query(
      "SELECT sip_domain, phone_number_id, missed_call_template, auto_missed_call, updated_at FROM pbx_whatsapp_configs WHERE sip_domain = $1 LIMIT 1",
      [domain]
    );
    const threads = await db.query(
      "SELECT * FROM pbx_whatsapp_threads WHERE sip_domain = $1 ORDER BY updated_at DESC LIMIT 50",
      [domain]
    );
    return res.json({ config: cfg.rows[0] || null, threads: threads.rows });
  } catch (err) {
    return res.status(500).json({ message: err.message });
  }
});

app.post('/v1/whatsapp/config', requireAuth, requireRole('super_admin', 'tenant_admin'), async (req, res) => {
  try {
    await ensureWaAndVoicebotTables();
    const { domain, phone_number_id, access_token, missed_call_template, auto_missed_call } = req.body || {};
    const sipDomain = (domain || await resolveTenantDomain(req.tenantCode) || "pbx.techskoop.my").toString().trim();
    await db.query(
      `INSERT INTO pbx_whatsapp_configs (sip_domain, tenant_code, phone_number_id, access_token, missed_call_template, auto_missed_call, updated_at)
       VALUES ($1, $2, $3, NULLIF($4, ''), $5, $6, NOW())
       ON CONFLICT (sip_domain) DO UPDATE SET
         phone_number_id = EXCLUDED.phone_number_id,
         access_token = COALESCE(NULLIF($4, ''), pbx_whatsapp_configs.access_token),
         missed_call_template = EXCLUDED.missed_call_template,
         auto_missed_call = EXCLUDED.auto_missed_call,
         updated_at = NOW()`,
      [sipDomain, req.tenantCode || "DEFAULT", phone_number_id || "", access_token || "", missed_call_template || "", auto_missed_call !== false]
    );
    return res.json({ ok: true });
  } catch (err) {
    return res.status(400).json({ message: err.message });
  }
});

app.get('/v1/whatsapp/webhook', (req, res) => {
  const verifyToken = process.env.WHATSAPP_VERIFY_TOKEN || "techskoop_waba_verify";
  if (req.query["hub.mode"] === "subscribe" && req.query["hub.verify_token"] === verifyToken) {
    return res.status(200).send(req.query["hub.challenge"]);
  }
  return res.sendStatus(403);
});

app.post('/v1/whatsapp/webhook', async (req, res) => {
  try {
    await ensureWaAndVoicebotTables();
    const entry = req.body?.entry?.[0]?.changes?.[0]?.value;
    const msg = entry?.messages?.[0];
    if (msg?.from) {
      const domain = (process.env.VOICE_DOMAIN || "pbx.techskoop.my").trim();
      const text = msg.text?.body || "[Media / Interactive Message]";
      await db.query(
        "INSERT INTO pbx_whatsapp_threads (sip_domain, customer_phone, last_message, updated_at) VALUES ($1, $2, $3, NOW())",
        [domain, String(msg.from), String(text)]
      );
    }
    return res.sendStatus(200);
  } catch (_) {
    return res.sendStatus(200);
  }
});

app.get('/v1/voicebot', requireAuth, async (req, res) => {
  try {
    await ensureWaAndVoicebotTables();
    const domain = (req.query.domain || await resolveTenantDomain(req.tenantCode) || "pbx.techskoop.my").toString().trim();
    const r = await db.query("SELECT * FROM pbx_voicebots WHERE sip_domain = $1 LIMIT 1", [domain]);
    return res.json({ bot: r.rows[0] || null });
  } catch (err) {
    return res.status(500).json({ message: err.message });
  }
});

app.post('/v1/voicebot', requireAuth, requireRole('super_admin', 'tenant_admin'), async (req, res) => {
  try {
    await ensureWaAndVoicebotTables();
    const { domain, bot_extension, handoff_extension, voice_profile, system_prompt, knowledge_base, enabled } = req.body || {};
    const sipDomain = (domain || await resolveTenantDomain(req.tenantCode) || "pbx.techskoop.my").toString().trim();
    const up = await db.query(
      `INSERT INTO pbx_voicebots (sip_domain, tenant_code, bot_extension, handoff_extension, voice_profile, system_prompt, knowledge_base, enabled, updated_at)
       VALUES ($1, $2, $3, $4, $5, $6, $7, $8, NOW())
       ON CONFLICT (sip_domain) DO UPDATE SET
         bot_extension = EXCLUDED.bot_extension,
         handoff_extension = EXCLUDED.handoff_extension,
         voice_profile = EXCLUDED.voice_profile,
         system_prompt = EXCLUDED.system_prompt,
         knowledge_base = EXCLUDED.knowledge_base,
         enabled = EXCLUDED.enabled,
         updated_at = NOW()
       RETURNING *`,
      [sipDomain, req.tenantCode || "DEFAULT", bot_extension || "7000", handoff_extension || "101", voice_profile || "en-MY-Neural-Female", system_prompt || "", knowledge_base || "", enabled !== false]
    );
    return res.json({ ok: true, bot: up.rows[0] });
  } catch (err) {
    return res.status(400).json({ message: err.message });
  }
});

app.get('/v1/extensions', requireAuth, async (req, res) => {
  try {
    if (Date.now() - lastRegSyncMs > 5000) {
      lastRegSyncMs = Date.now();
      await fusionBridge.syncLiveRegistrations().catch((e) => console.warn("Live reg sync warning:", e.message));
    }
    if (req.role === 'super_admin') {
      const result = await db.query('SELECT * FROM pbx_extensions ORDER BY sip_domain ASC, extension_number ASC');
      return res.json({ extensions: result.rows });
    }

    const result = await db.query(
      'SELECT * FROM pbx_extensions WHERE tenant_code = $1 ORDER BY extension_number ASC',
      [req.tenantCode]
    );

    if (req.role === 'tenant_admin') {
      return res.json({ extensions: result.rows });
    }

    const sanitized = result.rows.map((row) => {
      if (req.extensionNumber && String(row.extension_number) === req.extensionNumber) {
        return row;
      }
      return {
        ...row,
        sip_password: null,
      };
    });
    return res.json({ extensions: sanitized });
  } catch (err) {
    console.error('GET /extensions error:', err);
    res.status(500).json({ message: 'Failed to load SIP extensions.' });
  }
});

app.post('/v1/extensions', requireAuth, requireRole('super_admin', 'tenant_admin'), async (req, res) => {
  try {
    const {
      tenant_code,
      tenant_name,
      sip_domain,
      extension_number,
      display_name,
      sip_password,
      outbound_caller_id,
      device_type,
    } = req.body || {};

    if (!extension_number || !display_name) {
      return res.status(400).json({ message: 'extension_number and display_name are required.' });
    }

    const effectiveTenantCode = req.role === 'super_admin'
      ? (tenant_code || 'TEN-001')
      : req.tenantCode;

    const tenantRes = await db.query(
      'SELECT company_name, sip_domain FROM tenants WHERE code = $1 LIMIT 1',
      [effectiveTenantCode]
    );
    const ownedTenant = tenantRes.rows[0];

    const targetDomain = (req.role === 'tenant_admin' && ownedTenant?.sip_domain)
      ? ownedTenant.sip_domain
      : ((sip_domain || ownedTenant?.sip_domain || 'alphatech.pbx.techskoop.my').trim());

    const secret = (sip_password && sip_password.trim())
      ? sip_password.trim()
      : `TSk#${Math.floor(1000 + Math.random() * 9000)}Sip`;
    const cleanExt = extension_number.toString().trim();
    const cleanCallerId = (outbound_caller_id || '+603-3250-8800').trim();

    const livePush = await fusionBridge.pushExtensionToFusionPbx({
      sipDomain: targetDomain,
      extensionNumber: cleanExt,
      displayName: display_name.trim(),
      sipPassword: secret,
      outboundCallerId: cleanCallerId,
    });

    const result = await db.query(
      `INSERT INTO pbx_extensions (
        tenant_code, tenant_name, sip_domain, extension_number, display_name,
        sip_password, outbound_caller_id, device_type, registration_status
       )
       VALUES ($1, $2, $3, $4, $5, $6, $7, $8, 'Offline')
       RETURNING *`,
      [
        effectiveTenantCode,
        ownedTenant?.company_name || tenant_name || 'Techskoop Tenant',
        targetDomain,
        cleanExt,
        display_name.trim(),
        secret,
        cleanCallerId,
        device_type || 'Techskoop Softphone',
      ]
    );

    res.status(201).json({ extension: result.rows[0], live_fusionpbx: livePush });
  } catch (err) {
    console.error('POST /extensions error:', err);
    res.status(500).json({ message: 'Failed to create SIP extension.' });
  }
});

app.patch('/v1/extensions/:id', requireAuth, requireRole('super_admin', 'tenant_admin'), async (req, res) => {
  try {
    const { registration_status } = req.body || {};
    const allowed = ['Registered', 'Offline', 'Suspended'];
    if (!allowed.includes(registration_status)) {
      return res.status(400).json({ message: 'Invalid registration status.' });
    }
    const result = req.role === 'super_admin'
      ? await db.query(
          'UPDATE pbx_extensions SET registration_status = $1 WHERE id = $2 RETURNING *',
          [registration_status, req.params.id]
        )
      : await db.query(
          'UPDATE pbx_extensions SET registration_status = $1 WHERE id = $2 AND tenant_code = $3 RETURNING *',
          [registration_status, req.params.id, req.tenantCode]
        );
    if (result.rows.length === 0) {
      return res.status(404).json({ message: 'SIP extension not found in your tenant scope.' });
    }
    res.json({ extension: result.rows[0] });
  } catch (err) {
    console.error('PATCH /extensions/:id error:', err);
    res.status(500).json({ message: 'Failed to update SIP extension.' });
  }
});

app.delete('/v1/extensions/:id', requireAuth, requireRole('super_admin', 'tenant_admin'), async (req, res) => {
  try {
    const delRes = req.role === 'super_admin'
      ? await db.query('DELETE FROM pbx_extensions WHERE id = $1 RETURNING id', [req.params.id])
      : await db.query('DELETE FROM pbx_extensions WHERE id = $1 AND tenant_code = $2 RETURNING id', [req.params.id, req.tenantCode]);
    if (delRes.rows.length === 0) {
      return res.status(404).json({ message: 'SIP extension not found in your tenant scope.' });
    }
    res.json({ deleted: true });
  } catch (err) {
    console.error('DELETE /extensions/:id error:', err);
    res.status(500).json({ message: 'Failed to delete SIP extension.' });
  }
});

// --- TICKETS CRUD (Super Admin Autonomous Ops Queue) ---
app.get('/v1/tickets', requireAuth, requireRole('super_admin'), async (_req, res) => {
  try {
    const result = await db.query('SELECT * FROM tickets ORDER BY id DESC');
    res.json({ tickets: result.rows });
  } catch (err) {
    console.error('GET /tickets error:', err);
    res.status(500).json({ message: 'Failed to load operations jobs.' });
  }
});

app.post('/v1/tickets', requireAuth, requireRole('super_admin', 'tenant_admin'), async (req, res) => {
  try {
    const { ticket_code, client_name, title, platform, priority } = req.body || {};
    if (!client_name || !title) {
      return res.status(400).json({ message: 'client_name and title are required.' });
    }

    const code = ticket_code || `OPS-${Date.now().toString().slice(-4)}`;
    const result = await db.query(
      `INSERT INTO tickets (ticket_code, client_name, title, platform, priority, status)
       VALUES ($1, $2, $3, $4, $5, 'Open')
       RETURNING *`,
      [code, client_name.trim(), title.trim(), platform || 'Cloud PBX', priority || 'Normal']
    );

    res.status(201).json({ ticket: result.rows[0] });
  } catch (err) {
    console.error('POST /tickets error:', err);
    res.status(500).json({ message: 'Failed to create operations job.' });
  }
});

app.patch('/v1/tickets/:id', requireAuth, requireRole('super_admin'), async (req, res) => {
  try {
    const { status } = req.body || {};
    const allowed = ['Open', 'In Progress', 'Resolved'];
    if (!allowed.includes(status)) {
      return res.status(400).json({ message: 'Invalid ticket status.' });
    }
    const result = await db.query(
      'UPDATE tickets SET status = $1 WHERE id = $2 RETURNING *',
      [status, req.params.id]
    );
    if (result.rows.length === 0) {
      return res.status(404).json({ message: 'Operations job not found.' });
    }
    res.json({ ticket: result.rows[0] });
  } catch (err) {
    console.error('PATCH /tickets/:id error:', err);
    res.status(500).json({ message: 'Failed to update operations job.' });
  }
});

app.delete('/v1/tickets/:id', requireAuth, requireRole('super_admin'), async (req, res) => {
  try {
    await db.query('DELETE FROM tickets WHERE id = $1', [req.params.id]);
    res.json({ deleted: true });
  } catch (err) {
    console.error('DELETE /tickets/:id error:', err);
    res.status(500).json({ message: 'Failed to delete operations job.' });
  }
});

app.use('/v1/provision', provisionRoutes);
app.use('/v1/ai', aiRoutes);
app.use('/v1/resellers', resellerRoutes);
app.use('/v1', saasHookRoutes);
app.use('/v1', phase2SoftphoneRoutes);
app.use('/v1/livekit', livekitRoutes);
app.use('/v1/ops', opsControlRoutes);
app.use('/v1/realtime', realtimeRoutes);
app.use('/v1/growth', autonomousGrowthRoutes);

const port = Number(process.env.PORT) || 4000;
app.use('/v1/accounts', accountsRoutes);
app.use('/v1/autopilot', autopilotRoutes);
app.use('/v1/extensions-did', extensionsDidRoutes);
app.use('/v1/billing-manage', billingManageRoutes);
app.use('/v1/whatsapp', whatsappConfigRoutes);
app.use('/webhooks/whatsapp', whatsappWebhookRoutes);
app.use("/v1/automations", require("./routes/automations"));
app.use("/v1/whatsapp", require("./routes/whatsappInbox"));

app.use('/v1', compatRoutes);
app.listen(port, async () => {
  await ensureDefaultAdmin();
  console.log(`Techskoop Cloud PBX API running on http://localhost:${port}/v1`);
});

// Auto-sync FusionPBX -> pbx_extensions every 30s
try {
  const fbxBridge = require('./services/fusionpbx_bridge');
  const syncFn = fbxBridge.syncFromLiveFusionPbx;
  let _fpbxSyncRunning = false;
  if (typeof syncFn === 'function') {
    setInterval(async () => {
      if (_fpbxSyncRunning) return;
      _fpbxSyncRunning = true;
      try {
        await syncFn();
      } catch (err) {
        console.error('[AUTO-SYNC] FusionPBX sync failed:', err.message);
      } finally {
        _fpbxSyncRunning = false;
      }
    }, 30000);
    console.log('[AUTO-SYNC] FusionPBX background sync enabled (30s interval)');
  }
} catch (err) {
  console.error('[AUTO-SYNC] Failed to load fusionpbx_bridge:', err.message);
}
