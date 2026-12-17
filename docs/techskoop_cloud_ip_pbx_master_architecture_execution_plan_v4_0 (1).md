# TECHSKOOP CLOUD IP PBX — MASTER ARCHITECTURE, PROJECT STRUCTURE & EXECUTION PLAN

**Version:** 4.0 (Hybrid Voice + LiveKit HD Video SFU, Softphone UI Redesign, Real-Time Super Admin FusionPBX Operations, WhatsApp Integration & LHDN MyInvois e-Invoice Billing)  
**Target Server:** `vmi3793718` (`217.15.162.79` — 6 vCPUs, 17 GiB RAM)  
**Client Workspace:** `C:\Projects\techskoop_cloud_pbx` (Android, iOS, Windows Desktop, Web)  
**GitHub Repository:** `https://github.com/adiltradingservices-create/tech-ip-pbx.git` (`main` branch — `frontend/` & `backend/`)  
**Core Stack:** Flutter (`sip_ua`, `flutter_webrtc`, `livekit_client`, `flutter_local_notifications`, `audioplayers`, `shared_preferences`, `qr_flutter`, `mobile_scanner`, `web`), Node.js (`techskoop-api`), FusionPBX / FreeSWITCH (`wss://pbx.techskoop.my:7443`), LiveKit SFU + Redis (`wss://livekit.techskoop.my`), Coturn (STUN/TURN), WhatsApp Business Cloud / WAHA, LHDN MyInvois API

---

## 1. MANDATORY SERVER SAFETY & EXECUTION GUARDRAILS

To prevent any service interruption or server crash, **every server command and deployment script MUST obey these five rules**:

1. **Protected Production Services (DO NOT TOUCH OR RESTART UNLESS EXPLICITLY SCOPED):**
   * `waha` (`127.0.0.1:3005`, webhook pointing to `mbpj` on `http://172.17.0.1:3000/api/waha/webhook` — keep container config untouched; use `techskoop-api` for outbound replies).
   * `mbpj` / `mbpj-api` (Port `8082` industrial telemetry service, `mbpj-cloud-monitor`, `mbpj-cloud-archive` — strictly untouched across all PBX operations).
   * `techskoop-api` (`techskoop-api.service` on port `4000` Node.js backend — only restart after `node -c` / `node --check` passes).
   * `techskoop-livekit` & `techskoop-livekit-redis` (isolated Docker containers on `/opt/livekit` serving `wss://livekit.techskoop.my` — keep isolated from `mbpj` and FreeSWITCH).
   * `techskoop_db` & `fusionpbx` PostgreSQL databases (always back up before migrations; never drop databases or truncate core FusionPBX tables).
   * `fusionpbx-freeswitch` & `fusionpbx-php` (reload XML/modules via `fs_cli` instead of full container recreation whenever possible).
2. **Full-Path Commands Only:**
   * Never rely on relative paths (`./`) or assumed working directories. Every server file read, write, backup, or Docker command must use explicit full paths (e.g., `/opt/fusionpbx-docker/...`, `/opt/techskoop-api/...`, `/opt/livekit/...`, `/var/www/techskoop/...`).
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

## 2. END-TO-END HYBRID SYSTEM TOPOLOGY

```
+---------------------------------------------------------------------------------------------------+
|                             TECHSKOOP CLOUD PBX CLIENT (FLUTTER)                                  |
|  [Magic QR/Auth]  [SIP Audio Engine]  [LiveKit HD Video & Meet]  [Super Admin & LHDN Billing]     |
+------------+--------------------+--------------------+-------------------+------------------------+
             | HTTPS/REST + SSE   | SIP over WSS       | SFU WebRTC        | WSS/HTTPS
             v                    v                    v                   v
+------------------------+  +---------------------------+  +------------------------+  +------------+
|     techskoop-api      |  |  FusionPBX / FreeSWITCH   |  |   LiveKit SFU + Redis  |  |   Coturn   |
|  - /v1/health & /v1/*  |  |  - SIP Registrar / Proxy  |  |  - 720p/1080p SimCast  |  | STUN/TURN  |
|  - /v1/bootstrap       |  |  - fsDirectorySync XML    |  |  - 1-on-1 & Multi-Room |  +------------+
|  - /v1/livekit/token   |  |  - SIP MESSAGE Signaling  |  |  - Screen Share / PiP  |
|  - /v1/realtime/stream |  |  - ESL (`127.0.0.1:8021`)  |  +------------------------+
|  - /v1/fusionpbx/admin |  |  - SIP TLS Trunking (5061)|
|  - /v1/billing + LHDN  |  +-------------+-------------+
+------------+-----------+                | SIP TLS (`wa.meta.vc:5061`)
             |                            v
             |              +---------------------------+  +------------------------------------+
             +------------->|  WhatsApp Business Cloud  |  |    LHDN MyInvois API (Malaysia)    |
             | Graph API    |  - Customer VoIP Calls    |  |  - TIN Validation & UBL 2.1 JSON   |
             | / WAHA       |  - Chat & Screen-Pop      |  |  - Individual & Consolidated e-Inv   |
             +------------->+---------------------------+  +------------------------------------+
```

