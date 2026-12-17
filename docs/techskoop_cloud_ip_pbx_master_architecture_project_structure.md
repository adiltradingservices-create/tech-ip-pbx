# TECHSKOOP CLOUD IP PBX — MASTER ARCHITECTURE, PROJECT STRUCTURE & EXECUTION PLAN

**Version:** 3.0 (Unified Infrastructure + Enterprise Client, HD Video, WhatsApp & Zero-Downtime Upgrade Blueprint)

**Target Server:** `vmi3793718` (`217.15.162.79`)

**Client Workspace:** `C:\Projects\techskoop_cloud_pbx` (Android, iOS, Windows Desktop, Web)

**Core Stack:** Flutter (`sip_ua`, `flutter_webrtc`, `flutter_local_notifications`), Node.js (`techskoop-api`), FusionPBX / FreeSWITCH (`wss://pbx.techskoop.my:7443`), Coturn (STUN/TURN), WhatsApp Business Cloud / WAHA

## 1. MANDATORY SERVER SAFETY & EXECUTION GUARDRAILS

To prevent any service interruption or server crash, **every server command and deployment script MUST obey these five rules**:

1. **Protected Production Services (DO NOT TOUCH OR RESTART UNLESS EXPLICITLY SCOPED):**

   * `waha` (`127.0.0.1:3005`, webhook pointing to `mbpj` on `http://172.17.0.1:3000/api/waha/webhook` — keep container config untouched; use `techskoop-api` for outbound replies).

   * `mbpj` / `mbpj-api` (Port `8082` industrial telemetry service, `mbpj-cloud-monitor`, `mbpj-cloud-archive`).

   * `techskoop-api` (`techskoop-api.service` on port `4000` Node.js backend — only restart after `node --check` passes).

   * `techskoop_db` & `fusionpbx` PostgreSQL databases (always back up before migrations; never drop databases or truncate core FusionPBX tables).

   * `fusionpbx-freeswitch` & `fusionpbx-php` (reload XML/modules via `fs_cli` instead of full container recreation whenever possible).

2. **Full-Path Commands Only:**

   * Never rely on relative paths (`./`) or assumed working directories. Every server file read, write, backup, or Docker command must use explicit full paths (e.g., `/opt/fusionpbx-docker/...`, `/opt/techskoop-api/...`, `/var/www/techskoop/...`).

3. **Backup-Before-Modify & Pre-Reload Validation:**

   * Always copy existing configuration files into `/root/backups/YYYY-MM-DD/` before modifying them.

   * Always run `nginx -t` before `systemctl reload nginx`.

   * Always run `node --check` and verify `https://api.techskoop.my/v1/health` after updating `techskoop-api`.

4. **No Destructive Global Commands:**

   * Strictly forbidden: `rm -rf` on shared directories, `docker system prune -a`, `iptables -F`, `ufw reset`, or global `chmod 777`.

5. **Single-Phase Execution:**

   * Execute one logical step at a time, verify output, and confirm service health before moving to the next step.

## 2. END-TO-END SYSTEM TOPOLOGY

```
+-----------------------------------------------------------------------------------+
|                        TECHSKOOP CLOUD PBX CLIENT (FLUTTER)                       |
|  [Magic QR/Auth]  [SIP/WebRTC Engine]  [HD Video & Screen]  [WA & AI Inbox]       |
+------------+--------------------+--------------------+-------------------+--------+
             | HTTPS/REST         | SIP over WSS       | SRTP / ICE        | WSS/HTTPS
             v                    v                    v                   v
+------------------------+  +---------------------------+  +------------------------+
|     techskoop-api      |  |  FusionPBX / FreeSWITCH   |  |     Coturn Server      |
|  - /v1/bootstrap Config|  |  - SIP Registrar / Proxy  |  |  - STUN / TURN Relay   |
|  - Tenant Provisioning |  |  - VP8 / H.264 Video MCU  |  |  - NAT / 4G-5G Media   |
|  - Extension & BLF API |  |  - SIP TLS Trunking (5061)|  +------------------------+
|  - AI PBX, TTS & STT   |  +-------------+-------------+
|  - Tenant Export/Import|                | SIP TLS (`wa.meta.vc:5061`)
+------------+-----------+                v
             |              +---------------------------+  +------------------------+
             +------------->|  WhatsApp Business Cloud  |  | Object Storage (S3/B2) |
               Graph API    |  - Customer VoIP Calls    |  | - Call Recordings      |
               / WAHA       |  - Chat & Screen-Pop      |  | - IVR Prompts & Export |
                            +---------------------------+  +------------------------+

```

