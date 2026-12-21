const net = require('net');
const { EventEmitter } = require('events');
const { getPbxConfig } = require('../config/pbxEnv');

const WATCHED_EVENTS = [
  'CHANNEL_CREATE',
  'CHANNEL_ANSWER',
  'CHANNEL_HANGUP_COMPLETE',
  'CUSTOM sofia::register',
  'CUSTOM sofia::unregister',
  'HEARTBEAT',
];

class FsEslStream extends EventEmitter {
  constructor() {
    super();
    this.socket = null;
    this.buffer = '';
    this.connected = false;
    this.reconnectTimer = null;
    this.backoffMs = 2000;
    this.stopped = false;
  }

  start() {
    if (this.stopped || this.socket) return;
    const cfg = getPbxConfig();
    const sock = net.createConnection({ host: cfg.eslHost, port: cfg.eslPort });
    this.socket = sock;
    sock.setTimeout(30000);

    sock.on('connect', () => {
      this.connected = false;
      this.backoffMs = 2000;
    });

    sock.on('data', (chunk) => {
      this.buffer += chunk.toString('utf8');
      this._drainFrames(cfg.eslPassword);
    });

    sock.on('timeout', () => {
      this.emit('status', { connected: this.connected, reason: 'timeout' });
    });

    sock.on('error', (err) => {
      this.emit('status', { connected: false, reason: err.message });
    });

    sock.on('close', () => {
      this.connected = false;
      this.socket = null;
      this.buffer = '';
      this.emit('status', { connected: false, reason: 'closed' });
      if (!this.stopped) {
        this.reconnectTimer = setTimeout(() => this.start(), this.backoffMs);
        this.backoffMs = Math.min(this.backoffMs * 2, 30000);
      }
    });
  }

  _drainFrames(password) {
    while (true) {
      const sepIdx = this.buffer.indexOf('\n\n');
      if (sepIdx === -1) break;
      const rawHeaders = this.buffer.slice(0, sepIdx);
      this.buffer = this.buffer.slice(sepIdx + 2);

      const headers = {};
      for (const line of rawHeaders.split('\n')) {
        const idx = line.indexOf(':');
        if (idx > 0) {
          headers[line.slice(0, idx).trim().toLowerCase()] = decodeURIComponent(line.slice(idx + 1).trim());
        }
      }

      const contentLen = Number(headers['content-length'] || 0);
      if (contentLen > 0) {
        if (this.buffer.length < contentLen) {
          this.buffer = `${rawHeaders}\n\n${this.buffer}`;
          break;
        }
        this.buffer = this.buffer.slice(contentLen);
      }

      if (headers['content-type'] === 'auth/request' && this.socket) {
        this.socket.write(`auth ${password}\n\n`);
      } else if (headers['reply-text'] === '+OK accepted' && !this.connected) {
        this.connected = true;
        this.emit('status', { connected: true, reason: 'authenticated' });
        this.socket.write(`event plain ${WATCHED_EVENTS.join(' ')}\n\n`);
      } else if (headers['event-name']) {
        this.emit('esl_event', {
          event_name: headers['event-name'],
          unique_id: headers['unique-id'] || null,
          domain: (headers['variable_domain_name'] || headers['sip-auth-realm'] || headers['realm'] || '').toLowerCase(),
          caller: headers['caller-caller-id-number'] || headers['from-user'] || null,
          callee: headers['caller-destination-number'] || headers['to-user'] || null,
          timestamp: new Date().toISOString(),
        });
      }
    }
  }

  stop() {
    this.stopped = true;
    if (this.reconnectTimer) clearTimeout(this.reconnectTimer);
    if (this.socket) this.socket.destroy();
    this.socket = null;
  }
}

const fsEslStream = new FsEslStream();
module.exports = { fsEslStream };
