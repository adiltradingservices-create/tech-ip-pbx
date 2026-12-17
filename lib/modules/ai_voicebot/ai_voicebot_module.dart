import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import '../../config/api_config.dart';
import '../../core/modules/pbx_module.dart';
import '../../core/theme/hd_theme_tokens.dart';

class AiVoicebotModule extends PbxModule {
  @override
  String get id => 'ai_voicebot';

  @override
  String get label => 'AI Receptionist';

  @override
  String get subtitle => '24/7 Conversational AI IVR, FAQ Grounding & Warm Transfer';

  @override
  IconData get icon => Icons.support_agent_rounded;

  @override
  PbxModuleSection get section => PbxModuleSection.workspace;

  @override
  bool get requiresAdmin => true;

  @override
  Widget buildPage(BuildContext context, PbxModuleContext ctx) {
    return _AiVoicebotScreen(ctx: ctx);
  }
}

class _AiVoicebotScreen extends StatefulWidget {
  final PbxModuleContext ctx;
  const _AiVoicebotScreen({required this.ctx});

  @override
  State<_AiVoicebotScreen> createState() => _AiVoicebotScreenState();
}

class _AiVoicebotScreenState extends State<_AiVoicebotScreen> {
  final TextEditingController _botExtCtrl = TextEditingController(text: '7000');
  final TextEditingController _handoffExtCtrl = TextEditingController(text: '101');
  final TextEditingController _personaCtrl = TextEditingController(
    text: 'You are the virtual receptionist for Techskoop. Answer politely in English or Bahasa Melayu, capture caller name and requirement, and transfer urgent sales or support calls to extension 101.',
  );
  final TextEditingController _faqCtrl = TextEditingController(
    text: 'Business hours: Monday to Friday 9:00 AM - 6:00 PM MYT. Support email: support@techskoop.my.',
  );

  String _voiceModel = 'en-MY-Neural-Female';
  bool _enabled = true;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _loadVoicebot();
  }

  Future<dynamic> _authHeaders() async {
    final token = await widget.ctx.api.getToken();
    return <String, String>{
      'Content-Type': 'application/json',
      if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
    };
  }

  Future<void> _loadVoicebot() async {
    try {
      final q = Uri.encodeQueryComponent(widget.ctx.activeDomain);
      final res = await http.get(
        Uri.parse('${ApiConfig.baseUrl}/voicebot?domain=$q'),
        headers: Map<String, String>.from(await _authHeaders() as Map),
      );
      if (res.statusCode >= 200 && res.statusCode < 300) {
        final decoded = jsonDecode(res.body);
        if (mounted && decoded is Map && decoded['bot'] is Map) {
          final bot = decoded['bot'] as Map;
          setState(() {
            _botExtCtrl.text = (bot['bot_extension'] ?? '7000').toString();
            _handoffExtCtrl.text = (bot['handoff_extension'] ?? '101').toString();
            if ((bot['system_prompt'] ?? '').toString().isNotEmpty) {
              _personaCtrl.text = bot['system_prompt'].toString();
            }
            if ((bot['knowledge_base'] ?? '').toString().isNotEmpty) {
              _faqCtrl.text = bot['knowledge_base'].toString();
            }
            _voiceModel = (bot['voice_profile'] ?? _voiceModel).toString();
            _enabled = bot['enabled'] != false;
          });
        }
      }
    } catch (_) {}
  }

  Future<void> _saveVoicebot() async {
    setState(() => _saving = true);
    try {
      final res = await http.post(
        Uri.parse('${ApiConfig.baseUrl}/voicebot'),
        headers: Map<String, String>.from(await _authHeaders() as Map),
        body: jsonEncode({
          'domain': widget.ctx.activeDomain,
          'bot_extension': _botExtCtrl.text.trim(),
          'handoff_extension': _handoffExtCtrl.text.trim(),
          'voice_profile': _voiceModel,
          'system_prompt': _personaCtrl.text.trim(),
          'knowledge_base': _faqCtrl.text.trim(),
          'enabled': _enabled,
        }),
      );
      if (!mounted) return;
      if (res.statusCode >= 200 && res.statusCode < 300) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('AI Receptionist & Voice IVR saved and synced to FreeSWITCH.')),
        );
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Save failed (${res.statusCode})')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('AI Voicebot error: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  void dispose() {
    _botExtCtrl.dispose();
    _handoffExtCtrl.dispose();
    _personaCtrl.dispose();
    _faqCtrl.dispose();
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
                    child: Icon(Icons.support_agent_rounded, color: accent, size: 26),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '24/7 Conversational AI Receptionist & Voice IVR',
                          style: TextStyle(
                            color: HdThemeTokens.textPrimary(context),
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Voice Domain: ${widget.ctx.activeDomain} • Natural Voice Intent Routing & Warm SIP Handoff',
                          style: TextStyle(
                            color: HdThemeTokens.textSecondary(context),
                            fontSize: 12.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Switch(
                    value: _enabled,
                    onChanged: (v) => setState(() => _enabled = v),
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
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _botExtCtrl,
                          decoration: const InputDecoration(labelText: 'AI Receptionist Extension'),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextField(
                          controller: _handoffExtCtrl,
                          decoration: const InputDecoration(labelText: 'Human Warm-Transfer Extension'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      for (final v in const [
                        ('en-MY-Neural-Female', 'Bilingual EN/BM Female'),
                        ('en-US-Studio-Male', 'Executive English Male'),
                        ('ms-MY-OsmanNeural', 'Bahasa Melayu Natural'),
                      ])
                        ChoiceChip(
                          label: Text(v.$2),
                          selected: _voiceModel == v.$1,
                          onSelected: (_) => setState(() => _voiceModel = v.$1),
                        ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: _personaCtrl,
                    maxLines: 3,
                    decoration: const InputDecoration(
                      labelText: 'AI Receptionist System Prompt & Routing Rules',
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _faqCtrl,
                    maxLines: 3,
                    decoration: const InputDecoration(
                      labelText: 'Company Knowledge Base / Hours / Pricing FAQ',
                    ),
                  ),
                  const SizedBox(height: 16),
                  FilledButton.icon(
                    onPressed: _saving ? null : _saveVoicebot,
                    style: FilledButton.styleFrom(backgroundColor: accent),
                    icon: const Icon(Icons.auto_awesome_rounded, size: 18),
                    label: Text(_saving ? 'Deploying AI Agent...' : 'Save & Activate AI Receptionist'),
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