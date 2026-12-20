import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import '../../config/api_config.dart';
import '../../core/modules/pbx_module.dart';
import '../../core/theme/hd_theme_tokens.dart';

class DeviceProvisioningModule extends PbxModule {
  @override
  String get id => 'device_provisioning';

  @override
  String get label => 'IP Phones (RPS)';

  @override
  String get subtitle => 'Zero-Touch Yealink, Fanvil & Grandstream Provisioning';

  @override
  IconData get icon => Icons.settings_phone_rounded;

  @override
  PbxModuleSection get section => PbxModuleSection.administration;

  @override
  bool get requiresAdmin => true;

  @override
  Widget buildPage(BuildContext context, PbxModuleContext ctx) {
    return _DeviceProvisioningScreen(ctx: ctx);
  }
}

class _DeviceProvisioningScreen extends StatefulWidget {
  final PbxModuleContext ctx;
  const _DeviceProvisioningScreen({required this.ctx});

  @override
  State<_DeviceProvisioningScreen> createState() => _DeviceProvisioningScreenState();
}

class _DeviceProvisioningScreenState extends State<_DeviceProvisioningScreen> {
  final TextEditingController _macCtrl = TextEditingController();
  final TextEditingController _extCtrl = TextEditingController(text: '101');
  final TextEditingController _labelCtrl = TextEditingController(text: 'Reception Desk');

  String _vendor = 'yealink';
  bool _submitting = false;
  List<dynamic> _devices = [];

  @override
  void initState() {
    super.initState();
    _loadDevices();
  }

  Future<dynamic> _authHeaders() async {
    final token = await widget.ctx.api.getToken();
    return {
      'Content-Type': 'application/json',
      if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
    };
  }

  Future<void> _loadDevices() async {
    try {
      final q = Uri.encodeQueryComponent(widget.ctx.activeDomain);
      final res = await http.get(
        Uri.parse('${ApiConfig.baseUrl}/devices?domain=$q'),
        headers: Map<String, String>.from(await _authHeaders() as Map),
      );
      if (res.statusCode >= 200 && res.statusCode < 300) {
        final decoded = jsonDecode(res.body);
        if (mounted && decoded is Map) {
          setState(() {
            _devices = (decoded['devices'] as List<dynamic>?) ?? [];
          });
        }
      }
    } catch (_) {}
  }

  Future<void> _bindMacDevice() async {
    final cleanMac = _macCtrl.text.replaceAll(RegExp(r'[^0-9a-fA-F]'), '').toLowerCase();
    if (cleanMac.length != 12) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Enter a valid 12-character MAC address (e.g. 805ec0123456).')),
      );
      return;
    }
    setState(() => _submitting = true);
    try {
      final res = await http.post(
        Uri.parse('${ApiConfig.baseUrl}/devices'),
        headers: Map<String, String>.from(await _authHeaders() as Map),
        body: jsonEncode({
          'domain': widget.ctx.activeDomain,
          'mac_address': cleanMac,
          'vendor': _vendor,
          'extension_number': _extCtrl.text.trim(),
          'label': _labelCtrl.text.trim(),
        }),
      );
      if (!mounted) return;
      if (res.statusCode >= 200 && res.statusCode < 300) {
        _macCtrl.clear();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Bound MAC $cleanMac to Ext ${_extCtrl.text.trim()}.')),
        );
        await _loadDevices();
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Device binding failed (${res.statusCode})')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Provisioning error: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  void dispose() {
    _macCtrl.dispose();
    _extCtrl.dispose();
    _labelCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final accent = widget.ctx.brand.primaryColor;
    final provisionBaseUrl = '${ApiConfig.baseUrl}/provision';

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
                    child: Icon(Icons.settings_phone_rounded, color: accent, size: 26),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Zero-Touch IP Desk Phone Provisioning',
                          style: TextStyle(
                            color: HdThemeTokens.textPrimary(context),
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'RPS Server URL: $provisionBaseUrl',
                          style: TextStyle(
                            color: HdThemeTokens.textSecondary(context),
                            fontSize: 12.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Copy RPS Server URL',
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: provisionBaseUrl));
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('RPS Provisioning URL copied.')),
                      );
                    },
                    icon: const Icon(Icons.copy_rounded),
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
                    'Bind Hardware Desk Phone by MAC Address',
                    style: TextStyle(
                      color: HdThemeTokens.textPrimary(context),
                      fontWeight: FontWeight.w700,
                      fontSize: 15,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      for (final v in const [
                        ('yealink', 'Yealink'),
                        ('fanvil', 'Fanvil'),
                        ('grandstream', 'Grandstream'),
                      ])
                        ChoiceChip(
                          label: Text(v.$2),
                          selected: _vendor == v.$1,
                          onSelected: (_) => setState(() => _vendor = v.$1),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        flex: 2,
                        child: TextField(
                          controller: _macCtrl,
                          decoration: const InputDecoration(
                            labelText: 'MAC Address (e.g. 80:5E:C0:12:34:56)',
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextField(
                          controller: _extCtrl,
                          decoration: const InputDecoration(labelText: 'Extension'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _labelCtrl,
                    decoration: const InputDecoration(labelText: 'Desk / Location Label'),
                  ),
                  const SizedBox(height: 14),
                  FilledButton.icon(
                    onPressed: _submitting ? null : _bindMacDevice,
                    style: FilledButton.styleFrom(backgroundColor: accent),
                    icon: const Icon(Icons.add_link_rounded, size: 18),
                    label: Text(_submitting ? 'Generating XML...' : 'Bind Phone & Generate XML'),
                  ),
                ],
              ),
            ),
            if (_devices.isNotEmpty) ...[
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(20),
                decoration: HdThemeTokens.hdCardDecoration(context),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Provisioned Hardware Endpoints (${_devices.length})',
                      style: TextStyle(
                        color: HdThemeTokens.textPrimary(context),
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 10),
                    for (final d in _devices)
                      if (d is Map)
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: Icon(Icons.phone_in_talk_rounded, color: accent),
                          title: Text('${(d['vendor'] ?? '').toString().toUpperCase()} • ${d['mac_address'] ?? ''}'),
                          subtitle: Text('Ext ${d['extension_number'] ?? ''} • ${d['label'] ?? ''}'),
                          trailing: IconButton(
                            tooltip: 'Copy XML Config URL',
                            icon: const Icon(Icons.link_rounded),
                            onPressed: () {
                              final url = '$provisionBaseUrl/${d['mac_address']}.cfg';
                              Clipboard.setData(ClipboardData(text: url));
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text('Copied $url')),
                              );
                            },
                          ),
                        ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}