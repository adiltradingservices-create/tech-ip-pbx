# TECHSKOOP CLOUD IP PBX — MASTER ARCHITECTURE, PROJECT STRUCTURE & EXECUTION PLAN

**Version:** 3.3 (Unified Infrastructure + Enterprise Client, Real-Time XML Directory Sync, Lock-Screen Alerting, HD Video, WhatsApp & Zero-Downtime Upgrade Blueprint)  
**Target Server:** `vmi3793718` (`217.15.162.79`)  
**Client Workspace:** `C:\Projects\techskoop_cloud_pbx` (Android, iOS, Windows Desktop, Web)  
**Core Stack:** Flutter (`sip_ua`, `flutter_webrtc`, `flutter_local_notifications`, `audioplayers`, `shared_preferences`), Node.js (`techskoop-api`), FusionPBX / FreeSWITCH (`wss://pbx.techskoop.my:7443`), Coturn (STUN/TURN), WhatsApp Business Cloud / WAHA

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
|  - Tenant Provisioning |  |  - fsDirectorySync XML    |  |  - NAT / 4G-5G Media   |
|  - Extension & BLF API |  |  - VP8 / H.264 Video MCU  |  +------------------------+
|  - AI PBX, TTS & STT   |  |  - SIP TLS Trunking (5061)|
|  - Tenant Export/Import|  +-------------+-------------+
+------------+-----------+                | SIP TLS (`wa.meta.vc:5061`)
             |                            v
             |              +---------------------------+  +------------------------+
             +------------->|  WhatsApp Business Cloud  |  | Object Storage (S3/B2) |
               Graph API    |  - Customer VoIP Calls    |  | - Call Recordings      |
               / WAHA       |  - Chat & Screen-Pop      |  | - IVR Prompts & Export |
                            +---------------------------+  +------------------------+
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
* **REST API & Local `fs_cli` Execution:** `techskoop-api.service` runs as `root` on `http://localhost:4000/v1` (`/opt/techskoop-api/src/server.js`), with `isLocal` in `/opt/techskoop-api/src/services/fusionpbx_bridge.js` treating `127.0.0.1`, `localhost`, and `217.15.162.79` as local so `fs_cli` runs directly via `bash -c` without SSH key errors. Temporary `.bak` files have been cleaned from `/opt/techskoop-api/src`.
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

* **`techskoop_db` (SaaS Control Plane):** `pbx_nodes`, `resellers`, `tenants` (`code`, `company_name`, `contact_email`, `sip_domain`, `status`, `extension_count`, `fusionpbx_domain_uuid`), `users`, `pbx_extensions` (`tenant_code`, `tenant_name`, `sip_domain`, `extension_number`, `display_name`, `sip_password`, `outbound_caller_id`, `registration_status`, `webrtc_enabled`, `transport`), `tickets`, `ai_onboarding_sessions`, `device_push_tokens`, `subscriptions`, `audit_logs`, `did_inventory`, `pbx_call_dispositions`.
* **`fusionpbx` (Telephony Engine):** `v_domains`, `v_extensions` (`extension_uuid`, `domain_uuid`, `extension`, `password`, `effective_caller_id_name`, `outbound_caller_id_number`, `user_context`, `enabled`), `v_ring_groups`, `v_ring_group_destinations`, `v_ivr_menus`, `v_ivr_menu_options`, `v_dialplans`, `v_xml_cdr`.

---

## 4. CORPORATE & CUSTOMER-FRIENDLY APPLICATION FEATURES

### A. Effortless Customer Onboarding & Self-Service