### Domain & Port Map (`217.15.162.79`)

| Hostname | Target / Port | Purpose | 
| ----- | ----- | ----- | 
| `techskoop.my` | External Web Host | Public marketing website & AI lead-capture widget | 
| `app.techskoop.my` | Nginx HTTPS (`443`) -> `/var/www/techskoop` | Unified Flutter Web Portal (End-User, Admin, Reseller) | 
| `api.techskoop.my` | Nginx HTTPS (`443`) -> `127.0.0.1:4000` | `techskoop-api` backend, bootstrap config, AI engine, provisioning, push wake | 
| `pbx.techskoop.my` | Nginx HTTPS (`443`) + SIP (`5060`/`5080`) + WSS (`7443`) | FusionPBX admin UI, SIP domain/realm, WebRTC WSS endpoint | 

* **External Ports:** `80/tcp`, `443/tcp` (HTTPS), `5060/tcp+udp` (`internal` SIP), `5080/tcp+udp` (`external` SIP), `5061/tcp` (SIP-TLS / WhatsApp Trunk), `7443/tcp` (WebRTC WSS), `3478/tcp+udp` & `5349/tcp+udp` (Coturn STUN/TURN), `16384-32768/udp` (RTP audio/video media).

* **Localhost Only (`127.0.0.1`):** `8021/tcp` (FreeSWITCH ESL), `5432/tcp` (PostgreSQL), `4000/tcp` (`techskoop-api`), `3005/tcp` (`waha`).

## 3. VERIFIED INFRASTRUCTURE, UPGRADE & ZERO-DOWNTIME MIGRATION ARCHITECTURE

### A. Verified VPS Baseline (`217.15.162.79`)

* **Core Voice & Video Engine:** `fusionpbx-freeswitch` (`safarov/freeswitch`, `network_mode: host`) + `fusionpbx-php`, Fail2Ban `freeswitch` jail, and daily `logrotate`.

* **Audio & TTS Runtime:** `espeak-ng`, `ffmpeg`, and `sox` generating `8000 Hz` 16-bit mono PCM `.wav` prompts in `/var/lib/freeswitch/recordings/<sip_domain>/`.

* **Centralized Configuration & Recovery:** `/etc/techskoop/pbx.env` (`0600`), `/usr/local/sbin/techskoop-pbx-backup.sh`, and `/usr/local/sbin/techskoop-pbx-reip.sh`.

### B. Indirection Layers for Effortless Upgrades & Server Migrations

1. **Dynamic Bootstrap Indirection (`GET /v1/bootstrap`):**

   * Every client app (Android, iOS, Windows, Web) queries `https://api.techskoop.my/v1/bootstrap` on startup to resolve its assigned `wss_url`, `sip_domain`, `ice_servers`, `latest_app_version`, `force_update`, and `enabled_modules` (`video`, `whatsapp`, `ai_voicemail`).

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

* **`techskoop_db` (SaaS Control Plane):** `pbx_nodes`, `resellers`, `tenants`, `users`, `pbx_extensions`, `tickets`, `ai_onboarding_sessions`, `device_push_tokens`, `subscriptions`, `audit_logs`, `did_inventory`.

* **`fusionpbx` (Telephony Engine):** `v_domains`, `v_extensions`, `v_ring_groups`, `v_ring_group_destinations`, `v_ivr_menus`, `v_ivr_menu_options`, `v_dialplans`, `v_xml_cdr`.

## 4. CORPORATE & CUSTOMER-FRIENDLY APPLICATION FEATURES

### A. Effortless Customer Onboarding & Self-Service

