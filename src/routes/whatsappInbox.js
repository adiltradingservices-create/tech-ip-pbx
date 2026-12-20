const express = require('express');
const pool = require('../db');
const { sendWhatsAppMessage } = require('./whatsappWebhook');

const router = express.Router();

let requireAuth;
try {
  requireAuth = require('../middleware/auth').requireAuth || require('../middleware/auth');
} catch (_) {
  requireAuth = (req, res, next) => {
    if (!req.user) return res.status(401).json({ error: 'Authentication required' });
    return next();
  };
}

function normalizePhone(val) {
  return String(val || '').replace(/[^\d]/g, '');
}

function parsePositiveInt(val, fallback, max = 200) {
  const n = Number.parseInt(val, 10);
  if (!Number.isFinite(n) || n < 0) return fallback;
  return max !== null ? Math.min(n, max) : n;
}

function isThreadGroupingRequested(query = {}) {
  const g = String(query.group_by || '').toLowerCase();
  const t = String(query.threads || query.thread || '').toLowerCase();
  return g === 'thread' || g === 'phone' || g === 'contact' || t === '1' || t === 'true';
}

async function resolveAndAuthorizeInboxContext(req, res, { allowSuperAdminWithoutTenant = false } = {}) {
  const role = String(req.user?.role || '').toLowerCase();
  const isSuperAdmin = role === 'super_admin';

  const requestedTenant = String(
    req.body?.tenant_id || req.body?.tenant_code || req.query?.tenant_id || req.query?.tenant_code || ''
  ).trim();
  const userTenant = String(req.user?.tenant_id || req.user?.tenant_code || '').trim();

  if (!isSuperAdmin && requestedTenant && userTenant && requestedTenant.toUpperCase() !== userTenant.toUpperCase()) {
    res.status(403).json({ error: 'Forbidden: cross-tenant inbox access denied' });
    return null;
  }

  const effectiveTenant = isSuperAdmin ? (requestedTenant || userTenant) : userTenant;
  if (!effectiveTenant && (!isSuperAdmin || !allowSuperAdminWithoutTenant)) {
    res.status(400).json({ error: 'Tenant context is required' });
    return null;
  }

  const extFromUser = req.user?.extension_number || req.user?.extension || '';
  const extFromQuery = String(req.query?.extension || req.body?.extension || req.body?.extension_number || '').trim();
  const extToCheck = extFromUser || extFromQuery;

  if (extToCheck && effectiveTenant) {
    const extCheck = await checkExtensionInboxAllowed(effectiveTenant, extToCheck);
    if (extCheck.checked && !extCheck.allowed) {
      res.status(403).json({
        error: 'Forbidden: WhatsApp inbox access is disabled for this extension',
        reason: extCheck.reason,
      });
      return null;
    }
  }

  return { role, isSuperAdmin, effectiveTenant };
}

async function checkExtensionInboxAllowed(tenantCode, extensionNumber) {
  if (!tenantCode || !extensionNumber) return { checked: false, allowed: true };

  const { rows } = await pool.query(
    `SELECT extension_number, allow_whatsapp_inbox, status
       FROM pbx_extensions
      WHERE UPPER(tenant_code) = UPPER($1)
        AND extension_number = $2
        AND LOWER(COALESCE(status, 'active')) = 'active'
      LIMIT 1`,
    [String(tenantCode).trim(), String(extensionNumber).trim()]
  );

  if (!rows.length) {
    return { checked: true, allowed: false, reason: 'extension_not_found_or_inactive' };
  }

  return {
    checked: true,
    allowed: Boolean(rows[0].allow_whatsapp_inbox),
    reason: rows[0].allow_whatsapp_inbox ? 'allowed' : 'allow_whatsapp_inbox_disabled',
  };
}

async function resolveTenantPhoneNumberId(effectiveTenant, requestedPhoneNumberId, isSuperAdmin) {
  if (requestedPhoneNumberId) {
    if (isSuperAdmin && !effectiveTenant) {
      const { rows } = await pool.query(
        `SELECT phone_number_id, tenant_id
           FROM whatsapp_configs
          WHERE phone_number_id = $1 AND is_active = TRUE
          LIMIT 1`,
        [String(requestedPhoneNumberId).trim()]
      );
      return rows[0]?.phone_number_id || null;
    }

    const { rows } = await pool.query(
      `SELECT phone_number_id
         FROM whatsapp_configs
        WHERE phone_number_id = $1
          AND UPPER(COALESCE(tenant_id, '')) = UPPER($2)
          AND is_active = TRUE
        LIMIT 1`,
      [String(requestedPhoneNumberId).trim(), String(effectiveTenant).trim()]
    );
    return rows[0]?.phone_number_id || null;
  }

  if (!effectiveTenant) return null;

  const { rows } = await pool.query(
    `SELECT phone_number_id
       FROM whatsapp_configs
      WHERE scope = 'tenant'
        AND UPPER(COALESCE(tenant_id, '')) = UPPER($1)
        AND is_active = TRUE
      ORDER BY id DESC
      LIMIT 1`,
    [String(effectiveTenant).trim()]
  );

  return rows[0]?.phone_number_id || null;
}

