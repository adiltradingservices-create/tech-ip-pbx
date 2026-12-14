import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter/foundation.dart';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import '../services/web_qr_export_stub.dart' if (dart.library.js_interop) '../services/web_qr_export_web.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:flutter/services.dart';
import '../config/api_config.dart';
import '../services/pbx_api_service.dart';
import '../services/sip_webrtc_service.dart';
import '../theme/corporate_theme.dart';
import 'ai_onboarding_screen.dart';
import 'softphone_screen.dart';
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

class _DashboardShellState extends State<DashboardShell> with WidgetsBindingObserver {
  final SipWebRtcService _sipService = SipWebRtcService();
  int _selectedIndex = 0; // 0: Softphone, 1: AI Builder, 2: Overview, 3: Wallboard
  bool _darkMode = false;
  bool _syncing = false;
  Map<String, dynamic>? _extensionAuth;
  List<dynamic> _tenants = [];
  List<dynamic> _extensions = [];
  Map<String, dynamic>? _pbxStatus;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _initSessionData();
  }

  Future<void> _initSessionData() async {
    if (mounted) setState(() => _syncing = true);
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
      final boundExt = (prefs.getString('techskoop_bound_extension') ?? '').trim();
      final boundDomain = (prefs.getString('techskoop_bound_domain') ?? '').trim();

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

      final status = await widget.api.fetchFusionPbxStatus();
      final tenants = await widget.api.fetchTenants();
      final extensions = await widget.api.fetchExtensions();

      // If a Magic QR bound a specific extension (e.g. 102 or 103), honor it first
      if (boundExt.isNotEmpty && extensions.isNotEmpty) {
        for (final item in extensions) {
          if (item is Map) {
            final m = Map<String, dynamic>.from(item);
            if (m['extension_number']?.toString().trim() == boundExt &&
                (m['sip_password']?.toString() ?? '').isNotEmpty) {
              if (boundDomain.isEmpty ||
                  m['sip_domain']?.toString().trim() == boundDomain) {
                ext = m;
                break;
              }
            }
          }
        }
      }

      // Otherwise prefer extension matching serverBootstrap.sipDomain (pbx.techskoop.my)
      if (ext == null && extensions.isNotEmpty) {
        final preferredDomain = boundDomain.isNotEmpty
            ? boundDomain
            : widget.serverBootstrap.sipDomain.trim();
        Map<String, dynamic>? chosen;
        for (final item in extensions) {
          if (item is Map) {
            final m = Map<String, dynamic>.from(item);
            if ((m['extension_number']?.toString() ?? '').isNotEmpty &&
                (m['sip_password']?.toString() ?? '').isNotEmpty) {
              chosen ??= m;
              if (m['sip_domain']?.toString().trim() == preferredDomain) {
                chosen = m;
                break;
              }
            }
          }
        }
        ext = chosen;
      }

      if (ext != null) {
        final preferredDomain = widget.serverBootstrap.sipDomain.trim();
        final resolvedDomain = preferredDomain.isNotEmpty
            ? preferredDomain
            : ((ext['sip_domain']?.toString().trim().isNotEmpty == true)
                ? ext['sip_domain'].toString().trim()
                : ((webrtc?['sip_domain']?.toString().trim().isNotEmpty == true)
                    ? webrtc!['sip_domain'].toString().trim()
                    : 'pbx.techskoop.my'));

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
                : (defaultTargetPlatform == TargetPlatform.iOS ? 'ios' : 'windows'));
        widget.api.registerDevicePushToken(platform: platformName);
      }

      if (mounted) {
        setState(() {
          _pbxStatus = status;
          _tenants = tenants;
          _extensions = extensions;
        });
      }
    } catch (_) {
    } finally {
      if (mounted) setState(() => _syncing = false);
    }
  }

