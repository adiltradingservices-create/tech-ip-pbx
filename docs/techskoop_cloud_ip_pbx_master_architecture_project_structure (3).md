# TECHSKOOP CLOUD IP PBX — MASTER ARCHITECTURE, PROJECT STRUCTURE & EXECUTION PLAN

**Version:** 3.3c (Unified Infrastructure + Enterprise Client, Real-Time XML Directory Sync, Lock-Screen Alerting, Magic QR Generator/Scanner/PNG Export, Push Registration, Lifecycle Resume Reconnect & `*9196` Self-Test)  
**Target Server:** `vmi3793718` (`217.15.162.79`)  
**Client Workspace:** `C:\Projects\techskoop_cloud_pbx` (Android, iOS, Windows Desktop, Web)  
**GitHub Repository:** `https://github.com/adiltradingservices-create/tech-ip-pbx.git` (`main` branch — `frontend/` & `backend/`)  
**Core Stack:** Flutter (`sip_ua`, `flutter_webrtc`, `flutter_local_notifications`, `audioplayers`, `shared_preferences`, `qr_flutter`, `mobile_scanner`, `web`), Node.js (`techskoop-api`), FusionPBX / FreeSWITCH (`wss://pbx.techskoop.my:7443`), Coturn (STUN/TURN), WhatsApp Business Cloud / WAHA

---

## 1. MANDATORY SERVER SAFETY & EXECUTION GUARDRAILS

To prevent any service interruption or server crash, **every server command and deployment script MUST obey these five rules**:

1. **Protected Production Services (DO NOT TOUCH OR RESTART UNLESS EXPLICITLY SCOPED):**
   * `waha` (`127.0.0.1:3005`, webhook pointing to `mbpj` on `http://172.17.0.1:3000/api/waha/webhook` — keep container config untouched; use `techskoop-api` for outbound replies).
   * `mbpj` / `mbpj-api` (Port `8082` industrial telemetry service, `mbpj-cloud-monitor`, `mbpj-cloud-archive` — strictly untouched across all PBX operations).
   * `techskoop-api` (`techskoop-api.service` on port `4000` Node.js backend — only restart after `node -c` / `node --check` passes).
   * `techskoop_db` & `fusionpbx` PostgreSQL databases (always back up before migrations; never drop databases or truncate core FusionPBX tables).
   * `fusionpbx-freeswitch` & `fusionpbx-php` (reload XML/modules via `fs_cli` instead of full container recreation whenever possible).
2. **Full-Path Commands Only:**
   * Never rely on relative paths (`./`) or assumed working directories. Every server file read, write, backup, or Docker command must use explicit full paths (e.g., `/opt/fusionpbx-docker/...`, `/opt/techskoop-api/...`, `/var/www/techskoop/...`).
   * Prefix bash scripts containing `!` with `set +H` to disable history expansion.
3. **Backup-Before-Modify & Pre-Reload Validation:**
   * Always copy existing configuration files into `/root/backups/YYYY-MM-DD/` before modifying them, and remove temporary `.bak` artifacts after verification.
   * Always run `nginx -t` before `systemctl reload nginx` (and verify `www-data:www-data` `755`/`644` permissions on `/var/www/techskoop`).
   * Always run `node -c` / `node --check` and verify `/v1/health` after updating `techskoop-api`.
4. **No Destructive Global Commands:**
   * Strictly forbidden: `rm -rf` on shared directories, `docker system prune -a`, `iptables -F`, `ufw reset`, or global `chmod 777`.
5. **Single-Phase Execution:**
   * Execute one logical step at a time, verify output, and confirm service health before moving to the next step.

---

## 2. END-TO-END SYSTEM TOPOLOGY

