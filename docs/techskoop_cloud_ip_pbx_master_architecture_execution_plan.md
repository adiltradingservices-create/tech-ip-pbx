# TECHSKOOP CLOUD IP PBX — MASTER ARCHITECTURE & EXECUTION PLAN
**Version:** 1.1 (Live Progress Synced — Phase 2 Complete, Phase 3 In Progress)  
**Target Server:** `vmi3793718` (`217.15.162.79`)  
**Workspace Project:** `C:\Projects\techskoop_cloud_pbx` (Android, iOS, Windows, Web)  
**Scope:** End-User & White-Label Reseller Cloud PBX, Zero-Touch AI Automation, Unified Flutter App (Android, iOS, Windows, Web), Portable Multi-Server Architecture, and Deferred Payment Integration.

---

## 1. MANDATORY SERVER SAFETY & EXECUTION GUARDRAILS
To prevent any service interruption or server crash, **every future command and script MUST obey these five rules**:

1. **Protected Production Services (DO NOT TOUCH OR RESTART UNLESS EXPLICITLY SCOPED):**
   - `waha` (`127.0.0.1:3005`, webhook pointing to `mbpj` on `http://172.17.0.1:3000/api/waha/webhook` — keep container config untouched; use `techskoop-api` for outbound replies)
   - `mbpj` / `mbpj-api` (Port `8082` industrial telemetry service, `mbpj-cloud-monitor`, `mbpj-cloud-archive`)
   - `techskoop-api` (`techskoop-api.service` on port `4000` Node.js backend — only restart after `node --check` passes)
   - `techskoop_db` & `fusionpbx` PostgreSQL databases (always back up before migrations; never drop databases or truncate core FusionPBX tables)
   - `fusionpbx-freeswitch` & `fusionpbx-php` (already verified running; reload XML/modules via `fs_cli` instead of full container recreation whenever possible)
2. **Full-Path Commands Only:**
   - Never rely on relative paths (`./`) or assumed working directories. Every server file read, write, backup, or Docker command must use explicit full paths (e.g., `/opt/fusionpbx-docker/...`, `/opt/techskoop-api/...`, `/var/www/techskoop/...`).
3. **Backup-Before-Modify & Pre-Reload Validation:**
   - Always copy existing configuration files into `/root/backups/YYYY-MM-DD/` before modifying them.
   - Always run `nginx -t` before `systemctl reload nginx`.
   - Always run `node --check` and verify `https://api.techskoop.my/v1/health` after updating `techskoop-api`.
4. **No Destructive Global Commands:**
   - Strictly forbidden: `rm -rf` on shared directories, `docker system prune -a`, `iptables -F`, `ufw reset`, or global `chmod 777`.
5. **Single-Phase Execution:**
   - Execute one logical step at a time, verify output, and confirm service health before moving to the next step.

---

## 2. VERIFIED BASELINE ON VPS (`217.15.162.79`)
- **Core Voice Engine:** `fusionpbx-freeswitch` (`safarov/freeswitch`, `network_mode: host`, Docker healthcheck active) + `fusionpbx-php`.
- **SIP Profiles (`mod_sofia`):**
  - `internal` & `internal-ipv6`: `RUNNING` on TCP & UDP `5060`; WebRTC WSS active on `wss://pbx.techskoop.my:7443`.
  - `external` & `external-ipv6`: `RUNNING` on TCP & UDP `5080`.