| Feature | Technical Implementation | Customer Benefit |
| :--- | :--- | :--- |
| **Magic QR & One-Tap Link Login** | `techskooppbx://provision?token=<jwt>` deep link + QR scanner (`mobile_scanner`). | Staff scan one QR code from WhatsApp/email to auto-bind extension, WSS, TURN, and branding—zero manual SIP setup. |
| **1-Tap Network & Echo Self-Test** | Automated WSS probe, TURN ICE check, RTT/jitter test, and 5-second `*9196` loopback. | Displays a plain-English **MOS Call Quality Score (1.0–5.0)** and actionable tips (e.g., *"Switch from guest Wi-Fi to 5G"*). |
| **Multi-Device Simultaneous Ring** | FreeSWITCH `enterprise` / simultaneous ring across desktop + mobile registrations (`max-registrations=4`). | Desk app and mobile phone ring together; whichever device answers first takes the call seamlessly. |
| **Visual Call Park & Pickup** | FreeSWITCH `valet_park` slots (`*5901`–`*5904`) surfaced as live lobby cards in UI. | Place a caller in "Parking Slot 1" and let any colleague pick it up in 1 tap—no star codes to memorize. |
| **Follow-Me & Day/Night Switch** | `techskoop-api` toggles FusionPBX `call_flows` and `follow_me` flags via ESL/DB. | Managers switch the office between *Open Hours* and *Holiday / After Hours* with one toggle in the app. |
| **Desktop Click-to-Call Handler** | Windows `tel:` and `sip:` URI protocol registration + Chrome/Edge click-to-dial. | Clicking any phone number in CRM, ERP, email, or browser launches the dialer pre-filled. |

### B. Enterprise Voice, AI Voicemail & Call Control

| Feature | Technical Implementation | User Experience |
| :--- | :--- | :--- |
| **Idempotent WSS Registration Guard** | `_activeSessionKey` (`wssUrl\|sipDomain\|extNumber\|sipPassword\|displayName`) in `SipWebRtcService.connectFromProvisionedConfig`. | Keeps active `REGISTERED` WSS connections open instead of reconnecting (`close by local`) on UI refresh. |
| **Audio Routing & Speakerphone** | `Helper.setSpeakerphoneOn()` on Android/iOS; `enumerateDevices()` selector on Windows/Web. | Toggle earpiece/speaker on mobile or switch USB headset/mic on desktop mid-call. |
| **Blind & Attended Transfer** | SIP `REFER` (`call.refer(target)`) for blind; two-leg hold + `Replaces` header for attended. | Transfer active client calls to another department or extension in 2 taps. |
| **Hold, Mute & DTMF** | `call.hold()`, `call.mute()`, `call.sendDTMF()` (`RFC2833`). | Navigate external bank/telco IVR menus and place callers on FreeSWITCH hold music. |
| **Call Waiting (Multi-Line)** | Track `Map<String, Call> activeCalls` keyed by `call.id`. | Accept a second incoming call while automatically placing the first caller on hold. |
| **Live BLF & Directory** | `techskoop-api` directory + SIP `SUBSCRIBE`/`NOTIFY` (or WebSocket presence events). | See **Available (Green)**, **Ringing (Amber)**, or **In Call (Red)** before dialing. |
| **AI Voicemail Transcription** | FreeSWITCH voicemail `.wav` transcribed via Whisper/STT API and pushed to `/v1/voicemails`. | Staff read voicemail text + action summary inside Recents instead of dialing `*97`. |
| **Lock-Screen & Background Reliability** | `AndroidManifest.xml` (`POST_NOTIFICATIONS`, `USE_FULL_SCREEN_INTENT`, `WAKE_LOCK`, `VIBRATE`, `showWhenLocked="true"`, `turnScreenOn="true"`), pre-created `techskoop_incoming_calls_v3` `Importance.max` channel, `audioplayers` `AudioContext` (`AndroidUsageType.notificationRingtone`, `AndroidContentType.sonification`), `defaultTargetPlatform` web safety, plus planned FCM/APNs push wake (`/v1/push/wake`). | Screen-off / locked incoming calls wake the screen, show the notification, and play the ringtone reliably. |

### C. Corporate HD Video Calling & Screen Sharing

`sip_ua` + `flutter_webrtc` negotiates SIP `INVITE` sessions carrying both `m=audio` (Opus/PCMU) and `m=video` (VP8/H.264) SDP offers:

1. **Direct Video Calls & Mid-Call Audio-to-Video Escalation:**
   * Support both direct video calls (`voiceOnly: false`) and seamless mid-call escalation from voice (`voiceOnly: true`) by adding a `720p@30fps` camera `MediaStreamTrack` and triggering SIP SDP renegotiation.
2. **Picture-in-Picture (PiP) & Camera Controls:**
   * Dual `RTCVideoRenderer` views (`_localRenderer` mirrored front camera + `_remoteRenderer` full-screen), camera switch (`Helper.switchCamera`), camera mute (`videoTrack.enabled = false`), and floating PiP while checking CRM/Directory.