| Feature | Technical Implementation | Customer Benefit | 
| ----- | ----- | ----- | 
| **Magic QR & One-Tap Link Login** | `techskooppbx://provision?token=<jwt>` deep link + QR scanner (`mobile_scanner`). | Staff scan one QR code from WhatsApp/email to auto-bind extension, WSS, TURN, and branding—zero manual SIP setup. | 
| **1-Tap Network & Echo Self-Test** | Automated WSS probe, TURN ICE check, RTT/jitter test, and 5-second `*9196` loopback. | Displays a plain-English **MOS Call Quality Score (1.0–5.0)** and actionable tips (e.g., *"Switch from guest Wi-Fi to 5G"*). | 
| **Multi-Device Simultaneous Ring** | FreeSWITCH `enterprise` / simultaneous ring across desktop + mobile registrations (`max-registrations=4`). | Desk app and mobile phone ring together; whichever device answers first takes the call seamlessly. | 
| **Visual Call Park & Pickup** | FreeSWITCH `valet_park` slots (`*5901`–`*5904`) surfaced as live lobby cards in UI. | Place a caller in "Parking Slot 1" and let any colleague pick it up in 1 tap—no star codes to memorize. | 
| **Follow-Me & Day/Night Switch** | `techskoop-api` toggles FusionPBX `call_flows` and `follow_me` flags via ESL/DB. | Managers switch the office between *Open Hours* and *Holiday / After Hours* with one toggle in the app. | 
| **Desktop Click-to-Call Handler** | Windows `tel:` and `sip:` URI protocol registration + Chrome/Edge click-to-dial. | Clicking any phone number in CRM, ERP, email, or browser launches the dialer pre-filled. | 

### B. Enterprise Voice, AI Voicemail & Call Control

| Feature | Technical Implementation | User Experience | 
| ----- | ----- | ----- | 
| **Audio Routing & Speakerphone** | `Helper.setSpeakerphoneOn()` on Android/iOS; `enumerateDevices()` selector on Windows/Web. | Toggle earpiece/speaker on mobile or switch USB headset/mic on desktop mid-call. | 
| **Blind & Attended Transfer** | SIP `REFER` (`call.refer(target)`) for blind; two-leg hold + `Replaces` header for attended. | Transfer active client calls to another department or extension in 2 taps. | 
| **Hold, Mute & DTMF** | `call.hold()`, `call.mute()`, `call.sendDTMF()` (`RFC2833`). | Navigate external bank/telco IVR menus and place callers on FreeSWITCH hold music. | 
| **Call Waiting (Multi-Line)** | Track `Map<String, Call> activeCalls` keyed by `call.id`. | Accept a second incoming call while automatically placing the first caller on hold. | 
| **Live BLF & Directory** | `techskoop-api` directory + SIP `SUBSCRIBE`/`NOTIFY` (or WebSocket presence events). | See **Available (Green)**, **Ringing (Amber)**, or **In Call (Red)** before dialing. | 
| **AI Voicemail Transcription** | FreeSWITCH voicemail `.wav` transcribed via Whisper/STT API and pushed to `/v1/voicemails`. | Staff read voicemail text + action summary inside Recents instead of dialing `*97`. | 
| **Background Reliability** | Android Foreground Service + `flutter_local_notifications` (`FLAG_INSISTENT`) + FCM/APNs push wake (`/v1/push/wake`). | Screen-off / locked incoming calls ring continuously and wake the device reliably. | 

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

## 5. UNIFIED FLUTTER PROJECT STRUCTURE (`C:\Projects\techskoop_cloud_pbx`)

