const express = require('express');
const db = require('../db');
const { requireAuth, requireRole } = require('../middleware/auth');
const { fsEslStream } = require('../services/fsEslStream');

const router = express.Router();
fsEslStream.start();

async function resolveAllowedDomain(req) {
  if (req.role === 'super_admin') return null;
  if (!req.tenantCode || req.tenantCode === 'techskoop_master') return null;
  const { rows } = await db.query(
    'SELECT sip_domain FROM tenants WHERE code = $1 LIMIT 1',
    [req.tenantCode]
  );
  return String(rows[0]?.sip_domain || '').toLowerCase() || null;
}

router.get('/stream', requireAuth, requireRole('super_admin', 'tenant_admin'), async (req, res) => {
  const scopedDomain = await resolveAllowedDomain(req);

  res.setHeader('Content-Type', 'text/event-stream');
  res.setHeader('Cache-Control', 'no-cache, no-transform');
  res.setHeader('Connection', 'keep-alive');
  res.flushHeaders?.();

  const send = (event, data) => {
    res.write(`event: ${event}\ndata: ${JSON.stringify(data)}\n\n`);
  };

  send('hello', {
    connected: fsEslStream.connected,
    scope: scopedDomain || 'all_domains',
    timestamp: new Date().toISOString(),
  });

  const onStatus = (status) => send('esl_status', status);
  const onEvent = (evt) => {
    if (scopedDomain && evt.domain && evt.domain !== scopedDomain) return;
    send('pbx_event', evt);
  };

  fsEslStream.on('status', onStatus);
  fsEslStream.on('esl_event', onEvent);

  const heartbeat = setInterval(() => {
    send('heartbeat', { connected: fsEslStream.connected, timestamp: new Date().toISOString() });
  }, 25000);

  req.on('close', () => {
    clearInterval(heartbeat);
    fsEslStream.off('status', onStatus);
    fsEslStream.off('esl_event', onEvent);
    res.end();
  });
});

module.exports = router;
