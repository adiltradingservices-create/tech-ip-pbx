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
      throw Exception(data['message'] ?? 'Request failed (${res.statusCode})');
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
}