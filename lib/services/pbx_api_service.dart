import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../config/api_config.dart';

typedef JsonMap = Map<String, dynamic>;
typedef HeaderMap = Map<String, String>;

class PbxApiService {
  static const _tokenKey = 'techskoop_pbx_jwt';
  static const _crmWebhookKey = 'techskoop_pbx_crm_webhook';
  static const _localNotesKey = 'techskoop_pbx_call_notes_v1';
  static void Function()? onUnauthorized;
  static bool _handlingUnauthorized = false;

  Future<String?> getToken() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_tokenKey);
  }

  Future<void> saveToken(String token) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_tokenKey, token);
  }

  Future<void> clearToken() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_tokenKey);
  }

  Future<String> getCrmWebhookUrl() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_crmWebhookKey) ?? '';
  }

  Future<void> saveCrmWebhookUrl(String url) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_crmWebhookKey, url.trim());
  }

  Future<HeaderMap> _headers({bool auth = true}) async {
    final headers = <String, String>{'Content-Type': 'application/json'};
    if (auth) {
      final token = await getToken();
      if (token != null && token.isNotEmpty) {
        headers['Authorization'] = 'Bearer $token';
      }
    }
    return headers;
  }

  JsonMap _decode(http.Response res) {
    final trimmed = res.body.trim();
    JsonMap data = <String, dynamic>{};
    if (trimmed.isNotEmpty) {
      if (trimmed.startsWith('<')) {
        throw Exception(
          'Expected JSON from server but received HTML (${res.statusCode})',
        );
      }
      final decoded = jsonDecode(trimmed);
      if (decoded is JsonMap) {
        data = decoded;
      }
    }
    if (res.statusCode >= 400) {
      if (res.statusCode == 401 && !_handlingUnauthorized) {
        _handlingUnauthorized = true;
        clearToken().whenComplete(() {
          try {
            onUnauthorized?.call();
          } finally {
            _handlingUnauthorized = false;
          }
        });
      }
      final detail =
          (data['error'] ?? data['message'] ?? 'Request failed (${res.statusCode})')
              .toString();
      final reason = data['reason']?.toString();
      throw Exception(
        reason != null && reason.isNotEmpty ? '$detail [$reason]' : detail,
      );
    }
    return data;
  }

  Future<BootstrapConfig> fetchBootstrap() async {
    try {
      final res = await http
          .get(
            Uri.parse('${ApiConfig.baseUrl}/bootstrap'),
            headers: await _headers(auth: false),
          )
          .timeout(const Duration(seconds: 6));
      final data = _decode(res);
      return BootstrapConfig.fromJson(data);
    } catch (_) {
      return const BootstrapConfig();
    }
  }

  Future<JsonMap> fetchBranding(String hostDomain) async {
    final domain = hostDomain.isEmpty ? 'app.techskoop.my' : hostDomain;
    final uri = Uri.parse('${ApiConfig.baseUrl}/resellers/branding')
        .replace(queryParameters: {'domain': domain});
    final res = await http.get(uri, headers: await _headers(auth: false));
    return _decode(res);
  }

  Future<JsonMap> login(String email, String password) async {
    final res = await http.post(
      Uri.parse('${ApiConfig.baseUrl}/auth/login'),
      headers: await _headers(auth: false),
      body: jsonEncode({'email': email.trim(), 'password': password}),
    );
    final data = _decode(res);
    if (data['token'] != null) {
      await saveToken(data['token'] as String);
    }
    return data;
  }

  Future<JsonMap> extensionLogin({
    required String sipDomain,
    required String extensionNumber,
    required String sipPassword,
  }) async {
    final res = await http.post(
      Uri.parse('${ApiConfig.baseUrl}/auth/extension-login'),
      headers: await _headers(auth: false),
      body: jsonEncode({
        'sip_domain': sipDomain.trim(),
        'extension_number': extensionNumber.trim(),
        'sip_password': sipPassword.trim(),
      }),
    );
    final data = _decode(res);
    if (data['token'] != null) {
      await saveToken(data['token'] as String);
    }
    return data;
  }

  Future<JsonMap> saveTenantBranding(
    int tenantId,
    Map<String, dynamic> branding,
  ) async {
    final res = await http.patch(
      Uri.parse('${ApiConfig.baseUrl}/tenants/$tenantId/branding'),
      headers: await _headers(),
      body: jsonEncode({'branding': branding}),
    );
    return _decode(res);
  }

  Future<JsonMap> updateTenantWhitelist(
    int tenantId, {
    required String planTier,
    required Map<String, bool> planWhitelist,
  }) async {
    final res = await http.patch(
      Uri.parse('${ApiConfig.baseUrl}/tenants/$tenantId/whitelist'),
      headers: await _headers(),
      body: jsonEncode({
        'plan_tier': planTier,
        'plan_whitelist': planWhitelist,
      }),
    );
    return _decode(res);
  }

  Future<JsonMap> fetchOpsTelemetry() async {
    final res = await http.get(
      Uri.parse('${ApiConfig.baseUrl}/ops/telemetry'),
      headers: await _headers(),
    );
    return _decode(res);
  }

  Future<JsonMap> triggerSelfHealSweep() async {
    final res = await http.post(
      Uri.parse('${ApiConfig.baseUrl}/ops/self-heal'),
      headers: await _headers(),
    );
    return _decode(res);
  }

  Future<JsonMap> activateTenantPlan({
    required String tenantCode,
    required String planTier,
    String provider = 'fpx',
    int seatCount = 10,
    int durationDays = 30,
  }) async {
    final res = await http.post(
      Uri.parse('${ApiConfig.baseUrl}/ops/subscriptions/activate'),
      headers: await _headers(),
      body: jsonEncode({
        'tenant_code': tenantCode,
        'plan_tier': planTier,
        'provider': provider,
        'seat_count': seatCount,
        'duration_days': durationDays,
      }),
    );
    return _decode(res);
  }

  Future<JsonMap> fetchMyInvoisDocument(String tenantCode) async {
    final res = await http.get(
      Uri.parse('${ApiConfig.baseUrl}/ops/invoices/$tenantCode'),
      headers: await _headers(),
    );
    return _decode(res);
  }

  Future<JsonMap> fetchGrowthFunnel() async {
    final res = await http.get(
      Uri.parse('${ApiConfig.baseUrl}/growth/funnel'),
      headers: await _headers(),
    );
    return _decode(res);
  }

  Future<JsonMap> fetchWorkspaceBootstrap() async {
    final res = await http.get(
      Uri.parse('${ApiConfig.baseUrl}/provision/me'),
      headers: await _headers(),
    );
    return _decode(res);
  }

  Future<JsonMap> fetchWebRtcConfig({
    String? sipDomain,
    String? extension,
  }) async {
    final query = <String, String>{};
    if (sipDomain != null && sipDomain.isNotEmpty) {
      query['sip_domain'] = sipDomain;
    }
    if (extension != null && extension.isNotEmpty) {
      query['extension'] = extension;
    }

    final uri = Uri.parse('${ApiConfig.baseUrl}/provision/webrtc-config')
        .replace(queryParameters: query.isEmpty ? null : query);
    final res = await http.get(uri, headers: await _headers());
    return _decode(res);
  }

  Future<JsonMap> fetchFusionPbxStatus() async {
    final res = await http.get(
      Uri.parse('${ApiConfig.baseUrl}/fusionpbx/status'),
      headers: await _headers(),
    );
    return _decode(res);
  }

  Future<List<dynamic>> fetchTenants() async {
    final res = await http.get(
      Uri.parse('${ApiConfig.baseUrl}/tenants'),
      headers: await _headers(),
    );
    final data = _decode(res);
    return (data['tenants'] as List<dynamic>?) ?? [];
  }

  Future<List<dynamic>> fetchCallRecordings({String? domain}) async {
    final q = (domain != null && domain.trim().isNotEmpty)
        ? '?limit=100&domain=${Uri.encodeQueryComponent(domain.trim())}'
        : '?limit=100';
    for (final endpoint in ['/recordings$q', '/fusionpbx/cdr$q']) {
      try {
        final res = await http.get(
          Uri.parse('${ApiConfig.baseUrl}$endpoint'),
          headers: await _headers(),
        );
        if (res.statusCode >= 200 && res.statusCode < 300) {
          final data = _decode(res);
          final rawList = (data['cdr'] ??
              data['recordings'] ??
              data['records'] ??
              data['items']) as List<dynamic>?;
          if (rawList != null) {
            return rawList;
          }
        }
      } catch (_) {}
    }
    return [];
  }

  Future<List<dynamic>> fetchExtensions() async {
    final res = await http.get(
      Uri.parse('${ApiConfig.baseUrl}/extensions'),
      headers: await _headers(),
    );
    final data = _decode(res);
    return (data['extensions'] as List<dynamic>?) ?? [];
  }

  Future<JsonMap> createAiPbxPlan({
    required String companyName,
    required String contactEmail,
    required String prompt,
  }) async {
    final res = await http.post(
      Uri.parse('${ApiConfig.baseUrl}/ai/plan'),
      headers: await _headers(auth: false),
      body: jsonEncode({
        'channel': 'web',
        'company_name': companyName.trim(),
        'contact_email': contactEmail.trim(),
        'prompt': prompt.trim(),
      }),
    );
    return _decode(res);
  }

  Future<JsonMap> executeAiProvisioning({
    required String sessionCode,
    String? contactEmail,
  }) async {
    final res = await http.post(
      Uri.parse('${ApiConfig.baseUrl}/ai/provision'),
      headers: await _headers(auth: false),
      body: jsonEncode({
        'session_code': sessionCode,
        if (contactEmail != null && contactEmail.isNotEmpty)
          'contact_email': contactEmail.trim(),
      }),
    );
    return _decode(res);
  }

  Future<List<JsonMap>> fetchVoicemails({
    String? sipDomain,
    String? extension,
  }) async {
    try {
      final query = <String, String>{};
      if (sipDomain != null && sipDomain.isNotEmpty) {
        query['sip_domain'] = sipDomain;
      }
      if (extension != null && extension.isNotEmpty) {
        query['extension'] = extension;
      }
      final uri = Uri.parse('${ApiConfig.baseUrl}/voicemails')
          .replace(queryParameters: query.isEmpty ? null : query);
      final res = await http.get(uri, headers: await _headers());
      final data = _decode(res);
      final list = (data['voicemails'] as List<dynamic>?) ?? [];
      return list.whereType<JsonMap>().toList();
    } catch (_) {
      return [];
    }
  }

  Future<bool> deleteVoicemail(String voicemailId) async {
    try {
      final res = await http.delete(
        Uri.parse('${ApiConfig.baseUrl}/voicemails/$voicemailId'),
        headers: await _headers(),
      );
      return res.statusCode < 400;
    } catch (_) {
      return false;
    }
  }

  Future<JsonMap?> lookupCallerCrm(String phoneNumber) async {
    final clean = phoneNumber.trim();
    if (clean.isEmpty) return null;

    final localNotes = await getLocalCallNotes();
    final matchingLocal = localNotes.where((n) => n['peer'] == clean).toList();

    try {
      final uri = Uri.parse('${ApiConfig.baseUrl}/crm/lookup')
          .replace(queryParameters: {'phone': clean});
      final res = await http
          .get(uri, headers: await _headers())
          .timeout(const Duration(seconds: 3));
      if (res.statusCode < 400 && res.body.isNotEmpty) {
        final remote = jsonDecode(res.body) as JsonMap;
        if (matchingLocal.isNotEmpty) {
          remote['last_note'] = matchingLocal.first['notes'];
          remote['last_tag'] = matchingLocal.first['disposition'];
        }
        return remote;
      }
    } catch (_) {}

    if (matchingLocal.isNotEmpty) {
      return {
        'contact_name': matchingLocal.first['contact_name'] ?? clean,
        'company': matchingLocal.first['company'] ?? 'Returning Caller',
        'last_tag': matchingLocal.first['disposition'],
        'last_note': matchingLocal.first['notes'],
      };
    }
    return null;
  }

  Future<List<JsonMap>> getLocalCallNotes() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_localNotesKey);
    if (raw == null || raw.isEmpty) return [];
    final decoded = jsonDecode(raw) as List<dynamic>;
    return decoded.whereType<JsonMap>().toList();
  }

  Future<void> submitCallDisposition({
    required String peer,
    required String direction,
    required int durationSeconds,
    required String disposition,
    required String notes,
    String? contactName,
    String? company,
    String? sipDomain,
    String? extension,
  }) async {
    final payload = <String, dynamic>{
      'peer': peer,
      'direction': direction,
      'duration_seconds': durationSeconds,
      'disposition': disposition,
      'notes': notes.trim(),
      'contact_name': ?contactName?.trim(),
      'company': ?company?.trim(),
      'sip_domain': ?sipDomain,
      'extension': ?extension,
      'logged_at': DateTime.now().toIso8601String(),
    };

    final prefs = await SharedPreferences.getInstance();
    final existing = await getLocalCallNotes();
    existing.insert(0, payload);
    if (existing.length > 100) {
      existing.removeRange(100, existing.length);
    }
    await prefs.setString(_localNotesKey, jsonEncode(existing));

    try {
      await http.post(
        Uri.parse('${ApiConfig.baseUrl}/calls/disposition'),
        headers: await _headers(),
        body: jsonEncode(payload),
      );
    } catch (_) {}

    final webhookUrl = await getCrmWebhookUrl();
    if (webhookUrl.isNotEmpty) {
      try {
        await http.post(
          Uri.parse(webhookUrl),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode(payload),
        );
      } catch (_) {}
    }
  }

  Future<JsonMap> fetchLiveActiveCalls() async {
    try {
      final res = await http.get(
        Uri.parse('${ApiConfig.baseUrl}/fusionpbx/calls'),
        headers: await _headers(),
      );
      return _decode(res);
    } catch (_) {
      return {'calls': [], 'count': 0};
    }
  }

  Future<JsonMap> fetchCallAnalytics({String? sipDomain}) async {
    try {
      final query = <String, String>{};
      if (sipDomain != null && sipDomain.isNotEmpty) {
        query['sip_domain'] = sipDomain;
      }
      final uri = Uri.parse('${ApiConfig.baseUrl}/calls/analytics')
          .replace(queryParameters: query.isEmpty ? null : query);
      final res = await http.get(uri, headers: await _headers());
      return _decode(res);
    } catch (_) {
      return {
        'summary': {
          'total_logged_calls': 0,
          'total_duration_seconds': 0,
          'avg_duration_seconds': 0,
          'inbound_count': 0,
          'outbound_count': 0,
        },
        'dispositions': [],
        'recent_dispositions': [],
      };
    }
  }

  Future<void> registerDevicePushToken({
    required String platform,
    String? pushToken,
    String? voipToken,
    String appVersion = '1.0.0',
  }) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      var deviceId = prefs.getString('techskoop_pbx_device_id') ?? '';
      if (deviceId.isEmpty) {
        deviceId = '${platform}_${DateTime.now().millisecondsSinceEpoch}';
        await prefs.setString('techskoop_pbx_device_id', deviceId);
      }
      await http
          .post(
            Uri.parse('${ApiConfig.baseUrl}/push/register'),
            headers: await _headers(),
            body: jsonEncode({
              'device_id': deviceId,
              'platform': platform,
              if (pushToken != null && pushToken.isNotEmpty) 'push_token': pushToken,
              if (voipToken != null && voipToken.isNotEmpty) 'voip_token': voipToken,
              'app_version': appVersion,
            }),
          )
          .timeout(const Duration(seconds: 8));
    } catch (_) {}
  }

  Future<JsonMap> requestLiveKitToken({
    required String roomName,
    String? participantIdentity,
    String? participantName,
  }) async {
    final res = await http
        .post(
          Uri.parse('${ApiConfig.baseUrl}/livekit/token'),
          headers: await _headers(auth: true),
          body: jsonEncode({
            'room_name': roomName,
            if (participantIdentity != null && participantIdentity.isNotEmpty)
              'participant_identity': participantIdentity,
            if (participantName != null && participantName.isNotEmpty)
              'participant_name': participantName,
          }),
        )
        .timeout(const Duration(seconds: 8));
    return _decode(res);
  }

  Future<JsonMap> fetchCompanyProfile() async {
    final res = await http.get(
      Uri.parse('${ApiConfig.baseUrl}/accounts/company-profile'),
      headers: await _headers(),
    );
    return _decode(res);
  }

  Future<JsonMap> saveCompanyProfile(Map<String, dynamic> body) async {
    final res = await http.put(
      Uri.parse('${ApiConfig.baseUrl}/accounts/company-profile'),
      headers: await _headers(),
      body: jsonEncode(body),
    );
    return _decode(res);
  }

  Future<JsonMap> fetchAccountsCustomers() async {
    final res = await http.get(
      Uri.parse('${ApiConfig.baseUrl}/accounts/customers'),
      headers: await _headers(),
    );
    return _decode(res);
  }

  Future<JsonMap> saveAccountsCustomer(Map<String, dynamic> body) async {
    final res = await http.post(
      Uri.parse('${ApiConfig.baseUrl}/accounts/customers'),
      headers: await _headers(),
      body: jsonEncode(body),
    );
    return _decode(res);
  }

  Future<JsonMap> fetchQuotations({String? tenantCode}) async {
    final uri = Uri.parse('${ApiConfig.baseUrl}/accounts/quotations').replace(
      queryParameters: tenantCode != null ? {'tenant_code': tenantCode} : null,
    );
    final res = await http.get(uri, headers: await _headers());
    return _decode(res);
  }

  Future<JsonMap> createQuotation(Map<String, dynamic> body) async {
    final res = await http.post(
      Uri.parse('${ApiConfig.baseUrl}/accounts/quotations'),
      headers: await _headers(),
      body: jsonEncode(body),
    );
    return _decode(res);
  }

  Future<JsonMap> convertQuotationToInvoice(int quoteId, {String? tenantCode}) async {
    final res = await http.post(
      Uri.parse('${ApiConfig.baseUrl}/accounts/quotations/$quoteId/convert'),
      headers: await _headers(),
      body: jsonEncode({'tenant_code': ?tenantCode}),
    );
    return _decode(res);
  }

  Future<JsonMap> fetchInvoices({String? tenantCode}) async {
    final uri = Uri.parse('${ApiConfig.baseUrl}/accounts/invoices').replace(
      queryParameters: tenantCode != null ? {'tenant_code': tenantCode} : null,
    );
    final res = await http.get(uri, headers: await _headers());
    return _decode(res);
  }

  Future<JsonMap> createInvoice(Map<String, dynamic> body) async {
    final res = await http.post(
      Uri.parse('${ApiConfig.baseUrl}/accounts/invoices'),
      headers: await _headers(),
      body: jsonEncode(body),
    );
    return _decode(res);
  }

  Future<JsonMap> fetchAdjustments({String? tenantCode}) async {
    final uri = Uri.parse('${ApiConfig.baseUrl}/accounts/adjustments').replace(
      queryParameters: tenantCode != null ? {'tenant_code': tenantCode} : null,
    );
    final res = await http.get(uri, headers: await _headers());
    return _decode(res);
  }

  Future<JsonMap> createAdjustment(Map<String, dynamic> body) async {
    final res = await http.post(
      Uri.parse('${ApiConfig.baseUrl}/accounts/adjustments'),
      headers: await _headers(),
      body: jsonEncode(body),
    );
    return _decode(res);
  }

  Future<JsonMap> fetchPayments({String? tenantCode}) async {
    final uri = Uri.parse('${ApiConfig.baseUrl}/accounts/payments').replace(
      queryParameters: tenantCode != null ? {'tenant_code': tenantCode} : null,
    );
    final res = await http.get(uri, headers: await _headers());
    return _decode(res);
  }

  Future<JsonMap> recordPayment(Map<String, dynamic> body) async {
    final res = await http.post(
      Uri.parse('${ApiConfig.baseUrl}/accounts/payments'),
      headers: await _headers(),
      body: jsonEncode(body),
    );
    return _decode(res);
  }

  Future<JsonMap> fetchAccountsSummary() async {
    final res = await http.get(
      Uri.parse('${ApiConfig.baseUrl}/accounts/reports/summary'),
      headers: await _headers(),
    );
    return _decode(res);
  }

  Future<JsonMap> fetchTenantSoa(String tenantCode) async {
    final res = await http.get(
      Uri.parse('${ApiConfig.baseUrl}/accounts/soa/$tenantCode'),
      headers: await _headers(),
    );
    return _decode(res);
  }

  Future<JsonMap> getAutopilotStatus() async {
    final uri = Uri.parse('${ApiConfig.baseUrl}/autopilot/status');
    final res = await http.get(uri, headers: await _headers());
    return _decode(res);
  }

  Future<JsonMap> runAutopilotCycle() async {
    final uri = Uri.parse('${ApiConfig.baseUrl}/autopilot/run-cycle');
    final res = await http.post(
      uri,
      headers: await _headers(),
      body: jsonEncode({}),
    );
    return _decode(res);
  }

  Future<JsonMap> autopilotLeadToQuote({
    required String companyName,
    String? contactEmail,
    String? phone,
    int seatCount = 10,
  }) async {
    final uri = Uri.parse('${ApiConfig.baseUrl}/autopilot/lead-to-quote');
    final res = await http.post(
      uri,
      headers: await _headers(auth: false),
      body: jsonEncode({
        'company_name': companyName,
        'contact_email': contactEmail,
        'phone': phone,
        'seat_count': seatCount,
      }),
    );
    return _decode(res);
  }

  Future<JsonMap> getAutopilotIntegrations() async {
    final uri = Uri.parse('${ApiConfig.baseUrl}/autopilot/integrations');
    final res = await http.get(uri, headers: await _headers());
    return _decode(res);
  }

  Future<JsonMap> saveAutopilotIntegrations(JsonMap payload) async {
    final uri = Uri.parse('${ApiConfig.baseUrl}/autopilot/integrations');
    final res = await http.post(
      uri,
      headers: await _headers(),
      body: jsonEncode(payload),
    );
    return _decode(res);
  }

  Future<JsonMap> getPbxExtensions({String? tenantCode}) async {
    final q = (tenantCode != null && tenantCode.trim().isNotEmpty)
        ? '?tenant_code=${Uri.encodeComponent(tenantCode.trim())}'
        : '';
    final uri = Uri.parse('${ApiConfig.baseUrl}/extensions-did/extensions$q');
    final res = await http.get(uri, headers: await _headers());
    return _decode(res);
  }

  Future<JsonMap> savePbxExtension(JsonMap payload) async {
    final uri = Uri.parse('${ApiConfig.baseUrl}/extensions-did/extensions');
    final res = await http.post(
      uri,
      headers: await _headers(),
      body: jsonEncode(payload),
    );
    return _decode(res);
  }

  Future<JsonMap> deletePbxExtension(dynamic id) async {
    final uri = Uri.parse('${ApiConfig.baseUrl}/extensions-did/extensions/$id');
    final res = await http.delete(uri, headers: await _headers());
    return _decode(res);
  }

  Future<JsonMap> getPbxDids({String? tenantCode}) async {
    final q = (tenantCode != null && tenantCode.trim().isNotEmpty)
        ? '?tenant_code=${Uri.encodeComponent(tenantCode.trim())}'
        : '';
    final uri = Uri.parse('${ApiConfig.baseUrl}/extensions-did/dids$q');
    final res = await http.get(uri, headers: await _headers());
    return _decode(res);
  }

  Future<JsonMap> savePbxDid(JsonMap payload) async {
    final uri = Uri.parse('${ApiConfig.baseUrl}/extensions-did/dids');
    final res = await http.post(
      uri,
      headers: await _headers(),
      body: jsonEncode(payload),
    );
    return _decode(res);
  }

  Future<JsonMap> deletePbxDid(dynamic id) async {
    final uri = Uri.parse('${ApiConfig.baseUrl}/extensions-did/dids/$id');
    final res = await http.delete(uri, headers: await _headers());
    return _decode(res);
  }

  Future<JsonMap> updateDidCliVerification(dynamic id, JsonMap payload) async {
    final uri = Uri.parse('${ApiConfig.baseUrl}/extensions-did/dids/$id/cli-verification');
    final res = await http.patch(
      uri,
      headers: await _headers(),
      body: jsonEncode(payload),
    );
    return _decode(res);
  }

  Future<JsonMap> updateTenantBillingMode(String code, JsonMap payload) async {
    final uri = Uri.parse('${ApiConfig.baseUrl}/extensions-did/tenants/${Uri.encodeComponent(code)}/billing-mode');
    final res = await http.patch(
      uri,
      headers: await _headers(),
      body: jsonEncode(payload),
    );
    return _decode(res);
  }

  Future<JsonMap> getBillingSyncSummary() async {
    final uri = Uri.parse('${ApiConfig.baseUrl}/extensions-did/billing-summary');
    final res = await http.get(uri, headers: await _headers());
    return _decode(res);
  }

  Future<JsonMap> syncExtensionsToQuote({
    required String tenantCode,
    String? companyName,
    String? contactEmail,
  }) async {
    final uri = Uri.parse('${ApiConfig.baseUrl}/extensions-did/sync-to-quote');
    final res = await http.post(
      uri,
      headers: await _headers(),
      body: jsonEncode({
        'tenant_code': tenantCode,
        'company_name': companyName,
        'contact_email': contactEmail,
      }),
    );
    return _decode(res);
  }

  Future<JsonMap> getPbxTenants() async {
    final uri = Uri.parse('${ApiConfig.baseUrl}/extensions-did/tenants');
    final res = await http.get(uri, headers: await _headers());
    return _decode(res);
  }

  Future<JsonMap> getBillingPackages() async {
    final uri = Uri.parse('${ApiConfig.baseUrl}/billing-manage/packages');
    final res = await http.get(uri, headers: await _headers());
    return _decode(res);
  }

  Future<JsonMap> saveBillingPackage(JsonMap payload) async {
    final uri = Uri.parse('${ApiConfig.baseUrl}/billing-manage/packages');
    final res = await http.post(
      uri,
      headers: await _headers(),
      body: jsonEncode(payload),
    );
    return _decode(res);
  }

  Future<JsonMap> deleteBillingPackage(dynamic id) async {
    final uri = Uri.parse('${ApiConfig.baseUrl}/billing-manage/packages/$id');
    final res = await http.delete(uri, headers: await _headers());
    return _decode(res);
  }

  Future<JsonMap> getBillingDocShareLink({
    required String docType,
    required dynamic docId,
  }) async {
    final uri = Uri.parse('${ApiConfig.baseUrl}/billing-manage/whatsapp-link/$docType/$docId');
    final res = await http.get(uri, headers: await _headers());
    return _decode(res);
  }

  String getBillingDocPdfUrl({
    required String docType,
    required dynamic docId,
  }) {
    return '${ApiConfig.baseUrl}/billing-manage/${docType == "quotation" ? "quotations" : "invoices"}/$docId/pdf';
  }

  Future<JsonMap> updateBillingQuotation(dynamic id, JsonMap payload) async {
    final uri = Uri.parse('${ApiConfig.baseUrl}/billing-manage/quotations/$id');
    final res = await http.put(
      uri,
      headers: await _headers(),
      body: jsonEncode(payload),
    );
    return _decode(res);
  }

  Future<JsonMap> updateBillingInvoice(dynamic id, JsonMap payload) async {
    final uri = Uri.parse('${ApiConfig.baseUrl}/billing-manage/invoices/$id');
    final res = await http.put(
      uri,
      headers: await _headers(),
      body: jsonEncode(payload),
    );
    return _decode(res);
  }

  Future<JsonMap> getCdrBillingSummary() async {
    final uri = Uri.parse('${ApiConfig.baseUrl}/billing-manage/cdr/summary');
    final res = await http.get(uri, headers: await _headers());
    return _decode(res);
  }

  Future<JsonMap> runCdrBilling({bool dryRun = true, int limit = 250}) async {
    final uri = Uri.parse('${ApiConfig.baseUrl}/billing-manage/cdr/rate');
    final res = await http.post(
      uri,
      headers: await _headers(),
      body: jsonEncode({'dry_run': dryRun, 'limit': limit}),
    );
    return _decode(res);
  }
  Future<JsonMap> getTenantWallet(String tenantCode) async {
    final uri = Uri.parse(
      '${ApiConfig.baseUrl}/billing-manage/wallet/${Uri.encodeComponent(tenantCode)}',
    );
    final res = await http.get(uri, headers: await _headers());
    return _decode(res);
  }

  Future<JsonMap> topUpTenantWallet(
    String tenantCode, {
    required double amountMyr,
    String? referenceId,
    String? notes,
  }) async {
    final uri = Uri.parse(
      '${ApiConfig.baseUrl}/billing-manage/wallet/${Uri.encodeComponent(tenantCode)}/topup',
    );
    final res = await http.post(
      uri,
      headers: await _headers(),
      body: jsonEncode({
        'amount_myr': amountMyr,
        if (referenceId != null && referenceId.isNotEmpty)
          'reference_id': referenceId,
        if (notes != null && notes.isNotEmpty) 'notes': notes,
      }),
    );
    return _decode(res);
  }

  Future<JsonMap> syncExtensionRegistrations() async {
    final uri = Uri.parse('${ApiConfig.baseUrl}/extensions-did/sync-registrations');
    final res = await http.post(uri, headers: await _headers());
    return _decode(res);
  }

  Future<JsonMap> getTenantTelemetry(String tenantCode) async {
    final uri = Uri.parse('${ApiConfig.baseUrl}/ops/tenants/$tenantCode/telemetry');
    final res = await http.get(uri, headers: await _headers());
    return _decode(res);
  }

  Future<JsonMap> fetchMissedCallRules() async {
    final uri = Uri.parse('${ApiConfig.baseUrl}/automations/missed-call-rules');
    final res = await http.get(uri, headers: await _headers());
    return _decode(res);
  }

  Future<JsonMap> saveMissedCallRule(Map<String, dynamic> body) async {
    final uri = Uri.parse('${ApiConfig.baseUrl}/automations/missed-call-rules');
    final res = await http.post(uri, headers: await _headers(), body: jsonEncode(body));
    return _decode(res);
  }

  Future<JsonMap> generateAutoInvoice(String tenantCode, {double sstRate = 8}) async {
    final uri = Uri.parse('${ApiConfig.baseUrl}/automations/auto-invoice/generate');
    final res = await http.post(
      uri,
      headers: await _headers(),
      body: jsonEncode({'tenant_code': tenantCode, 'sst_rate': sstRate}),
    );
    return _decode(res);
  }

  Future<JsonMap> fetchAiCallSummaries() async {
    final uri = Uri.parse('${ApiConfig.baseUrl}/automations/ai-summaries');
    final res = await http.get(uri, headers: await _headers());
    return _decode(res);
  }

  Future<JsonMap> fetchWhatsAppInboxThreads({
    String? phone,
    int limit = 30,
    int offset = 0,
  }) async {
    final query = <String, String>{
      'group_by': 'thread',
      'limit': '$limit',
      'offset': '$offset',
    };
    final cleanPhone = (phone ?? '').replaceAll(RegExp(r'[^\d]'), '').trim();
    if (cleanPhone.isNotEmpty) {
      query['phone'] = cleanPhone;
    }
    final uri = Uri.parse('${ApiConfig.baseUrl}/whatsapp/inbox')
        .replace(queryParameters: query);
    final res = await http.get(uri, headers: await _headers());
    return _decode(res);
  }

  Future<JsonMap> fetchWhatsAppThreadHistory(
    String contactPhone, {
    int limit = 100,
    int offset = 0,
  }) async {
    final cleanPhone = contactPhone.replaceAll(RegExp(r'[^\d]'), '').trim();
    final uri = Uri.parse(
      '${ApiConfig.baseUrl}/whatsapp/inbox/${Uri.encodeComponent(cleanPhone)}',
    ).replace(queryParameters: {
      'limit': '$limit',
      'offset': '$offset',
    });
    final res = await http.get(uri, headers: await _headers());
    return _decode(res);
  }

  Future<JsonMap> sendWhatsAppInboxReply({
    required String to,
    required String text,
    String? phoneNumberId,
  }) async {
    final cleanTo = to.replaceAll(RegExp(r'[^\d]'), '').trim();
    final res = await http.post(
      Uri.parse('${ApiConfig.baseUrl}/whatsapp/inbox/reply'),
      headers: await _headers(),
      body: jsonEncode({
        'to': cleanTo,
        'text': text.trim(),
        if (phoneNumberId != null && phoneNumberId.trim().isNotEmpty)
          'phone_number_id': phoneNumberId.trim(),
      }),
    );
    return _decode(res);
  }

  Stream<JsonMap> streamRealtimeEvents({
    String? tenantCode,
    Duration retryDelay = const Duration(seconds: 3),
  }) async* {
    final uri = Uri.parse('${ApiConfig.baseUrl}/realtime/stream');
    while (true) {
      final token = await getToken();
      if (token == null || token.isEmpty) {
        yield {
          'event': 'stream_error',
          'data': {'message': 'Missing auth token', 'reconnecting_in_ms': retryDelay.inMilliseconds},
        };
        await Future<void>.delayed(retryDelay);
        continue;
      }

      final client = http.Client();
      try {
        final request = http.Request('GET', uri)
          ..headers['Authorization'] = 'Bearer $token'
          ..headers['Accept'] = 'text/event-stream'
          ..headers['Cache-Control'] = 'no-cache'
          ..headers['Accept-Encoding'] = 'identity';
        if (tenantCode != null && tenantCode.isNotEmpty) {
          request.headers['x-tenant-id'] = tenantCode;
        }

        final response = await client.send(request);
        if (response.statusCode != 200) {
          throw Exception('SSE status ${response.statusCode}');
        }

        String eventName = 'message';
        final dataLines = <String>[];

        await for (final line in response.stream
            .transform(utf8.decoder)
            .transform(const LineSplitter())) {
          if (line.isEmpty) {
            if (dataLines.isNotEmpty) {
              final raw = dataLines.join('\n');
              dataLines.clear();
              try {
                final decoded = jsonDecode(raw);
                yield {
                  'event': eventName,
                  'data': decoded is JsonMap ? decoded : {'value': decoded},
                };
              } catch (_) {
                yield {'event': eventName, 'data': {'raw': raw}};
              }
            }
            eventName = 'message';
          } else if (line.startsWith('event:')) {
            eventName = line.substring(6).trim();
          } else if (line.startsWith('data:')) {
            dataLines.add(line.substring(5).trimLeft());
          }
        }
      } catch (e) {
        yield {
          'event': 'stream_error',
          'data': {
            'message': e.toString(),
            'reconnecting_in_ms': retryDelay.inMilliseconds,
          },
        };
      } finally {
        client.close();
      }
      await Future<void>.delayed(retryDelay);
    }
  }

  Future<JsonMap> getSipTrunks() async {
    final res = await http.get(
      Uri.parse('${ApiConfig.baseUrl}/trunks'),
      headers: await _headers(),
    );
    if (res.statusCode >= 400) {
      throw Exception('Failed to load SIP trunks (${res.statusCode}): ${res.body}');
    }
    return jsonDecode(res.body) as JsonMap;
  }

  Future<JsonMap> saveSipTrunk(JsonMap payload) async {
    final res = await http.post(
      Uri.parse('${ApiConfig.baseUrl}/trunks'),
      headers: await _headers(),
      body: jsonEncode(payload),
    );
    if (res.statusCode >= 400) {
      throw Exception('Failed to save SIP trunk (${res.statusCode}): ${res.body}');
    }
    return jsonDecode(res.body) as JsonMap;
  }

  Future<JsonMap> deleteSipTrunk(String gatewayUuid) async {
    final res = await http.delete(
      Uri.parse('${ApiConfig.baseUrl}/trunks/${Uri.encodeComponent(gatewayUuid)}'),
      headers: await _headers(),
    );
    if (res.statusCode >= 400) {
      throw Exception('Failed to delete SIP trunk (${res.statusCode}): ${res.body}');
    }
    return jsonDecode(res.body) as JsonMap;
  }

  Future<JsonMap> rescanSipTrunks() async {
    final res = await http.post(
      Uri.parse('${ApiConfig.baseUrl}/trunks/rescan'),
      headers: await _headers(),
    );
    if (res.statusCode >= 400) {
      throw Exception('Failed to rescan Sofia (${res.statusCode}): ${res.body}');
    }
    return jsonDecode(res.body) as JsonMap;
  }
}