### Domain & Port Map (`217.15.162.79`)

| Hostname | Target / Port | Purpose | Status |
| :--- | :--- | :--- | :--- |
| `techskoop.my` | External Web Host | Public marketing website & AI lead-capture widget | Active |
| `app.techskoop.my` | Nginx HTTPS (`443`) -> `/var/www/techskoop` (`www-data:www-data`, `755`/`644`, SPA + `/v1/` -> `127.0.0.1:4000/v1/`) | Unified Flutter Web Portal (End-User, Tenant Admin, Reseller, Super Admin) & proxied `/v1/` API | **Verified Live** |
| `api.techskoop.my` | Nginx HTTPS (`443`) -> `127.0.0.1:4000` | `techskoop-api` backend, bootstrap config, LiveKit token minting, AI engine, provisioning, push wake, billing | **Verified Live** |
| `pbx.techskoop.my` | Nginx HTTPS (`443`) + SIP (`5060`/`5080`) + WSS (`7443`) | Unified SIP domain (`TSK-PBX`, extensions `101`–`103`), FusionPBX admin UI, WebRTC WSS & SIP `MESSAGE` signaling | **Verified Live** |
| `livekit.techskoop.my` | Nginx HTTPS/WSS (`443`) -> `127.0.0.1:7880` (`techskoop-livekit` + Redis) | Dedicated HD Video SFU (`720p/1080p`, Dynacast, AdaptiveStream, screen sharing, multi-party rooms) | **Verified Live** |

* **External Ports:** `80/tcp`, `443/tcp` (HTTPS/WSS), `5060/tcp+udp` (`internal` SIP), `5080/tcp+udp` (`external` SIP), `5061/tcp` (SIP-TLS / WhatsApp Trunk), `7443/tcp` (WebRTC WSS), `7881/tcp` & `50000-60000/udp` (LiveKit SFU WebRTC RTC media), `3478/tcp+udp` & `5349/tcp+udp` (Coturn STUN/TURN), `16384-32768/udp` (FreeSWITCH RTP audio media).
* **Localhost Only (`127.0.0.1`):** `8021/tcp` (FreeSWITCH ESL), `5432/tcp` (PostgreSQL), `4000/tcp` (`techskoop-api`), `7880/tcp` (LiveKit HTTP/WS), `3005/tcp` (`waha`).

---

## 3. VERIFIED INFRASTRUCTURE, REAL-TIME SYNC & ZERO-DOWNTIME ARCHITECTURE

### A. Verified VPS Baseline (`217.15.162.79` / `vmi3793718`)

* **Hybrid Voice + Video Media Split:**
  * **Voice & PSTN (`FreeSWITCH`):** `fusionpbx-freeswitch` (`safarov/freeswitch`, `network_mode: host`) + `fusionpbx-php` handles all SIP registrations, Opus/PCMU audio calls, call park, blind/warm transfers, IVRs, ring groups, and carrier trunks.
  * **HD Video & Multi-Party Rooms (`LiveKit SFU`):** Isolated Docker deployment at `/opt/livekit` (`techskoop-livekit` + `techskoop-livekit-redis`) behind Nginx SSL on `wss://livekit.techskoop.my`.
  * **SIP `MESSAGE` Video Signaling + Token Minting:** `POST /v1/livekit/token` in `/opt/techskoop-api/src/routes/livekit.js` mints 2-hour JWTs using `livekit-server-sdk`, while `SipWebRtcService` exchanges `livekit_invite`, `livekit_decline`, and `livekit_hangup` JSON payloads over existing FreeSWITCH SIP `MESSAGE` channels.