```
+-----------------------------------------------------------------------------------+
|                        TECHSKOOP CLOUD PBX CLIENT (FLUTTER)                       |
|  [Magic QR/Auth]  [SIP/WebRTC Engine]  [HD Video & Screen]  [WA & AI Inbox]       |
+------------+--------------------+--------------------+-------------------+--------+
             | HTTPS/REST (/v1/)  | SIP over WSS       | SRTP / ICE        | WSS/HTTPS
             v                    v                    v                   v
+------------------------+  +---------------------------+  +------------------------+
|     techskoop-api      |  |  FusionPBX / FreeSWITCH   |  |     Coturn Server      |
|  - /v1/health & /v1/*  |  |  - SIP Registrar / Proxy  |  |  - STUN / TURN Relay   |
|  - /v1/bootstrap       |  |  - fsDirectorySync XML    |  |  - NAT / 4G-5G Media   |
|  - /v1/push/register   |  |  - VP8 / H.264 Video MCU  |  +------------------------+
|  - Tenant Provisioning |  |  - SIP TLS Trunking (5061)|
|  - Extension & BLF API |  +-------------+-------------+
|  - AI PBX, TTS & STT   |                | SIP TLS (`wa.meta.vc:5061`)
|  - Tenant Export/Import|                v
+------------+-----------+  +---------------------------+  +------------------------+
             |              |  WhatsApp Business Cloud  |  | Object Storage (S3/B2) |
             +------------->|  - Customer VoIP Calls    |  | - Call Recordings      |
               Graph API    |  - Chat & Screen-Pop      |  | - IVR Prompts & Export |
               / WAHA       +---------------------------+  +------------------------+
```

### Domain & Port Map (`217.15.162.79`)

| Hostname | Target / Port | Purpose | Status |
| :--- | :--- | :--- | :--- |
| `techskoop.my` | External Web Host | Public marketing website & AI lead-capture widget | Active |
| `app.techskoop.my` | Nginx HTTPS (`443`) -> `/var/www/techskoop` (`www-data:www-data`, `755`/`644`, SPA + `/v1/` -> `127.0.0.1:4000/v1/`) | Unified Flutter Web Portal (End-User, Admin, Reseller) & proxied `/v1/` API | **Verified Live** |
| `api.techskoop.my` | Nginx HTTPS (`443`) -> `127.0.0.1:4000` | `techskoop-api` backend, bootstrap config, AI engine, provisioning, push wake | **Verified Live** |
| `pbx.techskoop.my` | Nginx HTTPS (`443`) + SIP (`5060`/`5080`) + WSS (`7443`) | Unified SIP domain (`TSK-PBX`, extensions `101`–`103`), FusionPBX admin UI, WebRTC WSS endpoint | **Verified Live** |

* **External Ports:** `80/tcp`, `443/tcp` (HTTPS), `5060/tcp+udp` (`internal` SIP), `5080/tcp+udp` (`external` SIP), `5061/tcp` (SIP-TLS / WhatsApp Trunk), `7443/tcp` (WebRTC WSS), `3478/tcp+udp` & `5349/tcp+udp` (Coturn STUN/TURN), `16384-32768/udp` (RTP audio/video media).
* **Localhost Only (`127.0.0.1`):** `8021/tcp` (FreeSWITCH ESL), `5432/tcp` (PostgreSQL), `4000/tcp` (`techskoop-api`), `3005/tcp` (`waha`).

---

## 3. VERIFIED INFRASTRUCTURE, UPGRADE & ZERO-DOWNTIME MIGRATION ARCHITECTURE

### A. Verified VPS Baseline (`217.15.162.79` / `vmi3793718`)

* **Core Voice & Video Engine:** `fusionpbx-freeswitch` (`safarov/freeswitch`, `network_mode: host`) + `fusionpbx-php`, Fail2Ban `freeswitch` jail, and daily `logrotate`.
* **Real-Time XML Directory Sync (`fsDirectorySync.js`):** `/opt/techskoop-api/src/services/fsDirectorySync.js` writes `/etc/freeswitch/directory/techskoop_domains.xml` (`www-data:www-data`) from PostgreSQL (`fusionpbx` `v_domains` & `v_extensions`), maps `pbx.techskoop.my` (`TSK-PBX` extensions `101`, `102`, `103` with password format `TSk#XXXLive`), triggers `reloadxml`, and hooks into `provisioner.js`.
* **REST API & Local `fs_cli` Execution:** `techskoop-api.service` runs as `root` on `http://localhost:4000/v1` (`/opt/techskoop-api/src/server.js`), with `isLocal` in `/opt/techskoop-api/src/services/fusionpbx_bridge.js` treating `127.0.0.1`, `localhost`, and `217.15.162.79` as local so `fs_cli` runs directly via `bash -c` without SSH key errors.
* **Push Wake & Device Registry (`saasHooks.js` + `pushWake.js`):** `/v1/push/register` stores persistent `device_id`, `platform` (`android`, `ios`, `windows`, `web`), `push_token`, and `voip_token` in `techskoop_db.device_push_tokens`, while `/v1/push/wake` dispatches incoming call wake notifications (`PUSH_WAKE_WEBHOOK_URL` / FCM/APNs bridge).
* **Web Static Permissions (`/var/www/techskoop`):** Owned by `www-data:www-data` with `755` directory and `644` file permissions so Nginx serves Flutter Web assets cleanly (`mbpj` untouched).
* **Audio & TTS Runtime:** `espeak-ng`, `ffmpeg`, and `sox` generating `8000 Hz` 16-bit mono PCM `.wav` prompts in `/var/lib/freeswitch/recordings/<sip_domain>/`.
* **Centralized Configuration & Recovery:** `/etc/techskoop/pbx.env` (`0600`), `/usr/local/sbin/techskoop-pbx-backup.sh`, `/usr/local/sbin/techskoop-pbx-reip.sh`, and `/root/backups/YYYY-MM-DD/`.

