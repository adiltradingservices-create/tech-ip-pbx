const crypto = require('crypto');

function requireHookSecretOrAuth(req, res, next) {
  const expected = (process.env.TECHSKOOK_HOOK_SECRET || '').trim();
  const provided = String(req.headers['x-techskoop-hook-secret'] || '').trim();

  if (expected && provided) {
    const a = Buffer.from(expected);
    const b = Buffer.from(provided);
    if (a.length === b.length && crypto.timingSafeEqual(a, b)) return next();
    return res.status(401).json({ message: 'Invalid hook secret.' });
  }

  if (req.user && ['super_admin', 'tenant_admin', 'reseller'].includes(req.role)) {
    return next();
  }

  if (process.env.ALLOW_UNSIGNED_TECHSKOOK_HOOKS === 'true') {
    return next();
  }

  return res.status(401).json({ message: 'Webhook authentication required.' });
}

module.exports = { requireHookSecretOrAuth };