```
C:\Projects\techskoop_cloud_pbx\
├── docs\
│   └── techskoop_cloud_ip_pbx_master_architecture_execution_plan.md
├── android\
│   └── app\
│       ├── build.gradle.kts              # AGP 9.1.0, Kotlin 2.4.0 compilerOptions, compileSdk 36, desugaring
│       └── src\main\
│           ├── AndroidManifest.xml       # INTERNET, RECORD_AUDIO, CAMERA, POST_NOTIFICATIONS, FOREGROUND_SERVICE_PHONE_CALL, USE_FULL_SCREEN_INTENT
│           └── kotlin\my\techskoop\techskoop_cloud_pbx\
│               └── MainActivity.kt
├── windows\                              # Windows Desktop runner, tel:/sip: URI protocol handler, tray/toast alerts
├── web\                                  # PWA manifest & WebRTC assets deployed to https://app.techskoop.my
├── lib\
│   ├── main.dart                         # App bootstrap, deep-link listener, theme, state injection, auth gate
│   ├── core\
│   │   ├── config\
│   │   │   └── api_config.dart           # Bootstrap endpoint (https://api.techskoop.my/v1/bootstrap), feature flags
│   │   ├── theme\
│   │   │   └── corporate_theme.dart      # Dynamic white-label branding + responsive mobile/desktop breakpoints
│   │   └── utils\
│   │       └── permission_guard.dart     # Runtime Mic, Camera, Notification & One UI battery checks
│   ├── models\
│   │   ├── bootstrap_config.dart       # Dynamic WSS URL, SIP domain, TURN servers, min/latest app version, flags
│   │   ├── tenant_session.dart         # JWT, RBAC role, bound extension, Magic QR token
│   │   ├── pbx_extension.dart          # Extension number, name, dept, BLF status (idle/ringing/busy), Follow-Me
│   │   ├── call_session_model.dart     # Call ID, direction, mediaType (audio/video/screen), parkSlot, WA metadata
│   │   ├── cdr_record.dart             # Direction, peer, timestamp, duration, disposition, recordingUrl, aiTranscript
│   │   └── whatsapp_thread.dart        # Customer phone, display name, last message, call permission state
│   ├── services\
│   │   ├── pbx_api_service.dart          # Bootstrap, Magic QR login, directory/BLF, park/flow toggles, CDRs, AI/WA APIs
│   │   ├── sip_webrtc_service.dart       # SIPUAHelper, multi-call map, audio/video/screenshare, hold, REFER, DTMF
│   │   ├── media_device_service.dart     # Speakerphone toggle (Mobile), Mic/Camera/Speaker picker (Desktop/Web)
│   │   ├── diagnostics_service.dart      # 6-step WSS/TURN/MOS quality check & *9196 audio echo test
│   │   ├── notification_service.dart     # Direction-safe Android full-screen ringtone alert + Windows toast
│   │   ├── call_history_service.dart     # Local shared_preferences CDR cache + API CDR & AI voicemail sync
│   │   └── background_keepalive.dart     # Android foreground service keepalive + FCM/APNs push token sync
│   ├── screens\
│   │   ├── auth\
│   │   │   ├── login_screen.dart         # Email/password + "Scan Magic QR Code" onboarding
│   │   │   └── ai_onboarding_screen.dart # Zero-touch AI PBX architect wizard
│   │   ├── shell\
│   │   │   └── workspace_shell.dart      # Adaptive NavigationRail (Windows/Web) + BottomNavigationBar (Mobile)
│   │   ├── calls\
│   │   │   ├── dialer_screen.dart        # Keypad, Audio/Video/WhatsApp dial toggle, Call Park lobby, Day/Night pill
│   │   │   ├── active_voice_screen.dart  # Mute, Hold, Speaker, Park, Transfer, DTMF, Upgrade-to-Video
│   │   │   ├── active_video_screen.dart  # Full-screen remote video, local PiP, ScreenShare, Camera flip/mute
│   │   │   └── incoming_call_overlay.dart# Caller/WA screen-pop, Answer Audio, Answer Video, Decline
│   │   ├── directory\
│   │   │   └── extensions_screen.dart    # Live BLF status board + 1-tap Audio/Video call or Blind Transfer
│   │   ├── history\
│   │   │   └── cdr_history_screen.dart   # All/Missed/Voicemail/WA filters, AI transcript, recording player, redial
│   │   ├── whatsapp\
│   │   │   └── whatsapp_inbox_screen.dart# Shared WhatsApp team inbox, Call Permission trigger, Click-to-Call
│   │   ├── admin\
│   │   │   ├── tenant_admin_screen.dart  # Extension CRUD, AI TTS IVR builder, Call Flows, DIDs, Audit Logs
│   │   │   └── reseller_portal_screen.dart# Partner tenant creation, seat quotas, white-label domain/logo
│   │   └── settings\
│   │       └── settings_screen.dart      # 1-Tap Network/MOS Self-Test, Magic QR share, Audio/Video tester, Logs
│   └── widgets\
│       ├── blf_status_badge.dart
│       ├── call_park_bar.dart
│       ├── crm_screen_pop_card.dart
│       └── call_quality_indicator.dart   # Live WebRTC RTT / jitter / packet-loss bars (RTCStatsReport)
└── pubspec.yaml

```