* **Real-Time XML Directory Sync (`fsDirectorySync.js`):** `/opt/techskoop-api/src/services/fsDirectorySync.js` writes `/etc/freeswitch/directory/techskoop_domains.xml` (`www-data:www-data`) from PostgreSQL (`fusionpbx` `v_domains` & `v_extensions`), maps `pbx.techskoop.my` (`TSK-PBX` extensions `101`, `102`, `103`), triggers `reloadxml`, and hooks into `provisioner.js`.
* **Real-Time Super Admin Sync Engine (Phase 4.2 Target):**
  * **FreeSWITCH ESL Event Listener (`127.0.0.1:8021`):** Subscribes to `CHANNEL_CREATE`, `CHANNEL_ANSWER`, `CHANNEL_HANGUP_COMPLETE`, `CUSTOM sofia::register`, `CUSTOM sofia::unregister`, and `HEARTBEAT` to stream live BLF registration states, active channels, and trunk status over SSE/WebSocket (`/v1/realtime/stream`) to `DashboardShell`.
  * **Bi-Directional FusionPBX Operations (`/v1/fusionpbx/admin/*`):** Full CRUD for Domains (`v_domains`), Extensions (`v_extensions`), Gateways/Trunks (`v_gateways`), Inbound DIDs & Outbound Routes (`v_dialplans`), Ring Groups (`v_ring_groups`), IVR Menus (`v_ivr_menus`), and live call control (`uuid_kill`, `uuid_transfer`, `eavesdrop`) without leaving the Techskoop UI.

### B. Database Separation (`techskoop_db` vs `fusionpbx`)

* **`techskoop_db` (SaaS Control Plane, Billing & LHDN e-Invoice):**
  * Core: `pbx_nodes`, `resellers`, `tenants` (extended with `tin`, `brn`, `sst_number`, `msic_code`, `billing_address`, `account_status`), `users`, `pbx_extensions`, `tickets`, `ai_onboarding_sessions`, `device_push_tokens`, `pbx_call_dispositions`.
  * Billing & MyInvois: `billing_plans`, `tenant_subscriptions`, `rate_cards`, `billing_ledger_items`, `invoices` (`subtotal`, `sst_amount`, `total_myr`, `payment_status`, `myinvois_uuid`, `myinvois_long_id`, `myinvois_status`, `validated_at`), `invoice_line_items`.
* **`fusionpbx` (Telephony Engine):**
  * `v_domains`, `v_extensions`, `v_gateways`, `v_ring_groups`, `v_ring_group_destinations`, `v_ivr_menus`, `v_ivr_menu_options`, `v_dialplans`, `v_xml_cdr`.

---

## 4. CORPORATE & CUSTOMER-FRIENDLY APPLICATION FEATURES

### A. Effortless Customer Onboarding & Self-Service

| Feature | Technical Implementation | Customer Benefit | Status |
| :--- | :--- | :--- | :--- |
| **Magic QR Generator, PNG Export & Mobile Scanner** | `QrImageView` + `QrPainter` (`techskoop_pbx_ext_<ext>_qr.png` export) in `DashboardShell`, `MobileScanner` camera scanner + paste-token fallback in `LoginScreen`. | Admins generate or download a labeled QR card for any extension; mobile staff scan one QR code to bind extension, WSS, TURN, and branding automatically. | **DONE** |
| **1-Tap Network & Echo Self-Test (`*9196`)** | `_showNetworkSelfTestDialog()` in `SoftphoneScreen` probing `/v1/bootstrap` RTT latency, SIP/WSS registration state, STUN/TURN ICE availability, MOS quality score, and 1-tap `*9196` loopback dial. | Displays a plain-English **MOS Call Quality Score (1.0–5.0)** and lets staff test mic, speaker, and RTP audio in one tap. | **DONE** |
| **Visual Call Park & Pickup** | FreeSWITCH `valet_park` slots (`*5901`–`*5904`) surfaced in `SoftphoneScreen`. | Place a caller in a parking slot and let any colleague pick it up in 1 tap. | **DONE** |

### B. Enterprise Voice & Redesigned LiveKit HD Video Softphone