3. **Desktop & Mobile Screen Sharing:**
   * `navigator.mediaDevices.getDisplayMedia({'video': true})` on Windows/Web (and Android MediaProjection foreground service) for live support, quotations, and screen demos.
4. **FreeSWITCH Video MCU / Bridge:**
   * Enable `VP8` and `H.264` in FreeSWITCH `vars.xml` (`global_codec_prefs` and `outbound_codec_prefs`) and route multi-party video rooms (`*3000`) through `mod_conference`.

### D. Corporate WhatsApp Integration (Dual Track)

1. **Track 1 — WhatsApp Business Calling API (Native SIP-TLS Trunk to FreeSWITCH):**
   * Connect Meta's WhatsApp Business Calling SIP-TLS endpoint (`wa.meta.vc:5061`) to FreeSWITCH's `external` TLS profile.
   * Inbound customer WhatsApp calls route through company IVR / Ring Groups (`101`, `102`) with a **"WhatsApp Business Call"** badge; outbound business calls trigger Meta's Call Permission Request template before dialing `sip:+<number>@wa.meta.vc;transport=tls`.
2. **Track 2 — Unified WhatsApp Inbox, CRM Screen-Pop & Post-Call Automation:**
   * **Incoming Call Screen-Pop:** `techskoop-api` matches caller ID against WhatsApp/CRM records so agents see customer name, company, open ticket, and last message before answering.
   * **Post-Call & Missed-Call Automation:** One-tap **"Send WhatsApp Follow-Up"** button after hangup (or automatic missed-call WhatsApp message via Cloud API / `techskoop-api` WAHA bridge).
   * **Embedded Team Inbox:** Unified WhatsApp chat workspace on Windows/Web with 1-tap click-to-call escalation.

### E. Enterprise Governance, DID Management & Compliance

* **Self-Service DID Ordering & Number Porting Tracker:** Tenant admins can search available Malaysian (`+60`) / international DID numbers, assign them to IVRs or extensions, and track number porting status inside the portal.
* **Emergency Location Tagging (e999) & Compliance Retention:** Per-extension physical address metadata for emergency dispatch and configurable retention policies (30/90/365 days) for call recordings with immutable admin `audit_logs`.
* **Strict Role-Based Access Control (RBAC):**
  * `extension_user`: Softphone (Audio/Video/ScreenShare), Call Park/Follow-Me, Company Directory & BLF, Call History & AI Voicemail, WhatsApp Inbox/Follow-up, Magic QR & Network Self-Test.
  * `tenant_admin`: Full `extension_user` suite + Extension CRUD, AI IVR Text-to-Speech generator, Day/Night Call Flows, DID assignment, Company CDRs & Recordings, Audit Logs, and Tenant Billing.
  * `reseller`: White-label Partner Portal to provision/suspend client tenants, manage seat quotas, configure custom portal domain/branding, and impersonate sub-tenant support.
  * `super_admin`: Global `pbx_nodes` health, wave tenant migration trigger, master SIP/WhatsApp trunks, reseller management, and AI onboarding logs.

---

## 5. UNIFIED PROJECT STRUCTURE (`C:\Projects\techskoop_cloud_pbx` & VPS `/opt/techskoop-api`)