- **Event Socket (`mod_event_socket`):** Bound to `127.0.0.1:8021` (`fs_cli` operational).
- **Database & CDRs:** PostgreSQL `fusionpbx` connected (`v_domains`, `v_extensions`, `v_ring_groups`, `v_ivr_menus`, `v_dialplans`, `v_xml_cdr` verified).
- **Security & Logs:** Fail2Ban `freeswitch` jail active (`backend = auto` watching `/var/log/freeswitch/freeswitch.log`), daily `logrotate` configured (`su root www-data`).
- **Centralized Server Config & Backup Scripts:** `/etc/techskoop/pbx.env` (`chmod 600`), `/usr/local/sbin/techskoop-pbx-backup.sh`, and `/usr/local/sbin/techskoop-pbx-reip.sh` verified.
- **Backend Bridge & SaaS API (`techskoop-api.service` on `127.0.0.1:4000`):** Active (`systemd`), connected to `techskoop_db` and `fusionpbx`, with `/v1/health`, `/v1/auth/login`, `/v1/fusionpbx/*`, `/v1/tenants`, `/v1/extensions`, `/v1/tickets`, `/v1/provision/*`, `/v1/ai/*`, `/v1/resellers/*`, `/v1/push/*`, and `/v1/webhooks/whatsapp` live.
- **Audio & TTS Runtime:** `espeak-ng`, `ffmpeg`, and `sox` installed; `/var/lib/freeswitch/recordings` writable (`33:33` / `www-data`), verified generating `8000 Hz`, 16-bit mono PCM `.wav` files.
- **Web Portal Directory:** `/var/www/techskoop` owned by `deploy:deploy` and served over HTTPS at `https://app.techskoop.my`.

---

## 3. DOMAIN, NETWORK & PORT TOPOLOGY

| Hostname | Hosting Location | Target / Port | Purpose |
| :--- | :--- | :--- | :--- |
| `techskoop.my` | External Web Host | External | Public marketing website & AI lead-capture widget |
| `app.techskoop.my` | VPS (`217.15.162.79`) | Nginx HTTPS (`443`) -> `/var/www/techskoop` | Unified Flutter Web Portal (End-User, Admin, Reseller) |
| `api.techskoop.my` | VPS (`217.15.162.79`) | Nginx HTTPS (`443`) -> `127.0.0.1:4000` | `techskoop-api` backend, AI engine, provisioning, push wake |
| `pbx.techskoop.my` | VPS (`217.15.162.79`) | Nginx HTTPS (`443`) + SIP (`5060`/`5080`) + WSS (`7443`) | FusionPBX admin UI, SIP domain/realm, WebRTC WSS endpoint |

