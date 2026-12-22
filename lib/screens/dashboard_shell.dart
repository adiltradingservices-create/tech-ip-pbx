import 'dart:async';
import 'package:qr_flutter/qr_flutter.dart';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../config/api_config.dart';
import '../models/tenant_brand_config.dart';
import '../services/pbx_api_service.dart';
import '../services/sip_webrtc_service.dart';
import '../core/modules/module_manifest.dart';
import '../core/modules/pbx_module.dart';
import '../core/shell/adaptive_shell.dart';
import '../core/theme/hd_theme_tokens.dart';
import '../theme/corporate_theme.dart';
import 'supervisor_wallboard_view.dart';

class DashboardShell extends StatefulWidget {
  final PbxApiService api;
  final Map<String, dynamic> bootstrap;
  final BootstrapConfig serverBootstrap;
  final VoidCallback onLogout;

  const DashboardShell({
    super.key,
    required this.api,
    required this.bootstrap,
    this.serverBootstrap = const BootstrapConfig(),
    required this.onLogout,
  });

  @override
  State<DashboardShell> createState() => _DashboardShellState();
}

class _DashboardShellState extends State<DashboardShell>
    with WidgetsBindingObserver {
  final SipWebRtcService _sipService = SipWebRtcService();
  String _activeNavKey = 'softphone';
  bool _darkMode = false;
  Map<String, dynamic>? _extensionAuth;
  List<dynamic> _tenants = [];
  List<dynamic> _extensions = [];
  Map<String, dynamic>? _pbxStatus;
  TenantBrandConfig _brandConfig = const TenantBrandConfig();

  // Brand Studio form controllers
  final TextEditingController _brandNameCtrl = TextEditingController();
  final TextEditingController _taglineCtrl = TextEditingController();
  final TextEditingController _logoUrlCtrl = TextEditingController();
  final TextEditingController _supportEmailCtrl = TextEditingController();
  final TextEditingController _supportPhoneCtrl = TextEditingController();
  Color _draftPrimaryColor = const Color(0xFF2563EB);
  Color _draftAccentColor = const Color(0xFF10B981);
  bool _draftAllowThemeSwitch = true;
  bool _draftEnableHdVideo = true;
  bool _draftEnableScreenShare = true;
  bool _draftEnableInCallChat = true;
  bool _draftEnableCallPark = true;
  bool _draftEnableCallRecording = true;
  bool _draftEnableAiArchitect = true;
  bool _draftEnableWallboard = true;
  StreamSubscription<Map<String, dynamic>>? _sseSub;
  Timer? _fallbackPollTimer;
  bool _realtimeConnected = false;
  Timer? _blfRefreshTimer;


  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    installDefaultPbxModules();
    _loadBrandConfig();
    _startRealtimeStream();
    // _setKeepAlive(true); // Disabled until Android 14+ notification permission flow is added
    _initSessionData();
  }

  Future<void> _loadBrandConfig() async {
    final baseConfig = TenantBrandConfig.fromJson(widget.bootstrap);
    final prefs = await SharedPreferences.getInstance();
    final rawOverride = prefs.getString('techskoop_whitelabel_override');
    TenantBrandConfig resolved = baseConfig;

    if (rawOverride != null && rawOverride.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(rawOverride);
        if (decoded is Map<String, dynamic>) {
          resolved = TenantBrandConfig.fromJson(decoded);
        }
      } catch (_) {}
    }

    if (!mounted) return;
    setState(() {
      _brandConfig = resolved;
      if (resolved.defaultThemeMode == ThemeMode.dark) {
        _darkMode = true;
      }
      _syncBrandFormFromConfig(resolved);
    });
  }

  void _syncBrandFormFromConfig(TenantBrandConfig cfg) {
    _brandNameCtrl.text = cfg.appName;
    _taglineCtrl.text = cfg.tagline;
    _logoUrlCtrl.text = cfg.logoLightUrl ?? '';
    _supportEmailCtrl.text = cfg.supportEmail;
    _supportPhoneCtrl.text = cfg.supportPhone;
    _draftPrimaryColor = cfg.primaryColor;
    _draftAccentColor = cfg.accentColor;
    _draftAllowThemeSwitch = cfg.allowUserThemeSwitch;
    _draftEnableHdVideo = cfg.features.enableHdVideo;
    _draftEnableScreenShare = cfg.features.enableScreenShare;
    _draftEnableInCallChat = cfg.features.enableInCallChat;
    _draftEnableCallPark = cfg.features.enableCallPark;
    _draftEnableCallRecording = cfg.features.enableCallRecording;
    _draftEnableAiArchitect = cfg.features.enableAiArchitect;
    _draftEnableWallboard = cfg.features.enableWallboard;
  }

  String _colorToHex(Color c) {
    final argb = c.toARGB32().toRadixString(16).padLeft(8, '0').toUpperCase();
    return '#${argb.substring(2)}';
  }

  Future<void> _saveBrandConfig() async {
    final payload = <String, dynamic>{
      'app_name': _brandNameCtrl.text.trim().isEmpty
          ? 'Techskoop Cloud PBX'
          : _brandNameCtrl.text.trim(),
      'tagline': _taglineCtrl.text.trim().isEmpty
          ? 'Enterprise Unified Communications'
          : _taglineCtrl.text.trim(),
      'logo_light_url': _logoUrlCtrl.text.trim().isEmpty
          ? null
          : _logoUrlCtrl.text.trim(),
      'support_email': _supportEmailCtrl.text.trim().isEmpty
          ? 'contact@techskoop.my'
          : _supportEmailCtrl.text.trim(),
      'support_phone': _supportPhoneCtrl.text.trim().isEmpty
          ? '0129444583'
          : _supportPhoneCtrl.text.trim(),
      'primary_color': _colorToHex(_draftPrimaryColor),
      'accent_color': _colorToHex(_draftAccentColor),
      'allow_user_theme_switch': _draftAllowThemeSwitch,
      'feature_flags': {
        'enable_hd_video': _draftEnableHdVideo,
        'enable_screen_share': _draftEnableScreenShare,
        'enable_in_call_chat': _draftEnableInCallChat,
        'enable_call_park': _draftEnableCallPark,
        'enable_call_recording': _draftEnableCallRecording,
        'enable_ai_architect': _draftEnableAiArchitect,
        'enable_wallboard': _draftEnableWallboard,
      },
    };

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('techskoop_whitelabel_override', jsonEncode(payload));

    final tenantObj = widget.bootstrap['tenant'];
    final tenantId = (tenantObj is Map && tenantObj['id'] != null)
        ? int.tryParse(tenantObj['id'].toString())
        : (_tenants.isNotEmpty && _tenants.first is Map && _tenants.first['id'] != null
            ? int.tryParse(_tenants.first['id'].toString())
            : null);
    if (tenantId != null) {
      try {
        await widget.api.saveTenantBranding(tenantId, payload);
      } catch (_) {}
    }

    final updated = TenantBrandConfig.fromJson(payload);
    if (!mounted) return;
    setState(() {
      _brandConfig = updated;
      if (!_brandConfig.features.enableAiArchitect &&
          _activeNavKey == 'ai_builder') {
        _activeNavKey = 'softphone';
      }
      if (!_brandConfig.features.enableWallboard &&
          _activeNavKey == 'wallboard') {
        _activeNavKey = 'softphone';
      }
    });

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'White-label branding & feature whitelist applied for ${updated.appName}.',
        ),
      ),
    );
  }

  Future<void> _resetBrandConfig() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('techskoop_whitelabel_override');
    const defaults = TenantBrandConfig();
    if (!mounted) return;
    setState(() {
      _brandConfig = defaults;
      _syncBrandFormFromConfig(defaults);
    });
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Reset to default Techskoop Cloud PBX brand.')),
    );
  }

  Future<void> _initSessionData() async {
    try {
      Map<String, dynamic>? ext;
      Map<String, dynamic>? webrtc;

      final prefs = await SharedPreferences.getInstance();
      final urlExt = (Uri.base.queryParameters['ext'] ?? '').trim();
      final urlDomain = (Uri.base.queryParameters['domain'] ?? '').trim();
      if (urlExt.isNotEmpty) {
        await prefs.setString('techskoop_bound_extension', urlExt);
      }
      if (urlDomain.isNotEmpty) {
        await prefs.setString('techskoop_bound_domain', urlDomain);
      }
      final boundExt =
          (prefs.getString('techskoop_bound_extension') ?? '').trim();
      final boundDomain =
          (prefs.getString('techskoop_bound_domain') ?? '').trim();
      final boundPass =
          (prefs.getString('techskoop_bound_password') ?? '').trim();

      try {
        final rtc = await widget.api.fetchWebRtcConfig(
          extension: boundExt.isNotEmpty ? boundExt : null,
          sipDomain: boundDomain.isNotEmpty ? boundDomain : null,
        );
        if (rtc['extension'] is Map<String, dynamic>) {
          ext = Map<String, dynamic>.from(rtc['extension'] as Map);
        }
        if (rtc['webrtc'] is Map<String, dynamic>) {
          webrtc = Map<String, dynamic>.from(rtc['webrtc'] as Map);
        }
      } catch (_) {}

      Map<String, dynamic>? status;
      List<dynamic> tenants = [];
      List<dynamic> extensions = [];
      try { status = await widget.api.fetchFusionPbxStatus(); } catch (_) {}
      try { tenants = await widget.api.fetchTenants(); } catch (_) {}
      try { extensions = await widget.api.fetchExtensions(); } catch (_) {}

      if (boundExt.isNotEmpty && extensions.isNotEmpty) {
        for (final item in extensions) {
          if (item is Map) {
            final m = Map<String, dynamic>.from(item);
            if (m['extension_number']?.toString().trim() == boundExt &&
                (m['sip_password']?.toString() ?? '').isNotEmpty) {
              if (boundDomain.isEmpty ||
                  m['sip_domain']?.toString().trim().toLowerCase() == boundDomain.toLowerCase()) {
                ext = m;
                break;
              }
            }
          }
        }
      }

      final profileRole = (widget.bootstrap['profile'] is Map
              ? (widget.bootstrap['profile']['role'] ?? '')
              : '')
          .toString()
          .toLowerCase();
      final isExtAccount = profileRole == 'extension' ||
          profileRole == 'extension_user' ||
          profileRole == 'user';
      final profileExtNum = (widget.bootstrap['profile'] is Map
              ? (widget.bootstrap['profile']['extension_number'] ?? '')
              : '')
          .toString()
          .trim();
      final targetExtNum = boundExt.isNotEmpty ? boundExt : profileExtNum;

      if (!isExtAccount && targetExtNum.isEmpty) {
        ext = null;
      }

      if (ext == null && extensions.isNotEmpty && (isExtAccount || targetExtNum.isNotEmpty)) {
        final preferredDomain = boundDomain.isNotEmpty
            ? boundDomain
            : widget.serverBootstrap.sipDomain.trim();
        Map<String, dynamic>? chosen;
        for (final item in extensions) {
          if (item is Map) {
            final m = Map<String, dynamic>.from(item);
            final itemExt = (m['extension_number']?.toString() ?? '').trim();
            if (itemExt.isNotEmpty &&
                (m['sip_password']?.toString() ?? '').isNotEmpty) {
              if (targetExtNum.isNotEmpty && itemExt != targetExtNum) continue;
              chosen ??= m;
              if (m['sip_domain']?.toString().trim().toLowerCase() == preferredDomain.toLowerCase()) {
                chosen = m;
                break;
              }
            }
          }
        }
        ext = chosen;
      }

      if (boundExt.isNotEmpty && boundPass.isNotEmpty) {
        ext = <String, dynamic>{
          ...(ext ?? <String, dynamic>{}),
          'extension_number': boundExt,
          'sip_password': boundPass,
          if (boundDomain.isNotEmpty) 'sip_domain': boundDomain,
          if ((ext?['display_name'] ?? '').toString().isEmpty)
            'display_name': 'Ext $boundExt',
        };
      } else if (ext != null && (ext['sip_password']?.toString() ?? '').isEmpty && boundPass.isNotEmpty) {
        ext['sip_password'] = boundPass;
      }

      if (ext != null) {
        final resolvedDomain = boundDomain.isNotEmpty
            ? boundDomain
            : ((ext['sip_domain']?.toString().trim().isNotEmpty == true)
                ? ext['sip_domain'].toString().trim()
                : ((webrtc?['sip_domain']?.toString().trim().isNotEmpty == true)
                    ? webrtc!['sip_domain'].toString().trim()
                    : (widget.serverBootstrap.sipDomain.trim().isNotEmpty
                        ? widget.serverBootstrap.sipDomain.trim()
                        : 'pbx.techskoop.my')));

        final resolvedWebrtc = <String, dynamic>{
          'wss_url': (webrtc?['wss_url']?.toString().trim().isNotEmpty == true)
              ? webrtc!['wss_url'].toString().trim()
              : widget.serverBootstrap.wssUrl,
          'sip_domain': resolvedDomain,
          'ice_servers': (webrtc?['ice_servers'] is List &&
                  (webrtc!['ice_servers'] as List).isNotEmpty)
              ? webrtc['ice_servers']
              : widget.serverBootstrap.iceServers,
        };

        _extensionAuth = {
          ...ext,
          'sip_domain': resolvedWebrtc['sip_domain'],
        };

        _sipService.connectFromProvisionedConfig(
          webrtcConfig: resolvedWebrtc,
          extensionAuth: _extensionAuth!,
        );

        final platformName = kIsWeb
            ? 'web'
            : (defaultTargetPlatform == TargetPlatform.android
                ? 'android'
                : (defaultTargetPlatform == TargetPlatform.iOS
                    ? 'ios'
                    : 'windows'));
        widget.api.registerDevicePushToken(platform: platformName);
      }

      if (mounted) {
        setState(() {
          _extensionAuth = ext != null ? _extensionAuth : null;
          _pbxStatus = status;
          _tenants = tenants;
          _extensions = extensions;
        });
      }
    } catch (_) {
    } finally {
    }
  }

  Widget _buildBrandMark({double size = 20}) {
    final customUrl = (_brandConfig.logoLightUrl ?? '').trim();
    if (customUrl.isNotEmpty) {
      return Image.network(
        customUrl,
        height: size,
        width: size,
        fit: BoxFit.contain,
        errorBuilder: (_, _, _) => Icon(
          Icons.phone_in_talk_rounded,
          size: size,
          color: _brandConfig.primaryColor,
        ),
      );
    }
    return Image.asset(
      'assets/images/techskoop_icon.png',
      height: size,
      errorBuilder: (_, _, _) => Icon(
        Icons.phone_in_talk_rounded,
        size: size,
        color: _brandConfig.primaryColor,
      ),
    );
  }
  static const MethodChannel _keepAliveChannel =
      MethodChannel('techskoop_pbx/keep_alive');

  Future<void> _setKeepAlive(bool enabled) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await _keepAliveChannel.invokeMethod(enabled ? 'start' : 'stop');
    } catch (_) {}
  }

  void _startRealtimeStream() {
    _sseSub?.cancel();
    _sseSub = widget.api.streamRealtimeEvents().listen((frame) {
      if (!mounted) return;
      final event = frame['event']?.toString() ?? '';
      final data = frame['data'] as Map<String, dynamic>? ?? const {};

      if (event == 'hello' || event == 'heartbeat' || event == 'esl_status') {
        final isUp = data['connected'] == true;
        if (_realtimeConnected != isUp) {
          setState(() => _realtimeConnected = isUp);
        }
        if (isUp) {
          _blfRefreshTimer?.cancel();
    _stopFallbackPolling();
        } else {
          _startFallbackPolling();
        }
      } else if (event == 'pbx_event') {
        _scheduleBlfRefresh();
      } else if (event == 'stream_error') {
        if (_realtimeConnected) {
          setState(() => _realtimeConnected = false);
        }
        _startFallbackPolling();
      }
    });
  }

  void _scheduleBlfRefresh() {
    _blfRefreshTimer?.cancel();
    _blfRefreshTimer = Timer(const Duration(seconds: 1), _refreshExtensionsOnly);
  }

  Future<void> _refreshExtensionsOnly() async {
    try {
      final extensions = await widget.api.fetchExtensions();
      if (!mounted) return;
      setState(() => _extensions = extensions);
    } catch (_) {}
  }

  void _startFallbackPolling() {
    if (_fallbackPollTimer != null) return;
    _fallbackPollTimer = Timer.periodic(
      const Duration(seconds: 30),
      (_) {
        if (!mounted) return;
        _loadBrandConfig();
      },
    );
  }

  void _stopFallbackPolling() {
    _fallbackPollTimer?.cancel();
    _fallbackPollTimer = null;
  }


  @override
  void dispose() {
    _setKeepAlive(false);
    _sseSub?.cancel();
    _blfRefreshTimer?.cancel();
    _stopFallbackPolling();
    WidgetsBinding.instance.removeObserver(this);
    _brandNameCtrl.dispose();
    _taglineCtrl.dispose();
    _logoUrlCtrl.dispose();
    _supportEmailCtrl.dispose();
    _supportPhoneCtrl.dispose();
    _sipService.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final profile = widget.bootstrap['profile'] is Map<String, dynamic>
        ? widget.bootstrap['profile'] as Map<String, dynamic>
        : <String, dynamic>{};
    final role = (profile['role'] ?? 'admin').toString().toLowerCase();
    final isExtensionUser = role == 'extension' || role == 'extension_user' || role == 'user';
    final isSuperAdminRole =
        role == 'super_admin' || role == 'superadmin' || role == 'owner';
    final isAdminRole = isSuperAdminRole || role == 'admin';
    final activeDomain = ((_extensionAuth?['sip_domain'] ?? '').toString().trim().isNotEmpty
            ? _extensionAuth!['sip_domain']
            : (profile['voice_domain'] ??
                profile['sip_domain'] ??
                profile['domain_name'] ??
                widget.serverBootstrap.sipDomain))
        .toString()
        .trim();

    final moduleContext = PbxModuleContext(
      api: widget.api,
      sipService: _sipService,
      brand: _brandConfig,
      profile: profile,
      activeDomain: activeDomain,
      isAdminRole: isAdminRole,
      isSuperAdminRole: isSuperAdminRole,
      isExtensionUser: isExtensionUser,
      extensionAuth: _extensionAuth,
      extensions: _extensions.map((raw) {
        if (raw is! Map) return raw;
        final m = Map<String, dynamic>.from(raw);
        final extNum = (m['extension_number'] ?? m['extension'] ?? '').toString().trim();
        final rawStatus = (m['registration_status'] ?? m['status'] ?? '').toString().toLowerCase();
        final isLocalReg = _sipService.registrationState.name.toUpperCase() == 'REGISTERED' &&
            extNum.isNotEmpty &&
            extNum == (_extensionAuth?['extension_number'] ?? '').toString().trim();
        if (rawStatus == 'registered' || rawStatus == 'online' || m['registered'] == true || isLocalReg) {
          m['registration_status'] = 'registered';
        }
        return m;
      }).toList(),
      pbxStatus: _pbxStatus,
      onSyncRequested: _initSessionData,
      onExtensionChanged: (ext) {
        if (mounted) {
          setState(() => _extensionAuth = ext);
        }
      },
      overviewBuilder: (ctx) =>
          _buildExecutiveOverview(ctx, profile, activeDomain),
      wallboardBuilder: (ctx) => _buildWallboardPage(ctx, activeDomain),
      brandStudioBuilder: (ctx) => _buildBrandStudioPage(ctx),
    );

    final brightness = _darkMode ? Brightness.dark : Brightness.light;
    final hdTheme = HdThemeTokens.buildHdTheme(
      seedColor: _brandConfig.primaryColor,
      brightness: brightness,
    );

    return Theme(
      data: hdTheme,
      child: AnimatedBuilder(
        animation: _sipService,
        builder: (context, _) {
          final isSipRegistered =
              _sipService.registrationState.name.toUpperCase() == 'REGISTERED';
          final extNum =
              (_extensionAuth?['extension_number'] ?? '').toString().trim();

          return AdaptiveModuleShell(
            moduleContext: moduleContext,
            onToggleBrightness: () => setState(() => _darkMode = !_darkMode),
            onLogout: widget.onLogout,
            topBarTrailing: [
              Container(
                margin: const EdgeInsets.only(right: 6),
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                decoration: BoxDecoration(
                  color: (_realtimeConnected
                          ? HdThemeTokens.emeraldLive
                          : HdThemeTokens.amberWarn)
                      .withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: (_realtimeConnected
                            ? HdThemeTokens.emeraldLive
                            : HdThemeTokens.amberWarn)
                        .withValues(alpha: 0.5),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 6,
                      height: 6,
                      decoration: BoxDecoration(
                        color: _realtimeConnected
                            ? HdThemeTokens.emeraldLive
                            : HdThemeTokens.amberWarn,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 5),
                    Text(
                      _realtimeConnected ? 'Live' : 'Polling',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
              if (extNum.isNotEmpty)
                Container(
                  margin: const EdgeInsets.only(right: 6),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: (isSipRegistered
                            ? HdThemeTokens.emeraldLive
                            : HdThemeTokens.amberWarn)
                        .withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: (isSipRegistered
                              ? HdThemeTokens.emeraldLive
                              : HdThemeTokens.amberWarn)
                          .withValues(alpha: 0.55),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 7,
                        height: 7,
                        decoration: BoxDecoration(
                          color: isSipRegistered
                              ? HdThemeTokens.emeraldLive
                              : HdThemeTokens.amberWarn,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        'Ext $extNum',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
  Widget _buildBrandStudioPage(BuildContext context) {
    final pad = CorporateTheme.pagePadding(context);
    const colorPresets = <({String name, Color color})>[
      (name: 'Royal Blue', color: Color(0xFF2563EB)),
      (name: 'Indigo', color: Color(0xFF4F46E5)),
      (name: 'Emerald', color: Color(0xFF059669)),
      (name: 'Teal', color: Color(0xFF0D9488)),
      (name: 'Crimson', color: Color(0xFFDC2626)),
      (name: 'Amber', color: Color(0xFFD97706)),
      (name: 'Slate', color: Color(0xFF334155)),
    ];

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1080),
        child: ListView(
          padding: EdgeInsets.fromLTRB(pad, pad, pad, pad + 24),
          children: [
            // Live White-Label Preview Header
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: const Color(0xFF0B1120),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color: _draftPrimaryColor.withValues(alpha: 0.45),
                ),
              ),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: _buildBrandMark(size: 26),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _brandNameCtrl.text.trim().isEmpty
                              ? 'Techskoop Cloud PBX'
                              : _brandNameCtrl.text.trim(),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${_taglineCtrl.text.trim()} • ${_supportEmailCtrl.text.trim()} • ${_supportPhoneCtrl.text.trim()}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.72),
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    decoration: BoxDecoration(
                      color: _draftPrimaryColor,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: const Text(
                      'Live Preview',
                      style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                        fontSize: 12,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),

            // Brand Identity Card
            Card(
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '1. Customer / Reseller Brand Identity',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: CorporateTheme.textPrimary(context),
                      ),
                    ),
                    const SizedBox(height: 14),
                    TextField(
                      controller: _brandNameCtrl,
                      onChanged: (_) => setState(() {}),
                      decoration: const InputDecoration(
                        labelText: 'Brand / Portal Name',
                        hintText: 'e.g. Acme Enterprise Voice',
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _taglineCtrl,
                      onChanged: (_) => setState(() {}),
                      decoration: const InputDecoration(
                        labelText: 'Brand Tagline',
                        hintText: 'Enterprise Unified Communications',
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _logoUrlCtrl,
                      onChanged: (_) => setState(() {}),
                      decoration: const InputDecoration(
                        labelText: 'Custom Logo URL (HTTPS PNG/SVG)',
                        hintText: 'https://yourdomain.com/logo.png',
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _supportEmailCtrl,
                            onChanged: (_) => setState(() {}),
                            decoration: const InputDecoration(
                              labelText: 'Support Email',
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: TextField(
                            controller: _supportPhoneCtrl,
                            onChanged: (_) => setState(() {}),
                            decoration: const InputDecoration(
                              labelText: 'Support Phone',
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'Primary Brand Color',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: CorporateTheme.textSecondary(context),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: [
                        for (final p in colorPresets)
                          ChoiceChip(
                            label: Text(p.name),
                            avatar: CircleAvatar(
                              backgroundColor: p.color,
                              radius: 8,
                            ),
                            selected:
                                _draftPrimaryColor.toARGB32() == p.color.toARGB32(),
                            onSelected: (_) =>
                                setState(() => _draftPrimaryColor = p.color),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),

            // Feature Whitelist Card
            Card(
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '2. Whitelisted Features & Tenant Permissions',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: CorporateTheme.textPrimary(context),
                      ),
                    ),
                    const SizedBox(height: 6),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('LiveKit 720p HD Video & Meetings'),
                      subtitle: const Text(
                          'Enable 1-tap voice-to-video escalation and meeting rooms'),
                      value: _draftEnableHdVideo,
                      onChanged: (v) => setState(() => _draftEnableHdVideo = v),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('In-Call Screen Sharing'),
                      subtitle:
                          const Text('Allow screen sharing inside video calls'),
                      value: _draftEnableScreenShare,
                      onChanged: (v) =>
                          setState(() => _draftEnableScreenShare = v),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('In-Meeting Data-Channel Chat'),
                      subtitle:
                          const Text('Allow live text messaging during video calls'),
                      value: _draftEnableInCallChat,
                      onChanged: (v) =>
                          setState(() => _draftEnableInCallChat = v),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Visual Call Park & Pickup'),
                      subtitle: const Text(
                          'Show Valet Call Park slots (*5900/*5901) on softphone'),
                      value: _draftEnableCallPark,
                      onChanged: (v) =>
                          setState(() => _draftEnableCallPark = v),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('On-Demand Call Recording'),
                      subtitle: const Text(
                          'Show Record button on active voice call stage'),
                      value: _draftEnableCallRecording,
                      onChanged: (v) =>
                          setState(() => _draftEnableCallRecording = v),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('AI PBX Architect Wizard'),
                      subtitle: const Text(
                          'Expose zero-touch AI dialplan & IVR builder tab'),
                      value: _draftEnableAiArchitect,
                      onChanged: (v) =>
                          setState(() => _draftEnableAiArchitect = v),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Supervisor Live Wallboard'),
                      subtitle: const Text(
                          'Expose real-time channel & call analytics tab'),
                      value: _draftEnableWallboard,
                      onChanged: (v) =>
                          setState(() => _draftEnableWallboard = v),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Allow End-User Light/Dark Switch'),
                      subtitle: const Text(
                          'Permit individual users to toggle Light/Dark workspace theme'),
                      value: _draftAllowThemeSwitch,
                      onChanged: (v) =>
                          setState(() => _draftAllowThemeSwitch = v),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 18),

            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                OutlinedButton.icon(
                  onPressed: _resetBrandConfig,
                  icon: const Icon(Icons.restore_rounded, size: 18),
                  label: const Text('Reset Default'),
                ),
                const SizedBox(width: 12),
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: _draftPrimaryColor,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 20, vertical: 14),
                  ),
                  onPressed: _saveBrandConfig,
                  icon: const Icon(Icons.check_circle_rounded, size: 18),
                  label: const Text('Apply & Save Brand'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildWallboardPage(BuildContext context, String? activeDomain) {
    final pad = CorporateTheme.pagePadding(context);
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1120),
        child: ListView(
          padding: EdgeInsets.fromLTRB(pad, pad, pad, pad + 24),
          children: [
            SupervisorWallboardView(
              api: widget.api,
              extensions: _extensions.map((raw) {
        if (raw is! Map) return raw;
        final m = Map<String, dynamic>.from(raw);
        final extNum = (m['extension_number'] ?? m['extension'] ?? '').toString().trim();
        final rawStatus = (m['registration_status'] ?? m['status'] ?? '').toString().toLowerCase();
        final isLocalReg = _sipService.registrationState.name.toUpperCase() == 'REGISTERED' &&
            extNum.isNotEmpty &&
            extNum == (_extensionAuth?['extension_number'] ?? '').toString().trim();
        if (rawStatus == 'registered' || rawStatus == 'online' || m['registered'] == true || isLocalReg) {
          m['registration_status'] = 'registered';
        }
        return m;
      }).toList(),
              sipDomain: activeDomain,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildExecutiveOverview(
    BuildContext context,
    Map<String, dynamic> profile,
    String? activeDomain,
  ) {
    final isConnected = _pbxStatus?['connected'] == true;
    final localRegisteredExt =
        _sipService.registrationState.name.toUpperCase() == 'REGISTERED'
            ? (_extensionAuth?['extension_number'] ?? '').toString().trim()
            : '';
    final effectiveExtensions = _extensions.map((raw) {
      if (raw is! Map) return raw;
      final m = Map<String, dynamic>.from(raw);
      final extNum = (m['extension_number'] ?? m['extension'] ?? '').toString().trim();
      final rawStatus = (m['registration_status'] ?? m['status'] ?? '').toString().toLowerCase();
      final isOnline = rawStatus == 'registered' ||
          rawStatus == 'online' ||
          m['registered'] == true ||
          m['online'] == true ||
          (localRegisteredExt.isNotEmpty && extNum == localRegisteredExt);
      if (isOnline) {
        m['registration_status'] = 'registered';
      }
      return m;
    }).toList();
    final registeredCount = effectiveExtensions
        .where(
          (e) =>
              e is Map &&
              (e['registration_status'] ?? '').toString().toLowerCase() ==
                  'registered',
        )
        .length;
    final pad = CorporateTheme.pagePadding(context);
    final compactPhone = CorporateTheme.isCompactPhone(context);
    final primary = _brandConfig.primaryColor;

    return LayoutBuilder(
      builder: (context, constraints) {
        final wideOverview = constraints.maxWidth >= 860;
        final kpiWidth = compactPhone
            ? constraints.maxWidth
            : (constraints.maxWidth - 36) / 4;

        final tenantSection = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.apartment_rounded, size: 18, color: primary),
                const SizedBox(width: 8),
                Text(
                  'Provisioned Tenants (${_tenants.length})',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: CorporateTheme.textPrimary(context),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            for (final t in _tenants) ...[
              Card(
                child: ListTile(
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                  leading: Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: primary.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(11),
                    ),
                    child: Icon(Icons.business_rounded, color: primary),
                  ),
                  title: Text(
                    t['company_name']?.toString() ?? '',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: Text(
                    '${t['sip_domain']} • ${t['extension_count']} seats',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: CorporateTheme.textSecondary(context),
                      fontSize: 12,
                    ),
                  ),
                  trailing: StatusBadge(
                    label: t['status']?.toString() ?? 'Setup',
                  ),
                ),
              ),
              const SizedBox(height: 8),
            ],
          ],
        );

        final extensionSection = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.dialpad_rounded, size: 18, color: primary),
                const SizedBox(width: 8),
                Text(
                  'SIP Extension Directory (${_extensions.length})',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: CorporateTheme.textPrimary(context),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            for (final e in _extensions) ...[
              Card(
                child: ListTile(
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                  leading: CircleAvatar(
                    backgroundColor: CorporateTheme.subtleFill(context),
                    foregroundColor: CorporateTheme.textPrimary(context),
                    child: Text(
                      e['extension_number']?.toString() ?? '#',
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 12,
                      ),
                    ),
                  ),
                  title: Text(
                    '${e['extension_number']} — ${e['display_name']}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: Text(
                    '${e['sip_domain']} • Pass: ${e['sip_password']}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: CorporateTheme.textSecondary(context),
                      fontSize: 12,
                    ),
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        tooltip: 'Provisioning QR & Magic Link',
                        icon: Icon(Icons.qr_code_2_rounded, size: 20, color: primary),
                        onPressed: () => _showExtensionQrDialog(
                          context,
                          e,
                          activeDomain ?? 'pbx.techskoop.my',
                          primary,
                        ),
                      ),
                      IconButton(
                        tooltip: 'Copy SIP Password',
                        icon: const Icon(Icons.copy_rounded, size: 18),
                        onPressed: () {
                          Clipboard.setData(
                            ClipboardData(
                              text: e['sip_password']?.toString() ?? '',
                            ),
                          );
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('SIP password copied to clipboard'),
                            ),
                          );
                        },
                      ),
                      const SizedBox(width: 4),
                      StatusBadge(
                        label:
                            e['registration_status']?.toString() ?? 'Offline',
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 8),
            ],
          ],
        );

        return Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1120),
            child: ListView(
              padding: EdgeInsets.fromLTRB(pad, pad, pad, pad + 24),
              children: [
                // Executive Health Banner
                Container(
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    color: const Color(0xFF0B1120),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: primary.withValues(alpha: 0.35),
                    ),
                  ),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: primary.withValues(alpha: 0.2),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Icon(
                          isConnected
                              ? Icons.verified_user_rounded
                              : Icons.sync_problem_rounded,
                          color: Colors.white,
                          size: 26,
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _pbxStatus?['message']?.toString() ??
                                  'Connected to live FusionPBX PostgreSQL & FreeSWITCH.',
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w700,
                                fontSize: 15,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              'Operator: ${profile['email'] ?? _brandConfig.supportEmail} • Active SIP Domains: ${_pbxStatus?['live_domains'] ?? _tenants.length}',
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.75),
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      StatusBadge(label: isConnected ? 'Live' : 'Staging'),
                    ],
                  ),
                ),
                const SizedBox(height: 16),

                // 4 Executive KPIs
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    SizedBox(
                      width: kpiWidth,
                      child: _ExecutiveKpiCard(
                        title: 'Active Tenants',
                        value: '${_tenants.length}',
                        subtitle: 'Isolated multi-tenant domains',
                        icon: Icons.apartment_rounded,
                        accent: primary,
                      ),
                    ),
                    SizedBox(
                      width: kpiWidth,
                      child: _ExecutiveKpiCard(
                        title: 'Total SIP Seats',
                        value: '${_extensions.length}',
                        subtitle: 'Provisioned extensions',
                        icon: Icons.phone_enabled_rounded,
                        accent: const Color(0xFF0EA5E9),
                      ),
                    ),
                    SizedBox(
                      width: kpiWidth,
                      child: _ExecutiveKpiCard(
                        title: 'Endpoints Online',
                        value: '$registeredCount / ${_extensions.length}',
                        subtitle: 'Live WSS/SIP registrations',
                        icon: Icons.wifi_tethering_rounded,
                        accent: const Color(0xFF10B981),
                      ),
                    ),
                    SizedBox(
                      width: kpiWidth,
                      child: _ExecutiveKpiCard(
                        title: 'Live Switch Domains',
                        value: '${_pbxStatus?['live_domains'] ?? 0}',
                        subtitle: activeDomain ?? 'pbx.techskoop.my',
                        icon: Icons.hub_rounded,
                        accent: const Color(0xFF6366F1),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 22),

                if (wideOverview)
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: tenantSection),
                      const SizedBox(width: 18),
                      Expanded(child: extensionSection),
                    ],
                  )
                else ...[
                  tenantSection,
                  const SizedBox(height: 16),
                  extensionSection,
                ],
              ],
            ),
          ),
        );
      },
    );
  }
  void _showExtensionQrDialog(
    BuildContext context,
    dynamic extRow,
    String fallbackDomain,
    Color accent,
  ) {
    final map = extRow is Map ? extRow : <String, dynamic>{};
    final extNum = (map['extension_number'] ?? '').toString().trim();
    final displayName = (map['display_name'] ?? extNum).toString().trim();
    final sipPass = (map['sip_password'] ?? '').toString().trim();
    final domain = ((map['sip_domain'] ?? '').toString().trim().isNotEmpty
            ? map['sip_domain'].toString().trim()
            : fallbackDomain)
        .trim();

    final magicUri = Uri(
      scheme: 'techskooppbx',
      host: 'provision',
      queryParameters: {
        'ext': extNum,
        'domain': domain,
        if (sipPass.isNotEmpty) 'pass': sipPass,
      },
    ).toString();

    final webAutoBindUrl = Uri.base
        .replace(
          queryParameters: {
            'ext': extNum,
            'domain': domain,
          },
        )
        .toString();

    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Row(
          children: [
            Icon(Icons.qr_code_2_rounded, color: accent),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'Ext $extNum — $displayName',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
        content: SizedBox(
          width: 340,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Scan with Techskoop Cloud PBX Mobile App or send the Magic Link to auto-provision this extension on $domain.',
                style: TextStyle(
                  fontSize: 12.5,
                  color: CorporateTheme.textSecondary(ctx),
                ),
              ),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: QrImageView(
                  data: magicUri,
                  version: QrVersions.auto,
                  size: 200,
                  backgroundColor: Colors.white,
                ),
              ),
              const SizedBox(height: 14),
              SelectableText(
                magicUri,
                maxLines: 2,
                style: TextStyle(
                  fontSize: 11,
                  color: CorporateTheme.textSecondary(ctx),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton.icon(
            onPressed: () {
              Clipboard.setData(ClipboardData(text: webAutoBindUrl));
              Navigator.of(ctx).pop();
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text('Web auto-bind URL copied to clipboard.'),
                ),
              );
            },
            icon: const Icon(Icons.language_rounded, size: 18),
            label: const Text('Copy Web Link'),
          ),
          FilledButton.icon(
            onPressed: () {
              Clipboard.setData(ClipboardData(text: magicUri));
              Navigator.of(ctx).pop();
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text('Magic Provision Link copied to clipboard.'),
                ),
              );
            },
            style: FilledButton.styleFrom(backgroundColor: accent),
            icon: const Icon(Icons.copy_rounded, size: 18),
            label: const Text('Copy Magic Link'),
          ),
        ],
      ),
    );
  }
}

class _ExecutiveKpiCard extends StatelessWidget {
  final String title;
  final String value;
  final String subtitle;
  final IconData icon;
  final Color accent;

  const _ExecutiveKpiCard({
    required this.title,
    required this.value,
    required this.subtitle,
    required this.icon,
    required this.accent,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(9),
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(11),
                  ),
                  child: Icon(icon, color: accent, size: 20),
                ),
                const Spacer(),
                Text(
                  value,
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                    fontFeatures: const [FontFeature.tabularFigures()],
                    color: CorporateTheme.textPrimary(context),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: CorporateTheme.textPrimary(context),
              ),
            ),
            const SizedBox(height: 2),
            Text(
              subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11,
                color: CorporateTheme.textSecondary(context),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

