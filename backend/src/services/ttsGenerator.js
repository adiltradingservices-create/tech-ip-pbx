const { execFile } = require('child_process');
const { promisify } = require('util');
const fs = require('fs');
const path = require('path');
const crypto = require('crypto');
const { getPbxConfig } = require('../config/pbxEnv');

const execFileAsync = promisify(execFile);

function sanitizeDomain(domain) {
  return String(domain || 'pbx.techskoop.my')
    .trim()
    .toLowerCase()
    .replace(/[^a-z0-9.-]/g, '') || 'pbx.techskoop.my';
}

function sanitizeWavName(fileName) {
  const base = String(fileName || 'greeting')
    .trim()
    .toLowerCase()
    .replace(/\.wav$/i, '')
    .replace(/[^a-z0-9_-]/g, '_')
    .replace(/_+/g, '_')
    .slice(0, 64) || 'greeting';
  return `${base}.wav`;
}

async function synthesizeCloudTts(text, tmpWav, voice) {
  const apiKey = (process.env.OPENAI_API_KEY || '').trim();
  if (!apiKey || process.env.TTS_PROVIDER === 'local') return false;

  const res = await fetch('https://api.openai.com/v1/audio/speech', {
    method: 'POST',
    headers: {
      Authorization: `Bearer ${apiKey}`,
      'Content-Type': 'application/json',
    },
    body: JSON.stringify({
      model: process.env.OPENAI_TTS_MODEL || 'gpt-4o-mini-tts',
      voice: voice || process.env.OPENAI_TTS_VOICE || 'nova',
      input: text,
      response_format: 'wav',
    }),
  });

  if (!res.ok) {
    throw new Error(`Cloud TTS HTTP ${res.status}`);
  }
  const buf = Buffer.from(await res.arrayBuffer());
  fs.writeFileSync(tmpWav, buf);
  return true;
}

async function generatePromptWav({ sipDomain, fileName, text, voice = 'en-us' }) {
  const cleanText = String(text || '').trim();
  if (!cleanText) {
    throw new Error('TTS text is required.');
  }

  const cfg = getPbxConfig();
  const safeDomain = sanitizeDomain(sipDomain);
  const safeFile = sanitizeWavName(fileName);
  const domainDir = path.join(cfg.recordingsDir, safeDomain);
  const finalPath = path.join(domainDir, safeFile);
  const tmpRaw = path.join('/tmp', `tsk_tts_${crypto.randomBytes(6).toString('hex')}.wav`);

  fs.mkdirSync(domainDir, { recursive: true });

  let engine = 'espeak-ng';
  try {
    let usedCloud = false;
    try {
      usedCloud = await synthesizeCloudTts(cleanText, tmpRaw, voice);
      if (usedCloud) engine = 'cloud-neural';
    } catch (cloudErr) {
      console.warn('Cloud TTS fallback to espeak-ng:', cloudErr.message);
    }

    if (!usedCloud) {
      await execFileAsync(
        'espeak-ng',
        ['-v', voice || 'en-us', '-s', '145', '-p', '48', '-w', tmpRaw, cleanText],
        { timeout: 15000 }
      );
    }

    await execFileAsync(
      'ffmpeg',
      ['-y', '-i', tmpRaw, '-ar', '8000', '-ac', '1', '-c:a', 'pcm_s16le', finalPath],
      { timeout: 15000 }
    );

    try {
      fs.chownSync(domainDir, 33, 33);
      fs.chownSync(finalPath, 33, 33);
      fs.chmodSync(finalPath, 0o644);
    } catch (_) {}

    return {
      ok: true,
      engine,
      sip_domain: safeDomain,
      file_name: safeFile,
      full_path: finalPath,
      relative_path: `${safeDomain}/${safeFile}`,
    };
  } finally {
    if (fs.existsSync(tmpRaw)) {
      fs.unlinkSync(tmpRaw);
    }
  }
}

module.exports = { generatePromptWav };
