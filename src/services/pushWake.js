const db = require('../db');

const ALLOWED_PLATFORMS = ['android', 'ios', 'windows', 'web'];

async function registerDeviceToken({
  userId,
  deviceId,
  platform = 'android',
  pushToken = null,
  voipToken = null,
  appVersion = '1.0.0',
}) {
  if (!userId || !deviceId) {
    throw new Error('userId and deviceId are required.');
  }
  const safePlatform = ALLOWED_PLATFORMS.includes(platform) ? platform : 'android';
const userCheck = await db.query('SELECT id FROM users WHERE id = $1 LIMIT 1', [userId]);
if (!userCheck.rows.length) {
return { skipped: true, reason: 'extension_user_not_in_users_table', user_id: userId, device_id: String(deviceId).trim() };
}

  const res = await db.query(
    `INSERT INTO device_push_tokens (
       user_id, device_id, platform, push_token, voip_token, app_version, is_active, updated_at
     ) VALUES ($1, $2, $3, $4, $5, $6, TRUE, NOW())
     ON CONFLICT (user_id, device_id) DO UPDATE SET
       platform = EXCLUDED.platform,
       push_token = COALESCE(EXCLUDED.push_token, device_push_tokens.push_token),
       voip_token = COALESCE(EXCLUDED.voip_token, device_push_tokens.voip_token),
       app_version = EXCLUDED.app_version,
       is_active = TRUE,
       updated_at = NOW()
     RETURNING id, user_id, device_id, platform, app_version, is_active, updated_at`,
    [userId, String(deviceId).trim(), safePlatform, pushToken, voipToken, appVersion]
  );
  return res.rows[0];
}

async function dispatchExtensionWake({ sipDomain, extensionNumber, callerNumber = 'Unknown', callUuid = '' }) {
  const tokensRes = await db.query(
    `SELECT d.id, d.platform, d.push_token, d.voip_token, u.email, u.full_name
     FROM device_push_tokens d
     JOIN users u ON u.id = d.user_id
     JOIN tenants t ON t.code = u.tenant_code
     WHERE LOWER(t.sip_domain) = LOWER($1)
       AND u.extension_number = $2
       AND d.is_active = TRUE
       AND u.is_active = TRUE`,
    [String(sipDomain || '').trim(), String(extensionNumber || '').trim()]
  );

  // Optional FCM HTTP v1 / webhook bridge when PUSH_WAKE_WEBHOOK_URL is set in .env
  const wakeWebhook = (process.env.PUSH_WAKE_WEBHOOK_URL || '').trim();
  if (wakeWebhook && tokensRes.rows.length > 0) {
    try {
      await fetch(wakeWebhook, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({
          event: 'incoming_sip_call',
          sip_domain: sipDomain,
          extension_number: extensionNumber,
          caller_number: callerNumber,
          call_uuid: callUuid,
          devices: tokensRes.rows,
        }),
      });
    } catch (err) {
      console.warn('Push wake webhook warning:', err.message);
    }
  }

  return {
    matched_devices: tokensRes.rows.length,
    platforms: tokensRes.rows.map((r) => r.platform),
    dispatched: tokensRes.rows.length > 0,
  };
}

module.exports = {
  registerDeviceToken,
  dispatchExtensionWake,
};