Future<void> _downloadProvisionQrPng(
  BuildContext context, {
  required String magicLink,
  required String extNum,
  required String domain,
}) async {
  try {
    const double qrSize = 520;
    const double pad = 40;
    const double footerH = 72;
    const double totalW = qrSize + (pad * 2);
    const double totalH = qrSize + (pad * 2) + footerH;

    final recorder = ui.PictureRecorder();
    final canvas = Canvas(
      recorder,
      const Rect.fromLTWH(0, 0, totalW, totalH),
    );

    // White card background
    canvas.drawRect(
      const Rect.fromLTWH(0, 0, totalW, totalH),
      Paint()..color = Colors.white,
    );

    // Render QR matrix
    final painter = QrPainter(
      data: magicLink,
      version: QrVersions.auto,
      gapless: false,
      eyeStyle: const QrEyeStyle(
        eyeShape: QrEyeShape.square,
        color: Color(0xFF0F172A),
      ),
      dataModuleStyle: const QrDataModuleStyle(
        dataModuleShape: QrDataModuleShape.square,
        color: Color(0xFF0F172A),
      ),
    );
    canvas.save();
    canvas.translate(pad, pad);
    painter.paint(canvas, const Size(qrSize, qrSize));
    canvas.restore();

    // Caption below QR
    final pb = ui.ParagraphBuilder(
      ui.ParagraphStyle(
        textAlign: TextAlign.center,
        fontSize: 22,
        fontWeight: FontWeight.w700,
      ),
    )
      ..pushStyle(ui.TextStyle(color: const Color(0xFF0F172A)))
      ..addText('Techskoop Cloud PBX • Ext $extNum ($domain)');
    final paragraph = pb.build()
      ..layout(const ui.ParagraphConstraints(width: totalW - 32));
    canvas.drawParagraph(paragraph, const Offset(16, qrSize + pad + 14));

    final img = await recorder.endRecording().toImage(
          totalW.toInt(),
          totalH.toInt(),
        );
    final byteData = await img.toByteData(format: ui.ImageByteFormat.png);
    if (byteData == null) return;

    final savedLocation = await exportQrPngBytes(
      byteData.buffer.asUint8List(),
      'techskoop_pbx_ext_${extNum}_qr.png',
    );
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('QR PNG exported: $savedLocation')),
      );
    }
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('QR export failed: $e')),
      );
    }
  }
}

Future<void> _showMagicProvisionDialog(BuildContext context) async {
final authToken = await widget.api.getToken() ?? '';
final extList = _extensions.whereType<Map>().toList();
Map<dynamic, dynamic>? selectedExt = extList.isNotEmpty
    ? extList.firstWhere(
        (e) =>
            e['extension_number']?.toString() ==
            _extensionAuth?['extension_number']?.toString(),
        orElse: () => extList.first,
      )
    : null;

String buildLink(Map<dynamic, dynamic>? ext) {
  final extNum = ext?['extension_number']?.toString() ??
      _extensionAuth?['extension_number']?.toString() ??
      '101';
  final domain = ext?['sip_domain']?.toString() ??
      _extensionAuth?['sip_domain']?.toString() ??
      widget.serverBootstrap.sipDomain;
  final wss = widget.serverBootstrap.wssUrl;
  final uri = Uri(
    scheme: 'techskooppbx',
    host: 'provision',
    queryParameters: {
      'ext': extNum,
      'domain': domain,
      'wss': wss,
      if (authToken.isNotEmpty) 'token': authToken,
    },
  );
  return uri.toString();
}

if (!context.mounted) return;
await showDialog<void>(
  context: context,
  builder: (ctx) => StatefulBuilder(
    builder: (ctx, setDlgState) {
      final magicLink = buildLink(selectedExt);
      return AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Row(
          children: [
            Icon(Icons.qr_code_2_rounded, color: CorporateTheme.brandCyan),
            SizedBox(width: 8),
            Text('Magic Link & QR Provisioning'),
          ],
        ),
        content: SizedBox(
          width: 440,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Generate a one-tap provisioning link for a mobile or desktop softphone.',
                style: TextStyle(fontSize: 12.5, color: CorporateTheme.slate500),
              ),
              if (extList.isNotEmpty) ...[
                const SizedBox(height: 12),
                DropdownButtonFormField<Map>(
                  initialValue: selectedExt,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Target Extension',
                    isDense: true,
                  ),
                  items: [
                    for (final e in extList)
                      DropdownMenuItem<Map>(
                        value: e,
                        child: Text(
                          'Ext ${e['extension_number']} — ${e['display_name'] ?? ''} (${e['sip_domain'] ?? ''})',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: (val) => setDlgState(() => selectedExt = val),
                ),
              ],
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: CorporateTheme.subtleFill(ctx),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: CorporateTheme.borderColor(ctx)),
                ),
                child: Column(
                  children: [
                    QrImageView(data: magicLink, version: QrVersions.auto, size: 190, backgroundColor: Colors.white, gapless: false),
                    const SizedBox(height: 6),
                    const Text(
                      'Provisioning Deep Link',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 12,
                      ),
                    ),
                    const SizedBox(height: 6),
                    SelectableText(
                      magicLink,
                      style: const TextStyle(
                        fontSize: 11,
                        fontFamily: 'Consolas',
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        actions: [
          OutlinedButton.icon(
            onPressed: () {
              final extNum = selectedExt?['extension_number']?.toString() ??
                  _extensionAuth?['extension_number']?.toString() ??
                  '101';
              final domain = selectedExt?['sip_domain']?.toString() ??
                  _extensionAuth?['sip_domain']?.toString() ??
                  widget.serverBootstrap.sipDomain;
              _downloadProvisionQrPng(
                context,
                magicLink: magicLink,
                extNum: extNum,
                domain: domain,
              );
            },
            icon: const Icon(Icons.download_rounded, size: 17),
            label: const Text('Download QR PNG'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),
          FilledButton.icon(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: magicLink));
              if (ctx.mounted) Navigator.pop(ctx);
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('Magic provisioning link copied to clipboard'),
                  ),
                );
              }
            },
            icon: const Icon(Icons.copy_rounded, size: 17),
            label: const Text('Copy Magic Link'),
          ),
        ],
      );
    },
  ),
);
}