// GET /v1/whatsapp/inbox
router.get('/inbox', requireAuth, async (req, res) => {
  try {
    const authCtx = await resolveAndAuthorizeInboxContext(req, res, { allowSuperAdminWithoutTenant: true });
    if (!authCtx) return;
    const { isSuperAdmin, effectiveTenant } = authCtx;

    const rawLimit = Number.parseInt(req.query?.limit, 10);
    const limit = Number.isFinite(rawLimit) && rawLimit > 0 ? Math.min(rawLimit, 200) : 50;
    const offset = parsePositiveInt(req.query?.offset, 0, null);
    const phoneFilter = normalizePhone(req.query?.phone);
    const groupByThread = isThreadGroupingRequested(req.query);

    const conditions = [];
    const params = [];

    if (effectiveTenant) {
      params.push(String(effectiveTenant));
      conditions.push(`UPPER(tenant_id) = UPPER($${params.length})`);
    } else if (!isSuperAdmin) {
      return res.status(403).json({ error: 'Forbidden: missing tenant scope' });
    }

    if (phoneFilter) {
      params.push(phoneFilter);
      const pIdx = params.length;
      conditions.push(`(sender_phone = $${pIdx} OR recipient_phone = $${pIdx})`);
    }

    const whereSql = conditions.length ? `WHERE ${conditions.join(' AND ')}` : '';

    if (groupByThread) {
      const threadParams = [...params, limit, offset];
      const limitIdx = threadParams.length - 1;
      const offsetIdx = threadParams.length;

      const threadSql = `
        WITH normalized_msgs AS (
          SELECT
            id,
            scope,
            tenant_id,
            phone_number_id,
            wa_message_id,
            direction,
            sender_phone,
            recipient_phone,
            message_type,
            message_body,
            status,
            created_at,
            CASE
              WHEN direction = 'outbound' THEN COALESCE(NULLIF(recipient_phone, ''), sender_phone)
              ELSE COALESCE(NULLIF(sender_phone, ''), recipient_phone)
            END AS contact_phone
          FROM whatsapp_messages
          ${whereSql}
        ),
        ranked_msgs AS (
          SELECT
            *,
            COUNT(*) OVER (PARTITION BY COALESCE(tenant_id, ''), contact_phone) AS message_count,
            ROW_NUMBER() OVER (
              PARTITION BY COALESCE(tenant_id, ''), contact_phone
              ORDER BY created_at DESC, id DESC
            ) AS rn
          FROM normalized_msgs
          WHERE COALESCE(contact_phone, '') <> ''
        ),
        threads_ranked AS (
          SELECT
            contact_phone,
            tenant_id,
            scope,
            phone_number_id,
            message_count,
            created_at AS last_message_at,
            id AS last_message_id,
            wa_message_id AS last_wa_message_id,
            direction AS last_direction,
            message_type AS last_message_type,
            message_body AS last_message_body,
            status AS last_status,
            COUNT(*) OVER () AS total_threads
          FROM ranked_msgs
          WHERE rn = 1
        )
        SELECT
          contact_phone,
          tenant_id,
          scope,
          phone_number_id,
          message_count::int AS message_count,
          last_message_at,
          last_message_id,
          last_wa_message_id,
          last_direction,
          last_message_type,
          last_message_body,
          last_status,
          total_threads::int AS total_threads
        FROM threads_ranked
        ORDER BY last_message_at DESC, last_message_id DESC
        LIMIT $${limitIdx}
        OFFSET $${offsetIdx}
      `;

      const { rows } = await pool.query(threadSql, threadParams);
      const totalThreads = rows.length ? rows[0].total_threads : 0;
      const cleanThreads = rows.map(({ total_threads, ...rest }) => rest);

      return res.json({
        ok: true,
        tenant_id: effectiveTenant || null,
        grouped_by: 'contact_phone',
        limit,
        offset,
        total_threads: totalThreads,
        count: cleanThreads.length,
        threads: cleanThreads,
      });
    }

    const countSql = `SELECT COUNT(*)::int AS total FROM whatsapp_messages ${whereSql}`;
    const { rows: countRows } = await pool.query(countSql, params);
    const totalMessages = countRows[0]?.total ?? 0;

    const msgParams = [...params, limit, offset];
    const limitIdx = msgParams.length - 1;
    const offsetIdx = msgParams.length;

    const msgSql = `
      SELECT id, scope, tenant_id, phone_number_id, wa_message_id, direction,
             sender_phone, recipient_phone, message_type, message_body, status, created_at
        FROM whatsapp_messages
        ${whereSql}
       ORDER BY created_at DESC, id DESC
       LIMIT $${limitIdx}
       OFFSET $${offsetIdx}
    `;

    const { rows } = await pool.query(msgSql, msgParams);

    return res.json({
      ok: true,
      tenant_id: effectiveTenant || null,
      limit,
      offset,
      total_messages: totalMessages,
      count: rows.length,
      messages: rows,
    });
  } catch (err) {
    console.error('[GET /v1/whatsapp/inbox]', err);
    return res.status(500).json({ error: 'Failed to load WhatsApp inbox' });
  }
});

