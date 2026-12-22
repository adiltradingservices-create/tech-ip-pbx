import 'package:flutter/material.dart';
import '../services/pbx_api_service.dart';

class SipTrunksView extends StatefulWidget {
  final PbxApiService api;

  const SipTrunksView({super.key, required this.api});

  @override
  State<SipTrunksView> createState() => _SipTrunksViewState();
}

class _SipTrunksViewState extends State<SipTrunksView> {
  static const Map<String, Map<String, String>> _routePresets = {
    'Malaysia Local (01X / 03X–09X)': {
      'regex': r'^(?:\+?60|0)([1-9]\d{7,9})$',
      'prefix': '0',
    },
    'Malaysia E.164 (60XXXXXXXXX)': {
      'regex': r'^(?:\+?60|0)([1-9]\d{7,9})$',
      'prefix': '60',
    },
    'USA / Canada (+1)': {
      'regex': r'^\+?1?([2-9]\d{2}[2-9]\d{6})$',
      'prefix': '1',
    },
    'Pakistan (+92)': {
      'regex': r'^(?:\+?92|0)(3\d{9}|[2-9]\d{7,9})$',
      'prefix': '92',
    },
    'International / Custom': {
      'regex': r'^\+?(\d{7,15})$',
      'prefix': '',
    },
  };

