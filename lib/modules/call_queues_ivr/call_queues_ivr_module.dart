import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import '../../config/api_config.dart';
import '../../core/modules/pbx_module.dart';
import '../../core/theme/hd_theme_tokens.dart';

class CallQueuesIvrModule extends PbxModule {
  @override
  String get id => 'call_queues_ivr';

  @override
  String get label => 'IVR & Queues';

  @override
  String get subtitle => 'Visual Auto-Attendant, Time Conditions & Agent Queues';

  @override
  IconData get icon => Icons.account_tree_rounded;

  @override
  PbxModuleSection get section => PbxModuleSection.administration;

  @override
  bool get requiresAdmin => true;

  @override
  Widget buildPage(BuildContext context, PbxModuleContext ctx) {
    return _CallQueuesIvrScreen(ctx: ctx);
  }
}

class _CallQueuesIvrScreen extends StatefulWidget {
  final PbxModuleContext ctx;
  const _CallQueuesIvrScreen({required this.ctx});

  @override
  State<_CallQueuesIvrScreen> createState() => _CallQueuesIvrScreenState();
}

class _CallQueuesIvrScreenState extends State<_CallQueuesIvrScreen> {
  final TextEditingController _ivrNameCtrl = TextEditingController(text: 'Main Reception IVR');
  final TextEditingController _ivrExtCtrl = TextEditingController(text: '5000');
  final TextEditingController _greetingCtrl = TextEditingController(
    text: 'Thank you for calling. Press 1 for Sales, Press 2 for Technical Support, or Press 0 for Operator.',
  );

  bool _saving = false;
  bool _loading = true;
  String _ringStrategy = 'simultaneous';
  final Map<String, String> _dtmfRoutes = {
    '1': 'Ring Group: Sales (6001)',
    '2': 'Call Queue: Support (6002)',
    '0': 'Extension: Reception (101)',
  };
  List<dynamic> _ivrList = [];

  @override
  void initState() {
    super.initState();
    _loadIvrMenus();
  }

  Future<dynamic> _authHeaders() async {
    final token = await widget.ctx.api.getToken();
    return {
      'Content-Type': 'application/json',
      if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
    };
  }

  Future<void> _loadIvrMenus() async {
    setState(() => _loading = true);
    try {
      final q = Uri.encodeQueryComponent(widget.ctx.activeDomain);
      final res = await http.get(
        Uri.parse('${ApiConfig.baseUrl}/ivr?domain=$q'),
        headers: Map<String, String>.from(await _authHeaders() as Map),
      );
      if (res.statusCode >= 200 && res.statusCode < 300) {
        final decoded = jsonDecode(res.body);
        if (mounted && decoded is Map) {
          setState(() {
            _ivrList = (decoded['ivrs'] as List<dynamic>?) ?? [];
          });
        }
      }
    } catch (_) {}
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _saveIvrMenu() async {
    setState(() => _saving = true);
    try {
      final res = await http.post(
        Uri.parse('${ApiConfig.baseUrl}/ivr'),
        headers: Map<String, String>.from(await _authHeaders() as Map),
        body: jsonEncode({
          'domain': widget.ctx.activeDomain,
          'name': _ivrNameCtrl.text.trim(),
          'extension': _ivrExtCtrl.text.trim(),
          'greeting_text': _greetingCtrl.text.trim(),
          'ring_strategy': _ringStrategy,
          'dtmf_routes': _dtmfRoutes,
        }),
      );
      if (!mounted) return;
      if (res.statusCode >= 200 && res.statusCode < 300) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('IVR & Queue dialplan saved and synced to FreeSWITCH.')),
        );
        await _loadIvrMenus();
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('IVR save failed (${res.statusCode})')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('IVR request error: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  void dispose() {
    _ivrNameCtrl.dispose();
    _ivrExtCtrl.dispose();
    _greetingCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final accent = widget.ctx.brand.primaryColor;

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1120),
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Container(
              padding: const EdgeInsets.all(20),
              decoration: HdThemeTokens.hdCardDecoration(context),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Icon(Icons.account_tree_rounded, color: accent, size: 26),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Visual IVR & Call Queue Builder',
                          style: TextStyle(
                            color: HdThemeTokens.textPrimary(context),
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Voice Domain: ${widget.ctx.activeDomain} • Auto-Attendant & ACD Queues',
                          style: TextStyle(
                            color: HdThemeTokens.textSecondary(context),
                            fontSize: 12.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Reload IVRs',
                    onPressed: _loadIvrMenus,
                    icon: const Icon(Icons.refresh_rounded),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(20),
              decoration: HdThemeTokens.hdCardDecoration(context),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Configure Auto-Attendant Menu',
                    style: TextStyle(
                      color: HdThemeTokens.textPrimary(context),
                      fontWeight: FontWeight.w700,
                      fontSize: 15,
                    ),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        flex: 2,
                        child: TextField(
                          controller: _ivrNameCtrl,
                          decoration: const InputDecoration(labelText: 'IVR Menu Name'),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextField(
                          controller: _ivrExtCtrl,
                          decoration: const InputDecoration(labelText: 'IVR Extension'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _greetingCtrl,
                    maxLines: 2,
                    decoration: const InputDecoration(
                      labelText: 'TTS / Audio Greeting Prompt',
                    ),
                  ),
                  const SizedBox(height: 14),
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      for (final strat in const [
                        ('simultaneous', 'Ring All Agents'),
                        ('round_robin', 'Round Robin Queue'),
                        ('longest_idle', 'Longest Idle Agent'),
                      ])
                        ChoiceChip(
                          label: Text(strat.$2),
                          selected: _ringStrategy == strat.$1,
                          onSelected: (_) => setState(() => _ringStrategy = strat.$1),
                        ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  for (final entry in _dtmfRoutes.entries)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Row(
                        children: [
                          Container(
                            width: 34,
                            height: 34,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: accent.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              entry.key,
                              style: TextStyle(
                                color: accent,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              'DTMF Key ${entry.key} -> ${entry.value}',
                              style: TextStyle(
                                color: HdThemeTokens.textPrimary(context),
                                fontSize: 13.5,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  const SizedBox(height: 14),
                  FilledButton.icon(
                    onPressed: _saving ? null : _saveIvrMenu,
                    style: FilledButton.styleFrom(backgroundColor: accent),
                    icon: const Icon(Icons.publish_rounded, size: 18),
                    label: Text(_saving ? 'Deploying Dialplan...' : 'Save & Deploy IVR'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            if (!_loading && _ivrList.isNotEmpty)
              Container(
                padding: const EdgeInsets.all(20),
                decoration: HdThemeTokens.hdCardDecoration(context),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Active Domain IVRs (${_ivrList.length})',
                      style: TextStyle(
                        color: HdThemeTokens.textPrimary(context),
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 10),
                    for (final item in _ivrList)
                      if (item is Map)
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: Icon(Icons.dialpad_rounded, color: accent),
                          title: Text('${item['name'] ?? 'IVR'} (Ext ${item['extension'] ?? '-'})'),
                          subtitle: Text('${item['greeting_text'] ?? ''}'),
                        ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}