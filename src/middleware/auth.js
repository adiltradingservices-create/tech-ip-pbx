const jwt = require('jsonwebtoken');

function normalizeRole(rawRole) {
  const r = String(rawRole || '').trim().toLowerCase();
  if (r === 'super_admin') return 'super_admin';
  if (r === 'extension_user' || r === 'agent' || r === 'user') return 'extension_user';
  return 'tenant_admin';
}

function requireAuth(req, res, next) {
  const authHeader = req.headers.authorization || '';
  const token = authHeader.startsWith('Bearer ') ? authHeader.slice(7) : null;

  if (!token) {
    return res.status(401).json({ message: 'Missing authorization token.' });
  }

  try {
    const decoded = jwt.verify(token, process.env.JWT_SECRET);
    const role = normalizeRole(decoded.role);
    const jwtTenant = String(decoded.tenant_code || 'techskoop_master').trim();

    req.user = { ...decoded, role };
    req.role = role;
    // Only super_admin may override tenant scope via header; tenant_admin & extension_user are strictly locked.
    req.tenantCode = (role === 'super_admin' && req.headers['x-tenant-id'])
      ? String(req.headers['x-tenant-id']).trim()
      : jwtTenant;
    req.tenantId = req.tenantCode;
    req.sipDomain = decoded.sip_domain ? String(decoded.sip_domain).trim() : null;
    req.extensionNumber = decoded.extension_number ? String(decoded.extension_number).trim() : null;

    return next();
  } catch (err) {
    return res.status(401).json({ message: 'Invalid or expired session token.' });
  }
}

function requireRole(...allowedRoles) {
  return (req, res, next) => {
    if (!req.user) {
      return res.status(401).json({ message: 'Authentication required.' });
    }
    if (!allowedRoles.includes(req.role)) {
      return res.status(403).json({
        message: `Access denied for role '${req.role}'. Required: ${allowedRoles.join(' or ')}.`,
      });
    }
    return next();
  };
}

module.exports = { requireAuth, requireRole, normalizeRole };