const express = require('express');
const fs = require('fs');
const path = require('path');
const jwt = require('jsonwebtoken');
const { Pool } = require('pg');
const db = require('../db');
const { requireAuth } = require('../middleware/auth');

const router = express.Router();

const VOICEMAIL_BASE_DIR =
  process.env.VOICEMAIL_STORAGE_DIR || '/var/lib/freeswitch/storage/voicemail/default';

let pbxPool = null;
function getPbxPool() {
  const url = process.env.FUSIONPBX_DB_URL || '';
  if (!url.startsWith('postgres')) return null;
  if (!pbxPool) {
    pbxPool = new Pool({
      connectionString: url,
      connectionTimeoutMillis: 6000,
      idleTimeoutMillis: 15000,
      ssl: process.env.FUSIONPBX_SSL === 'true' ? { rejectUnauthorized: false } : false,
    });
    pbxPool.on('error', (err) => {
      console.error('FusionPBX voicemail pool warning:', err.message);
    });
  }
  return pbxPool;
}

// Allow either Authorization: Bearer <jwt> OR ?token=<jwt> (for audioplayers streaming)
function requireAuthOrAudioQueryToken(req, res, next) {
  const authHeader = req.headers.authorization || '';
  const bearer = authHeader.startsWith('Bearer ') ? authHeader.slice(7) : null;
  const token = bearer || (req.query.token ? String(req.query.token) : null);

  if (!token) {
    return res.status(401).json({ message: 'Missing authorization token.' });
  }
  try {
    req.user = jwt.verify(token, process.env.JWT_SECRET);
    return next();
  } catch (_) {
    return res.status(401).json({ message: 'Invalid or expired session token.' });
  }
}

// 1. GET /v1/voicemails?sip_domain=...&extension=...
router.get('/voicemails', requireAuth, async (req, res) => {
  try {
    const fpbx = getPbxPool();
    if (!fpbx) {
      return res.json({ voicemails: [] });
    }

    const sipDomain = (req.query.sip_domain || '').trim();
    const extension = (req.query.extension || '').trim();

    if (!sipDomain || !extension) {
      return res.status(400).json({ message: 'sip_domain and extension are required' });
    }

    const sql = `
      SELECT
        m.voicemail_message_uuid AS id,
        m.caller_id_name,
        m.caller_id_number,
        m.message_length AS duration_seconds,
        m.message_status,
        to_timestamp(m.created_epoch) AS created_at
      FROM v_voicemail_messages m
      INNER JOIN v_voicemails v ON v.voicemail_uuid = m.voicemail_uuid
      INNER JOIN v_domains d ON d.domain_uuid = v.domain_uuid
      WHERE d.domain_name = $1
        AND v.voicemail_id = $2
      ORDER BY m.created_epoch DESC
      LIMIT 50
    `;

    const { rows } = await fpbx.query(sql, [sipDomain, extension]);

    const proto = req.headers['x-forwarded-proto'] || req.protocol;
    const host = req.get('host');
    const baseUrl = `${proto}://${host}`;
    const rawAuth = req.headers.authorization || '';
    const callerToken = rawAuth.startsWith('Bearer ') ? rawAuth.slice(7) : '';

    const voicemails = rows.map((r) => ({
      id: r.id,
      caller_id_name: r.caller_id_name || r.caller_id_number || 'Unknown Caller',
      caller_id_number: r.caller_id_number || '',
      duration_seconds: Number(r.duration_seconds || 0),
      is_unread: (r.message_status || '').toLowerCase() !== 'saved',
      created_at: r.created_at ? new Date(r.created_at).toISOString() : '',
      audio_url: `${baseUrl}/v1/voicemails/${r.id}/audio?sip_domain=${encodeURIComponent(
        sipDomain
      )}&extension=${encodeURIComponent(extension)}&token=${encodeURIComponent(callerToken)}`,
    }));

    return res.json({ voicemails });
  } catch (err) {
    console.error('[GET /v1/voicemails] error:', err);
    return res.status(500).json({ message: 'Failed to load voicemails' });
  }
});

