import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../config/api_config.dart';
import '../models/tenant_brand_config.dart';
import '../services/pbx_api_service.dart';
import '../core/theme/hd_theme_tokens.dart';
import '../theme/corporate_theme.dart';
import 'ai_onboarding_screen.dart';

class LoginScreen extends StatefulWidget {
  final PbxApiService api;
  final Map<String, dynamic> brand;
  final BootstrapConfig serverBootstrap;
  final VoidCallback onAuthenticated;

  const LoginScreen({
    super.key,
    required this.api,
    required this.brand,
    this.serverBootstrap = const BootstrapConfig(),
    required this.onAuthenticated,
  });

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _emailCtrl = TextEditingController();
  final _passCtrl = TextEditingController();
  final _domainCtrl = TextEditingController();
  final _extCtrl = TextEditingController();
  final _sipPassCtrl = TextEditingController();

  bool _extensionMode = true;
  bool _loading = false;
  bool _obscure = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _domainCtrl.text = widget.serverBootstrap.sipDomain;
    final qp = Uri.base.queryParameters;
    if (qp['signup'] == '1' || qp['order'] == '1' || qp['trial'] == '1') {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => AiOnboardingScreen(
              api: widget.api,
              onProvisioned: widget.onAuthenticated,
            ),
          ),
        );
      });
    }
  }

  String? _extractProvisionToken(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    if (trimmed.contains('token=')) {
      final uri = Uri.tryParse(trimmed);
      final qToken = uri?.queryParameters['token'];
      if (qToken != null && qToken.isNotEmpty) return qToken;
      final after = trimmed.split('token=').last.split('&').first;
      return after.isNotEmpty ? after : null;
    }
    return trimmed;
  }

  Future<void> _applyProvisionRaw(String rawValue) async {
    final trimmed = rawValue.trim();
    final parsedUri = Uri.tryParse(trimmed);
    final qrExt = parsedUri?.queryParameters['ext']?.trim() ?? '';
    final qrDomain = parsedUri?.queryParameters['domain']?.trim() ?? '';
    final qrPass = parsedUri?.queryParameters['pass']?.trim() ?? '';
    final hasExtCreds = qrExt.isNotEmpty && qrDomain.isNotEmpty && qrPass.isNotEmpty;
    final token = trimmed.contains('token=') || !hasExtCreds
        ? _extractProvisionToken(trimmed)
        : null;

    if (!hasExtCreds && (token == null || token.startsWith('techskooppbx://'))) {
      setState(() => _error = 'Invalid QR code: missing provisioning credentials or token.');
      return;
    }

    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final prefs = await SharedPreferences.getInstance();
      if (qrExt.isNotEmpty) {
        await prefs.setString('techskoop_bound_extension', qrExt);
      } else {
        await prefs.remove('techskoop_bound_extension');
      }
      if (qrDomain.isNotEmpty) {
        await prefs.setString('techskoop_bound_domain', qrDomain);
      } else {
        await prefs.remove('techskoop_bound_domain');
      }
      if (qrPass.isNotEmpty) {
        await prefs.setString('techskoop_bound_password', qrPass);
      } else {
        await prefs.remove('techskoop_bound_password');
      }

      if (hasExtCreds) {
        await widget.api.extensionLogin(
          sipDomain: qrDomain,
          extensionNumber: qrExt,
          sipPassword: qrPass,
        );
      } else {
        await widget.api.saveToken(token!);
      }
      await widget.api.fetchWorkspaceBootstrap();
      widget.onAuthenticated();
    } catch (e) {
      await widget.api.clearToken();
      if (mounted) {
        setState(() {
          _loading = false;
          _error = e.toString().replaceFirst('Exception: ', '');
        });
      }
    }
  }

  Future<void> _openQrScanner() async {
    bool handled = false;
    final scanned = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (scanCtx) => Scaffold(
          backgroundColor: Colors.black,
          appBar: AppBar(
            backgroundColor: Colors.black,
            foregroundColor: Colors.white,
            title: const Text('Scan Magic Provision QR'),
          ),
          body: Stack(
            alignment: Alignment.center,
            children: [
              MobileScanner(
                onDetect: (capture) {
                  if (handled) return;
                  for (final barcode in capture.barcodes) {
                    final raw = barcode.rawValue;
                    if (raw != null && raw.trim().isNotEmpty) {
                      handled = true;
                      Navigator.of(scanCtx).pop(raw.trim());
                      break;
                    }
                  }
                },
              ),
              Container(
                width: 240,
                height: 240,
                decoration: BoxDecoration(
                  border: Border.all(color: CorporateTheme.brandCyan, width: 3),
                  borderRadius: BorderRadius.circular(20),
                ),
              ),
              const Positioned(
                bottom: 36,
                child: Text(
                  'Point camera at the QR code on your desktop or admin portal',
                  style: TextStyle(color: Colors.white, fontSize: 13),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (scanned != null && scanned.isNotEmpty) {
      await _applyProvisionRaw(scanned);
    }
  }

  Future<void> _showMagicLinkDialog() async {
    final linkCtrl = TextEditingController();
    String? dialogError;
    bool saving = false;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: const Row(
            children: [
              Icon(Icons.qr_code_2_rounded, color: CorporateTheme.brandCyan),
              SizedBox(width: 8),
              Text('Magic Provision Link'),
            ],
          ),
          content: SizedBox(
            width: 380,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Paste a techskooppbx://provision?token=... link or session token to bind your extension.',
                  style:
                      TextStyle(fontSize: 12.5, color: HdThemeTokens.textSecondary(context)),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: linkCtrl,
                  autofocus: true,
                  decoration: const InputDecoration(
                    labelText: 'Provision Link or Token',
                    hintText: 'techskooppbx://provision?token=...',
                  ),
                ),
                if (dialogError != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    dialogError!,
                    style:
                        const TextStyle(color: Color(0xFFB91C1C), fontSize: 12),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: saving ? null : () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: saving
                  ? null
                  : () async {
                      final token = _extractProvisionToken(linkCtrl.text);
                      if (token == null) {
                        setDlgState(
                            () => dialogError = 'Enter a valid link or token.');
                        return;
                      }
                      setDlgState(() {
                        saving = true;
                        dialogError = null;
                      });
                      try {
                        final rawLink = linkCtrl.text.trim();
                        if (ctx.mounted) Navigator.pop(ctx);
                        await _applyProvisionRaw(rawLink);
                      } catch (e) {
                        await widget.api.clearToken();
                        setDlgState(() {
                          saving = false;
                          dialogError =
                              e.toString().replaceFirst('Exception: ', '');
                        });
                      }
                    },
              child: Text(saving ? 'Connecting...' : 'Apply Token'),
            ),
          ],
        ),
      ),
    );
    linkCtrl.dispose();
  }

  Future<void> _submit() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final prefs = await SharedPreferences.getInstance();
      if (_extensionMode) {
        final domain = _domainCtrl.text.trim().isEmpty
            ? widget.serverBootstrap.sipDomain
            : _domainCtrl.text.trim();
        final ext = _extCtrl.text.trim();
        final sipPass = _sipPassCtrl.text.trim();

        await widget.api.extensionLogin(
          sipDomain: domain,
          extensionNumber: ext,
          sipPassword: sipPass,
        );
        await prefs.setString('techskoop_bound_extension', ext);
        await prefs.setString('techskoop_bound_domain', domain);
        await prefs.setString('techskoop_bound_password', sipPass);
      } else {
        await prefs.remove('techskoop_bound_extension');
        await prefs.remove('techskoop_bound_domain');
        await prefs.remove('techskoop_bound_password');
        await widget.api.login(_emailCtrl.text, _passCtrl.text);
      }
      widget.onAuthenticated();
    } catch (e) {
      setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  void dispose() {
    _emailCtrl.dispose();
    _passCtrl.dispose();
    _domainCtrl.dispose();
    _extCtrl.dispose();
    _sipPassCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final brandCfg = TenantBrandConfig.fromJson(widget.brand);
    final companyName =
        widget.brand['company_name']?.toString() ?? brandCfg.appName;
    final primaryColor = brandCfg.primaryColor;

    return Scaffold(
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(28),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: (brandCfg.logoLightUrl ?? '').trim().isNotEmpty
                          ? Image.network(
                              brandCfg.logoLightUrl!.trim(),
                              height: 92,
                              fit: BoxFit.contain,
                              errorBuilder: (_, _, _) => Image.asset(
                                'assets/images/techskoop_logo.png',
                                height: 104,
                                fit: BoxFit.contain,
                              ),
                            )
                          : Image.asset(
                              'assets/images/techskoop_logo.png',
                              height: 104,
                              fit: BoxFit.contain,
                            ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      companyName,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                        color: Theme.of(context).colorScheme.onSurface,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      brandCfg.tagline,
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 12.5, color: HdThemeTokens.textSecondary(context),
                      ),
                    ),
                    const SizedBox(height: 18),

                    // Segmented Role Switcher: Extension Softphone vs Admin Portal
                    SegmentedButton<bool>(
                      segments: const [
                        ButtonSegment<bool>(
                          value: true,
                          icon: Icon(Icons.dialpad_rounded, size: 17),
                          label: Text('Extension'),
                        ),
                        ButtonSegment<bool>(
                          value: false,
                          icon: Icon(Icons.admin_panel_settings_rounded,
                              size: 17),
                          label: Text('Admin Portal'),
                        ),
                      ],
                      selected: {_extensionMode},
                      onSelectionChanged: (sel) {
                        setState(() {
                          _extensionMode = sel.first;
                          _error = null;
                        });
                      },
                    ),
                    const SizedBox(height: 18),

                    if (_extensionMode) ...[
                      TextField(
                        controller: _domainCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Company SIP Domain',
                          hintText: 'pbx.techskoop.my',
                          prefixIcon: Icon(Icons.dns_outlined),
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _extCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Extension Number',
                          hintText: 'e.g. 101',
                          prefixIcon: Icon(Icons.phone_in_talk_outlined),
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _sipPassCtrl,
                        obscureText: _obscure,
                        onSubmitted: (_) => _loading ? null : _submit(),
                        decoration: InputDecoration(
                          labelText: 'SIP Password',
                          prefixIcon: const Icon(Icons.lock_outline),
                          suffixIcon: IconButton(
                            icon: Icon(
                              _obscure
                                  ? Icons.visibility_off
                                  : Icons.visibility,
                            ),
                            onPressed: () =>
                                setState(() => _obscure = !_obscure),
                          ),
                        ),
                      ),
                    ] else ...[
                      TextField(
                        controller: _emailCtrl,
                        keyboardType: TextInputType.emailAddress,
                        decoration: const InputDecoration(
                          labelText: 'Admin Work Email',
                          prefixIcon: Icon(Icons.mail_outline),
                        ),
                      ),
                      const SizedBox(height: 14),
                      TextField(
                        controller: _passCtrl,
                        obscureText: _obscure,
                        onSubmitted: (_) => _loading ? null : _submit(),
                        decoration: InputDecoration(
                          labelText: 'Password',
                          prefixIcon: const Icon(Icons.lock_outline),
                          suffixIcon: IconButton(
                            icon: Icon(
                              _obscure
                                  ? Icons.visibility_off
                                  : Icons.visibility,
                            ),
                            onPressed: () =>
                                setState(() => _obscure = !_obscure),
                          ),
                        ),
                      ),
                    ],

                    if (_error != null) ...[
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFEF2F2),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: const Color(0xFFFECACA)),
                        ),
                        child: Text(
                          _error!,
                          style: const TextStyle(
                            color: Color(0xFFB91C1C),
                            fontSize: 12.5,
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 20),
                    FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: primaryColor,
                      ),
                      onPressed: _loading ? null : _submit,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 13),
                        child: Text(
                          _loading
                              ? 'Authenticating...'
                              : (_extensionMode
                                  ? 'Connect Extension'
                                  : 'Sign In to Admin Portal'),
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    if (!kIsWeb &&
                        (defaultTargetPlatform == TargetPlatform.android ||
                            defaultTargetPlatform == TargetPlatform.iOS)) ...[
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          side: BorderSide(color: primaryColor),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        onPressed: _loading ? null : _openQrScanner,
                        icon: Icon(
                          Icons.qr_code_scanner_rounded,
                          size: 20,
                          color: primaryColor,
                        ),
                        label: const Text('Scan Magic QR Code'),
                      ),
                      const SizedBox(height: 6),
                    ],
                    TextButton.icon(
                      onPressed: _loading ? null : _showMagicLinkDialog,
                      icon: const Icon(Icons.link_rounded, size: 18),
                      label: const Text('Paste Magic Provision Link / Token'),
                    ),
                    const SizedBox(height: 10),
                    Divider(color: HdThemeTokens.hairlineBorder(context)),
                    const SizedBox(height: 12),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        side:
                            BorderSide(color: HdThemeTokens.hairlineBorder(context)),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      onPressed: () {
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => Scaffold(
                              appBar: AppBar(
                                title: Row(
                                  children: [
                                    Image.asset(
                                      'assets/images/techskoop_icon.png',
                                      height: 26,
                                    ),
                                    const SizedBox(width: 10),
                                    const Text('Zero-Touch AI PBX Setup'),
                                  ],
                                ),
                              ),
                              body: AiOnboardingScreen(api: widget.api),
                            ),
                          ),
                        );
                      },
                      icon: const Icon(Icons.auto_awesome),
                      label: const Text('New Business? Launch PBX with AI'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