@override
void dispose() {
    _sipService.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final profile = widget.bootstrap['profile'] as Map<String, dynamic>? ?? {};
    final wide = CorporateTheme.isDesktop(context);
    final compactPhone = CorporateTheme.isCompactPhone(context);
    final activeDomain = _extensionAuth?['sip_domain']?.toString() ??
        (_tenants.isNotEmpty
            ? _tenants.first['sip_domain']?.toString()
            : widget.serverBootstrap.sipDomain);

    final pages = [
      SoftphoneScreen(
        api: widget.api,
        sipService: _sipService,
        extensionAuth: _extensionAuth,
        extensions: _extensions,
        onSyncRequested: _initSessionData,
        onExtensionChanged: (nextAuth) {
          if (mounted) {
            setState(() {
              _extensionAuth = nextAuth;
            });
          }
        },
      ),
      AiOnboardingScreen(api: widget.api, onProvisioned: _initSessionData),
      _buildExecutiveOverview(context, profile, activeDomain),
      _buildWallboardPage(context, activeDomain),
    ];

    return Theme(
      data: _darkMode ? CorporateTheme.darkTheme() : CorporateTheme.lightTheme(),
      child: AnimatedBuilder(
        animation: _sipService,
        builder: (context, _) {
          final isSipRegistered =
              _sipService.registrationState.name == 'REGISTERED';
          final extLabel =
              _extensionAuth?['extension_number']?.toString() ?? 'No Ext';

          return Scaffold(
            appBar: wide
                ? null
                : AppBar(
                    backgroundColor: CorporateTheme.brandNavy,
                    foregroundColor: Colors.white,
                    titleSpacing: compactPhone ? 12 : 16,
                    title: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(6),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Image.asset(
                            'assets/images/techskoop_icon.png',
                            height: 20,
                            errorBuilder: (_, _, _) => const Icon(
                              Icons.phone_in_talk,
                              size: 19,
                              color: CorporateTheme.brandBlue,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        const Expanded(
                          child: Text(
                            'Techskoop Cloud PBX',
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.3,
                              fontSize: 16,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ],
                    ),
                    actions: [
                      IconButton(
                        tooltip: _darkMode ? 'Light Theme' : 'Dark Theme',
                        onPressed: () => setState(() => _darkMode = !_darkMode),
                        icon: Icon(
                          _darkMode
                              ? Icons.light_mode_rounded
                              : Icons.dark_mode_rounded,
                        ),
                      ),
                      IconButton(
                        tooltip: 'Sync PBX',
                        onPressed: _syncing ? null : _initSessionData,
                        icon: const Icon(Icons.refresh_rounded),
                      ),
                      IconButton(
                        tooltip: 'Sign Out',
                        onPressed: () async { final p = await SharedPreferences.getInstance(); await p.remove('techskoop_bound_extension'); await p.remove('techskoop_bound_domain'); widget.onLogout(); },
                        icon: const Icon(Icons.logout_rounded),
                      ),
                    ],
                  ),
            body: Row(
              children: [
                if (wide)
                  _buildExecutiveSidebar(
                    context,
                    profile: profile,
                    extLabel: extLabel,
                    isSipRegistered: isSipRegistered,
                    activeDomain: activeDomain ?? widget.serverBootstrap.sipDomain,
                  ),
                Expanded(
                  child: Column(
                    children: [
                      if (wide)
                        _buildExecutiveTopBar(
                          context,
                          profile: profile,
                          isSipRegistered: isSipRegistered,
                          extLabel: extLabel,
                        ),
                      Expanded(child: pages[_selectedIndex]),
                    ],
                  ),
                ),
              ],
            ),
            bottomNavigationBar: wide
                ? null
                : Container(
                    decoration: BoxDecoration(
                      color: CorporateTheme.brandNavy,
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.22),
                          blurRadius: 14,
                          offset: const Offset(0, -3),
                        ),
                      ],
                    ),
                    child: SafeArea(
                      top: false,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 8,
                        ),
                        child: Row(
                          children: [
                            _MobileNavItem(
                              icon: Icons.dialpad_rounded,
                              label: 'Softphone',
                              selected: _selectedIndex == 0,
                              onTap: () => setState(() => _selectedIndex = 0),
                            ),
                            const SizedBox(width: 6),
                            _MobileNavItem(
                              icon: Icons.auto_awesome,
                              label: 'AI Builder',
                              selected: _selectedIndex == 1,
                              onTap: () => setState(() => _selectedIndex = 1),
                            ),
                            const SizedBox(width: 6),
                            _MobileNavItem(
                              icon: Icons.grid_view_rounded,
                              label: 'Overview',
                              selected: _selectedIndex == 2,
                              onTap: () => setState(() => _selectedIndex = 2),
                            ),
                            const SizedBox(width: 6),
                            _MobileNavItem(
                              icon: Icons.analytics_rounded,
                              label: 'Wallboard',
                              selected: _selectedIndex == 3,
                              onTap: () => setState(() => _selectedIndex = 3),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
          );
        },
      ),
    );
  }

  Widget _buildExecutiveSidebar(
    BuildContext context, {
    required Map<String, dynamic> profile,
    required String extLabel,
    required bool isSipRegistered,
    required String activeDomain,
  }) {
    final role = (profile['role'] ?? 'admin').toString().toUpperCase();
    final email = (profile['email'] ?? 'admin@techskoop.my').toString();

    return Container(
      width: 248,
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [Color(0xFF091526), Color(0xFF0F2342)],
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
        ),
      ),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 18, 16, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Corporate Brand Header
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.06),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.10),
                  ),
                ),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(7),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Image.asset(
                        'assets/images/techskoop_icon.png',
                        height: 24,
                        errorBuilder: (_, _, _) => const Icon(
                          Icons.phone_in_talk,
                          size: 22,
                          color: CorporateTheme.brandBlue,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'TECHSKOOP',
                            style: TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w900,
                              fontSize: 13.5,
                              letterSpacing: 0.8,
                            ),
                          ),
                          Text(
                            'Cloud IP PBX',
                            style: TextStyle(
                              color: Color(0xFF93C5FD),
                              fontWeight: FontWeight.w600,
                              fontSize: 11,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),

              // Active SIP Line Telemetry Card
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: isSipRegistered
                      ? const Color(0xFF10B981).withValues(alpha: 0.14)
                      : const Color(0xFFF59E0B).withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: isSipRegistered
                        ? const Color(0xFF10B981).withValues(alpha: 0.35)
                        : const Color(0xFFF59E0B).withValues(alpha: 0.35),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            color: isSipRegistered
                                ? const Color(0xFF34D399)
                                : const Color(0xFFFBBF24),
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 7),
                        Expanded(
                          child: Text(
                            isSipRegistered
                                ? 'EXT $extLabel • REGISTERED'
                                : 'EXT $extLabel • ${_sipService.statusMessage.toUpperCase()}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 10.5,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.4,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      activeDomain,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.72),
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 20),
              Padding(
                padding: const EdgeInsets.only(left: 8, bottom: 8),
                child: Text(
                  'COMMUNICATIONS',
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.45),
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.1,
                  ),
                ),
              ),
              _SidebarNavTile(
                icon: Icons.dialpad_rounded,
                title: 'Softphone Console',
                subtitle: 'Voice, BLF & CRM Pop',
                selected: _selectedIndex == 0,
                onTap: () => setState(() => _selectedIndex = 0),
              ),

              const SizedBox(height: 18),
              Padding(
                padding: const EdgeInsets.only(left: 8, bottom: 8),
                child: Text(
                  'CONTROL PLANE',
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.45),
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.1,
                  ),
                ),
              ),
              _SidebarNavTile(
                icon: Icons.auto_awesome_rounded,
                title: 'AI PBX Architect',
                subtitle: 'Zero-Touch Provisioning',
                selected: _selectedIndex == 1,
                onTap: () => setState(() => _selectedIndex = 1),
              ),
              const SizedBox(height: 6),
              _SidebarNavTile(
                icon: Icons.grid_view_rounded,
                title: 'Executive Overview',
                subtitle: 'Tenants & SIP Seats',
                selected: _selectedIndex == 2,
                onTap: () => setState(() => _selectedIndex = 2),
              ),
              const SizedBox(height: 6),
              _SidebarNavTile(
                icon: Icons.analytics_rounded,
                title: 'Live Wallboard',
                subtitle: 'Channels & Call Analytics',
                selected: _selectedIndex == 3,
                onTap: () => setState(() => _selectedIndex = 3),
              ),

              const Spacer(),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.05),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.08),
                  ),
                ),
                child: Row(
                  children: [
                    CircleAvatar(
                      radius: 17,
                      backgroundColor: CorporateTheme.brandCyan,
                      child: Text(
                        email.isNotEmpty ? email[0].toUpperCase() : 'A',
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w800,
                          fontSize: 13,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            email,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w700,
                              fontSize: 11.5,
                            ),
                          ),
                          Text(
                            role,
                            style: const TextStyle(
                              color: Color(0xFF7DD3FC),
                              fontWeight: FontWeight.w800,
                              fontSize: 10,
                              letterSpacing: 0.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Sign Out',
                      visualDensity: VisualDensity.compact,
                      onPressed: () async { final p = await SharedPreferences.getInstance(); await p.remove('techskoop_bound_extension'); await p.remove('techskoop_bound_domain'); widget.onLogout(); },
                      icon: Icon(
                        Icons.logout_rounded,
                        size: 18,
                        color: Colors.white.withValues(alpha: 0.78),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildExecutiveTopBar(
    BuildContext context, {
    required Map<String, dynamic> profile,
    required bool isSipRegistered,
    required String extLabel,
  }) {
    const titles = [
      ('Softphone & Unified Communications', 'WebRTC HD Voice, Team BLF & Live CRM Screen-Pop'),
      ('Zero-Touch AI PBX Architect', 'Automated Multi-Tenant Dialplan, Extensions & IVR Builder'),
      ('Executive Infrastructure Overview', 'Multi-Tenant Capacity, SIP Seat Inventory & Switch Health'),
      ('Supervisor Live Wallboard', 'Real-Time FreeSWITCH Channels, SLA Metrics & Call Dispositions'),
    ];
    final current = titles[_selectedIndex];
    final switchLive = _pbxStatus?['connected'] == true;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
      decoration: BoxDecoration(
        color: CorporateTheme.cardColor(context),
        border: Border(
          bottom: BorderSide(color: CorporateTheme.borderColor(context)),
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  current.$1,
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.3,
                    color: CorporateTheme.textPrimary(context),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  current.$2,
                  style: TextStyle(
                    fontSize: 12,
                    color: CorporateTheme.textSecondary(context),
                  ),
                ),
              ],
            ),
          ),
          _TopTelemetryPill(
            icon: Icons.dns_rounded,
            label: switchLive ? 'FusionPBX Live' : 'Switch Staging',
            positive: switchLive,
          ),
          const SizedBox(width: 8),
          _TopTelemetryPill(
            icon: Icons.headset_mic_rounded,
            label: isSipRegistered ? 'Ext $extLabel Online' : 'Ext $extLabel Offline',
            positive: isSipRegistered,
          ),
          const SizedBox(width: 12),
          IconButton.outlined(
            tooltip: _darkMode ? 'Switch to Executive Light' : 'Switch to Midnight Dark',
            onPressed: () => setState(() => _darkMode = !_darkMode),
            icon: Icon(
              _darkMode ? Icons.light_mode_rounded : Icons.dark_mode_rounded,
              size: 19,
            ),
          ),
          const SizedBox(width: 8),
      OutlinedButton.icon(
        onPressed: () => _showMagicProvisionDialog(context),
        icon: const Icon(Icons.qr_code_2_rounded, size: 17),
        label: const Text('Magic Link'),
      ),
      const SizedBox(width: 8),          FilledButton.tonalIcon(
            onPressed: _syncing ? null : _initSessionData,
            icon: _syncing
                ? const SizedBox(
                    width: 15,
                    height: 15,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.sync_rounded, size: 17),
            label: Text(_syncing ? 'Syncing...' : 'Sync Live'),
          ),
        ],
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
              extensions: _extensions,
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
    final registeredCount = _extensions
        .where(
          (e) =>
              (e['registration_status'] ?? '').toString().toLowerCase() ==
              'registered',
        )
        .length;
    final pad = CorporateTheme.pagePadding(context);
    final compactPhone = CorporateTheme.isCompactPhone(context);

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
                const Icon(
                  Icons.apartment_rounded,
                  size: 18,
                  color: CorporateTheme.brandBlue,
                ),
                const SizedBox(width: 8),
                Text(
                  'Provisioned Tenants (${_tenants.length})',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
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
                      color: const Color(0xFFEFF6FF),
                      borderRadius: BorderRadius.circular(11),
                    ),
                    child: const Icon(
                      Icons.business_rounded,
                      color: CorporateTheme.brandBlue,
                    ),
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
                const Icon(
                  Icons.dialpad_rounded,
                  size: 18,
                  color: CorporateTheme.brandCyan,
                ),
                const SizedBox(width: 8),
                Text(
                  'SIP Extension Directory (${_extensions.length})',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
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
                    backgroundColor: const Color(0xFFF1F5F9),
                    foregroundColor: CorporateTheme.slate700,
                    child: Text(
                      e['extension_number']?.toString() ?? '#',
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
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
                    gradient: CorporateTheme.brandGradient,
                    borderRadius: BorderRadius.circular(18),
                    boxShadow: [
                      BoxShadow(
                        color: const Color(0xFF0B192C).withValues(alpha: 0.22),
                        blurRadius: 16,
                        offset: const Offset(0, 6),
                      ),
                    ],
                  ),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.14),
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
                                fontWeight: FontWeight.w800,
                                fontSize: 15,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              'Operator: ${profile['email'] ?? 'admin@techskoop.my'} • Active SIP Domains: ${_pbxStatus?['live_domains'] ?? _tenants.length}',
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.80),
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
                        accent: CorporateTheme.brandBlue,
                      ),
                    ),
                    SizedBox(
                      width: kpiWidth,
                      child: _ExecutiveKpiCard(
                        title: 'Total SIP Seats',
                        value: '${_extensions.length}',
                        subtitle: 'Provisioned extensions',
                        icon: Icons.phone_enabled_rounded,
                        accent: CorporateTheme.brandCyan,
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
}

class _SidebarNavTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final bool selected;
  final VoidCallback onTap;

  const _SidebarNavTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(13),
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            gradient: selected
                ? const LinearGradient(
                    colors: [CorporateTheme.brandBlue, CorporateTheme.brandCyan],
                  )
                : null,
            color: selected ? null : Colors.transparent,
            borderRadius: BorderRadius.circular(13),
          ),
          child: Row(
            children: [
              Icon(
                icon,
                size: 20,
                color: selected
                    ? Colors.white
                    : Colors.white.withValues(alpha: 0.68),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: selected
                            ? Colors.white
                            : Colors.white.withValues(alpha: 0.88),
                        fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                        fontSize: 13,
                      ),
                    ),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: selected
                            ? Colors.white.withValues(alpha: 0.86)
                            : Colors.white.withValues(alpha: 0.50),
                        fontSize: 10.5,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TopTelemetryPill extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool positive;

  const _TopTelemetryPill({
    required this.icon,
    required this.label,
    required this.positive,
  });

  @override
  Widget build(BuildContext context) {
    final fg = positive ? const Color(0xFF047857) : const Color(0xFFB45309);
    final bg = positive ? const Color(0xFFECFDF5) : const Color(0xFFFFFBEB);
    final border = positive ? const Color(0xFFA7F3D0) : const Color(0xFFFDE68A);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: fg),
          const SizedBox(width: 6),
          Text(
            label,
            style: TextStyle(
              color: fg,
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
            ),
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
                    fontWeight: FontWeight.w800,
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

class _MobileNavItem extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _MobileNavItem({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
          decoration: BoxDecoration(
            gradient: selected
                ? const LinearGradient(
                    colors: [CorporateTheme.brandBlue, CorporateTheme.brandCyan],
                  )
                : null,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 17,
                color: selected
                    ? Colors.white
                    : Colors.white.withValues(alpha: 0.65),
              ),
              const SizedBox(width: 4),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    color: selected
                        ? Colors.white
                        : Colors.white.withValues(alpha: 0.65),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}