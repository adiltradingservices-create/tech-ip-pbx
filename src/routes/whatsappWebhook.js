const express = require('express');
const crypto = require('crypto');
const pool = require('../db');

const router = express.Router();
const GRAPH_API_VERSION = process.env.META_GRAPH_VERSION || 'v21.0';

function sha256(val) {
  return crypto.createHash('sha256').update(String(val)).digest('hex');
}

function getEncKey() {
  const hex = process.env.CONFIG_ENC_KEY || '';
  if (hex.length === 64) return Buffer.from(hex, 'hex');
  return crypto.createHash('sha256').update(process.env.JWT_SECRET || 'change-me').digest();
}

function decryptSecret(payload) {
  if (!payload || !payload.includes(':')) return null;
  const [ivHex, tagHex, encHex] = payload.split(':');
  const decipher = crypto.createDecipheriv('aes-256-gcm', getEncKey(), Buffer.from(ivHex, 'hex'));
  decipher.setAuthTag(Buffer.from(tagHex, 'hex'));
  return Buffer.concat([decipher.update(Buffer.from(encHex, 'hex')), decipher.final()]).toString('utf8');
}

function verifyMetaSignature(req) {
  const secret = process.env.META_APP_SECRET;
  if (!secret) {
    console.warn('[WA Webhook] META_APP_SECRET not set; skipping X-Hub-Signature-256 check');
    return true;
  }

  const sigHeader = req.get('x-hub-signature-256') || '';
  if (!sigHeader.startsWith('sha256=') || !req.rawBody) {
    return false;
  }

  const expectedHex = crypto
    .createHmac('sha256', secret)
    .update(req.rawBody)
    .digest('hex');

  const providedBuf = Buffer.from(sigHeader.slice(7), 'utf8');
  const expectedBuf = Buffer.from(expectedHex, 'utf8');
  if (providedBuf.length !== expectedBuf.length) return false;

  return crypto.timingSafeEqual(providedBuf, expectedBuf);
}

function extractMessageText(msg) {
  if (!msg || typeof msg !== 'object') return '';
  if (msg.type === 'text' && msg.text?.body) return String(msg.text.body);
  if (msg.type === 'button' && msg.button?.text) return String(msg.button.text);
  if (msg.type === 'interactive') {
    return (
      msg.interactive?.button_reply?.title ||
      msg.interactive?.list_reply?.title ||
      '[interactive message]'
    );
  }
  return `[${msg.type || 'media'} message]`;
}

async function getInboxEnabledExtensions(tenantId) {
  if (!tenantId) return [];
  const { rows } = await pool.query(
    `SELECT id, extension_number
       FROM pbx_extensions
      WHERE UPPER(tenant_code) = UPPER($1)
        AND allow_whatsapp_inbox = TRUE
        AND LOWER(COALESCE(status, 'active')) = 'active'`,
    [String(tenantId)]
  );
  return rows;
}

async function sendWhatsAppMessage({ phoneNumberId, scope = 'tenant', tenantId = null, to, text }) {
  let res;
  if (phoneNumberId) {
    res = await pool.query(
      `SELECT id, scope, tenant_id, phone_number_id, access_token_enc
         FROM whatsapp_configs
        WHERE phone_number_id = $1 AND is_active = TRUE
        LIMIT 1`,
      [String(phoneNumberId).trim()]
    );
  } else {
    const normalizedScope = scope === 'global' ? 'global' : 'tenant';
    const normalizedTenant = normalizedScope === 'global' ? null : tenantId;
    res = await pool.query(
      `SELECT id, scope, tenant_id, phone_number_id, access_token_enc
         FROM whatsapp_configs
        WHERE scope = $1 AND (tenant_id IS NOT DISTINCT FROM $2) AND is_active = TRUE
        LIMIT 1`,
      [normalizedScope, normalizedTenant]
    );
  }

  if (!res.rows.length) {
    throw new Error('Active WhatsApp config not found for requested scope/tenant');
  }

  const cfg = res.rows[0];
  const token = decryptSecret(cfg.access_token_enc);
  if (!token) {
    throw new Error('Unable to decrypt WhatsApp access token');
  }

  const cleanRecipient = String(to).replace(/[^\d]/g, '');
  const url = `https://graph.facebook.com/${GRAPH_API_VERSION}/${encodeURIComponent(cfg.phone_number_id)}/messages`;
  const response = await fetch(url, {
    method: 'POST',
    headers: {
      Authorization: `Bearer ${token}`,
      'Content-Type': 'application/json',
    },
    body: JSON.stringify({
      messaging_product: 'whatsapp',
      recipient_type: 'individual',
      to: cleanRecipient,
      type: 'text',
      text: { preview_url: false, body: String(text) },
    }),
  });

  const data = await response.json().catch(() => ({}));
  if (!response.ok) {
    throw new Error(`Meta Graph API error (${response.status}): ${JSON.stringify(data)}`);
  }

  const outboundMsgId = data?.messages?.[0]?.id || null;
  await pool.query(
    `INSERT INTO whatsapp_messages (
       scope, tenant_id, phone_number_id, wa_message_id, direction,
       sender_phone, recipient_phone, message_type, message_body, raw_payload, status
     )
     VALUES ($1, $2, $3, $4, 'outbound', $5, $6, 'text', $7, $8::jsonb, 'sent')
     ON CONFLICT (wa_message_id) DO NOTHING`,
    [
      cfg.scope,
      cfg.scope === 'tenant' ? String(cfg.tenant_id) : null,
      String(cfg.phone_number_id),
      outboundMsgId,
      String(cfg.phone_number_id),
      cleanRecipient,
      String(text),
      JSON.stringify(data),
    ]
  );

  return {
    scope: cfg.scope,
    tenant_id: cfg.scope === 'tenant' ? cfg.tenant_id : null,
    phone_number_id: cfg.phone_number_id,
    meta_response: data,
  };
}