### B. Indirection Layers for Effortless Upgrades & Server Migrations

1. **Dynamic Bootstrap Indirection (`GET /v1/bootstrap` & `ApiConfig.baseUrl`):**
   * `ApiConfig.baseUrl` defaults to `https://app.techskoop.my/v1` (overridable via `--dart-define=API_BASE_URL=...`), and clients resolve assigned `wss_url`, `sip_domain`, `ice_servers`, `latest_app_version`, `force_update`, and `enabled_modules` (`video`, `whatsapp`, `ai_voicemail`).
   * **Migration Benefit:** Moving `pbx.techskoop.my` to a new VPS IP or splitting tenants across multiple media nodes (`pbx2.techskoop.my`) requires zero app store updates or customer re-logins.
2. **Wave-by-Wave Tenant-to-Node Routing (`pbx_nodes`):**
   * Each tenant in `techskoop_db` binds to a `pbx_node_id` (`NODE-01`, `NODE-02`, etc.). High-volume enterprise tenants can be migrated individually onto dedicated FreeSWITCH nodes by updating one database row and DNS record.
3. **One-Command Tenant Portability Bundle (`Export / Import`):**
   * `POST /v1/admin/tenants/:code/export` and `POST /v1/admin/tenants/import` package a tenant's `techskoop_db` records, FusionPBX extensions, ring groups, IVR menus, dialplans, and `.wav` prompts into a portable signed JSON + ZIP bundle for instant backup, cloning, or cross-server migration.
4. **Externalized Object Storage for Media & Recordings:**
   * Offload historical call recordings (`record_session`) and custom IVR audio to S3-compatible object storage (e.g., Backblaze B2 / Cloudflare R2 / MinIO) so VPS upgrades require migrating only PostgreSQL databases (`techskoop_db` + `fusionpbx`) without multi-gigabyte file transfers.
5. **Additive API Versioning & Feature Flags:**
   * Keep `/v1/*` backward-compatible via additive nullable fields while gating new capabilities (HD Video, WhatsApp Calling, AI Voicemail) per tenant via server-side feature flags and soft in-app update banners.

### C. Database Separation (`techskoop_db` vs `fusionpbx`)

* **`techskoop_db` (SaaS Control Plane — 10 Active Tables):** `pbx_nodes`, `resellers`, `tenants` (`code`, `company_name`, `contact_email`, `sip_domain`, `status`, `extension_count`, `fusionpbx_domain_uuid`), `users`, `pbx_extensions` (`tenant_code`, `tenant_name`, `sip_domain`, `extension_number`, `display_name`, `sip_password`, `outbound_caller_id`, `registration_status`, `webrtc_enabled`, `transport`), `tickets`, `ai_onboarding_sessions`, `device_push_tokens`, `subscriptions`, `pbx_call_dispositions`.
* **`fusionpbx` (Telephony Engine):** `v_domains`, `v_extensions` (`extension_uuid`, `domain_uuid`, `extension`, `password`, `effective_caller_id_name`, `outbound_caller_id_number`, `user_context`, `enabled`), `v_ring_groups`, `v_ring_group_destinations`, `v_ivr_menus`, `v_ivr_menu_options`, `v_dialplans`, `v_xml_cdr`.

---