| Feature | Technical Implementation | User Experience | Status |
| :--- | :--- | :--- | :--- |
| **Dedicated LiveKit HD Video SFU (`wss://livekit.techskoop.my`)** | `livekit_client: ^2.13.2` + `LiveKitVideoRoomSheet` (`720p@16:9` AdaptiveStream/Dynacast, local PiP preview, camera on/off, front/back flip, screen share, participant counter, Copy Room ID). | Crystal-clear 1-on-1 and multi-party HD video calls without loading FreeSWITCH audio workers. | **WIRED (BUILD/TEST NEXT)** |
| **1-Tap Voice → HD Video Escalation** | `_upgradeActiveCallToLiveKitVideo` in `SoftphoneScreen` sending `livekit_invite` over SIP `MESSAGE`, opening `LiveKitVideoRoomSheet`, and cleanly hanging up the audio leg. | Upgrade any live voice call into an HD video session in one tap with zero audio echo. | **WIRED (BUILD/TEST NEXT)** |
| **Instant HD Video Meeting Hub** | `_showVideoMeetingHubDialog` in `_buildExecutiveLineBar` launching named or instant multi-party LiveKit rooms with shareable Room IDs. | Sales and support teams start or join group video meetings directly from the softphone header. | **WIRED (BUILD/TEST NEXT)** |
| **Enterprise Voice Controls & Lock-Screen Alerting** | Idempotent WSS registration (`_activeSessionKey`), lifecycle resume reconnect, `Importance.max` notification channel, `audioplayers` ringtone `AudioContext`, Hold, Mute, DTMF, Blind/Warm Transfer, Speaker/Audio selector, AI Voicemail inbox. | Reliable incoming call wakeups on locked phones and full desk-phone call control on Windows, Web, Android, and iOS. | **DONE** |

### C. Super Admin Real-Time FusionPBX Operations, WhatsApp & LHDN MyInvois Billing

1. **Super Admin Full FusionPBX Operations & Live Dashboard (`Phase 4.2`):**
   * Real-time telemetry bar (Active FreeSWITCH Voice Calls, Active LiveKit Video Rooms, Online Extensions, Trunk Registration Health, VPS Load) fed by `/v1/realtime/stream`.
   * Full management console for Domains, SIP Trunks/Gateways, Inbound DIDs & Outbound Routes, Ring Groups, IVRs, and Live Switchboard (`Eavesdrop`, `Whisper`, `Barge`, `Transfer`, `Hangup`).
2. **Corporate WhatsApp Integration (`Phase 4.3`):**
   * Track 1: FreeSWITCH SIP-TLS (`5061`) trunking to Meta WhatsApp Business Calling (`wa.meta.vc`).
   * Track 2: Unified WhatsApp Team Inbox, incoming caller CRM screen-pop, and 1-tap post-call / missed-call WhatsApp follow-up via `techskoop-api` (keeping `waha` container untouched).
3. **Accounts, Prorated Extension Billing & LHDN MyInvois e-Invoice (`Phase 5.1`):**
   * Automated monthly billing cycle metering active/prorated seats from `pbx_extensions` + rated outbound PSTN minutes from `v_xml_cdr`.
   * Full **LHDN MyInvois API** integration: Buyer TIN/BRN validation, UBL 2.1 JSON signing, Individual e-Invoice submission (B2B / `> RM10,000`), Monthly Consolidated e-Invoice (`EI00000000010`), Credit Notes (`02`), 72-hour cancellation, and official MyInvois verification QR rendering on PDF invoices.

---

## 5. UNIFIED PROJECT STRUCTURE (`C:\Projects\techskoop_cloud_pbx`, GitHub `tech-ip-pbx`, & VPS `/opt/techskoop-api`)

