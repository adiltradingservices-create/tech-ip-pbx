const fs = require('fs');
const dotenv = require('dotenv');

const CENTRAL_ENV_PATH = '/etc/techskoop/pbx.env';
if (fs.existsSync(CENTRAL_ENV_PATH)) {
  dotenv.config({ path: CENTRAL_ENV_PATH, override: false });
}

function getPbxConfig() {
  return {
    publicIpv4: (process.env.PUBLIC_IPV4 || process.env.FUSIONPBX_VPS_IP || '217.15.162.79').trim(),
    marketingDomain: (process.env.MARKETING_DOMAIN || 'techskoop.my').trim(),
    portalDomain: (process.env.PORTAL_DOMAIN || 'app.techskoop.my').trim(),
    apiDomain: (process.env.API_DOMAIN || 'api.techskoop.my').trim(),
    pbxDomain: (process.env.PBX_DOMAIN || 'pbx.techskoop.my').trim(),
    wssUrl: (process.env.WSS_URL || 'wss://pbx.techskoop.my:7443').trim(),
    stunUrl: (process.env.STUN_URL || 'stun:pbx.techskoop.my:3478').trim(),
    turnUrl: (process.env.TURN_URL || 'turn:pbx.techskoop.my:3478').trim(),
    turnsUrl: (process.env.TURNS_URL || 'turns:pbx.techskoop.my:5349').trim(),
    turnSecret: (process.env.TURN_SECRET || '').trim(),
    eslHost: (process.env.FS_ESL_HOST || '127.0.0.1').trim(),
    eslPort: Number(process.env.FS_ESL_PORT) || 8021,
    eslPassword: (process.env.FS_ESL_PASSWORD || 'ClueCon').trim(),
    fsContainer: (process.env.FS_CONTAINER_NAME || 'fusionpbx-freeswitch').trim(),
    recordingsDir: (process.env.FS_RECORDINGS_DIR || '/var/lib/freeswitch/recordings').trim(),
    cacheDir: (process.env.FS_CACHE_DIR || '/var/cache/fusionpbx').trim(),
  };
}

module.exports = { getPbxConfig };