## 4. CORPORATE & CUSTOMER-FRIENDLY APPLICATION FEATURES

### A. Effortless Customer Onboarding & Self-Service

| Feature | Technical Implementation | Customer Benefit | Status |
| :--- | :--- | :--- | :--- |
| **Magic QR Generator, PNG Export & Mobile Scanner** | `QrImageView` + `QrPainter` (`techskoop_pbx_ext_<ext>_qr.png` export via `web_qr_export_stub.dart` / `web_qr_export_web.dart`) in `DashboardShell`, `MobileScanner` camera scanner (`android.permission.CAMERA`) + paste-token fallback in `LoginScreen`. | Admins generate, copy, or download a labeled QR card for any extension; mobile staff scan one QR code to bind extension, WSS, TURN, and branding automatically. | **DONE** |
| **1-Tap Network & Echo Self-Test (`*9196`)** | `_showNetworkSelfTestDialog()` in `SoftphoneScreen` probing `/v1/bootstrap` RTT latency, SIP/WSS registration state, STUN/TURN ICE availability, MOS quality score, and 1-tap `*9196` loopback dial. | Displays a plain-English **MOS Call Quality Score (1.0–5.0)** and lets staff test mic, speaker, and RTP audio in one tap. | **DONE** |
| **Multi-Device Simultaneous Ring** | FreeSWITCH `enterprise` / simultaneous ring across desktop + mobile registrations (`max-registrations=4`). | Desk app and mobile phone ring together; whichever device answers first takes the call seamlessly. | **ACTIVE** |
| **Visual Call Park & Pickup** | FreeSWITCH `valet_park` slots (`*5901`–`*5904`) surfaced in `SoftphoneScreen`. | Place a caller in a parking slot and let any colleague pick it up in 1 tap—no star codes to memorize. | **DONE** |
| **Follow-Me & Day/Night Switch** | `techskoop-api` toggles FusionPBX `call_flows` and `follow_me` flags via ESL/DB. | Managers switch the office between *Open Hours* and *Holiday / After Hours* with one toggle in the app. | **PLANNED** |
| **Desktop Click-to-Call Handler** | Windows `tel:` and `sip:` URI protocol registration + Chrome/Edge click-to-dial. | Clicking any phone number in CRM, ERP, email, or browser launches the dialer pre-filled. | **PLANNED** |

### B. Enterprise Voice, AI Voicemail & Call Control

| Feature | Technical Implementation | User Experience | Status |
| :--- | :--- | :--- | :--- |
| **Idempotent WSS Registration Guard & Resume Reconnect** | `_activeSessionKey` in `SipWebRtcService` + `WidgetsBindingObserver.didChangeAppLifecycleState` in `DashboardShell`. | Keeps active `REGISTERED` WSS connections open on UI refresh and immediately re-verifies SIP registration when unlocking or resuming the app. | **DONE** |
| **Device Push Token Registration** | `PbxApiService.registerDevicePushToken` posting persistent `device_id` & `platform` to `POST /v1/push/register`. | Registers Android, iOS, Windows, and Web endpoints in `techskoop_db.device_push_tokens` for incoming call wakeups. | **DONE** |
| **Audio Routing & Speakerphone** | `Helper.setSpeakerphoneOn()` on Android/iOS; `enumerateDevices()` selector (`selectAudioOutput`) on Windows/Web. | Toggle earpiece/speaker on mobile or switch USB headset/mic on desktop mid-call. | **DONE** |
| **Blind & Warm/Attended Transfer** | SIP `REFER` (`call.refer(target)`) for blind transfer + consult/warm transfer controls in `SoftphoneScreen`. | Transfer active client calls to another department or extension in 2 taps. | **DONE** |
| **Hold, Mute & DTMF** | `call.hold()`, `call.unhold()`, `call.mute()`, `call.sendDTMF()` (`RFC2833`). | Navigate external bank/telco IVR menus and place callers on FreeSWITCH hold music. | **DONE** |
| **Live BLF & Directory** | `techskoop-api` directory + Team BLF pane in `SoftphoneScreen` with 1-tap call & blind transfer. | See colleagues and transfer active calls directly from the team directory. | **DONE** |
| **AI Voicemail Inbox & Audio Player** | `/v1/voicemails` & `/v1/voicemails/:id/audio` surfaced in `VoicemailInboxView`. | Staff browse, play, and delete voicemails directly inside the softphone console. | **DONE** |
| **Lock-Screen & Background Reliability** | `AndroidManifest.xml` (`POST_NOTIFICATIONS`, `USE_FULL_SCREEN_INTENT`, `WAKE_LOCK`, `VIBRATE`, `showWhenLocked="true"`, `turnScreenOn="true"`), `techskoop_incoming_calls_v3` `Importance.max` channel, `audioplayers` `AudioContext` (`notificationRingtone`/`sonification`), and `defaultTargetPlatform` web safety. | Screen-off / locked incoming calls wake the screen, show the full-screen notification, and play the ringtone reliably. | **DONE** |

