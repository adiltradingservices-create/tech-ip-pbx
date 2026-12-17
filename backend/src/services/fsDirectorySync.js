const fs = require('fs/promises');
const path = require('path');
const { execFile } = require('child_process');
const { promisify } = require('util');
const { Pool } = require('pg');

const execFileAsync = promisify(execFile);
const FS_DIR_FILE = '/etc/freeswitch/directory/techskoop_domains.xml';
const UNIFIED_DOMAIN = (process.env.UNIFIED_SIP_DOMAIN || 'pbx.techskoop.my').trim();

let syncPool = null;

function getSyncPool() {
  if (!syncPool) {
    const connStr = process.env.FUSIONPBX_DB_URL || 'postgres://postgres:postgres@localhost:5432/fusionpbx';
    syncPool = new Pool({
      connectionString: connStr,
      connectionTimeoutMillis: 5000,
      idleTimeoutMillis: 15000,
      ssl: process.env.FUSIONPBX_SSL === 'true' ? { rejectUnauthorized: false } : false,
    });
  }
  return syncPool;
}

function escapeXml(val) {
  return String(val ?? '')
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;')
    .replace(/'/g, '&apos;');
}

function renderDomainXml(domainName, userContext, extensions) {
  const usersXml = extensions.map((e) => {
    const ext = escapeXml(e.extension);
    const pass = escapeXml(e.password);
    const ctx = escapeXml(userContext || e.user_context || domainName);
    const cidName = escapeXml(e.effective_caller_id_name || e.extension);
    const cidNum = escapeXml(e.outbound_caller_id_number || e.extension);
    return [
      "          <user id=\"" + ext + "\">",
      "            <params>",
      "              <param name=\"password\" value=\"" + pass + "\"/>",
      "              <param name=\"vm-password\" value=\"" + ext + "\"/>",
      "            </params>",
      "            <variables>",
      "              <variable name=\"user_context\" value=\"" + ctx + "\"/>",
      "              <variable name=\"effective_caller_id_name\" value=\"" + cidName + "\"/>",
      "              <variable name=\"effective_caller_id_number\" value=\"" + cidNum + "\"/>",
      "            </variables>",
      "          </user>",
    ].join("\n");
  }).join("\n");

  return [
    "  <domain name=\"" + escapeXml(domainName) + "\">",
    "    <params>",
    "      <param name=\"dial-string\" value=\"{presence_id=${dialed_user}@${dialed_domain}}${sofia_contact(${dialed_user}@${dialed_domain})}\"/>",
    "    </params>",
    "    <variables>",
    "      <variable name=\"user_context\" value=\"" + escapeXml(userContext || domainName) + "\"/>",
    "    </variables>",
    "    <groups>",
    "      <group name=\"default\">",
    "        <users>",
    usersXml,
    "        </users>",
    "      </group>",
    "    </groups>",
    "  </domain>",
  ].join("\n");
}

async function syncFreeSwitchDirectory() {
  const pool = getSyncPool();
  const domainsRes = await pool.query(`SELECT domain_uuid, domain_name FROM v_domains WHERE COALESCE(domain_enabled, true) = true ORDER BY insert_date ASC`);
  const extsRes = await pool.query(`SELECT domain_uuid, extension, password, effective_caller_id_name, outbound_caller_id_number, user_context FROM v_extensions WHERE COALESCE(enabled, true) = true ORDER BY extension ASC`);

  const extsByDomain = new Map();
  for (const row of extsRes.rows) {
    const key = String(row.domain_uuid);
    if (!extsByDomain.has(key)) extsByDomain.set(key, []);
    extsByDomain.get(key).push(row);
  }

  const domainBlocks = [];
  let unifiedSourceDomain = null;
  for (const d of domainsRes.rows) {
    const dExts = extsByDomain.get(String(d.domain_uuid)) || [];
    if (dExts.length > 0) {
      domainBlocks.push(renderDomainXml(d.domain_name, d.domain_name, dExts));
      if (!unifiedSourceDomain && d.domain_name !== "217.15.162.79") {
        unifiedSourceDomain = d;
      }
    }
  }

  if (unifiedSourceDomain) {
    const uExts = extsByDomain.get(String(unifiedSourceDomain.domain_uuid)) || [];
    if (uExts.length > 0 && unifiedSourceDomain.domain_name !== UNIFIED_DOMAIN) {
      domainBlocks.push(renderDomainXml(UNIFIED_DOMAIN, unifiedSourceDomain.domain_name, uExts));
    }
  }

  const fullXml = ["<include>", ...domainBlocks, "</include>", ""].join("\n");
  const tmpFile = FS_DIR_FILE + ".tmp";
  await fs.mkdir(path.dirname(FS_DIR_FILE), { recursive: true });
  await fs.writeFile(tmpFile, fullXml, "utf8");
  await fs.rename(tmpFile, FS_DIR_FILE);

  try {
    await execFileAsync("bash", ["-c", "chown www-data:www-data /etc/freeswitch/directory/techskoop_domains.xml && (fs_cli -x \"reloadxml\" 2>/dev/null || freeswitch -rx \"reloadxml\" 2>/dev/null || systemctl reload freeswitch 2>/dev/null || true)"], { timeout: 10000 });
  } catch (err) {
    console.warn("fsDirectorySync reloadxml warning:", err.message);
  }

  return { file: FS_DIR_FILE, domains_written: domainBlocks.length, extensions_synced: extsRes.rows.length };
}

module.exports = { syncFreeSwitchDirectory };