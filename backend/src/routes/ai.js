const express = require('express');
const db = require('../db');
const { requireAuth } = require('../middleware/auth');
const aiArchitect = require('../services/aiArchitect');
const { generatePromptWav } = require('../services/ttsGenerator');

const router = express.Router();

// 1. Generate AI PBX Blueprint from natural-language intake (Web / WhatsApp / API)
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

// 2. Execute Zero-Touch Provisioning from an AI session (or direct prompt)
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

// 3. Generate or update custom 8kHz mono PCM IVR .wav greeting
router.post('/tts', requireAuth, async (req, res) => {
  try {
    const { sip_domain, file_name, text, voice } = req.body || {};
    const wav = await generatePromptWav({
      sipDomain: sip_domain,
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

// 4. List AI onboarding sessions (Admin / Reseller)
router.get('/sessions', requireAuth, async (_req, res) => {
  try {
    const result = await db.query(
      'SELECT id, session_code, channel, contact_name, contact_email, account_type, provisioning_status, tenant_code, created_at FROM ai_onboarding_sessions ORDER BY id DESC LIMIT 50'
    );
    return res.json({ sessions: result.rows });
  } catch (err) {
    console.error('GET /v1/ai/sessions error:', err.message);
    return res.status(500).json({ message: 'Failed to load AI onboarding sessions.' });
  }
});

module.exports = router;