  bool _loading = true;
  bool _rescanning = false;
  String? _error;
  List<dynamic> _trunks = [];
  List<dynamic> _outboundRoutes = [];
  List<dynamic> _domains = [];
  String _sofiaRaw = '';
  int _activeChannels = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await widget.api.getSipTrunks();
      if (!mounted) return;
      setState(() {
        _trunks = (data['trunks'] as List?) ?? [];
        _outboundRoutes = (data['outbound_routes'] as List?) ?? [];
        _domains = (data['domains'] as List?) ?? [];
        _sofiaRaw = (data['sofia_status_raw'] ?? '').toString();
        _activeChannels = int.tryParse((data['active_channels_total'] ?? 0).toString()) ?? 0;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  Future<void> _rescan() async {
    setState(() => _rescanning = true);
    try {
      await widget.api.rescanSipTrunks();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('FreeSWITCH XML reloaded & Sofia external rescanned.')),
      );
      await _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Rescan failed: $e')),
      );
    } finally {
      if (mounted) setState(() => _rescanning = false);
    }
  }

  Future<void> _toggleEnabled(Map<String, dynamic> t, bool newVal) async {
    try {
      await widget.api.saveSipTrunk({
        'gateway': t['gateway'],
        'proxy': t['proxy'],
        'domain_name': t['domain_name'] ?? 'pbx.techskoop.my',
        'register': t['register'] == true,
        'register_transport': t['register_transport'] ?? 'udp',
        'username': t['username'] ?? '',
        'password': '',
        'from_user': t['from_user'] ?? '',
        'from_domain': t['from_domain'] ?? '',
        'caller_id_in_from': t['caller_id_in_from'] == true,
        'sip_cid_type': t['sip_cid_type'] ?? 'none',
        'channels': t['channels'],
        'codec_prefs': t['codec_prefs'] ?? 'PCMU,PCMA,G729',
        'enabled': newVal,
        'description': t['description'] ?? '',
        'create_outbound_route': true,
        'dial_regex': t['dial_regex'] ?? r'^(?:\+?60|0)([1-9]\d{7,9})$',
        'outbound_prefix': t['outbound_prefix'] ?? '',
        'dialplan_order': t['dialplan_order'] ?? 100,
      });
      await _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Toggle failed: $e')),
      );
    }
  }

  Future<void> _deleteTrunk(Map<String, dynamic> trunk) async {
    final uuid = (trunk['gateway_uuid'] ?? '').toString();
    final name = (trunk['gateway'] ?? uuid).toString();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete SIP Trunk'),
        content: Text('Delete "$name" and its linked outbound dialplan routes?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await widget.api.deleteSipTrunk(uuid);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Deleted trunk $name')));
      await _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Delete failed: $e')));
    }
  }

  Future<void> _openTrunkDialog([Map<String, dynamic>? existing]) async {
    final gwCtrl = TextEditingController(text: existing?['gateway']?.toString() ?? '');
    final proxyCtrl = TextEditingController(text: existing?['proxy']?.toString() ?? '');
    final userCtrl = TextEditingController(text: existing?['username']?.toString() ?? '');
    final passCtrl = TextEditingController();
    final fromUserCtrl = TextEditingController(text: existing?['from_user']?.toString() ?? '');
    final fromDomainCtrl = TextEditingController(text: existing?['from_domain']?.toString() ?? '');
    final channelsCtrl = TextEditingController(text: existing?['channels']?.toString() ?? '');
    final codecsCtrl = TextEditingController(
      text: existing?['codec_prefs']?.toString() ?? 'PCMU,PCMA,G729',
    );
    final descCtrl = TextEditingController(
      text: existing?['description']?.toString() ?? 'Malaysia SIP Trunk',
    );
    final regexCtrl = TextEditingController(
      text: existing?['dial_regex']?.toString() ?? r'^(?:\+?60|0)([1-9]\d{7,9})$',
    );
    final prefixCtrl = TextEditingController(
      text: existing?['outbound_prefix']?.toString() ?? '',
    );
    final orderCtrl = TextEditingController(
      text: (existing?['dialplan_order'] ?? 100).toString(),
    );

    String domainName = existing?['domain_name']?.toString() ??
        (_domains.any((d) => d['domain_name'] == 'pbx.techskoop.my') ? 'pbx.techskoop.my' : (_domains.isNotEmpty ? _domains.first['domain_name'].toString() : 'pbx.techskoop.my'));
    String transport = existing?['register_transport']?.toString() ?? 'udp';
    String selectedPreset = 'Malaysia Local (01X / 03X–09X)';
    bool register = existing?['register'] == true;
    bool callerIdInFrom = existing == null ? true : existing['caller_id_in_from'] == true;
    String sipCidType = (existing?['sip_cid_type']?.toString().toLowerCase() ?? 'none');
    if (!const ['none', 'pid', 'rpid'].contains(sipCidType)) sipCidType = 'none';
    bool enabled = existing == null ? true : existing['enabled'] != false;
    bool createOutbound = true;

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => AlertDialog(
          title: Text(existing == null ? 'Add Vendor SIP Trunk' : 'Edit Vendor SIP Trunk'),
          content: SizedBox(
            width: 580,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: gwCtrl,
                    enabled: existing == null,
                    decoration: const InputDecoration(
                      labelText: 'Vendor / Gateway Name (e.g. MY_ORENCLOUD, US_TELNYX)',
                    ),
                  ),
                  TextField(
                    controller: proxyCtrl,
                    decoration: const InputDecoration(
                      labelText: 'SIP Proxy / Host (e.g. sip.carrier.my:5060)',
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          isExpanded: true,
                          initialValue: _domains.any((d) => d['domain_name'] == domainName) ? domainName : null,
                          decoration: const InputDecoration(labelText: 'Tenant Domain'),
                          items: _domains
                              .map((d) => DropdownMenuItem<String>(
                                    value: d['domain_name'].toString(),
                                    child: Text(d['domain_name'].toString(), overflow: TextOverflow.ellipsis),
                                  ))
                              .toList(),
                          onChanged: (v) {
                            if (v != null) setModalState(() => domainName = v);
                          },
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          isExpanded: true,
                          initialValue: transport,
                          decoration: const InputDecoration(labelText: 'Transport'),
                          items: const [
                            DropdownMenuItem(value: 'udp', child: Text('UDP')),
                            DropdownMenuItem(value: 'tcp', child: Text('TCP')),
                            DropdownMenuItem(value: 'tls', child: Text('TLS')),
                          ],
                          onChanged: (v) {
                            if (v != null) setModalState(() => transport = v);
                          },
                        ),
                      ),
                    ],
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Register with Username/Password'),
                    subtitle: const Text('Turn off for IP-authenticated trunks'),
                    value: register,
                    onChanged: (v) => setModalState(() => register = v),
                  ),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: userCtrl,
                          decoration: const InputDecoration(labelText: 'Username (optional for IP auth)'),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextField(
                          controller: passCtrl,
                          obscureText: true,
                          decoration: InputDecoration(
                            labelText: existing == null ? 'Password' : 'New Password (blank keeps current)',
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: fromUserCtrl,
                          decoration: const InputDecoration(labelText: 'From User (optional)'),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextField(
                          controller: fromDomainCtrl,
                          decoration: const InputDecoration(labelText: 'From Domain (optional)'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: channelsCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(labelText: 'Max Channels (optional)'),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextField(
                          controller: codecsCtrl,
                          decoration: const InputDecoration(labelText: 'Codecs'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: descCtrl,
                    decoration: const InputDecoration(labelText: 'Vendor Notes / Description'),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Caller ID in From Header'),
                    value: callerIdInFrom,
                    onChanged: (v) => setModalState(() => callerIdInFrom = v),
                  ),
                  DropdownButtonFormField<String>(
                    isExpanded: true,
                    initialValue: sipCidType,
                    decoration: const InputDecoration(
                      labelText: 'SIP CID Header Type (use "none" for Metaswitch)',
                    ),
                    items: const [
                      DropdownMenuItem(value: 'none', child: Text('none (From header only — Metaswitch)')),
                      DropdownMenuItem(value: 'pid', child: Text('pid (P-Asserted-Identity)')),
                      DropdownMenuItem(value: 'rpid', child: Text('rpid (Remote-Party-ID)')),
                    ],
                    onChanged: (v) {
                      if (v != null) setModalState(() => sipCidType = v);
                    },
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Gateway Enabled'),
                    value: enabled,
                    onChanged: (v) => setModalState(() => enabled = v),
                  ),
                  const Divider(),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Auto-create / Update Outbound Route'),
                    value: createOutbound,
                    onChanged: (v) => setModalState(() => createOutbound = v),
                  ),
                  if (createOutbound) ...[
                    DropdownButtonFormField<String>(
                      isExpanded: true,
                      initialValue: selectedPreset,
                      decoration: const InputDecoration(labelText: 'Country / Dial-Pattern Preset'),
                      items: _routePresets.keys
                          .map((k) => DropdownMenuItem<String>(value: k, child: Text(k)))
                          .toList(),
                      onChanged: (v) {
                        if (v != null && _routePresets.containsKey(v)) {
                          setModalState(() {
                            selectedPreset = v;
                            regexCtrl.text = _routePresets[v]!['regex']!;
                            prefixCtrl.text = _routePresets[v]!['prefix']!;
                          });
                        }
                      },
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          flex: 2,
                          child: TextField(
                            controller: prefixCtrl,
                            decoration: const InputDecoration(
                              labelText: 'Outbound Prefix (e.g. 0, 60, 1, 92)',
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: TextField(
                            controller: orderCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'Priority (100=1st)',
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: regexCtrl,
                      decoration: const InputDecoration(labelText: 'Dial Pattern Regex'),
                    ),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(
              onPressed: () async {
                if (gwCtrl.text.trim().isEmpty || proxyCtrl.text.trim().isEmpty) {
                  ScaffoldMessenger.of(ctx).showSnackBar(
                    const SnackBar(content: Text('Gateway name and SIP proxy are required.')),
                  );
                  return;
                }
                await widget.api.saveSipTrunk({
                  'gateway': gwCtrl.text.trim(),
                  'proxy': proxyCtrl.text.trim(),
                  'domain_name': domainName,
                  'register': register,
                  'register_transport': transport,
                  'username': userCtrl.text.trim(),
                  'password': passCtrl.text,
                  'from_user': fromUserCtrl.text.trim(),
                  'from_domain': fromDomainCtrl.text.trim(),
                  'caller_id_in_from': callerIdInFrom,
                  'sip_cid_type': sipCidType,
                  'channels': int.tryParse(channelsCtrl.text.trim()),
                  'codec_prefs': codecsCtrl.text.trim(),
                  'enabled': enabled,
                  'description': descCtrl.text.trim(),
                  'create_outbound_route': createOutbound,
                  'dial_regex': regexCtrl.text.trim(),
                  'outbound_prefix': prefixCtrl.text.trim(),
                  'dialplan_order': int.tryParse(orderCtrl.text.trim()) ?? 100,
                });
                if (ctx.mounted) Navigator.pop(ctx, true);
              },
              child: const Text('Save & Reload Sofia'),
            ),
          ],
        ),
      ),
    );

    if (saved == true) await _load();
  }

  Color _stateColor(String state) {
    final s = state.toUpperCase();
    if (s.contains('REGED')) return Colors.green;
    if (s.contains('NOREG')) return Colors.blue;
    if (s.contains('DISABLED')) return Colors.grey;
    return Colors.orange;
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Error loading SIP trunks: $_error'),
            const SizedBox(height: 12),
            FilledButton(onPressed: _load, child: const Text('Retry')),
          ],
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.all(20),
      child: ListView(
        children: [
          Row(
            children: [
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Multi-Vendor SIP Trunks & Routing',
                      style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
                    ),
                    SizedBox(height: 4),
                    Text('Add, prioritize, toggle, and delete multiple carriers directly from the portal.'),
                  ],
                ),
              ),
              Builder(
                builder: (_) {
                  final totalPool = _trunks
                      .where((raw) => (raw as Map)['enabled'] != false)
                      .fold<int>(0, (sum, raw) => sum + (int.tryParse(((raw as Map)['channels'] ?? 0).toString()) ?? 0));
                  final label = totalPool > 0 ? '$_activeChannels / $totalPool ch' : '$_activeChannels active ch';
                  final highLoad = totalPool > 0 && (_activeChannels / totalPool) >= 0.8;
                  return Padding(
                    padding: const EdgeInsets.only(right: 10),
                    child: Chip(
                      avatar: Icon(
                        Icons.call_split_rounded,
                        size: 16,
                        color: highLoad ? Colors.white : Colors.blueGrey,
                      ),
                      label: Text(
                        label,
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          color: highLoad ? Colors.white : null,
                        ),
                      ),
                      backgroundColor: highLoad ? Colors.orange : null,
                    ),
                  );
                },
              ),
              OutlinedButton.icon(
                onPressed: _rescanning ? null : _rescan,
                icon: _rescanning
                    ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.refresh_rounded),
                label: const Text('Rescan Sofia'),
              ),
              const SizedBox(width: 10),
              FilledButton.icon(
                onPressed: () => _openTrunkDialog(),
                icon: const Icon(Icons.add_rounded),
                label: const Text('Add Vendor Trunk'),
              ),
            ],
          ),
          const SizedBox(height: 20),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: _trunks.isEmpty
                  ? const Padding(
                      padding: EdgeInsets.all(24),
                      child: Center(
                        child: Text('No SIP trunks configured yet. Click "Add Vendor Trunk" to add your first carrier.'),
                      ),
                    )
                  : Column(
                      children: _trunks.map((raw) {
                        final t = Map<String, dynamic>.from(raw as Map);
                        final status = (t['live_status'] ?? 'UNLOADED').toString();
                        final isEnabled = t['enabled'] != false;
                        return ListTile(
                          leading: Icon(Icons.router_rounded, color: _stateColor(status)),
                          title: Text('${t['gateway']}  •  ${t['proxy']}'),
                          subtitle: Text(
                            'Domain: ${t['domain_name'] ?? '-'} | Priority: ${t['dialplan_order'] ?? 100} | '
                            'Auth: ${t['register'] == true ? 'Register' : 'IP Auth'} | '
                            '${(t['register_transport'] ?? 'udp').toString().toUpperCase()}',
                          ),
                          trailing: Wrap(
                            spacing: 6,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Switch(
                                value: isEnabled,
                                onChanged: (v) => _toggleEnabled(t, v),
                              ),
                              Chip(
                                label: Text(status, style: const TextStyle(color: Colors.white, fontSize: 12)),
                                backgroundColor: _stateColor(status),
                              ),
                              IconButton(
                                tooltip: 'Edit',
                                icon: const Icon(Icons.edit_outlined),
                                onPressed: () => _openTrunkDialog(t),
                              ),
                              IconButton(
                                tooltip: 'Delete',
                                icon: const Icon(Icons.delete_outline, color: Colors.red),
                                onPressed: () => _deleteTrunk(t),
                              ),
                            ],
                          ),
                        );
                      }).toList(),
                    ),
            ),
          ),
          const SizedBox(height: 16),
          Card(
            child: ExpansionTile(
              title: Text('Outbound Dialplan Routes (${_outboundRoutes.length})'),
              children: _outboundRoutes.isEmpty
                  ? const [ListTile(title: Text('No outbound routes configured yet.'))]
                  : _outboundRoutes.map((r) {
                      final dp = Map<String, dynamic>.from(r as Map);
                      return ListTile(
                        dense: true,
                        title: Text(dp['dialplan_name']?.toString() ?? ''),
                        subtitle: Text(
                          'Context: ${dp['dialplan_context']} | Priority: ${dp['dialplan_order'] ?? 100} | ${dp['dialplan_description'] ?? ''}',
                        ),
                        trailing: Text(dp['dialplan_enabled'] == true ? 'Enabled' : 'Disabled'),
                      );
                    }).toList(),
            ),
          ),
          const SizedBox(height: 16),
          Card(
            child: ExpansionTile(
              title: const Text('Live FreeSWITCH Sofia Status (ESL)'),
              children: [
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: SelectableText(
                    _sofiaRaw.isEmpty ? 'No Sofia status returned.' : _sofiaRaw,
                    style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
