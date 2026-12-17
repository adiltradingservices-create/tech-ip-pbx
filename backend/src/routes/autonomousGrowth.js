const express = require('express');
const crypto = require('crypto');
const db = require('../db');
const { requireAuth, requireRole } = require('../middleware/auth');
const aiArchitect = require('../services/aiArchitect');

const router = express.Router();

async function sendWhatsAppMessage(phoneOrChatId, text) {
  const wahaUrl = (process.env.WAHA_API_URL || '').trim().replace(/\/$/, '');
  if (!wahaUrl || !phoneOrChatId) return { sent: false, reason: 'WAHA_API_URL not configured' };

  const digits = String(phoneOrChatId).replace(/[^\d]/g, '');
  const chatId = phoneOrChatId.includes('@') ? phoneOrChatId : `${digits}@c.us`;
  const headers = { 'Content-Type': 'application/json' };
  if (process.env.WAHA_API_KEY) {
    headers['X-Api-Key'] = process.env.WAHA_API_KEY.trim();
  }

  const resp = await fetch(`${wahaUrl}/api/sendText`, {
    method: 'POST',
    headers,
    body: JSON.stringify({
      session: process.env.WAHA_SESSION || 'default',
      chatId,
      text,
    }),
  });
  return { sent: resp.ok, status: resp.status, chatId };
}

// 1. AI Missed-Call WhatsApp Auto-Recovery Hook (Triggered by FreeSWITCH Hangup Hook)
router.post('/missed-call', async (req, res) => {
  try {
    const { sip_domain, caller_number, called_extension, hangup_cause } = req.body || {};
    const cleanCaller = String(caller_number || '').trim();
    const cleanDomain = String(sip_domain || '').trim().toLowerCase();

    if (!cleanCaller || !cleanDomain) {
      return res.status(400).json({ message: 'sip_domain and caller_number are required.' });
    }

    const tRes = await db.query('SELECT * FROM tenants WHERE LOWER(sip_domain) = $1 LIMIT 1', [cleanDomain]);
    const tenant = tRes.rows[0];
    if (!tenant) {
      return res.status(404).json({ message: 'Tenant domain not found.' });
    }

    const companyName = tenant.metadata_json?.branding?.app_name || tenant.company_name;
    const replyText =
      `Hi! Sorry we missed your call at *${companyName}* (Ext ${called_extension || 'Reception'}). ` +
      `How can our team assist you today? Reply here and we will get right back to you.`;

    const waResult = await sendWhatsAppMessage(cleanCaller, replyText).catch((e) => ({
      sent: false,
      reason: e.message,
    }));

    const sessionCode = `MC-${crypto.randomInt(100000, 999999)}`;
    await db.query(
      `INSERT INTO ai_onboarding_sessions (
         session_code, channel, external_contact_id, contact_name, contact_phone,
         business_profile_json, provisioning_status, tenant_code
       )
       VALUES ($1, 'whatsapp', $2, $3, $4, $5::jsonb, 'completed', $6)`,
      [
        sessionCode,
        cleanCaller,
        `Missed Call (${cleanCaller})`,
        cleanCaller,
        JSON.stringify({
          type: 'missed_call_recovery',
          sip_domain: cleanDomain,
          called_extension: called_extension || null,
          hangup_cause: hangup_cause || 'NO_ANSWER',
          whatsapp_sent: waResult.sent === true,
        }),
        tenant.code,
      ]
    );

    return res.status(201).json({
      ok: true,
      session_code: sessionCode,
      tenant_code: tenant.code,
      whatsapp: waResult,
    });
  } catch (err) {
    console.error('POST /v1/growth/missed-call error:', err.message);
    return res.status(500).json({ message: 'Failed to process missed-call recovery.' });
  }
});

// 2. Public AI Voice Demo & 60-Second Self-Service Trial Funnel
router.post('/demo-lead', async (req, res) => {
  try {
    const {
      company_name,
      contact_name,
      contact_email,
      contact_phone,
      prompt,
      auto_provision = true,
    } = req.body || {};

    if (!company_name || !contact_email) {
      return res.status(400).json({ message: 'company_name and contact_email are required.' });
    }

    const session = await aiArchitect.createOnboardingPlan({
      channel: 'web',
      contact_name: contact_name || company_name,
      contact_phone: contact_phone || null,
      contact_email: contact_email.trim().toLowerCase(),
      company_name: company_name.trim(),
      prompt: prompt || '5 extensions with AI Receptionist, Sales & Support IVR',
    });

    if (!auto_provision) {
      return res.status(201).json({
        ok: true,
        mode: 'plan_created',
        session_code: session.session_code,
        plan: session.generated_pbx_plan_json,
      });
    }

    const provisioned = await aiArchitect.executeOnboardingSession({
      sessionCode: session.session_code,
    });

    if (contact_phone) {
      const welcomeMsg =
        `Welcome to *Techskoop Cloud IP PBX*! Your 14-day trial for *${provisioned.tenant.company_name}* is LIVE.\n` +
        `Portal: ${provisioned.portal_login.url}\n` +
        `Login: ${provisioned.portal_login.admin_email}\n` +
        `Temp Password: ${provisioned.portal_login.admin_password}\n` +
        `SIP Domain: ${provisioned.tenant.sip_domain}`;
      await sendWhatsAppMessage(contact_phone, welcomeMsg).catch(() => {});
    }

    return res.status(201).json({
      ok: true,
      mode: 'trial_provisioned',
      session_code: session.session_code,
      ...provisioned,
    });
  } catch (err) {
    console.error('POST /v1/growth/demo-lead error:', err.message);
    return res.status(400).json({ message: err.message });
  }
});

// 3. Super Admin Autonomous Growth Funnel Analytics
router.get('/funnel', requireAuth, requireRole('super_admin'), async (_req, res) => {
  try {
    const [sessionsRes, tenantsRes] = await Promise.all([
      db.query(
        `SELECT channel, provisioning_status, COUNT(*)::int AS cnt
         FROM ai_onboarding_sessions
         GROUP BY channel, provisioning_status`
      ),
      db.query(
        `SELECT status, COUNT(*)::int AS cnt
         FROM tenants
         GROUP BY status`
      ),
    ]);

    return res.json({
      ok: true,
      ai_sessions: sessionsRes.rows,
      tenant_funnel: tenantsRes.rows,
    });
  } catch (err) {
    console.error('GET /v1/growth/funnel error:', err.message);
    return res.status(500).json({ message: 'Failed to load growth funnel metrics.' });
  }
});

module.exports = router;