// GET /v1/whatsapp/inbox/:phone
router.get('/inbox/:phone', requireAuth, async (req, res) => {
  try {
    const authCtx = await resolveAndAuthorizeInboxContext(req, res, { allowSuperAdminWithoutTenant: true });
    if (!authCtx) return;
    const { isSuperAdmin, effectiveTenant } = authCtx;

    const contactPhone = normalizePhone(req.params?.phone);
    if (!contactPhone || contactPhone.length < 5) {
      return res.status(400).json({ error: 'Valid contact phone number is required' });
    }

    const rawLimit = Number.parseInt(req.query?.limit, 10);
    const limit = Number.isFinite(rawLimit) && rawLimit > 0 ? Math.min(rawLimit, 200) : 100;
    const offset = parsePositiveInt(req.query?.offset, 0, null);

    const conditions = [`(sender_phone = $1 OR recipient_phone = $1)`];
    const params = [contactPhone];

    if (effectiveTenant) {
      params.push(String(effectiveTenant));
      conditions.push(`UPPER(tenant_id) = UPPER($${params.length})`);
    } else if (!isSuperAdmin) {
      return res.status(403).json({ error: 'Forbidden: missing tenant scope' });
    }

    const whereSql = `WHERE ${conditions.join(' AND ')}`;

    const countSql = `SELECT COUNT(*)::int AS total FROM whatsapp_messages ${whereSql}`;
    const { rows: countRows } = await pool.query(countSql, params);
    const totalMessages = countRows[0]?.total ?? 0;

    const msgParams = [...params, limit, offset];
    const limitIdx = msgParams.length - 1;
    const offsetIdx = msgParams.length;

    const msgSql = `
      SELECT id, scope, tenant_id, phone_number_id, wa_message_id, direction,
             sender_phone, recipient_phone, message_type, message_body, status, created_at
        FROM whatsapp_messages
        ${whereSql}
       ORDER BY created_at ASC, id ASC
       LIMIT $${limitIdx}
       OFFSET $${offsetIdx}
    `;

    const { rows } = await pool.query(msgSql, msgParams);

    return res.json({
      ok: true,
      tenant_id: effectiveTenant || null,
      contact_phone: contactPhone,
      order: 'asc',
      limit,
      offset,
      total_messages: totalMessages,
      count: rows.length,
      messages: rows,
    });
  } catch (err) {
    console.error('[GET /v1/whatsapp/inbox/:phone]', err);
    return res.status(500).json({ error: 'Failed to load WhatsApp conversation history' });
  }
});

// POST /v1/whatsapp/inbox/reply
router.post('/inbox/reply', requireAuth, async (req, res) => {
  try {
    const authCtx = await resolveAndAuthorizeInboxContext(req, res, { allowSuperAdminWithoutTenant: false });
    if (!authCtx) return;
    const { isSuperAdmin, effectiveTenant } = authCtx;

    const cleanRecipient = normalizePhone(req.body?.to || req.body?.recipient_phone || req.body?.phone);
    const replyText = String(req.body?.text || req.body?.message || req.body?.message_body || '').trim();

    if (!cleanRecipient || cleanRecipient.length < 7) {
      return res.status(400).json({ error: 'Valid recipient phone number (`to`) is required' });
    }
    if (!replyText) {
      return res.status(400).json({ error: 'Reply `text` is required' });
    }

    const phoneNumberId = await resolveTenantPhoneNumberId(
      effectiveTenant,
      req.body?.phone_number_id,
      isSuperAdmin
    );

    if (!phoneNumberId) {
      return res.status(404).json({ error: 'No active WhatsApp configuration found for this tenant' });
    }

    const sentResult = await sendWhatsAppMessage({
      phoneNumberId,
      scope: 'tenant',
      tenantId: effectiveTenant,
      to: cleanRecipient,
      text: replyText,
    });

    return res.status(200).json({
      ok: true,
      tenant_id: effectiveTenant,
      to: cleanRecipient,
      whatsapp: sentResult,
    });
  } catch (err) {
    console.error('[POST /v1/whatsapp/inbox/reply]', err);
    return res.status(502).json({ error: err.message || 'Failed to send WhatsApp reply' });
  }
});

module.exports = router;
