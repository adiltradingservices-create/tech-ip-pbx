const express = require('express');
const db = require('../db');
const { requireAuth, requireRole } = require('../middleware/auth');
const aiArchitect = require('../services/aiArchitect');
const { generatePromptWav } = require('../services/ttsGenerator');

const router = express.Router();

// 1. Generate AI PBX Blueprint from natural-language intake
router.post('/plan', async (req, res) => {
  try {
    const session = await aiArchitect.createOnboardingPlan(req.body || {});
    return res.status(201).json({
      ok: true,
      session_code: session.session_code,
      provisioning_status: session.provisioning_status,
      plan: session.generated_pbx_plan_json,
    });
  } catch (err) {
    console.error('POST /v1/ai/plan error:', err.message);
    return res.status(400).json({ message: err.message });
  }
});

// 2. Execute Zero-Touch Provisioning from an AI session
router.post('/provision', async (req, res) => {
  try {
    const body = req.body || {};
    let sessionCode = (body.session_code || '').trim();

    if (!sessionCode) {
      const created = await aiArchitect.createOnboardingPlan(body);
      sessionCode = created.session_code;
    }

    const result = await aiArchitect.executeOnboardingSession({
      sessionCode,
      overrides: body,
    });

    return res.status(201).json({ ok: true, ...result });
  } catch (err) {
    console.error('POST /v1/ai/provision error:', err.message);
    return res.status(400).json({ message: err.message });
  }
});

// 3. Generate or update custom 8kHz mono PCM IVR .wav greeting (Admin Only, Tenant-Scoped)
router.post('/tts', requireAuth, requireRole('super_admin', 'tenant_admin'), async (req, res) => {
  try {
    const { sip_domain, file_name, text, voice } = req.body || {};
    let targetDomain = sip_domain;
    if (req.role === 'tenant_admin') {
      const tRes = await db.query('SELECT sip_domain FROM tenants WHERE code = $1 LIMIT 1', [req.tenantCode]);
      targetDomain = tRes.rows[0]?.sip_domain || sip_domain;
    }
    const wav = await generatePromptWav({
      sipDomain: targetDomain,
      fileName: file_name || 'custom_greeting',
      text,
      voice,
    });
    return res.status(201).json(wav);
  } catch (err) {
    console.error('POST /v1/ai/tts error:', err.message);
    return res.status(400).json({ message: err.message });
  }
});

// 4. List AI onboarding sessions (Admin Only, Tenant-Scoped)
router.get('/sessions', requireAuth, requireRole('super_admin', 'tenant_admin'), async (req, res) => {
  try {
    const result = req.role === 'super_admin'
      ? await db.query(
          'SELECT id, session_code, channel, contact_name, contact_email, account_type, provisioning_status, tenant_code, created_at FROM ai_onboarding_sessions ORDER BY id DESC LIMIT 50'
        )
      : await db.query(
          'SELECT id, session_code, channel, contact_name, contact_email, account_type, provisioning_status, tenant_code, created_at FROM ai_onboarding_sessions WHERE tenant_code = $1 ORDER BY id DESC LIMIT 50',
          [req.tenantCode]
        );
    return res.json({ sessions: result.rows });
  } catch (err) {
    console.error('GET /v1/ai/sessions error:', err.message);
    return res.status(500).json({ message: 'Failed to load AI onboarding sessions.' });
  }
});

module.exports = router;