### C. Corporate HD Video Calling & Screen Sharing (Phase 4.1)

`sip_ua` + `flutter_webrtc` negotiates SIP `INVITE` sessions carrying both `m=audio` (Opus/PCMU) and `m=video` (VP8/H.264) SDP offers:

1. **Direct Video Calls & Mid-Call Audio-to-Video Escalation:**
   * Support both direct video calls (`voiceOnly: false`) and seamless mid-call escalation from voice (`voiceOnly: true`) by adding a `720p@30fps` camera `MediaStreamTrack` and triggering SIP SDP renegotiation.
2. **Picture-in-Picture (PiP) & Camera Controls:**
   * Dual `RTCVideoRenderer` views (`_localRenderer` mirrored front camera + `_remoteRenderer` full-screen), camera switch (`Helper.switchCamera`), camera mute (`videoTrack.enabled = false`), and floating PiP while checking CRM/Directory.
3. **Desktop & Mobile Screen Sharing:**
   * `navigator.mediaDevices.getDisplayMedia({'video': true})` on Windows/Web (and Android MediaProjection foreground service) for live support, quotations, and screen demos.
4. **FreeSWITCH Video MCU / Bridge:**
   * Enable `VP8` and `H.264` in FreeSWITCH `vars.xml` (`global_codec_prefs` and `outbound_codec_prefs`) and route multi-party video rooms (`*3000`) through `mod_conference`.

### D. Corporate WhatsApp Integration (Phase 4.2 — Dual Track)

1. **Track 1 — WhatsApp Business Calling API (Native SIP-TLS Trunk to FreeSWITCH):**
   * Connect Meta's WhatsApp Business Calling SIP-TLS endpoint (`wa.meta.vc:5061`) to FreeSWITCH's `external` TLS profile.
   * Inbound customer WhatsApp calls route through company IVR / Ring Groups (`101`, `102`) with a **"WhatsApp Business Call"** badge; outbound business calls trigger Meta's Call Permission Request template before dialing `sip:+<number>@wa.meta.vc;transport=tls`.
2. **Track 2 — Unified WhatsApp Inbox, CRM Screen-Pop & Post-Call Automation:**
   * **Incoming Call Screen-Pop:** `techskoop-api` matches caller ID against WhatsApp/CRM records so agents see customer name, company, open ticket, and last message before answering (`SoftphoneScreen` CRM lookup already wired).
   * **Post-Call & Missed-Call Automation:** One-tap **"Send WhatsApp Follow-Up"** button after hangup (or automatic missed-call WhatsApp message via Cloud API / `techskoop-api` WAHA bridge).
   * **Embedded Team Inbox:** Unified WhatsApp chat workspace on Windows/Web with 1-tap click-to-call escalation.

### E. Enterprise Governance, DID Management & Compliance (Phase 4.3)

* **Self-Service DID Ordering & Number Porting Tracker:** Tenant admins can search available Malaysian (`+60`) / international DID numbers, assign them to IVRs or extensions, and track number porting status inside the portal.
* **Emergency Location Tagging (e999) & Compliance Retention:** Per-extension physical address metadata for emergency dispatch and configurable retention policies (30/90/365 days) for call recordings with immutable admin `audit_logs`.
* **Strict Role-Based Access Control (RBAC):**
  * `extension_user`: Softphone (Audio/Video/ScreenShare), Call Park/Follow-Me, Company Directory & BLF, Call History & AI Voicemail, WhatsApp Inbox/Follow-up, Magic QR & Network Self-Test.
  * `tenant_admin`: Full `extension_user` suite + Extension CRUD, AI IVR Text-to-Speech generator, Day/Night Call Flows, DID assignment, Company CDRs & Recordings, Audit Logs, and Tenant Billing.
  * `reseller`: White-label Partner Portal to provision/suspend client tenants, manage seat quotas, configure custom portal domain/branding, and impersonate sub-tenant support.
  * `super_admin`: Global `pbx_nodes` health, wave tenant migration trigger, master SIP/WhatsApp trunks, reseller management, and AI onboarding logs.