// 2. GET /v1/voicemails/:id/audio
router.get('/voicemails/:id/audio', requireAuthOrAudioQueryToken, async (req, res) => {
  try {
    const fpbx = getPbxPool();
    const { id } = req.params;
    const sipDomain = (req.query.sip_domain || '').trim();
    const extension = (req.query.extension || '').trim();

    if (!/^[0-9a-fA-F-]{36}$/.test(id)) {
      return res.status(400).json({ message: 'Invalid voicemail UUID' });
    }

    if (fpbx) {
      await fpbx.query(
        `UPDATE v_voicemail_messages SET message_status = 'saved' WHERE voicemail_message_uuid = $1`,
        [id]
      );
    }

    const wavPath = path.join(VOICEMAIL_BASE_DIR, sipDomain, extension, `msg_${id}.wav`);
    const mp3Path = path.join(VOICEMAIL_BASE_DIR, sipDomain, extension, `msg_${id}.mp3`);
    const filePath = fs.existsSync(mp3Path) ? mp3Path : wavPath;

    if (!fs.existsSync(filePath)) {
      return res.status(404).json({ message: 'Voicemail audio file not found on disk' });
    }

    const stat = fs.statSync(filePath);
    const contentType = filePath.endsWith('.mp3') ? 'audio/mpeg' : 'audio/wav';
    res.setHeader('Content-Type', contentType);
    res.setHeader('Content-Length', stat.size);
    res.setHeader('Accept-Ranges', 'bytes');

    return fs.createReadStream(filePath).pipe(res);
  } catch (err) {
    console.error('[GET /v1/voicemails/:id/audio] error:', err);
    return res.status(500).json({ message: 'Failed to stream voicemail audio' });
  }
});

// 3. DELETE /v1/voicemails/:id
router.delete('/voicemails/:id', requireAuth, async (req, res) => {
  try {
    const fpbx = getPbxPool();
    const { id } = req.params;

    if (!/^[0-9a-fA-F-]{36}$/.test(id)) {
      return res.status(400).json({ message: 'Invalid voicemail UUID' });
    }

    if (fpbx) {
      const lookup = await fpbx.query(
        `
        SELECT d.domain_name, v.voicemail_id
        FROM v_voicemail_messages m
        INNER JOIN v_voicemails v ON v.voicemail_uuid = m.voicemail_uuid
        INNER JOIN v_domains d ON d.domain_uuid = v.domain_uuid
        WHERE m.voicemail_message_uuid = $1
        `,
        [id]
      );

      await fpbx.query(`DELETE FROM v_voicemail_messages WHERE voicemail_message_uuid = $1`, [id]);

      if (lookup.rows.length > 0) {
        const { domain_name, voicemail_id } = lookup.rows[0];
        for (const ext of ['wav', 'mp3']) {
          const candidate = path.join(VOICEMAIL_BASE_DIR, domain_name, voicemail_id, `msg_${id}.${ext}`);
          if (fs.existsSync(candidate)) {
            fs.unlinkSync(candidate);
          }
        }
      }
    }

    return res.json({ deleted: true, id });
  } catch (err) {
    console.error('[DELETE /v1/voicemails/:id] error:', err);
    return res.status(500).json({ message: 'Failed to delete voicemail' });
  }
});

