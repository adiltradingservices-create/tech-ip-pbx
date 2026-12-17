import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import '../config/api_config.dart';
import '../services/pbx_api_service.dart';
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
bool _loading = false;
bool _obscure = true;
String? _error;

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
  final token = _extractProvisionToken(rawValue);
  if (token == null) {
    setState(() => _error = 'Invalid QR code: missing provisioning token.');
    return;
  }
  final parsedUri = Uri.tryParse(rawValue.trim());
  final qrExt = parsedUri?.queryParameters['ext']?.trim() ?? '';
  final qrDomain = parsedUri?.queryParameters['domain']?.trim() ?? '';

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

    await widget.api.saveToken(token);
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
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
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
            const Text(
              'Paste a techskooppbx://provision?token=... link or session token to bind your extension.',
              style: TextStyle(fontSize: 12.5, color: CorporateTheme.slate500),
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
                style: const TextStyle(color: Color(0xFFB91C1C), fontSize: 12),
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
                    setDlgState(() => dialogError = 'Enter a valid link or token.');
                    return;
                  }
                  setDlgState(() {
                    saving = true;
                    dialogError = null;
                  });
                  try {
                    await widget.api.saveToken(token);
                    await widget.api.fetchWorkspaceBootstrap();
                    if (ctx.mounted) Navigator.pop(ctx);
                    widget.onAuthenticated();
                  } catch (e) {
                    await widget.api.clearToken();
                    setDlgState(() {
                      saving = false;
                      dialogError = e.toString().replaceFirst('Exception: ', '');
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
  final prefs = await SharedPreferences.getInstance(); await prefs.remove('techskoop_bound_extension'); await prefs.remove('techskoop_bound_domain'); await widget.api.login(_emailCtrl.text, _passCtrl.text);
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
super.dispose();
}

@override
Widget build(BuildContext context) {
final companyName =
    widget.brand['company_name']?.toString() ?? 'Techskoop Cloud IP PBX';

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
                  child: Image.asset(
                    'assets/images/techskoop_logo.png',
                    height: 112,
                    fit: BoxFit.contain,
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  companyName,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                    color: CorporateTheme.slate900,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'SIP Domain: ${widget.serverBootstrap.sipDomain}',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 12.5,
                    color: CorporateTheme.slate500,
                  ),
                ),
                const SizedBox(height: 24),
                TextField(
                  controller: _emailCtrl,
                  keyboardType: TextInputType.emailAddress,
                  decoration: const InputDecoration(
                    labelText: 'Work Email',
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
                        _obscure ? Icons.visibility_off : Icons.visibility,
                      ),
                      onPressed: () => setState(() => _obscure = !_obscure),
                    ),
                  ),
                ),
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
                  onPressed: _loading ? null : _submit,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    child: Text(_loading ? 'Authenticating...' : 'Sign In to Portal'),
                  ),
                ),
                const SizedBox(height: 10),
                if (!kIsWeb &&
                    (defaultTargetPlatform == TargetPlatform.android ||
                        defaultTargetPlatform == TargetPlatform.iOS)) ...[
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      side: const BorderSide(color: CorporateTheme.brandCyan),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    onPressed: _loading ? null : _openQrScanner,
                    icon: const Icon(
                      Icons.qr_code_scanner_rounded,
                      size: 20,
                      color: CorporateTheme.brandCyan,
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
                const Divider(color: CorporateTheme.borderSubtle),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    side: const BorderSide(color: CorporateTheme.borderSubtle),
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