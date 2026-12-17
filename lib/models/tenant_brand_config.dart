import 'package:flutter/material.dart';

class TenantFeatureFlags {
  final bool enableHdVideo;
  final bool enableScreenShare;
  final bool enableInCallChat;
  final bool enableCallPark;
  final bool enableCallRecording;
  final bool enableVoicemailAi;
  final bool enableWhatsappInbox;
  final bool enableAiArchitect;
  final bool enableWallboard;

  const TenantFeatureFlags({
    this.enableHdVideo = true,
    this.enableScreenShare = true,
    this.enableInCallChat = true,
    this.enableCallPark = true,
    this.enableCallRecording = true,
    this.enableVoicemailAi = true,
    this.enableWhatsappInbox = true,
    this.enableAiArchitect = true,
    this.enableWallboard = true,
  });

  factory TenantFeatureFlags.fromMap(Map<String, dynamic>? map) {
    if (map == null) return const TenantFeatureFlags();
    bool flag(String key, bool fallback) {
      final v = map[key];
      if (v is bool) return v;
      if (v is String) return v.toLowerCase() == 'true' || v == '1';
      if (v is num) return v != 0;
      return fallback;
    }

    return TenantFeatureFlags(
      enableHdVideo: flag('enable_hd_video', true),
      enableScreenShare: flag('enable_screen_share', true),
      enableInCallChat: flag('enable_in_call_chat', true),
      enableCallPark: flag('enable_call_park', true),
      enableCallRecording: flag('enable_call_recording', true),
      enableVoicemailAi: flag('enable_voicemail_ai', true),
      enableWhatsappInbox: flag('enable_whatsapp_inbox', true),
      enableAiArchitect: flag('enable_ai_architect', true),
      enableWallboard: flag('enable_wallboard', true),
    );
  }
}

class TenantBrandConfig {
  final String appName;
  final String tagline;
  final String? logoLightUrl;
  final String? logoDarkUrl;
  final String supportEmail;
  final String supportPhone;
  final Color primaryColor;
  final Color secondaryColor;
  final Color accentColor;
  final ThemeMode defaultThemeMode;
  final bool allowUserThemeSwitch;
  final String echoTestCode;
  final List<String> parkSlots;
  final TenantFeatureFlags features;

  const TenantBrandConfig({
    this.appName = 'Techskoop Cloud PBX',
    this.tagline = 'Enterprise Unified Communications',
    this.logoLightUrl,
    this.logoDarkUrl,
    this.supportEmail = 'contact@techskoop.my',
    this.supportPhone = '0129444583',
    this.primaryColor = const Color(0xFF2563EB),
    this.secondaryColor = const Color(0xFF0B1120),
    this.accentColor = const Color(0xFF10B981),
    this.defaultThemeMode = ThemeMode.light,
    this.allowUserThemeSwitch = true,
    this.echoTestCode = '*9196',
    this.parkSlots = const ['*5901', '*5902', '*5903', '*5904'],
    this.features = const TenantFeatureFlags(),
  });

  static Color _parseHex(dynamic raw, Color fallback) {
    if (raw == null) return fallback;
    final cleaned = raw.toString().trim().replaceAll('#', '');
    if (cleaned.length == 6) {
      final val = int.tryParse('FF$cleaned', radix: 16);
      if (val != null) return Color(val);
    } else if (cleaned.length == 8) {
      final val = int.tryParse(cleaned, radix: 16);
      if (val != null) return Color(val);
    }
    return fallback;
  }

  factory TenantBrandConfig.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const TenantBrandConfig();
    final branding = (json['branding'] is Map<String, dynamic>)
        ? json['branding'] as Map<String, dynamic>
        : json;
    final flagsMap = (json['feature_flags'] is Map<String, dynamic>)
        ? json['feature_flags'] as Map<String, dynamic>
        : (branding['feature_flags'] is Map<String, dynamic>
            ? branding['feature_flags'] as Map<String, dynamic>
            : null);

    final themeRaw = (branding['default_theme_mode'] ?? 'light').toString();
    ThemeMode mode = ThemeMode.light;
    if (themeRaw == 'dark') mode = ThemeMode.dark;
    if (themeRaw == 'system') mode = ThemeMode.system;

    return TenantBrandConfig(
      appName: (branding['app_name'] ??
              branding['brand_name'] ??
              'Techskoop Cloud PBX')
          .toString(),
      tagline: (branding['tagline'] ?? 'Enterprise Unified Communications')
          .toString(),
      logoLightUrl: branding['logo_light_url']?.toString(),
      logoDarkUrl: branding['logo_dark_url']?.toString(),
      supportEmail:
          (branding['support_email'] ?? 'contact@techskoop.my').toString(),
      supportPhone: (branding['support_phone'] ?? '0129444583').toString(),
      primaryColor: _parseHex(
          branding['primary_color'] ?? branding['seed_color'],
          const Color(0xFF2563EB)),
      secondaryColor:
          _parseHex(branding['secondary_color'], const Color(0xFF0B1120)),
      accentColor:
          _parseHex(branding['accent_color'], const Color(0xFF10B981)),
      defaultThemeMode: mode,
      allowUserThemeSwitch: branding['allow_user_theme_switch'] != false,
      echoTestCode: (branding['echo_test_code'] ?? '*9196').toString(),
      features: TenantFeatureFlags.fromMap(flagsMap),
    );
  }
}