## 6. MASTER PHASED EXECUTION ROADMAP

### PHASE 1 — HTTPS Domains, WebRTC WSS (`7443`), Coturn & Portable `.env` (**COMPLETED**)

* \[x\] Nginx reverse proxies + Let's Encrypt SSL configured for `app.techskoop.my`, `api.techskoop.my`, and `pbx.techskoop.my`.

* \[x\] TLS/WSS enabled on port `7443` in FreeSWITCH `internal` profile; Coturn STUN/TURN active (`3478` / `5349`).

* \[x\] Centralized `/etc/techskoop/pbx.env` (`0600`) and verified backup/re-IP scripts.

### PHASE 2 — `techskoop-api` SaaS Database, AI Provisioner & WhatsApp Delivery (**COMPLETED**)

* \[x\] Applied `005_saas_control_plane.sql` to `techskoop_db` and seeded `NODE-01` (`pbx.techskoop.my`).

* \[x\] Built `/v1/provision/*`, `/v1/ai/*` (with `8kHz` mono PCM TTS `.wav` generator), `/v1/resellers/*`, `/v1/push/*`, and `/v1/webhooks/whatsapp`.

### PHASE 3 — Unified Flutter App Core Voice, UX Polish & Bootstrap Indirection (**IN PROGRESS**)

* \[x\] **Step 3.1:** Scaffolded clean Flutter project (`C:\Projects\techskoop_cloud_pbx`) across `web`, `windows`, `android`, and `ios`.

* \[x\] **Step 3.2:** Verified live two-way SIP/WebRTC voice call (`101` Windows <-> `102` Android `SM A325F`), direction-safe `flutter_local_notifications` alerting, and standalone Android release APK build (`AGP 9.1.0` + `Kotlin 2.4.0` + `compileSdk 36`).

* \[ \] **Step 3.3:** Add `/v1/bootstrap` indirection + Magic QR onboarding, refactor UI into responsive `WorkspaceShell` (`Dialer`, `Directory/BLF`, `Recents + AI Voicemail`, `WhatsApp`, `Admin/Settings`), add Speakerphone/Audio device selector, Hold, Call Park, Blind Transfer (`REFER`), 1-Tap Network/MOS Self-Test, and Android Foreground Service keepalive + FCM/APNs push wake.

### PHASE 4 — Enterprise HD Video, Screen Sharing, WhatsApp & Migration Tooling (**NEXT**)

* \[ \] **Step 4.1:** Enable `VP8`/`H.264` video codecs on FreeSWITCH and implement `active_video_screen.dart` (`RTCVideoRenderer` local PiP + remote HD stream, mid-call Audio-to-Video upgrade, and `getDisplayMedia` screen sharing).

* \[ \] **Step 4.2:** Configure FreeSWITCH SIP-TLS (`5061`) trunking to Meta WhatsApp Business Calling (`wa.meta.vc`) and add CRM Screen-Pop + Post-Call WhatsApp Follow-Up + `whatsapp_inbox_screen.dart`.

* \[ \] **Step 4.3:** Build `POST /v1/admin/tenants/:code/export` & `/import` migration endpoints, S3/object storage recording offload, full `tenant_admin` (extensions, AI TTS IVR, Day/Night Call Flows, DIDs, audit logs) and `reseller` management screens, and deploy updated release bundles to `app.techskoop.my`, Windows, and Android.

### PHASE 5 — Payment Gateway Activation (**FINAL STEP**)

* \[ \] **Step 5.1:** Connect Stripe / Malaysian FPX webhook into `techskoop-api` `subscriptions` billing adapter for automated plan upgrades and seat billing.