```
C:\Projects\techskoop_cloud_pbx\
├── docs\
│   └── techskoop_cloud_ip_pbx_master_architecture_project_structure.md
├── android\
│   └── app\
│       ├── build.gradle.kts              # [DONE] AGP 9.1.0, Kotlin 2.4.0 compilerOptions, compileSdk 36, desugaring
│       └── src\main\
│           ├── AndroidManifest.xml       # [DONE] INTERNET, RECORD_AUDIO, POST_NOTIFICATIONS, USE_FULL_SCREEN_INTENT, WAKE_LOCK, VIBRATE, showWhenLocked, turnScreenOn
│           └── kotlin\my\techskoop\techskoop_cloud_pbx\
│               └── MainActivity.kt       # [DONE]
├── windows\                              # [DONE] Windows Desktop runner, tel:/sip: URI protocol handler, tray/toast alerts
├── web\                                  # [DONE] PWA manifest & WebRTC assets deployed to /var/www/techskoop (https://app.techskoop.my, www-data 755/644)
├── lib\
│   ├── main.dart                         # [DONE] App bootstrap, branding/session init, auth gate, DashboardShell / LoginScreen routing
│   ├── config\
│   │   └── api_config.dart               # [DONE] API_BASE_URL (default https://app.techskoop.my/v1) & feature flags
│   ├── theme\
│   │   └── corporate_theme.dart          # [DONE] Dynamic white-label branding + light/dark themes & responsive layout helpers
│   ├── services\
│   │   ├── pbx_api_service.dart          # [DONE] HTML-guarded _decode, branding, login, /provision/me, webrtc-config, calls, analytics, CRM, voicemails
│   │   ├── sip_webrtc_service.dart       # [DONE] Web-safe stubbed SIPUAHelper/WebRTC, _activeSessionKey guard, pre-created Importance.max channel, audioplayers ringtone context, defaultTargetPlatform check, hold, REFER, DTMF
│   │   ├── media_device_service.dart     # [PLANNED] Speakerphone toggle (Mobile), Mic/Camera/Speaker picker (Desktop/Web)
│   │   ├── diagnostics_service.dart      # [PLANNED] 6-step WSS/TURN/MOS quality check & *9196 audio echo test
│   │   ├── notification_service.dart     # [DONE] Direction-safe Android full-screen ringtone alert + Windows toast
│   │   ├── call_history_service.dart     # [DONE] Local shared_preferences CDR/notes cache + API CDR & voicemail sync
│   │   └── background_keepalive.dart     # [PLANNED] Android foreground service keepalive + FCM/APNs push token sync
│   ├── screens\
│   │   ├── dashboard_shell.dart          # [DONE] Main workspace shell (Softphone, AI Builder, Overview, Supervisor Wallboard)
│   │   ├── login_screen.dart             # [DONE] Email/password sign-in + Magic QR onboarding entry
│   │   ├── supervisor_wallboard_view.dart# [DONE] Live KPIs, active channels, disposition filter chips, CSV clipboard/preview export, safe list/int parsing
│   │   ├── auth\
│   │   │   └── ai_onboarding_screen.dart # [DONE] Zero-touch AI PBX architect wizard
│   │   ├── calls\
│   │   │   ├── dialer_screen.dart        # [IN PROGRESS] Keypad, Audio/Video/WhatsApp dial toggle, Call Park lobby, Day/Night pill
│   │   │   ├── active_voice_screen.dart  # [IN PROGRESS] Mute, Hold, Speaker, Park, Transfer, DTMF, Upgrade-to-Video
│   │   │   ├── active_video_screen.dart  # [PLANNED] Full-screen remote video, local PiP, ScreenShare, Camera flip/mute
│   │   │   └── incoming_call_overlay.dart# [IN PROGRESS] Caller/WA screen-pop, Answer Audio, Answer Video, Decline
│   │   ├── directory\
│   │   │   └── extensions_screen.dart    # [PLANNED] Live BLF status board + 1-tap Audio/Video call or Blind Transfer
│   │   ├── history\
│   │   │   └── cdr_history_screen.dart   # [PLANNED] All/Missed/Voicemail/WA filters, AI transcript, recording player, redial
│   │   ├── whatsapp\
│   │   │   └── whatsapp_inbox_screen.dart# [PLANNED] Shared WhatsApp team inbox, Call Permission trigger, Click-to-Call
│   │   ├── admin\
│   │   │   ├── tenant_admin_screen.dart  # [PLANNED] Extension CRUD, AI TTS IVR builder, Call Flows, DIDs, Audit Logs
│   │   │   └── reseller_portal_screen.dart# [PLANNED] Partner tenant creation, seat quotas, white-label domain/logo
│   │   └── settings\
│   │       └── settings_screen.dart      # [PLANNED] 1-Tap Network/MOS Self-Test, Magic QR share, Audio/Video tester, Logs
│   ├── models\                           # [PLANNED] Typed models (bootstrap_config, tenant_session, pbx_extension, call_session_model, cdr_record, whatsapp_thread)
│   └── widgets\
│       ├── blf_status_badge.dart         # [PLANNED]
│       ├── call_park_bar.dart            # [PLANNED]
│       ├── crm_screen_pop_card.dart      # [DONE]
│       └── call_quality_indicator.dart   # [PLANNED] Live WebRTC RTT / jitter / packet-loss bars (RTCStatsReport)
└── pubspec.yaml

/opt/techskoop-api/ (VPS 217.15.162.79)
├── src\
│   ├── server.js                         # [DONE] Express REST API on port 4000 (/v1/*)
│   ├── db.js                             # [DONE] PostgreSQL pool for techskoop_db
│   └── services\
│       ├── fsDirectorySync.js            # [DONE] PostgreSQL v_domains/v_extensions -> /etc/freeswitch/directory/techskoop_domains.xml + reloadxml
│       ├── fusionpbx_bridge.js           # [DONE] Local fs_cli execution via isLocal (127.0.0.1, localhost, 217.15.162.79), active calls, registrations
│       └── provisioner.js                # [DONE] Tenant/extension provisioning, fsDirectorySync hook & AI TTS WAV generation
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
| **Phase 3: Unified Client & Production Stabilization** | **Step 3.3a** | Stabilize Web (`https://app.techskoop.my`), Supervisor Wallboard, and VPS backend: set `ApiConfig.baseUrl` default to `https://app.techskoop.my/v1`, guard `PbxApiService._decode` against HTML (`<!DOCTYPE`) responses, stub `dart:io` `Process`/`Platform` for Web, fix `isLocal` in `fusionpbx_bridge.js` for `217.15.162.79` (removing SSH `Permission denied` errors), add `Future.wait` timeouts and type-safe `active_calls` list/int parsing in `SupervisorWallboardView`, deploy `/var/www/techskoop`, and clean up `.bak` artifacts on `vmi3793718`. | **COMPLETED** |
| **Phase 3: Unified Client & Production Stabilization** | **Step 3.3b** | Back up & clean demo data (`mbpj` untouched), create `fsDirectorySync.js` for real-time FreeSWITCH XML directory sync (`pbx.techskoop.my` `TSK-PBX` extensions `101`–`103`), guard `connectFromProvisionedConfig` with `_activeSessionKey`, add Android lock-screen permissions (`POST_NOTIFICATIONS`, `USE_FULL_SCREEN_INTENT`, `WAKE_LOCK`, `VIBRATE`, `showWhenLocked`, `turnScreenOn`) + `Importance.max` notification channel + `audioplayers` ringtone `AudioContext` + `defaultTargetPlatform` web safety, and build/deploy Web, Windows, and Android with `www-data` `755`/`644` permissions on `/var/www/techskoop`. | **COMPLETED** |
| **Phase 3: Unified Client & Production Stabilization** | **Step 3.3c** | Add `/v1/bootstrap` indirection + Magic QR onboarding, expand `WorkspaceShell` (`Dialer`, `Directory/BLF`, `Recents + AI Voicemail`, `WhatsApp`, `Admin/Settings`), add Speakerphone/Audio device selector, Hold, Call Park, Blind Transfer (`REFER`), 1-Tap Network/MOS Self-Test, and Android Foreground Service keepalive + FCM/APNs push wake. | **NEXT** |
| **Phase 4: HD Video, WhatsApp & Migration Tooling** | **Step 4.1** | Enable `VP8`/`H.264` video codecs on FreeSWITCH and implement `active_video_screen.dart` (`RTCVideoRenderer` local PiP + remote HD stream, mid-call Audio-to-Video upgrade, and `getDisplayMedia` screen sharing). | **PENDING** |
| **Phase 4: HD Video, WhatsApp & Migration Tooling** | **Step 4.2** | Configure FreeSWITCH SIP-TLS (`5061`) trunking to Meta WhatsApp Business Calling (`wa.meta.vc`) and add CRM Screen-Pop + Post-Call WhatsApp Follow-Up + `whatsapp_inbox_screen.dart`. | **PENDING** |
| **Phase 4: HD Video, WhatsApp & Migration Tooling** | **Step 4.3** | Build `POST /v1/admin/tenants/:code/export` & `/import` migration endpoints, S3/object storage recording offload, full `tenant_admin` (extensions, AI TTS IVR, Day/Night Call Flows, DIDs, audit logs) and `reseller` management screens, and deploy updated release bundles to `app.techskoop.my`, Windows, and Android. | **PENDING** |
| **Phase 5: Billing & Monetization** | **Step 5.1** | Connect Stripe / Malaysian FPX webhook into `techskoop-api` `subscriptions` billing adapter for automated plan upgrades and seat billing. | **PENDING** |