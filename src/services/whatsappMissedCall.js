const pool = require('../db');
const { sendWhatsAppMessage } = require('../routes/whatsappWebhook');

const MISSED_CAUSES = new Set(['NO_ANSWER', 'USER_BUSY', 'ORIGINATOR_CANCEL', 'NO_USER_RESPONSE']);

async function wasRecentlyTexted(tenantId, callerNumber, cooldownMinutes = 15) {
  const { rows } = await pool.query(
    `SELECT 1
       FROM whatsapp_missed_call_logs
      WHERE tenant_code = $1
        AND caller_number = $2
        AND status = 'sent'
        AND created_at >= NOW() - ($3 || ' minutes')::interval
      LIMIT 1`,
    [String(tenantId), String(callerNumber), String(cooldownMinutes)]
  );
  return rows.length > 0;
}

async function logMissedCallAttempt(tenantCode, callerNumber, status, payloadObj) {
  try {
    await pool.query(
      `INSERT INTO whatsapp_missed_call_logs (tenant_code, caller_number, status, waha_response)
       VALUES ($1, $2, $3, $4)`,
      [String(tenantCode), String(callerNumber), String(status), JSON.stringify(payloadObj || {})]
    );
  } catch (err) {
    console.error('[whatsappMissedCall] Failed to write whatsapp_missed_call_logs:', err.message);
  }
}

async function handleMissedCallAutoTextBack({
  tenantId,
  extensionNumber,
  callerNumber,
  hangupCause,
  cooldownMinutes = 15,
}) {
  if (!tenantId || !callerNumber) {
    return { sent: false, reason: 'missing_tenant_or_caller' };
  }

  const normalizedCause = String(hangupCause || '').toUpperCase();
  if (!MISSED_CAUSES.has(normalizedCause)) {
    return { sent: false, reason: 'cause_ignored', hangupCause: normalizedCause };
  }

  const cleanTenantId = String(tenantId).trim();
  const cleanCaller = String(callerNumber).trim();

  if (extensionNumber) {
    const extRes = await pool.query(
      `SELECT allow_whatsapp_inbox
         FROM pbx_extensions
        WHERE UPPER(tenant_code) = UPPER($1)
          AND extension_number = $2
          AND LOWER(COALESCE(status, 'active')) = 'active'
        LIMIT 1`,
      [cleanTenantId, String(extensionNumber).trim()]
    );
    if (extRes.rows.length && !extRes.rows[0].allow_whatsapp_inbox) {
      return { sent: false, reason: 'extension_whatsapp_disabled' };
    }
  }

  const cfgRes = await pool.query(
    `SELECT phone_number_id, missed_call_template
       FROM whatsapp_configs
      WHERE scope = 'tenant'
        AND tenant_id = $1
        AND is_active = TRUE
        AND auto_missed_call_text_back = TRUE
      LIMIT 1`,
    [cleanTenantId]
  );

  if (!cfgRes.rows.length || !cfgRes.rows[0].missed_call_template) {
    return { sent: false, reason: 'no_active_tenant_config' };
  }

  const recent = await wasRecentlyTexted(cleanTenantId, cleanCaller, cooldownMinutes);
  if (recent) {
    await logMissedCallAttempt(cleanTenantId, cleanCaller, 'skipped_cooldown', {
      reason: 'cooldown_active',
      cooldown_minutes: cooldownMinutes,
      hangup_cause: normalizedCause,
      extension_number: extensionNumber || null,
    });
    return { sent: false, reason: 'cooldown_active' };
  }

  const body = cfgRes.rows[0].missed_call_template
    .replace(/\{\{caller\}\}/g, cleanCaller)
    .replace(/\{\{extension\}\}/g, String(extensionNumber || ''));

  try {
    const result = await sendWhatsAppMessage({
      phoneNumberId: cfgRes.rows[0].phone_number_id,
      to: cleanCaller,
      text: body,
    });

    await logMissedCallAttempt(cleanTenantId, cleanCaller, 'sent', result);
    return { sent: true, ...result };
  } catch (err) {
    await logMissedCallAttempt(cleanTenantId, cleanCaller, 'failed', { error: err.message });
    throw err;
  }
}

module.exports = { handleMissedCallAutoTextBack, wasRecentlyTexted };
