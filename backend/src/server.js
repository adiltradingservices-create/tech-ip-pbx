require('dotenv').config();
const express = require('express');
const cors = require('cors');
const helmet = require('helmet');
const bcrypt = require('bcryptjs');
const jwt = require('jsonwebtoken');
const db = require('./db');
const { requireAuth } = require('./middleware/auth');
const fusionBridge = require('./services/fusionpbx_bridge');
const provisionRoutes = require('./routes/provision');
const aiRoutes = require('./routes/ai');
const resellerRoutes = require('./routes/resellers');
const saasHookRoutes = require('./routes/saasHooks');
const phase2SoftphoneRoutes = require('./routes/phase2_softphone');
const livekitRoutes = require('./routes/livekit');

const app = express();
app.use(helmet());
app.use(cors({ origin: process.env.CORS_ORIGIN || '*' }));
app.use(express.json());

async function ensureDefaultAdmin() {
  try {
    const hash = await bcrypt.hash('Techskoop@2026', 10);
    await db.query(
      `INSERT INTO users (tenant_code, email, password_hash, role)
       VALUES ($1, $2, $3, $4)
       ON CONFLICT (email) DO UPDATE SET password_hash = EXCLUDED.password_hash`,
      ['techskoop_master', 'admin@techskoop.my', hash, 'super_admin']
    );
  } catch (err) {
    console.warn('Database not yet initialized:', err.message);
  }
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

app.post('/v1/auth/login', async (req, res) => {
  try {
    const { email, password } = req.body || {};
    if (!email || !password) {
      return res.status(400).json({ message: 'Email and password are required.' });
    }

    const result = await db.query(
      'SELECT id, tenant_code, email, password_hash, role FROM users WHERE LOWER(email) = LOWER($1)',
      [email.trim()]
    );

    if (result.rows.length === 0) {
      return res.status(401).json({ message: 'Invalid email or password.' });
    }

    const user = result.rows[0];
    const valid = await bcrypt.compare(password, user.password_hash);
    if (!valid) {
      return res.status(401).json({ message: 'Invalid email or password.' });
    }

    const token = jwt.sign(
      { sub: user.id, email: user.email, tenant_code: user.tenant_code, role: user.role },
      process.env.JWT_SECRET,
      { expiresIn: '7d' }
    );

    return res.json({
      token,
      user: { id: user.id, email: user.email, tenant_code: user.tenant_code, role: user.role },
    });
  } catch (err) {
    console.error('Login error:', err);
    return res.status(500).json({ message: 'Server error during login.' });
  }
});

// --- LIVE FUSIONPBX & FREESWITCH ENDPOINTS ---
app.get('/v1/fusionpbx/status', requireAuth, async (_req, res) => {
  const status = await fusionBridge.checkFusionPbxHealth();
  res.json(status);
});

app.get('/v1/fusionpbx/calls', requireAuth, async (_req, res) => {
  try {
    const calls = await fusionBridge.fetchLiveActiveCalls();
    res.json(calls);
  } catch (err) {
    console.error('Active calls error:', err.message);
    res.status(502).json({ message: err.message });
  }
});

app.get('/v1/fusionpbx/cdr', requireAuth, async (req, res) => {
  try {
    const data = await fusionBridge.fetchFusionPbxCdr({
      limit: req.query.limit,
      domain: req.query.domain,
    });
    res.json(data);
  } catch (err) {
    console.error('CDR query error:', err.message);
    res.status(400).json({ message: err.message });
  }
});

app.post('/v1/fusionpbx/registrations', requireAuth, async (_req, res) => {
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

app.post('/v1/fusionpbx/sync', requireAuth, async (_req, res) => {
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

// --- CLOUD IP PBX TENANTS CRUD ---
app.get('/v1/tenants', requireAuth, async (_req, res) => {
  try {
    const result = await db.query('SELECT * FROM tenants ORDER BY id DESC');
    res.json({ tenants: result.rows });
  } catch (err) {
    console.error('GET /tenants error:', err);
    res.status(500).json({ message: 'Failed to load PBX tenants.' });
  }
});

app.post('/v1/tenants', requireAuth, async (req, res) => {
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

app.patch('/v1/tenants/:id', requireAuth, async (req, res) => {
  try {
    const { status, trunk_status } = req.body || {};
    if (status) {
      const allowedStatus = ['Setup', 'Staging', 'Live'];
      if (!allowedStatus.includes(status)) {
        return res.status(400).json({ message: 'Invalid deployment status.' });
      }
      const trunkMap = { Setup: 'Provisioning', Staging: 'Testing', Live: 'Registered' };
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

app.delete('/v1/tenants/:id', requireAuth, async (req, res) => {
  try {
    await db.query('DELETE FROM tenants WHERE id = $1', [req.params.id]);
    res.json({ deleted: true });
  } catch (err) {
    console.error('DELETE /tenants/:id error:', err);
    res.status(500).json({ message: 'Failed to delete PBX tenant.' });
  }
});

// --- SIP EXTENSIONS & CREDENTIALS CRUD ---
app.get('/v1/extensions', requireAuth, async (_req, res) => {
  try {
    const result = await db.query('SELECT * FROM pbx_extensions ORDER BY sip_domain ASC, extension_number ASC');
    res.json({ extensions: result.rows });
  } catch (err) {
    console.error('GET /extensions error:', err);
    res.status(500).json({ message: 'Failed to load SIP extensions.' });
  }
});

app.post('/v1/extensions', requireAuth, async (req, res) => {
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

    const secret = (sip_password && sip_password.trim())
      ? sip_password.trim()
      : `TSk#${Math.floor(1000 + Math.random() * 9000)}Sip`;
    const targetDomain = (sip_domain || 'alphatech.pbx.techskoop.my').trim();
    const cleanExt = extension_number.toString().trim();
    const cleanCallerId = (outbound_caller_id || '+603-3250-8800').trim();

    const livePush = await fusionBridge.pushExtensionToFusionPbx({
      sipDomain: targetDomain,
      extensionNumber: cleanExt,
      displayName: displayName.trim(),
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
        tenant_code || 'TEN-001',
        tenant_name || 'Alpha Tech Networks Sdn. Bhd.',
        targetDomain,
        cleanExt,
        display_name.trim(),
        secret,
        cleanCallerId,
        device_type || 'Techskoop Mobile App',
      ]
    );

    res.status(201).json({ extension: result.rows[0], live_fusionpbx: livePush });
  } catch (err) {
    console.error('POST /extensions error:', err);
    res.status(500).json({ message: 'Failed to create SIP extension.' });
  }
});

app.patch('/v1/extensions/:id', requireAuth, async (req, res) => {
  try {
    const { registration_status } = req.body || {};
    const allowed = ['Registered', 'Offline', 'Suspended'];
    if (!allowed.includes(registration_status)) {
      return res.status(400).json({ message: 'Invalid registration status.' });
    }
    const result = await db.query(
      'UPDATE pbx_extensions SET registration_status = $1 WHERE id = $2 RETURNING *',
      [registration_status, req.params.id]
    );
    if (result.rows.length === 0) {
      return res.status(404).json({ message: 'SIP extension not found.' });
    }
    res.json({ extension: result.rows[0] });
  } catch (err) {
    console.error('PATCH /extensions/:id error:', err);
    res.status(500).json({ message: 'Failed to update SIP extension.' });
  }
});

app.delete('/v1/extensions/:id', requireAuth, async (req, res) => {
  try {
    await db.query('DELETE FROM pbx_extensions WHERE id = $1', [req.params.id]);
    res.json({ deleted: true });
  } catch (err) {
    console.error('DELETE /extensions/:id error:', err);
    res.status(500).json({ message: 'Failed to delete SIP extension.' });
  }
});

// --- TICKETS CRUD ---
app.get('/v1/tickets', requireAuth, async (_req, res) => {
  try {
    const result = await db.query('SELECT * FROM tickets ORDER BY id DESC');
    res.json({ tickets: result.rows });
  } catch (err) {
    console.error('GET /tickets error:', err);
    res.status(500).json({ message: 'Failed to load operations jobs.' });
  }
});

app.post('/v1/tickets', requireAuth, async (req, res) => {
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

app.patch('/v1/tickets/:id', requireAuth, async (req, res) => {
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

app.delete('/v1/tickets/:id', requireAuth, async (req, res) => {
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

const port = Number(process.env.PORT) || 4000;
app.listen(port, async () => {
  await ensureDefaultAdmin();
  console.log(`Techskoop Cloud PBX API running on http://localhost:${port}/v1`);
});