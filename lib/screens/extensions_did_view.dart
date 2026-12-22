import 'package:flutter/material.dart';
import '../services/pbx_api_service.dart';

class ExtensionsDidView extends StatefulWidget {
  final PbxApiService api;
  const ExtensionsDidView({super.key, required this.api});

  @override
  State<ExtensionsDidView> createState() => _ExtensionsDidViewState();
}

class _ExtensionsDidViewState extends State<ExtensionsDidView>
    with SingleTickerProviderStateMixin {
  late TabController _tabs;
  bool _loading = true;
  String? _error;

  List<Map<String, dynamic>> _extensions = [];
  List<Map<String, dynamic>> _dids = [];
  List<Map<String, dynamic>> _summary = [];
  List<Map<String, dynamic>> _tenants = [];

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: 3, vsync: this);
    _loadAll();
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  Future<void> _loadAll() async {
    try { await widget.api.syncExtensionRegistrations(); } catch (_) {}
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await Future.wait([
        widget.api.getPbxExtensions(),
        widget.api.getPbxDids(),
        widget.api.getBillingSyncSummary(),
        widget.api.getPbxTenants(),
      ]);
      if (!mounted) return;
      setState(() {
        _extensions = ((results[0]['extensions'] as List?) ?? [])
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList();
        _dids = ((results[1]['dids'] as List?) ?? [])
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList();
        _summary = ((results[2]['summary'] as List?) ?? [])
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList();
        _tenants = ((results.length > 3 ? results[3]['tenants'] : []) as List? ?? []).map((e) => Map<String, dynamic>.from(e as Map)).toList();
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

  Future<void> _editExtension([Map<String, dynamic>? ext]) async {
    final tenantCtrl = TextEditingController(text: ext?['tenant_code']?.toString() ?? 'TEN-001');
    final numCtrl = TextEditingController(text: ext?['extension_number']?.toString() ?? '');
    final nameCtrl = TextEditingController(text: ext?['display_name']?.toString() ?? '');
    final domainCtrl = TextEditingController(text: ext?['sip_domain']?.toString() ?? 'pbx.techskoop.my');
    final deviceCtrl = TextEditingController(text: ext?['device_type']?.toString() ?? 'softphone');
    final rateCtrl = TextEditingController(text: ext?['monthly_rate_myr']?.toString() ?? '');
    String status = ext?['status']?.toString() ?? 'active';

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(ext == null ? 'Add SIP Extension' : 'Edit Extension ${ext['extension_number']}'),
          content: SizedBox(
            width: 440,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _tenants.isEmpty
                      ? TextField(controller: tenantCtrl, decoration: const InputDecoration(labelText: 'Tenant Code *', border: OutlineInputBorder()))
                      : DropdownButtonFormField<String>(
                          initialValue: _tenants.any((t) => t['tenant_code'] == tenantCtrl.text)
                              ? tenantCtrl.text
                              : _tenants.first['tenant_code']?.toString(),
                          decoration: const InputDecoration(labelText: 'Tenant *', border: OutlineInputBorder()),
                          items: _tenants.map((t) {
                            final code = t['tenant_code']?.toString() ?? '';
                            final name = t['tenant_name']?.toString() ?? code;
                            return DropdownMenuItem<String>(value: code, child: Text('$name ($code)'));
                          }).toList(),
                          onChanged: (v) {
                            if (v == null) return;
                            setD(() {
                              tenantCtrl.text = v;
                              final match = _tenants.firstWhere((t) => t['tenant_code'] == v, orElse: () => {});
                              if (match['sip_domain'] != null && match['sip_domain'].toString().isNotEmpty) {
                                domainCtrl.text = match['sip_domain'].toString();
                              }
                            });
                          },
                        ),
                  const SizedBox(height: 10),
                  TextField(controller: numCtrl, decoration: const InputDecoration(labelText: 'Extension Number (e.g. 101) *', border: OutlineInputBorder())),
                  const SizedBox(height: 10),
                  TextField(controller: nameCtrl, decoration: const InputDecoration(labelText: 'Display Name', border: OutlineInputBorder())),
                  const SizedBox(height: 10),
                  TextField(controller: domainCtrl, decoration: const InputDecoration(labelText: 'SIP Domain', border: OutlineInputBorder())),
                  const SizedBox(height: 10),
                  TextField(controller: deviceCtrl, decoration: const InputDecoration(labelText: 'Device Type', border: OutlineInputBorder())),
                  const SizedBox(height: 10),
                  TextField(controller: rateCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Monthly Rate Override (RM, optional)', border: OutlineInputBorder())),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    initialValue: status == 'inactive' ? 'inactive' : 'active',
                    decoration: const InputDecoration(labelText: 'Status', border: OutlineInputBorder()),
                    items: const [
                      DropdownMenuItem(value: 'active', child: Text('Active')),
                      DropdownMenuItem(value: 'inactive', child: Text('Inactive')),
                    ],
                    onChanged: (v) => setD(() => status = v ?? 'active'),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Save Extension')),
          ],
        ),
      ),
    );

    if (saved == true) {
      try {
        await widget.api.savePbxExtension({
          'tenant_code': tenantCtrl.text.trim(),
          'extension_number': numCtrl.text.trim(),
          'display_name': nameCtrl.text.trim(),
          'sip_domain': domainCtrl.text.trim(),
          'device_type': deviceCtrl.text.trim(),
          'monthly_rate_myr': rateCtrl.text.trim().isEmpty ? null : double.tryParse(rateCtrl.text.trim()),
          'status': status,
        });
        await _loadAll();
      } catch (e) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Error: $e')));
      }
    }
    tenantCtrl.dispose();
    numCtrl.dispose();
    nameCtrl.dispose();
    domainCtrl.dispose();
    deviceCtrl.dispose();
    rateCtrl.dispose();
  }

  Future<void> _editDid([Map<String, dynamic>? did]) async {
    final tenantCtrl = TextEditingController(text: did?['tenant_code']?.toString() ?? 'TEN-001');
    final numCtrl = TextEditingController(text: did?['did_number']?.toString() ?? '');
    final provCtrl = TextEditingController(text: did?['provider']?.toString() ?? 'SIP Trunk');
    final routeCtrl = TextEditingController(text: did?['route_target']?.toString() ?? 'ivr_main');
    final rateCtrl = TextEditingController(text: '${did?['monthly_rate_myr'] ?? '50.00'}');
    final setupCtrl = TextEditingController(text: '${did?['setup_fee_myr'] ?? '0.00'}');
    String status = did?['status']?.toString() ?? 'active';

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(did == null ? 'Assign DID Number' : 'Edit DID ${did['did_number']}'),
          content: SizedBox(
            width: 440,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _tenants.isEmpty
                      ? TextField(controller: tenantCtrl, decoration: const InputDecoration(labelText: 'Tenant Code *', border: OutlineInputBorder()))
                      : DropdownButtonFormField<String>(
                          initialValue: _tenants.any((t) => t['tenant_code'] == tenantCtrl.text)
                              ? tenantCtrl.text
                              : _tenants.first['tenant_code']?.toString(),
                          decoration: const InputDecoration(labelText: 'Tenant *', border: OutlineInputBorder()),
                          items: _tenants.map((t) {
                            final code = t['tenant_code']?.toString() ?? '';
                            final name = t['tenant_name']?.toString() ?? code;
                            return DropdownMenuItem<String>(value: code, child: Text('$name ($code)'));
                          }).toList(),
                          onChanged: (v) {
                            if (v == null) return;
                            setD(() => tenantCtrl.text = v);
                          },
                        ),
                  const SizedBox(height: 10),
                  TextField(controller: numCtrl, decoration: const InputDecoration(labelText: 'DID Number (e.g. +60312345678) *', border: OutlineInputBorder())),
                  const SizedBox(height: 10),
                  TextField(controller: provCtrl, decoration: const InputDecoration(labelText: 'Provider / Trunk', border: OutlineInputBorder())),
                  const SizedBox(height: 10),
                  TextField(controller: routeCtrl, decoration: const InputDecoration(labelText: 'Route Target (e.g. ivr_main)', border: OutlineInputBorder())),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(child: TextField(controller: rateCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Monthly (RM)', border: OutlineInputBorder()))),
                      const SizedBox(width: 10),
                      Expanded(child: TextField(controller: setupCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Setup Fee (RM)', border: OutlineInputBorder()))),
                    ],
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    initialValue: status == 'inactive' ? 'inactive' : 'active',
                    decoration: const InputDecoration(labelText: 'Status', border: OutlineInputBorder()),
                    items: const [
                      DropdownMenuItem(value: 'active', child: Text('Active')),
                      DropdownMenuItem(value: 'inactive', child: Text('Inactive')),
                    ],
                    onChanged: (v) => setD(() => status = v ?? 'active'),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Save DID')),
          ],
        ),
      ),
    );

    if (saved == true) {
      try {
        await widget.api.savePbxDid({
          'tenant_code': tenantCtrl.text.trim(),
          'did_number': numCtrl.text.trim(),
          'provider': provCtrl.text.trim(),
          'route_target': routeCtrl.text.trim(),
          'monthly_rate_myr': double.tryParse(rateCtrl.text.trim()) ?? 50,
          'setup_fee_myr': double.tryParse(setupCtrl.text.trim()) ?? 0,
          'status': status,
        });
        await _loadAll();
      } catch (e) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Error: $e')));
      }
    }
    tenantCtrl.dispose();
    numCtrl.dispose();
    provCtrl.dispose();
    routeCtrl.dispose();
    rateCtrl.dispose();
    setupCtrl.dispose();
  }

  Future<void> _syncToQuote(String tenantCode) async {
    final compCtrl = TextEditingController(text: tenantCode);
    final emailCtrl = TextEditingController();

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Sync $tenantCode → Draft Quotation'),
        content: SizedBox(
          width: 400,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('Generates a new Draft quotation from active extensions, DID rentals, and your live Packages & Rates.'),
              const SizedBox(height: 12),
              TextField(controller: compCtrl, decoration: const InputDecoration(labelText: 'Company Name', border: OutlineInputBorder())),
              const SizedBox(height: 10),
              TextField(controller: emailCtrl, decoration: const InputDecoration(labelText: 'Contact Email (optional)', border: OutlineInputBorder())),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton.icon(
            onPressed: () => Navigator.pop(ctx, true),
            icon: const Icon(Icons.sync, size: 16),
            label: const Text('Create Draft Quote'),
          ),
        ],
      ),
    );

    if (ok == true) {
      try {
        final res = await widget.api.syncExtensionsToQuote(
          tenantCode: tenantCode,
          companyName: compCtrl.text.trim(),
          contactEmail: emailCtrl.text.trim().isEmpty ? null : emailCtrl.text.trim(),
        );
        final q = (res['quotation'] as Map?) ?? {};
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Created ${q['quote_no']} (RM ${q['total_myr']}) from ${res['synced_extensions']} ext & ${res['synced_dids']} DID.')),
        );
      } catch (e) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Error: $e')));
      }
    }
    compCtrl.dispose();
    emailCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
          child: Wrap(
            spacing: 12,
            runSpacing: 8,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Extensions & DID Management Centre', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
                  Text('Live SIP seats, Malaysian DIDs & one-click Billing / Quotation Sync', style: TextStyle(fontSize: 13, color: Colors.grey.shade600)),
                ],
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  OutlinedButton.icon(onPressed: _loading ? null : _loadAll, icon: const Icon(Icons.refresh, size: 18), label: const Text('Refresh')),
                  const SizedBox(width: 8),
                  OutlinedButton.icon(onPressed: () => _editDid(), icon: const Icon(Icons.add_call, size: 18), label: const Text('Add DID')),
                  const SizedBox(width: 8),
                  FilledButton.icon(onPressed: () => _editExtension(), icon: const Icon(Icons.person_add, size: 18), label: const Text('Add Extension')),
                ],
              ),
            ],
          ),
        ),
        TabBar(
          controller: _tabs,
          isScrollable: true,
          tabs: const [
            Tab(icon: Icon(Icons.sync), text: 'Billing Sync'),
            Tab(icon: Icon(Icons.headset_mic_outlined), text: 'Extensions'),
            Tab(icon: Icon(Icons.phone_in_talk_outlined), text: 'DID Numbers'),
          ],
        ),
        if (_error != null)
          Padding(padding: const EdgeInsets.all(12), child: Text('Error: $_error', style: const TextStyle(color: Colors.red))),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : TabBarView(
                  controller: _tabs,
                  children: [_buildSyncTab(), _buildExtensionsTab(), _buildDidsTab()],
                ),
        ),
      ],
    );
  }

  Widget _buildSyncTab() {
    if (_summary.isEmpty) {
      return const Center(child: Text('No tenants found yet. Add an extension or DID to see live billing totals.'));
    }
    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: _summary.length,
      itemBuilder: (ctx, i) {
        final s = _summary[i];
        final tenant = s['tenant_code']?.toString() ?? 'TEN-001';
        return Card(
          margin: const EdgeInsets.only(bottom: 10),
          child: ListTile(
            leading: const Icon(Icons.business, color: Colors.indigo),
            title: Text(tenant, style: const TextStyle(fontWeight: FontWeight.w700)),
            subtitle: Text('Active Extensions: ${s['active_extensions']}  •  Active DIDs: ${s['active_dids']} (RM ${s['did_monthly_total_myr']}/mo)'),
            trailing: FilledButton.icon(
              onPressed: () => _syncToQuote(tenant),
              icon: const Icon(Icons.sync, size: 16),
              label: const Text('Sync to Quote'),
            ),
          ),
        );
      },
    );
  }

  Widget _buildExtensionsTab() {
    if (_extensions.isEmpty) {
      return const Center(child: Text('No extensions yet. Click "Add Extension" to create one.'));
    }
    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: _extensions.length,
      itemBuilder: (ctx, i) {
        final e = _extensions[i];
        final active = (e['status'] ?? 'active') == 'active';
        return Card(
          margin: const EdgeInsets.only(bottom: 10),
          child: ListTile(
            leading: Icon(Icons.phone, color: active ? Colors.green : Colors.grey),
            title: Text('${e['extension_number']} — ${e['display_name']} (${e['tenant_code']})', style: const TextStyle(fontWeight: FontWeight.w600)),
            subtitle: Text('${e['sip_domain']} • ${e['device_type']} • Status: ${e['status'] ?? 'active'}'),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(tooltip: 'Edit', icon: const Icon(Icons.edit), onPressed: () => _editExtension(e)),
                IconButton(
                  tooltip: 'Delete',
                  icon: const Icon(Icons.delete_outline, color: Colors.red),
                  onPressed: () async {
                    await widget.api.deletePbxExtension(e['id']);
                    await _loadAll();
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildDidsTab() {
    if (_dids.isEmpty) {
      return const Center(child: Text('No DID numbers assigned yet. Click "Add DID" to assign one.'));
    }
    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: _dids.length,
      itemBuilder: (ctx, i) {
        final d = _dids[i];
        final active = (d['status'] ?? 'active') == 'active';
        return Card(
          margin: const EdgeInsets.only(bottom: 10),
          child: ListTile(
            leading: Icon(Icons.dialer_sip, color: active ? Colors.teal : Colors.grey),
            title: Text('${d['did_number']} (${d['tenant_code']})', style: const TextStyle(fontWeight: FontWeight.w600)),
            subtitle: Text('${d['provider']} → ${d['route_target']} • RM ${d['monthly_rate_myr']}/mo'),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  tooltip: d['telco_bill_verified'] == true
                      ? 'CLI Verified (Masking: ${d['cli_masking_enabled'] == true ? 'ON' : 'OFF'})'
                      : 'Verify Telco Bill / CLI Masking',
                  icon: Icon(
                    d['telco_bill_verified'] == true ? Icons.verified_user : Icons.shield_outlined,
                    color: d['telco_bill_verified'] == true ? Colors.green : Colors.orange,
                  ),
                  onPressed: () => _editDidCliVerification(d),
                ),
                IconButton(tooltip: 'Edit', icon: const Icon(Icons.edit), onPressed: () => _editDid(d)),
                IconButton(
                  tooltip: 'Delete',
                  icon: const Icon(Icons.delete_outline, color: Colors.red),
                  onPressed: () async {
                    await widget.api.deletePbxDid(d['id']);
                    await _loadAll();
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _editDidCliVerification(Map<String, dynamic> did) async {
    bool verified = did['telco_bill_verified'] == true;
    bool masking = verified && (did['cli_masking_enabled'] == true);
    final refCtrl = TextEditingController(text: (did['telco_bill_ref'] ?? '').toString());
    final whCostCtrl = TextEditingController(text: '');

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text('CLI Masking — ${did['did_number']}'),
          content: SizedBox(
            width: 420,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Telco Bill Verified'),
                    subtitle: const Text('Required by MCMC before enabling custom CLI masking'),
                    value: verified,
                    onChanged: (v) => setD(() {
                      verified = v;
                      if (!v) masking = false;
                    }),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('CLI Masking Enabled'),
                    subtitle: const Text('Send verified DID in From header'),
                    value: masking,
                    onChanged: verified ? (v) => setD(() => masking = v) : null,
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: refCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Telco Bill Reference / File Note',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: whCostCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Wholesale DID Cost (RM/mo)',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(
              onPressed: () async {
                await widget.api.updateDidCliVerification(did['id'], {
                  'telco_bill_verified': verified,
                  'telco_bill_ref': refCtrl.text.trim(),
                  'cli_masking_enabled': verified ? masking : false,
                  'wholesale_cost_myr': double.tryParse(whCostCtrl.text.trim()),
                });
                if (ctx.mounted) Navigator.pop(ctx, true);
              },
              child: const Text('Save Verification'),
            ),
          ],
        ),
      ),
    );

    if (saved == true) {
      await _loadAll();
    }
  }
}
