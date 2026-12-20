import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import '../../config/api_config.dart';
import '../../core/modules/pbx_module.dart';
import '../../core/theme/hd_theme_tokens.dart';

class WhatsAppOmnichannelModule extends PbxModule {
  @override
  String get id => 'whatsapp_omnichannel';

  @override
  String get label => 'WhatsApp';

  @override
  String get subtitle => 'Shared WABA Inbox & Missed-Call Auto Text-Back';

  @override
  IconData get icon => Icons.chat_bubble_rounded;

  @override
  PbxModuleSection get section => PbxModuleSection.workspace;

  @override
  Widget buildPage(BuildContext context, PbxModuleContext ctx) {
    return _WhatsAppOmnichannelScreen(ctx: ctx);
  }
}

class _WhatsAppOmnichannelScreen extends StatefulWidget {
  final PbxModuleContext ctx;
  const _WhatsAppOmnichannelScreen({required this.ctx});

  @override
  State<_WhatsAppOmnichannelScreen> createState() => _WhatsAppOmnichannelScreenState();
}

class _WhatsAppOmnichannelScreenState extends State<_WhatsAppOmnichannelScreen> {
  final TextEditingController _phoneIdCtrl = TextEditingController();
  final TextEditingController _tokenCtrl = TextEditingController();
  final TextEditingController _templateCtrl = TextEditingController(
    text: 'Hi! Sorry we missed your call at Techskoop Cloud PBX. Reply here or call us back anytime.',
  );

  bool _loading = true;
  bool _saving = false;
  bool _autoMissedCallTextBack = true;
  List<dynamic> _threads = [];

  @override
  void initState() {
    super.initState();
    _loadWhatsAppState();
  }

  Future<dynamic> _authHeaders() async {
    final token = await widget.ctx.api.getToken();
    return <String, String>{
      'Content-Type': 'application/json',
      if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
    };
  }

  Future<void> _loadWhatsAppState() async {
    setState(() => _loading = true);
    try {
      final q = Uri.encodeQueryComponent(widget.ctx.activeDomain);
      final res = await http.get(
        Uri.parse('${ApiConfig.baseUrl}/whatsapp/config?domain=$q'),
        headers: Map<String, String>.from(await _authHeaders() as Map),
      );
      if (res.statusCode >= 200 && res.statusCode < 300) {
        final decoded = jsonDecode(res.body);
        if (mounted && decoded is Map) {
          final cfg = decoded['config'];
          if (cfg is Map) {
            _phoneIdCtrl.text = (cfg['phone_number_id'] ?? '').toString();
            if ((cfg['missed_call_template'] ?? '').toString().isNotEmpty) {
              _templateCtrl.text = cfg['missed_call_template'].toString();
            }
            _autoMissedCallTextBack = cfg['auto_missed_call'] != false;
          }
          _threads = (decoded['threads'] as List<dynamic>?) ?? [];
        }
      }
    } catch (_) {}
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _saveWhatsAppConfig() async {
    setState(() => _saving = true);
    try {
      final res = await http.post(
        Uri.parse('${ApiConfig.baseUrl}/whatsapp/config'),
        headers: Map<String, String>.from(await _authHeaders() as Map),
        body: jsonEncode({
          'domain': widget.ctx.activeDomain,
          'phone_number_id': _phoneIdCtrl.text.trim(),
          'access_token': _tokenCtrl.text.trim(),
          'missed_call_template': _templateCtrl.text.trim(),
          'auto_missed_call': _autoMissedCallTextBack,
        }),
      );
      if (!mounted) return;
      if (res.statusCode >= 200 && res.statusCode < 300) {
        _tokenCtrl.clear();
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('WhatsApp Cloud API & Missed-Call Auto-Reply saved.')),
        );
        await _loadWhatsAppState();
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to save WABA config (${res.statusCode})')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('WhatsApp save error: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  void dispose() {
    _phoneIdCtrl.dispose();
    _tokenCtrl.dispose();
    _templateCtrl.dispose();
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
                      color: const Color(0xFF10B981).withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: const Icon(Icons.chat_bubble_rounded, color: Color(0xFF10B981), size: 26),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'WhatsApp Business Cloud Omnichannel',
                          style: TextStyle(
                            color: HdThemeTokens.textPrimary(context),
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Voice Domain: ${widget.ctx.activeDomain} • Missed-Call WhatsApp Follow-Up & Shared Inbox',
                          style: TextStyle(
                            color: HdThemeTokens.textSecondary(context),
                            fontSize: 12.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Refresh Inbox',
                    onPressed: _loadWhatsAppState,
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
                    'Meta WhatsApp Cloud API & Missed-Call Automation',
                    style: TextStyle(
                      color: HdThemeTokens.textPrimary(context),
                      fontWeight: FontWeight.w700,
                      fontSize: 15,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _phoneIdCtrl,
                          decoration: const InputDecoration(
                            labelText: 'WABA Phone Number ID',
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextField(
                          controller: _tokenCtrl,
                          obscureText: true,
                          decoration: const InputDecoration(
                            labelText: 'Permanent System User Access Token',
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: _autoMissedCallTextBack,
                    onChanged: (v) => setState(() => _autoMissedCallTextBack = v),
                    title: const Text('Auto-send WhatsApp message on unanswered inbound calls'),
                    subtitle: const Text('Triggered automatically from FreeSWITCH CDR hangup cause NO_ANSWER / USER_BUSY'),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _templateCtrl,
                    maxLines: 2,
                    decoration: const InputDecoration(
                      labelText: 'Missed-Call WhatsApp Follow-Up Message',
                    ),
                  ),
                  const SizedBox(height: 14),
                  FilledButton.icon(
                    onPressed: _saving ? null : _saveWhatsAppConfig,
                    style: FilledButton.styleFrom(backgroundColor: accent),
                    icon: const Icon(Icons.save_rounded, size: 18),
                    label: Text(_saving ? 'Saving WABA...' : 'Save WhatsApp Integration'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            if (!_loading)
              Container(
                padding: const EdgeInsets.all(20),
                decoration: HdThemeTokens.hdCardDecoration(context),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Recent Omnichannel Conversations (${_threads.length})',
                      style: TextStyle(
                        color: HdThemeTokens.textPrimary(context),
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    if (_threads.isEmpty)
                      Text(
                        'Webhook endpoint ready at ${ApiConfig.baseUrl}/whatsapp/webhook. Incoming customer messages and missed-call follow-ups appear here.',
                        style: TextStyle(color: HdThemeTokens.textSecondary(context), fontSize: 13),
                      )
                    else
                      for (final t in _threads)
                        if (t is Map)
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: const Icon(Icons.person_rounded, color: Color(0xFF10B981)),
                            title: Text('${t['customer_phone'] ?? 'Unknown'}'),
                            subtitle: Text('${t['last_message'] ?? ''}'),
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