---

## 5. UNIFIED PROJECT STRUCTURE (`C:\Projects\techskoop_cloud_pbx`, GitHub `tech-ip-pbx`, & VPS `/opt/techskoop-api`)

```
C:\Projects\techskoop_cloud_pbx\  (synced to C:\Projects\tech-ip-pbx-git\frontend\)
├── docs\
│   └── techskoop_cloud_ip_pbx_master_architecture_project_structure.md
├── release_bundle\                       # [DONE] Packaged release outputs (gitignored)
│   ├── android\techskoop-cloud-pbx-v3.3c.apk
│   └── windows\techskoop_cloud_pbx.exe + runtime DLLs/data
├── android\
│   └── app\
│       ├── build.gradle.kts              # [DONE] AGP 9.1.0, Kotlin 2.4.0 compilerOptions, compileSdk 36, desugaring
│       └── src\main\
│           ├── AndroidManifest.xml       # [DONE] INTERNET, RECORD_AUDIO, CAMERA, POST_NOTIFICATIONS, USE_FULL_SCREEN_INTENT, WAKE_LOCK, VIBRATE, showWhenLocked, turnScreenOn
│           └── kotlin\my\techskoop\techskoop_cloud_pbx\
│               └── MainActivity.kt       # [DONE]
├── windows\                              # [DONE] Windows Desktop runner
├── web\                                  # [DONE] PWA manifest & WebRTC assets deployed to /var/www/techskoop (https://app.techskoop.my, www-data 755/644)
├── lib\
│   ├── main.dart                         # [DONE] App bootstrap (/v1/bootstrap + /provision/me), auth gate, DashboardShell / LoginScreen routing
│   ├── config\
│   │   └── api_config.dart               # [DONE] BootstrapConfig model + API_BASE_URL (default https://app.techskoop.my/v1)
│   ├── theme\
│   │   └── corporate_theme.dart          # [DONE] Dynamic white-label branding + light/dark themes & responsive layout helpers
│   ├── services\
│   │   ├── pbx_api_service.dart          # [DONE] HTML-guarded _decode, bootstrap, branding, login, /provision/me, webrtc-config, calls, analytics, CRM, voicemails, registerDevicePushToken
│   │   ├── sip_webrtc_service.dart       # [DONE] Web-safe SIPUAHelper/WebRTC, _activeSessionKey guard, Importance.max notification channel, audioplayers ringtone AudioContext, defaultTargetPlatform check, hold, speaker/audio device selector, REFER, DTMF
│   │   ├── web_process_stub.dart         # [DONE] Web stub for dart:io Process/Platform
│   │   ├── web_qr_export_stub.dart       # [DONE] Native IO (Windows/Android) QR PNG saver to Downloads
│   │   └── web_qr_export_web.dart        # [DONE] Wasm-safe package:web Blob download for QR PNG export
│   └── screens\
│       ├── dashboard_shell.dart          # [DONE] Main workspace shell (Softphone, AI Builder, Overview, Wallboard), WidgetsBindingObserver resume reconnect, Magic QR dialog (QrImageView + Download QR PNG + Copy Link)
│       ├── login_screen.dart             # [DONE] Email/password sign-in, MobileScanner QR camera onboarding, Paste Magic Provision Link/Token dialog, AI PBX launch
│       ├── softphone_screen.dart         # [DONE] Dialpad, Team BLF, Call Park, Warm/Blind Transfer, Hold, Speaker/Audio output, CRM lookup, 1-Tap Network & Echo (*9196) Self-Test
│       ├── recents_screen.dart           # [DONE] Call history & disposition log view
│       ├── voicemail_inbox_view.dart     # [DONE] Voicemail list, streaming audio player & delete controls
│       ├── supervisor_wallboard_view.dart# [DONE] Live KPIs, active channels, disposition filter chips, CSV clipboard/preview export
│       └── ai_onboarding_screen.dart     # [DONE] Zero-touch AI PBX architect wizard
└── pubspec.yaml                          # [DONE] sip_ua, flutter_webrtc, flutter_local_notifications, audioplayers, shared_preferences, qr_flutter, mobile_scanner, web

/opt/techskoop-api/ (VPS 217.15.162.79 — synced to C:\Projects\tech-ip-pbx-git\backend\)
├── sql\
│   ├── schema.sql
│   ├── 002_ip_pbx.sql
│   ├── 003_pbx_extensions.sql
│   ├── 004_ensure_pbx_columns.sql
│   └── 005_saas_control_plane.sql
└── src\
    ├── server.js                         # [DONE] Express REST API on port 4000 (/v1/health, /v1/bootstrap, /v1/auth/login, /v1/fusionpbx/*, /v1/tenants, /v1/extensions, /v1/tickets)
    ├── db.js                             # [DONE] PostgreSQL pool for techskoop_db
    ├── config\pbxEnv.js                  # [DONE] Centralized /etc/techskoop/pbx.env loader
    ├── middleware\auth.js                # [DONE] JWT requireAuth middleware
    ├── routes\
    │   ├── ai.js                         # [DONE] /v1/ai/plan, /provision, /tts, /sessions
    │   ├── phase2_softphone.js           # [DONE] /v1/voicemails, /crm/lookup, /calls/disposition, /calls/analytics
    │   ├── provision.js                  # [DONE] /v1/provision/me, /webrtc-config, /tenant, /nodes
    │   ├── resellers.js                  # [DONE] /v1/resellers/branding, CRUD, /tenants
    │   └── saasHooks.js                  # [DONE] /v1/push/register, /v1/push/wake, /v1/webhooks/whatsapp
    └── services\
        ├── aiArchitect.js                # [DONE] AI PBX planner & provisioner
        ├── billingAdapter.js             # [DONE] Subscription & seat billing adapter
        ├── fsDirectorySync.js            # [DONE] PostgreSQL v_domains/v_extensions -> /etc/freeswitch/directory/techskoop_domains.xml + reloadxml
        ├── fusionpbx_bridge.js           # [DONE] Local fs_cli execution via isLocal (127.0.0.1, localhost, 217.15.162.79), active calls, registrations
        ├── provisioner.js                # [DONE] Tenant/extension provisioning, fsDirectorySync hook & AI TTS WAV generation
        ├── pushWake.js                   # [DONE] device_push_tokens upsert & incoming call wake dispatcher
        └── ttsGenerator.js               # [DONE] espeak-ng + ffmpeg + sox 8kHz mono PCM WAV generator
```

