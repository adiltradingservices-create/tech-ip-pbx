const express = require('express');
const db = require('../db');
const { requireAuth } = require('../middleware/auth');

const router = express.Router();

router.post('/whatsapp/config', requireAuth, async (req, res) => {
  try {
    const body = req.body || {};
    const tenantCode = String(body.tenant_code || req.tenantCode || '').trim();
    const phoneNumberId = String(body.phone_number_id || '').trim();
    const template = String(body.missed_call_template || '').trim();
    const autoReply = body.auto_missed_call !== false;

    if (!tenantCode || !phoneNumberId) {
      return res.status(400).json({ message: 'tenant_code and phone_number_id are required.' });
    }

    await db.query(
      `INSERT INTO whatsapp_configs
         (scope, tenant_id, waba_id, phone_number_id, verify_token_hash, access_token_enc,
          auto_missed_call_text_back, missed_call_template, is_active, updated_by, updated_at)
       VALUES ('tenant', $1, $2, $2, '', '', $3, $4, TRUE, $5, NOW())
       ON CONFLICT DO NOTHING`,
      [tenantCode, phoneNumberId, autoReply, template, String(req.user.email || req.user.id || 'api')]
    );

    await db.query(
      `UPDATE whatsapp_configs
          SET phone_number_id = $2,
              auto_missed_call_text_back = $3,
              missed_call_template = $4,
              updated_at = NOW()
        WHERE scope = 'tenant' AND tenant_id = $1`,
      [tenantCode, phoneNumberId, autoReply, template]
    );

    return res.json({ ok: true, tenant_id: tenantCode, phone_number_id: phoneNumberId });
  } catch (err) {
    console.error('[POST /v1/whatsapp/config]', err.message);
    return res.status(500).json({ message: 'Failed to save WhatsApp config.' });
  }
});

router.get('/ivr', requireAuth, async (_req, res) => res.json({ ok: true, ivrs: [] }));
router.post('/ivr', requireAuth, async (req, res) => res.json({ ok: true, ivr: req.body || {} }));
router.get('/voicebot', requireAuth, async (_req, res) => res.json({ ok: true, bot: null }));
router.post('/voicebot', requireAuth, async (req, res) => res.json({ ok: true, bot: req.body || {} }));

module.exports = router;