```
C:\Projects\techskoop_cloud_pbx\  (synced to C:\Projects\tech-ip-pbx-git\frontend\)
├── docs\
│   └── techskoop_cloud_ip_pbx_master_architecture_project_structure.md
├── release_bundle\                       # Packaged release outputs (gitignored)
├── android\                              # [DONE] AGP 9.1.0, Kotlin 2.4.0, compileSdk 36, lock-screen & camera permissions
├── windows\                              # [DONE] Windows Desktop runner
├── web\                                  # [DONE] PWA deployed to /var/www/techskoop (https://app.techskoop.my)
├── lib\
│   ├── main.dart                         # [DONE] App bootstrap (/v1/bootstrap + /provision/me), auth gate, DashboardShell / LoginScreen
│   ├── config\
│   │   └── api_config.dart               # [DONE] BootstrapConfig model + API_BASE_URL (default https://app.techskoop.my/v1)
│   ├── theme\
│   │   └── corporate_theme.dart          # [DONE] Dynamic white-label branding + light/dark themes & responsive helpers
│   ├── services\
│   │   ├── pbx_api_service.dart          # [DONE] Auth, bootstrap, branding, /provision/me, requestLiveKitToken, calls, analytics, CRM, voicemails, push token
│   │   ├── sip_webrtc_service.dart       # [DONE] SIPUAHelper/WebRTC audio + SIP MESSAGE LiveKit signaling (sendLiveKitSignal / onNewMessage)
│   │   ├── web_process_stub.dart         # [DONE] Web stub for dart:io Process/Platform
│   │   ├── web_qr_export_stub.dart       # [DONE] Native IO QR PNG saver
│   │   └── web_qr_export_web.dart        # [DONE] Wasm-safe package:web Blob QR PNG download
│   ├── widgets\
│   │   └── livekit_video_room_sheet.dart # [DONE] Full-screen LiveKit 720p HD video room, local PiP, camera flip, screen share, Copy Room ID
│   └── screens\
│       ├── dashboard_shell.dart          # [DONE -> UPGRADING IN PHASE 4.2] Main workspace shell, resume reconnect, Magic QR, Super Admin console
│       ├── login_screen.dart             # [DONE] Email/password sign-in, MobileScanner QR camera onboarding, Paste Magic Token
│       ├── softphone_screen.dart         # [DONE] Dialpad, Team BLF, Call Park, Transfer, LiveKit HD Video, Voice->Video Escalation, Meeting Hub, *9196 Self-Test
│       ├── recents_screen.dart           # [DONE] Call history & disposition log view
│       ├── voicemail_inbox_view.dart     # [DONE] Voicemail list, streaming audio player & delete controls
│       ├── supervisor_wallboard_view.dart# [DONE] Live KPIs, active channels, disposition filters, CSV export
│       └── ai_onboarding_screen.dart     # [DONE] Zero-touch AI PBX architect wizard
└── pubspec.yaml                          # [UPDATED] sip_ua 1.1.0, flutter_webrtc ^1.6.3, livekit_client ^2.13.2, http ^1.3.0, uuid ^4.5.3

/opt/techskoop-api/ (VPS 217.15.162.79 — synced to C:\Projects\tech-ip-pbx-git\backend\)
├── sql\
│   ├── schema.sql
│   ├── 002_ip_pbx.sql
│   ├── 003_pbx_extensions.sql
│   ├── 004_ensure_pbx_columns.sql
│   └── 005_saas_control_plane.sql
└── src\
    ├── server.js                         # [DONE] Express REST API on port 4000 (/v1/health, /v1/bootstrap, /v1/auth/login, /v1/livekit, /v1/fusionpbx/*, /v1/tenants, /v1/extensions, /v1/tickets)
    ├── db.js                             # [DONE] PostgreSQL pool for techskoop_db
    ├── config\pbxEnv.js                  # [DONE] Centralized /etc/techskoop/pbx.env loader
    ├── middleware\auth.js                # [DONE] JWT requireAuth middleware
    ├── routes\
    │   ├── ai.js                         # [DONE] /v1/ai/plan, /provision, /tts, /sessions
    │   ├── livekit.js                    # [DONE] POST /v1/livekit/token (livekit-server-sdk JWT generator)
    │   ├── phase2_softphone.js           # [DONE] /v1/voicemails, /crm/lookup, /calls/disposition, /calls/analytics
    │   ├── provision.js                  # [DONE] /v1/provision/me, /webrtc-config, /tenant, /nodes
    │   ├── resellers.js                  # [DONE] /v1/resellers/branding, CRUD, /tenants
    │   └── saasHooks.js                  # [DONE] /v1/push/register, /v1/push/wake, /v1/webhooks/whatsapp
    └── services\
        ├── aiArchitect.js                # [DONE] AI PBX planner & provisioner
        ├── billingAdapter.js             # [DONE -> EXPANDING IN PHASE 5.1] Subscription, CDR rating & LHDN MyInvois adapter
        ├── fsDirectorySync.js            # [DONE] PostgreSQL v_domains/v_extensions -> /etc/freeswitch/directory/techskoop_domains.xml + reloadxml
        ├── fusionpbx_bridge.js           # [DONE] Local fs_cli execution, active calls, registrations
        ├── provisioner.js                # [DONE] Tenant/extension provisioning, fsDirectorySync hook & AI TTS WAV generation
        ├── pushWake.js                   # [DONE] device_push_tokens upsert & incoming call wake dispatcher
        └── ttsGenerator.js               # [DONE] espeak-ng + ffmpeg + sox 8kHz mono PCM WAV generator
```

