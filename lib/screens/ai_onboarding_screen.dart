import 'package:flutter/material.dart';
import '../services/pbx_api_service.dart';

class AiOnboardingScreen extends StatefulWidget {
  final PbxApiService api;
  final VoidCallback? onProvisioned;

  const AiOnboardingScreen({
    super.key,
    required this.api,
    this.onProvisioned,
  });

  @override
  State<AiOnboardingScreen> createState() => _AiOnboardingScreenState();
}

class _AiOnboardingScreenState extends State<AiOnboardingScreen> {
  final _companyCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _promptCtrl = TextEditingController(
    text: '4 extensions with Sales and Support departments and a welcome IVR.',
  );

  bool _loading = false;
  String? _error;
  String? _sessionCode;
  Map<String, dynamic>? _plan;
  Map<String, dynamic>? _provisionedResult;

  Future<void> _generatePlan() async {
    setState(() {
      _loading = true;
      _error = null;
      _provisionedResult = null;
    });
    try {
      final res = await widget.api.createAiPbxPlan(
        companyName: _companyCtrl.text,
        contactEmail: _emailCtrl.text,
        prompt: _promptCtrl.text,
      );
      setState(() {
        _sessionCode = res['session_code'] as String?;
        _plan = res['plan'] as Map<String, dynamic>?;
      });
    } catch (e) {
      setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      setState(() => _loading = false);
    }
  }

  Future<void> _provisionNow() async {
    if (_sessionCode == null) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await widget.api.executeAiProvisioning(
        sessionCode: _sessionCode!,
        contactEmail: _emailCtrl.text,
      );
      setState(() => _provisionedResult = res);
      widget.onProvisioned?.call();
    } catch (e) {
      setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      setState(() => _loading = false);
    }
  }

  @override
  void dispose() {
    _companyCtrl.dispose();
    _emailCtrl.dispose();
    _promptCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 680),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Zero-Touch AI PBX Architect',
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              const SizedBox(height: 6),
              const Text(
                'Describe your team and call flow—AI designs extensions, ring groups, and an 8kHz IVR greeting, then deploys live on Techskoop Cloud PBX.',
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _companyCtrl,
                decoration: const InputDecoration(
                  labelText: 'Company Name',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _emailCtrl,
                decoration: const InputDecoration(
                  labelText: 'Admin Email',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _promptCtrl,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'Describe Extensions, Departments & IVR Greeting',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 14),
              FilledButton.icon(
                onPressed: _loading ? null : _generatePlan,
                icon: const Icon(Icons.auto_awesome),
                label: Text(_loading ? 'Working...' : '1. Generate AI PBX Plan'),
              ),
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(_error!, style: const TextStyle(color: Colors.red)),
              ],
              if (_plan != null) ...[
                const SizedBox(height: 16),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Blueprint (${_plan!['sip_domain']})',
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'Extensions: ${(_plan!['extensions'] as List).map((e) => '${e['extension']} (${e['display_name']})').join(', ')}',
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Ring Groups: ${(_plan!['ring_groups'] as List).map((r) => '${r['extension']} ${r['name']}').join(', ')}',
                        ),
                        const SizedBox(height: 14),
                        FilledButton.icon(
                          onPressed: _loading ? null : _provisionNow,
                          icon: const Icon(Icons.rocket_launch),
                          label: const Text('2. Deploy Live Cloud IP PBX'),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
              if (_provisionedResult != null) ...[
                const SizedBox(height: 16),
                Card(
                  color: Colors.green.shade50,
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: SelectableText(
                      'LIVE! Portal: ${_provisionedResult!['portal_login']['url']}\n'
                      'Admin Email: ${_provisionedResult!['portal_login']['admin_email']}\n'
                      'Temp Password: ${_provisionedResult!['portal_login']['admin_password']}\n'
                      'SIP Domain: ${_provisionedResult!['tenant']['sip_domain']}',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}