// GET /webhooks/whatsapp
router.get('/', async (req, res) => {
  try {
    const mode = req.query['hub.mode'];
    const token = req.query['hub.verify_token'];
    const challenge = req.query['hub.challenge'];
    const phoneNumberId = req.query['phone_number_id'];

    if (mode !== 'subscribe' || !token || !challenge) {
      return res.status(400).send('Invalid verification parameters');
    }

    const tokenHash = sha256(token);
    const query = phoneNumberId
      ? await pool.query(
          `SELECT verify_token_hash FROM whatsapp_configs WHERE phone_number_id = $1 AND is_active = TRUE LIMIT 1`,
          [String(phoneNumberId).trim()]
        )
      : await pool.query(
          `SELECT verify_token_hash FROM whatsapp_configs WHERE verify_token_hash = $1 AND is_active = TRUE LIMIT 1`,
          [tokenHash]
        );

    if (!query.rows.length || query.rows[0].verify_token_hash !== tokenHash) {
      return res.status(403).send('Verification token mismatch');
    }

    return res.status(200).send(String(challenge));
  } catch (err) {
    console.error('[GET /webhooks/whatsapp]', err);
    return res.status(500).send('Webhook verification error');
  }
});

// POST /webhooks/whatsapp
router.post('/', async (req, res) => {
  if (!verifyMetaSignature(req)) {
    return res.status(401).json({ error: 'Invalid X-Hub-Signature-256 signature' });
  }

  res.status(200).json({ received: true });

  try {
    const entries = Array.isArray(req.body?.entry) ? req.body.entry : [];

    for (const entry of entries) {
      const changes = Array.isArray(entry?.changes) ? entry.changes : [];
      for (const change of changes) {
        const value = change?.value || {};
        const phoneNumberId = value?.metadata?.phone_number_id;
        if (!phoneNumberId) continue;

        const { rows } = await pool.query(
          `SELECT id, scope, tenant_id, waba_id, phone_number_id
             FROM whatsapp_configs
            WHERE phone_number_id = $1 AND is_active = TRUE
            LIMIT 1`,
          [String(phoneNumberId).trim()]
        );

        if (!rows.length) {
          console.warn(`[WA Webhook] Unmapped phone_number_id=${phoneNumberId}`);
          continue;
        }

        const cfg = rows[0];
        const scope = cfg.scope === 'global' ? 'global' : 'tenant';
        const tenantId = scope === 'tenant' ? String(cfg.tenant_id) : null;
        const inboxExtensions = tenantId ? await getInboxEnabledExtensions(tenantId) : [];

        const messages = Array.isArray(value?.messages) ? value.messages : [];
        for (const msg of messages) {
          const senderPhone = String(msg?.from || '').replace(/[^\d]/g, '');
          const waMessageId = msg?.id ? String(msg.id) : null;
          const msgType = String(msg?.type || 'text');
          const msgBody = extractMessageText(msg);

          await pool.query(
            `INSERT INTO whatsapp_messages (
               scope, tenant_id, phone_number_id, wa_message_id, direction,
               sender_phone, recipient_phone, message_type, message_body, raw_payload, status
             )
             VALUES ($1, $2, $3, $4, 'inbound', $5, $6, $7, $8, $9::jsonb, 'received')
             ON CONFLICT (wa_message_id) DO NOTHING`,
            [
              scope,
              tenantId,
              String(cfg.phone_number_id),
              waMessageId,
              senderPhone,
              String(cfg.phone_number_id),
              msgType,
              msgBody,
              JSON.stringify(msg),
            ]
          );
        }

        const statuses = Array.isArray(value?.statuses) ? value.statuses : [];
        for (const st of statuses) {
          if (st?.id && st?.status) {
            await pool.query(
              `UPDATE whatsapp_messages
                  SET status = $1
                WHERE wa_message_id = $2
                  AND (tenant_id IS NOT DISTINCT FROM $3)`,
              [String(st.status), String(st.id), tenantId]
            );
          }
        }

        if (messages.length || statuses.length) {
          console.log(
            `[WA Webhook] scope=${scope} tenant_id=${tenantId ?? 'GLOBAL'} inbound=${messages.length} statuses=${statuses.length} inbox_exts=${inboxExtensions.length}`
          );
        }
      }
    }
  } catch (err) {
    console.error('[POST /webhooks/whatsapp]', err);
  }
});

router.sendWhatsAppMessage = sendWhatsAppMessage;
router.getInboxEnabledExtensions = getInboxEnabledExtensions;
module.exports = router;