// 4. GET /v1/crm/lookup?phone=...
router.get('/crm/lookup', requireAuth, async (req, res) => {
  try {
    const phone = (req.query.phone || '').trim();
    if (!phone) {
      return res.status(400).json({ message: 'phone query parameter is required' });
    }

    const suffix = phone.replace(/\D/g, '').slice(-8);

    const { rows } = await db.query(
      `
      SELECT contact_name, company, disposition AS last_tag, notes AS last_note, logged_at
      FROM pbx_call_dispositions
      WHERE peer = $1 OR RIGHT(REGEXP_REPLACE(peer, '\\D', '', 'g'), 8) = $2
      ORDER BY logged_at DESC
      LIMIT 1
      `,
      [phone, suffix || phone]
    );

    if (rows.length === 0) {
      return res.status(404).json({ message: 'No CRM record found' });
    }

    return res.json(rows[0]);
  } catch (err) {
    console.error('[GET /v1/crm/lookup] error:', err);
    return res.status(500).json({ message: 'CRM lookup failed' });
  }
});

// 5. POST /v1/calls/disposition
router.post('/calls/disposition', requireAuth, async (req, res) => {
  try {
    const {
      peer,
      direction = 'outbound',
      duration_seconds = 0,
      disposition = 'General',
      notes = '',
      contact_name = null,
      company = null,
      sip_domain = '',
      extension = '',
      logged_at,
    } = req.body || {};

    if (!peer) {
      return res.status(400).json({ message: 'peer is required' });
    }

    const { rows } = await db.query(
      `
      INSERT INTO pbx_call_dispositions
        (sip_domain, extension, peer, direction, duration_seconds, disposition, contact_name, company, notes, logged_at)
      VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, COALESCE($10::timestamptz, NOW()))
      RETURNING id, logged_at
      `,
      [
        sip_domain,
        extension,
        peer,
        direction,
        Number(duration_seconds) || 0,
        disposition,
        contact_name,
        company,
        notes,
        logged_at || null,
      ]
    );

    return res.status(201).json({
      saved: true,
      id: rows[0].id,
      logged_at: rows[0].logged_at,
    });
  } catch (err) {
    console.error('[POST /v1/calls/disposition] error:', err);
    return res.status(500).json({ message: 'Failed to save call disposition' });
  }
});

module.exports = router;

// 6. GET /v1/calls/analytics?sip_domain=...
router.get('/calls/analytics', requireAuth, async (req, res) => {
  try {
    const sipDomain = (req.query.sip_domain || '').trim();
    const params = [];
    const whereClause = sipDomain ? 'WHERE sip_domain = $1' : '';
    if (sipDomain) params.push(sipDomain);

    const summaryRes = await db.query(
      `
      SELECT
        COUNT(*)::int AS total_logged_calls,
        COALESCE(SUM(duration_seconds), 0)::int AS total_duration_seconds,
        COALESCE(ROUND(AVG(duration_seconds)), 0)::int AS avg_duration_seconds,
        COUNT(*) FILTER (WHERE direction = 'inbound')::int AS inbound_count,
        COUNT(*) FILTER (WHERE direction = 'outbound')::int AS outbound_count
      FROM pbx_call_dispositions
      ${whereClause}
      `,
      params
    );

    const breakdownRes = await db.query(
      `
      SELECT
        disposition,
        COUNT(*)::int AS count
      FROM pbx_call_dispositions
      ${whereClause}
      GROUP BY disposition
      ORDER BY count DESC, disposition ASC
      `,
      params
    );

    const recentRes = await db.query(
      `
      SELECT
        id,
        sip_domain,
        extension,
        peer,
        direction,
        duration_seconds,
        disposition,
        contact_name,
        notes,
        logged_at
      FROM pbx_call_dispositions
      ${whereClause}
      ORDER BY logged_at DESC
      LIMIT 15
      `,
      params
    );

    return res.json({
      summary: summaryRes.rows[0] || {
        total_logged_calls: 0,
        total_duration_seconds: 0,
        avg_duration_seconds: 0,
        inbound_count: 0,
        outbound_count: 0,
      },
      dispositions: breakdownRes.rows,
      recent_dispositions: recentRes.rows,
    });
  } catch (err) {
    console.error('[GET /v1/calls/analytics] error:', err);
    return res.status(500).json({ message: 'Failed to load call analytics' });
  }
});