### VPS Firewall & Service Port Map
- **HTTP / HTTPS:** `80/tcp`, `443/tcp` (Nginx reverse proxy & Let's Encrypt SSL)
- **SIP Signaling:** `5060/tcp+udp` (`internal`), `5080/tcp+udp` (`external`)
- **WebRTC SIP (WSS):** `7443/tcp` (FreeSWITCH `mod_sofia` TLS WebSocket)
- **NAT Traversal (Coturn):** `3478/tcp+udp`, `5349/tcp+udp` (STUN/TURN for mobile CGNAT)
- **RTP Media:** `16384-32768/udp` (Voice audio packets)
- **Internal Only (`127.0.0.1`):** `8021/tcp` (FreeSWITCH ESL), `5432/tcp` (PostgreSQL), `4000/tcp` (`techskoop-api`), `3005/tcp` (`waha`)

---

## 4. PORTABILITY & FUTURE SERVER MIGRATION DESIGN
1. **Domain-First Client Configuration:** All Flutter apps connect to `https://api.techskoop.my/v1` (configurable via `--dart-define=API_BASE_URL=...`) and receive dynamic `WSS` + time-limited HMAC Coturn credentials from `/v1/provision/webrtc-config`.
2. **Single `.env` Server Configuration:** Centralized in `/etc/techskoop/pbx.env` and loaded via `/opt/techskoop-api/src/config/pbxEnv.js`.
3. **Multi-Node Registry (`pbx_nodes` Table):** `NODE-01` (`pbx.techskoop.my` at `217.15.162.79`) seeded in `techskoop_db`.
4. **Database Separation:**
   - `techskoop_db`: SaaS control plane (`pbx_nodes`, `resellers`, `tenants`, `users`, `pbx_extensions`, `tickets`, `ai_onboarding_sessions`, `device_push_tokens`, `subscriptions`).
   - `fusionpbx`: Core multi-tenant telephony (`v_domains`, `v_extensions`, `v_ring_groups`, `v_ring_group_destinations`, `v_ivr_menus`, `v_ivr_menu_options`, `v_dialplans`, `v_xml_cdr`).

---

## 5. SAAS DATABASE SCHEMA (`techskoop_db`)
All 9 control-plane and operational tables are present in `techskoop_db` after migration `005_saas_control_plane.sql`:

1. **`pbx_nodes`:** `id`, `node_code` (`NODE-01`), `name`, `sip_domain`, `wss_url`, `stun_url`, `turn_url`, `turns_url`, `public_ip`, `esl_host`, `esl_port`, `pg_host`, `pg_port`, `pg_db`, `max_tenants`, `is_active`
2. **`resellers`:** `id`, `reseller_code`, `company_name`, `contact_email`, `contact_phone`, `custom_portal_domain`, `brand_logo_url`, `primary_color`, `seat_quota`, `seats_used`, `wholesale_plan`, `status`
3. **`tenants`:** Extended with `reseller_id`, `pbx_node_id`, `fusionpbx_domain_uuid`, `timezone`, `metadata_json`, `updated_at` alongside `code`, `company_name`, `contact_email`, `platforms`, `status`, `brand_color`, `sip_domain`, `extension_count`, `did_count`, `voice_channels`, `trunk_status`
4. **`users`:** Extended with `full_name`, `phone`, `reseller_id`, `extension_number`, `fusionpbx_extension_uuid`, `is_active`, `last_login_at`, `updated_at` alongside `tenant_code`, `email`, `password_hash`, `role` (`extension_user`, `tenant_admin`, `reseller`, `super_admin`)
5. **`pbx_extensions`:** Extended with `fusionpbx_extension_uuid`, `webrtc_enabled`, `transport` (`wss,tcp`)
6. **`tickets`:** Operational support/provisioning queue (`ticket_code`, `client_name`, `title`, `platform`, `priority`, `status`)
7. **`ai_onboarding_sessions`:** `id`, `session_code`, `channel` (`web` / `whatsapp` / `api`), `external_contact_id`, `contact_name`, `contact_phone`, `contact_email`, `account_type`, `business_profile_json`, `generated_pbx_plan_json`, `provisioning_status`, `tenant_code`, `error_message`
8. **`device_push_tokens`:** `id`, `user_id`, `device_id`, `platform` (`android`, `ios`, `windows`, `web`), `push_token`, `voip_token`, `app_version`, `is_active`, `updated_at`
9. **`subscriptions`:** `id`, `tenant_code`, `reseller_id`, `provider` (`trial` / `manual` / `stripe` / `fpx`), `plan_code`, `seat_count`, `billing_cycle`, `status`, `trial_ends_at`, `expires_at`

---

## 6. END-TO-END ZERO-TOUCH AI AUTOMATION PIPELINE
1. **AI Lead Capture & Intake:** Implemented across `POST /v1/ai/plan`, `POST /v1/ai/provision`, and `POST /v1/webhooks/whatsapp` (`PBX: Company | Email | Requirements`).
2. **AI PBX Architect (`src/services/aiArchitect.js`):** Generates structured extensions, ring groups, IVR digit mappings, and greeting copy (supports optional OpenAI JSON mode with deterministic fallback).
3. **Automated TTS Audio Prompt Generator (`src/services/ttsGenerator.js`):** Synthesizes `8000 Hz`, 16-bit mono PCM `.wav` files into `/var/lib/freeswitch/recordings/<sip_domain>/` via `espeak-ng` + `ffmpeg` (with optional cloud neural TTS hook).
4. **Automated FusionPBX Provisioner (`src/services/provisioner.js`):** Provisions `v_domains`, clones `user_exists` and `local_extension` dialplans, creates `v_extensions`, `v_ring_groups` + destinations + dialplan, `v_ivr_menus` + options + dialplan, creates portal/extension users in `techskoop_db`, activates `trial`/`manual` subscription, clears `/var/cache/fusionpbx`, and runs `reloadxml`.
5. **Instant Client Onboarding & AI Support:** WhatsApp webhook returns live portal URL, admin email, temporary password, SIP domain, and extensions; live SIP registration & active calls remain queryable via `/v1/fusionpbx/*`.

---

## 7. UNIFIED CROSS-PLATFORM CLIENT APP (FLUTTER)
- **Project Location:** `C:\Projects\techskoop_cloud_pbx` (clean VS Code workspace separate from prior project and `mbpj`).
- **Core Modules Built:** `lib/config/api_config.dart`, `lib/services/pbx_api_service.dart`, `lib/services/sip_webrtc_service.dart`, `lib/screens/login_screen.dart`, `lib/screens/ai_onboarding_screen.dart`, `lib/screens/softphone_screen.dart`, `lib/screens/dashboard_shell.dart`, `lib/main.dart`.
- **Pending Native & Production Polish:**
  - Android/iOS background VoIP push wake-up (`POST /v1/push/wake` + FCM/APNs VoIP PushKit + CallKit/ConnectionService).
  - Full role-specific management screens for `tenant_admin` (extension CRUD, TTS IVR prompt generator, ring groups, CDRs) and `reseller` (partner tenant creation, seat quotas, white-label branding).

---

## 8. STRICT PHASED BUILD ROADMAP & STATUS

### PHASE 1 — HTTPS Domains, WebRTC WSS (`7443`), Coturn & Portable `.env` (**COMPLETED**)
- [x] **Step 1.1:** Nginx reverse proxies + Let's Encrypt SSL configured for `app.techskoop.my`, `api.techskoop.my`, and `pbx.techskoop.my`.
- [x] **Step 1.2:** TLS/WSS enabled on port `7443` in FreeSWITCH `internal` profile with certificates in place.
- [x] **Step 1.3:** Coturn STUN/TURN configured (`3478` / `5349`) with HMAC shared secret.
- [x] **Step 1.4:** Centralized `/etc/techskoop/pbx.env` (`0600`) and verified `/usr/local/sbin/techskoop-pbx-backup.sh` + `techskoop-pbx-reip.sh`.

### PHASE 2 — `techskoop-api` SaaS Database, AI Provisioner & WhatsApp Delivery (**COMPLETED**)
- [x] **Step 2.1:** Applied `005_saas_control_plane.sql` to `techskoop_db` and seeded `NODE-01` (`pbx.techskoop.my`).
- [x] **Step 2.2:** Built `src/config/pbxEnv.js`, `src/services/billingAdapter.js`, `src/services/provisioner.js`, and `src/routes/provision.js` (`/v1/provision/me`, `/v1/provision/webrtc-config`, `/v1/provision/tenant`, `/v1/provision/nodes`).
- [x] **Step 2.3:** Built `src/services/ttsGenerator.js` (`8kHz` mono PCM `.wav`), `src/services/aiArchitect.js`, and `src/routes/ai.js` (`/v1/ai/plan`, `/v1/ai/provision`, `/v1/ai/tts`, `/v1/ai/sessions`).
- [x] **Step 2.4:** Built `src/services/pushWake.js`, `src/routes/resellers.js`, and `src/routes/saasHooks.js` (`/v1/resellers/branding`, `/v1/push/register`, `/v1/push/wake`, `/v1/webhooks/whatsapp`).

### PHASE 3 — Unified Flutter App (Android, iOS, Windows, Web) & Final Payment Hook (**IN PROGRESS**)
- [x] **Step 3.1:** Scaffolded clean VS Code Flutter project (`C:\Projects\techskoop_cloud_pbx`) across `web`, `windows`, `android`, and `ios` with RBAC bootstrap and white-label branding.
- [~] **Step 3.2:** Integrated `sip_ua` + `flutter_webrtc` with dynamic WSS/TURN config and fixed Windows compilation types; **pending** end-to-end live SIP call test, Android/iOS background VoIP PushKit/CallKit wiring, and full `/v1/push/wake` dispatch.
- [ ] **Step 3.3:** Expand Flutter UI screens for full `tenant_admin` (extensions, TTS IVR, CDRs) and `reseller` management, and deploy updated release bundle to `app.techskoop.my`.
- [ ] **Step 3.4 (Final Step):** Connect your chosen payment gateway (Stripe / Malaysian FPX) into the `subscriptions` billing adapter webhook.