---

## 6. MASTER PHASED EXECUTION ROADMAP & STEP STATUS

| Phase | Step | Description | Status |
| :--- | :--- | :--- | :--- |
| **Phase 1: Core Infrastructure** | **Step 1.1** | Configure Nginx reverse proxies + Let's Encrypt SSL for `app.techskoop.my`, `api.techskoop.my`, and `pbx.techskoop.my` (with `/v1/` proxied to `127.0.0.1:4000/v1/`). | **COMPLETED** |
| **Phase 1: Core Infrastructure** | **Step 1.2** | Enable TLS/WSS on port `7443` in FreeSWITCH `internal` profile; verify Coturn STUN/TURN (`3478` / `5349`) and Fail2Ban jail. | **COMPLETED** |
| **Phase 1: Core Infrastructure** | **Step 1.3** | Centralize `/etc/techskoop/pbx.env` (`0600`) and verify backup (`techskoop-pbx-backup.sh`) & re-IP (`techskoop-pbx-reip.sh`) scripts. | **COMPLETED** |
| **Phase 2: SaaS Backend & AI Engine** | **Step 2.1** | Apply `005_saas_control_plane.sql` to `techskoop_db` and seed `NODE-01` (`pbx.techskoop.my`). | **COMPLETED** |
| **Phase 2: SaaS Backend & AI Engine** | **Step 2.2** | Build `/v1/provision/*`, `/v1/ai/*` (with `8kHz` mono PCM TTS `.wav` generator), `/v1/resellers/*`, `/v1/push/*`, `/v1/fusionpbx/calls`, `/v1/calls/analytics`, and `/v1/webhooks/whatsapp`. | **COMPLETED** |
| **Phase 3: Unified Client & Production Stabilization** | **Step 3.1** | Scaffold clean Flutter project (`C:\Projects\techskoop_cloud_pbx`) across `web`, `windows`, `android`, and `ios`. | **COMPLETED** |
| **Phase 3: Unified Client & Production Stabilization** | **Step 3.2** | Verify live two-way SIP/WebRTC voice call (`101` Windows <-> `102` Android `SM A325F`), direction-safe `flutter_local_notifications` alerting, and standalone Android release APK / Play Store AAB build (`AGP 9.1.0` + `Kotlin 2.4.0` + `compileSdk 36`). | **COMPLETED** |
| **Phase 3: Unified Client & Production Stabilization** | **Step 3.3a** | Stabilize Web (`https://app.techskoop.my`), Supervisor Wallboard, and VPS backend: set `ApiConfig.baseUrl` default to `https://app.techskoop.my/v1`, guard `PbxApiService._decode` against HTML (`<!DOCTYPE`) responses, stub `dart:io` `Process`/`Platform` for Web, fix `isLocal` in `fusionpbx_bridge.js` for `217.15.162.79`, add `Future.wait` timeouts and type-safe `active_calls` list/int parsing in `SupervisorWallboardView`, deploy `/var/www/techskoop`, and clean up `.bak` artifacts on `vmi3793718`. | **COMPLETED** |
| **Phase 3: Unified Client & Production Stabilization** | **Step 3.3b** | Back up & clean demo data (`mbpj` untouched), create `fsDirectorySync.js` for real-time FreeSWITCH XML directory sync (`pbx.techskoop.my` `TSK-PBX` extensions `101`–`103`), guard `connectFromProvisionedConfig` with `_activeSessionKey`, add Android lock-screen permissions (`POST_NOTIFICATIONS`, `USE_FULL_SCREEN_INTENT`, `WAKE_LOCK`, `VIBRATE`, `showWhenLocked`, `turnScreenOn`) + `Importance.max` notification channel + `audioplayers` ringtone `AudioContext` + `defaultTargetPlatform` web safety, and build/deploy Web, Windows, and Android with `www-data` `755`/`644` permissions on `/var/www/techskoop`. | **COMPLETED** |
| **Phase 3: Unified Client & Production Stabilization** | **Step 3.3c** | Complete full GitHub repository backup (`https://github.com/adiltradingservices-create/tech-ip-pbx.git`), wire `/v1/bootstrap` indirection + Magic QR generator (`QrImageView`), branded QR PNG export (`QrPainter` + Web/IO export), and mobile camera QR scanner (`MobileScanner` + `CAMERA` permission), wire `POST /v1/push/register` device token sync + `WidgetsBindingObserver` resume WSS reconnect, add **1-Tap Network & Echo (`*9196`) Self-Test**, and package/deploy Android APK, Windows executable, and Web portal (`/var/www/techskoop`). | **COMPLETED** |
| **Phase 4: HD Video, WhatsApp & Migration Tooling** | **Step 4.1** | Enable `VP8`/`H.264` video codecs on FreeSWITCH and implement `active_video_screen.dart` (`RTCVideoRenderer` local PiP + remote HD stream, mid-call Audio-to-Video upgrade, and `getDisplayMedia` screen sharing). | **NEXT** |
| **Phase 4: HD Video, WhatsApp & Migration Tooling** | **Step 4.2** | Configure FreeSWITCH SIP-TLS (`5061`) trunking to Meta WhatsApp Business Calling (`wa.meta.vc`) and add CRM Screen-Pop + Post-Call WhatsApp Follow-Up + `whatsapp_inbox_screen.dart`. | **PENDING** |
| **Phase 4: HD Video, WhatsApp & Migration Tooling** | **Step 4.3** | Build `POST /v1/admin/tenants/:code/export` & `/import` migration endpoints, S3/object storage recording offload, full `tenant_admin` (extensions, AI TTS IVR, Day/Night Call Flows, DIDs, audit logs) and `reseller` management screens, and deploy updated release bundles to `app.techskoop.my`, Windows, and Android. | **PENDING** |
| **Phase 5: Billing & Monetization** | **Step 5.1** | Connect Stripe / Malaysian FPX webhook into `techskoop-api` `subscriptions` billing adapter for automated plan upgrades and seat billing. | **PENDING** |