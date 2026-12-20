const express = require('express');
const { requireAuth } = require('../middleware/auth');
const pushWake = require('../services/pushWake');
const aiArchitect = require('../services/aiArchitect');

const router = express.Router();

// 1. Register Mobile / Desktop FCM or APNs VoIP Token
router.post('/push/register', requireAuth, async (req, res) => {
  try {
    const { device_id, platform, push_token, voip_token, app_version } = req.body || {};
    const saved = await pushWake.registerDeviceToken({
      userId: (typeof req.user.sub === "string" ? parseInt(req.user.sub.replace(/^ext_/i, ""), 10) : req.user.sub),
      deviceId: device_id,
      platform,
      pushToken: push_token || null,
      voipToken: voip_token || null,
      appVersion: app_version || '1.0.0',
    });
    return res.status(201).json({ ok: true, device: saved });
  } catch (err) {
    console.error('POST /v1/push/register error:', err.message);
    return res.status(400).json({ message: err.message });
  }
});

// 2. Trigger Incoming-Call Mobile Wake-Up (called by FreeSWITCH Lua/ESL hook or internal API)
router.post('/push/wake', async (req, res) => {
  try {
    const { sip_domain, extension_number, caller_number, call_uuid } = req.body || {};
    if (!sip_domain || !extension_number) {
      return res.status(400).json({ message: 'sip_domain and extension_number are required.' });
    }
    const result = await pushWake.dispatchExtensionWake({
      sipDomain: sip_domain,
      extensionNumber: extension_number,
      callerNumber: caller_number,
      callUuid: call_uuid,
    });
    return res.json({ ok: true, ...result });
  } catch (err) {
    console.error('POST /v1/push/wake error:', err.message);
    return res.status(500).json({ message: 'Failed to dispatch push wake.' });
  }
});

async function sendWahaReply(chatId, text) {
  const wahaUrl = (process.env.WAHA_API_URL || '').trim().replace(/\/$/, '');
  if (!wahaUrl || !chatId) return false;
  const headers = { 'Content-Type': 'application/json' };
  if (process.env.WAHA_API_KEY) {
    headers['X-Api-Key'] = process.env.WAHA_API_KEY.trim();
  }
  await fetch(`${wahaUrl}/api/sendText`, {
    method: 'POST',
    headers,
    body: JSON.stringify({
      session: process.env.WAHA_SESSION || 'default',
      chatId,
      text,
    }),
  });
  return true;
}

// 3. Zero-Touch WhatsApp Onboarding Webhook (WAHA compatible)
// Format: "PBX: <Company Name> | <Admin Email> | <Requirements>"
router.post('/webhooks/whatsapp', async (req, res) => {
  try {
    const payload = req.body || {};
    const msg = payload.payload || payload;
    if (msg.fromMe) {
      return res.json({ ok: true, ignored: 'outbound_message' });
    }

    const chatId = String(msg.from || payload.from || '').trim();
    const text = String(msg.body || payload.text || '').trim();
    if (!text) {
      return res.status(400).json({ message: 'Empty message text.' });
    }

    const match = text.match(/^pbx\s*:\s*([^|]+)\|\s*([^|]+)(?:\|\s*(.+))?$/i);
    if (!match) {
      const guideText =
        'Welcome to Techskoop Cloud IP PBX! Reply in this format to launch your PBX in 30 seconds:\n' +
        'PBX: Company Name | admin@company.com | 4 extensions with Sales and Support IVR';
      await sendWahaReply(chatId, guideText).catch(() => {});
      return res.json({ ok: true, mode: 'guide', reply_text: guideText });
    }

    const companyName = match[1].trim();
    const contactEmail = match[2].trim().toLowerCase();
    const promptText = (match[3] || '3 extensions with Sales and Support IVR').trim();

    const session = await aiArchitect.createOnboardingPlan({
      channel: 'whatsapp',
      external_contact_id: chatId || null,
      contact_name: companyName,
      contact_phone: chatId ? chatId.replace(/@.*/, '') : null,
      contact_email: contactEmail,
      company_name: companyName,
      prompt: promptText,
    });

    const provisioned = await aiArchitect.executeOnboardingSession({
      sessionCode: session.session_code,
    });

    const replyText = [
      `Your Cloud IP PBX for *${provisioned.tenant.company_name}* is LIVE!`,
      `Portal: ${provisioned.portal_login.url}`,
      `Admin Email: ${provisioned.portal_login.admin_email}`,
      `Temp Password: ${provisioned.portal_login.admin_password}`,
      `SIP Domain: ${provisioned.tenant.sip_domain}`,
      `Extensions: ${provisioned.extensions.map((e) => `${e.extension_number} (${e.display_name})`).join(', ')}`,
    ].join('\n');

    await sendWahaReply(chatId, replyText).catch(() => {});

    return res.status(201).json({
      ok: true,
      mode: 'provisioned',
      session_code: session.session_code,
      tenant_code: provisioned.tenant.code,
      sip_domain: provisioned.tenant.sip_domain,
      reply_text: replyText,
    });
  } catch (err) {
    console.error('POST /v1/webhooks/whatsapp error:', err.message);
    return res.status(400).json({ message: err.message });
  }
});

module.exports = router;