---

## 6. MASTER PHASED EXECUTION ROADMAP & LIVE PROGRESS

| Phase | Step | Description | Status |
| :--- | :--- | :--- | :--- |
| **Phase 1: Core Infrastructure** | **Step 1.1 – 1.3** | Configure Nginx SSL reverse proxies (`app`, `api`, `pbx`), FreeSWITCH WSS (`7443`), Coturn STUN/TURN (`3478`/`5349`), Fail2Ban jail, `/etc/techskoop/pbx.env`, and backup/re-IP scripts. | **COMPLETED** |
| **Phase 2: SaaS Backend & AI Engine** | **Step 2.1 – 2.2** | Apply `005_saas_control_plane.sql`, seed `NODE-01`, and build `/v1/provision/*`, `/v1/ai/*` (with `8kHz` mono TTS `.wav`), `/v1/resellers/*`, `/v1/push/*`, `/v1/fusionpbx/calls`, and `/v1/calls/analytics`. | **COMPLETED** |
| **Phase 3: Unified Client & Stabilization** | **Step 3.1 – 3.3c** | Scaffold Flutter client, verify two-way SIP/WebRTC voice (`101` <-> `102`), deploy `/var/www/techskoop`, create `fsDirectorySync.js`, wire lock-screen `Importance.max` notifications + ringtone `AudioContext`, Magic QR generator/scanner/PNG export, push registration, resume reconnect, and `*9196` self-test. | **COMPLETED** |
| **Phase 4: LiveKit HD Video & Softphone Redesign** | **Step 4.1a** | Deploy isolated LiveKit SFU + Redis Docker stack at `/opt/livekit` behind Nginx SSL (`wss://livekit.techskoop.my`) and implement `POST /v1/livekit/token` in `/opt/techskoop-api/src/routes/livekit.js`. | **COMPLETED** |
| **Phase 4: LiveKit HD Video & Softphone Redesign** | **Step 4.1b** | Integrate `livekit_client` (`LiveKitVideoRoomSheet`), SIP `MESSAGE` video invite/hangup signaling, 1-tap Voice → Video escalation, and Instant HD Meeting Hub in `SoftphoneScreen` (`0` analyzer issues). | **COMPLETED (CODE)** |
| **Phase 4: LiveKit HD Video & Softphone Redesign** | **Step 4.1c** | Align `livekit_client: ^2.13.2` + `flutter_webrtc: ^1.6.3`, compile Windows EXE (`101`) & Android APK (`102`), and verify 30+ second two-way audio, direct HD video, Voice → Video escalation, and multi-party room calls. | **ACTIVE / NEXT** |
| **Phase 4: Super Admin FusionPBX & Dashboard** | **Step 4.2** | Build FreeSWITCH ESL (`127.0.0.1:8021`) real-time event stream (`/v1/realtime/stream`), full `/v1/fusionpbx/admin/*` CRUD (Domains, Trunks/Gateways, DIDs, Ring Groups, IVRs, Live Switchboard), and redesign `DashboardShell` for `super_admin` operations. | **PENDING** |
| **Phase 4: Corporate WhatsApp Integration** | **Step 4.3** | Configure FreeSWITCH SIP-TLS (`5061`) trunking to Meta WhatsApp Business Calling (`wa.meta.vc`) and add CRM Screen-Pop + Post-Call WhatsApp Follow-Up + unified WhatsApp Team Inbox (`waha` container untouched). | **PENDING** |
| **Phase 5: Accounts, Billing & LHDN e-Invoice** | **Step 5.1** | Implement `billing_plans`, `tenant_subscriptions`, automated monthly extension proration + CDR PSTN rating, Stripe/FPX payment webhooks, and full **LHDN MyInvois API** e-Invoice submission (TIN validation, UBL 2.1 signing, Individual & Consolidated e-Invoices, Credit Notes, and MyInvois QR code on PDF receipts). | **PENDING** |