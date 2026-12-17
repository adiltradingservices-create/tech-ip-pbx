class BootstrapConfig {
  final String sipDomain;
  final String wssUrl;
  final List<Map<String, dynamic>> iceServers;
  final String latestAppVersion;
  final String minSupportedVersion;
  final bool forceUpdate;
  final bool videoEnabled;
  final bool whatsappEnabled;
  final bool aiVoicemailEnabled;

  const BootstrapConfig({
    this.sipDomain = 'pbx.techskoop.my',
    this.wssUrl = 'wss://pbx.techskoop.my:7443',
    this.iceServers = const [
      {
        'urls': ['stun:pbx.techskoop.my:3478'],
      },
      {
        'urls': ['turn:pbx.techskoop.my:3478'],
      },
    ],
    this.latestAppVersion = '1.0.0',
    this.minSupportedVersion = '1.0.0',
    this.forceUpdate = false,
    this.videoEnabled = false,
    this.whatsappEnabled = true,
    this.aiVoicemailEnabled = true,
  });

  factory BootstrapConfig.fromJson(Map<String, dynamic> json) {
    final versionMap =
        (json['app_version'] as Map?)?.cast<String, dynamic>() ?? const {};
    final featuresMap =
        (json['features'] as Map?)?.cast<String, dynamic>() ?? const {};
    final rawIce = (json['ice_servers'] as List<dynamic>?) ?? const [];
    final parsedIce = rawIce
        .whereType<Map>()
        .map((m) => m.cast<String, dynamic>())
        .toList();

    return BootstrapConfig(
      sipDomain: (json['sip_domain']?.toString().trim().isNotEmpty == true)
          ? json['sip_domain'].toString().trim()
          : 'pbx.techskoop.my',
      wssUrl: (json['wss_url']?.toString().trim().isNotEmpty == true)
          ? json['wss_url'].toString().trim()
          : 'wss://pbx.techskoop.my:7443',
      iceServers: parsedIce.isNotEmpty
          ? parsedIce
          : const [
              {
                'urls': ['stun:pbx.techskoop.my:3478'],
              },
              {
                'urls': ['turn:pbx.techskoop.my:3478'],
              },
            ],
      latestAppVersion: versionMap['latest']?.toString() ?? '1.0.0',
      minSupportedVersion: versionMap['min_supported']?.toString() ?? '1.0.0',
      forceUpdate: versionMap['force_update'] == true,
      videoEnabled: featuresMap['video'] == true,
      whatsappEnabled: featuresMap['whatsapp'] != false,
      aiVoicemailEnabled: featuresMap['ai_voicemail'] != false,
    );
  }
}

class ApiConfig {
  static const String baseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'https://app.techskoop.my/v1',
  );
}