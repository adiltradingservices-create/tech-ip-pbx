import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/pbx_api_service.dart';

class BillingPackagesView extends StatefulWidget {
  final PbxApiService api;
  const BillingPackagesView({super.key, required this.api});

  @override
  State<BillingPackagesView> createState() => _BillingPackagesViewState();
}

class _BillingPackagesViewState extends State<BillingPackagesView> {
  List<Map<String, dynamic>> _packages = [];
  bool _loading = true;
  String? _error;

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
      final res = await widget.api.getBillingPackages();
      final list = (res['packages'] as List? ?? [])
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();
      if (!mounted) return;
      setState(() {
        _packages = list;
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

  Future<void> _editPackage([Map<String, dynamic>? existing]) async {
    final codeCtrl = TextEditingController(text: existing?['code']?.toString() ?? '');
    final nameCtrl = TextEditingController(text: existing?['name']?.toString() ?? '');
    final descCtrl = TextEditingController(text: existing?['description']?.toString() ?? '');
    final seatCtrl = TextEditingController(text: (existing?['seat_limit'] ?? 5).toString());
    final priceCtrl = TextEditingController(text: (existing?['monthly_price_myr'] ?? 99).toString());
    final setupCtrl = TextEditingController(text: (existing?['setup_fee_myr'] ?? 0).toString());
    final taxCtrl = TextEditingController(text: (existing?['tax_rate'] ?? 8).toString());
    final blockCtrl = TextEditingController(text: (existing?['billing_block_seconds'] ?? 30).toString());
    final whDidCtrl = TextEditingController(text: (existing?['wholesale_did_cost_myr'] ?? 25.00).toString());
    final whFixedCtrl = TextEditingController(text: (existing?['wholesale_fixed_rate_myr'] ?? 0.05).toString());
    final whMobileCtrl = TextEditingController(text: (existing?['wholesale_mobile_rate_myr'] ?? 0.08).toString());
    final rtFixedCtrl = TextEditingController(text: (existing?['retail_fixed_rate_myr'] ?? 0.10).toString());
    final rtMobileCtrl = TextEditingController(text: (existing?['retail_mobile_rate_myr'] ?? 0.15).toString());
    bool active = existing?['active'] == false ? false : true;

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(existing == null ? 'Add Billing Package' : 'Edit Package (${existing['code']})'),
          content: SizedBox(
            width: 440,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: codeCtrl,
                    enabled: existing == null,
                    decoration: const InputDecoration(
                      labelText: 'Package Code (e.g. starter_5) *',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: nameCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Package Name *',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: descCtrl,
                    maxLines: 2,
                    decoration: const InputDecoration(
                      labelText: 'Description',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: seatCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Seat Limit',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: taxCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Tax Rate (%)',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: priceCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Monthly (RM)',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: setupCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Setup Fee (RM)',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: blockCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Billing Block (sec)',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: whDidCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Wholesale DID (RM)',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: whFixedCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Wh. Fixed (/min)',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: rtFixedCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Retail Fixed (/min)',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: whMobileCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Wh. Mobile (/min)',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: rtMobileCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Retail Mobile (/min)',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Active Package'),
                    value: active,
                    onChanged: (v) => setD(() => active = v),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(
              onPressed: () async {
                if (codeCtrl.text.trim().isEmpty || nameCtrl.text.trim().isEmpty) return;
                await widget.api.saveBillingPackage({
                  'code': codeCtrl.text.trim().toLowerCase(),
                  'name': nameCtrl.text.trim(),
                  'description': descCtrl.text.trim(),
                  'seat_limit': int.tryParse(seatCtrl.text.trim()) ?? 5,
                  'monthly_price_myr': double.tryParse(priceCtrl.text.trim()) ?? 99,
                  'setup_fee_myr': double.tryParse(setupCtrl.text.trim()) ?? 0,
                  'tax_rate': double.tryParse(taxCtrl.text.trim()) ?? 8,
                  'billing_block_seconds': int.tryParse(blockCtrl.text.trim()) ?? 30,
                  'wholesale_did_cost_myr': double.tryParse(whDidCtrl.text.trim()) ?? 25.00,
                  'wholesale_fixed_rate_myr': double.tryParse(whFixedCtrl.text.trim()) ?? 0.05,
                  'wholesale_mobile_rate_myr': double.tryParse(whMobileCtrl.text.trim()) ?? 0.08,
                  'retail_fixed_rate_myr': double.tryParse(rtFixedCtrl.text.trim()) ?? 0.10,
                  'retail_mobile_rate_myr': double.tryParse(rtMobileCtrl.text.trim()) ?? 0.15,
                  'active': active,
                });
                if (ctx.mounted) Navigator.pop(ctx, true);
              },
              child: const Text('Save Package'),
            ),
          ],
        ),
      ),
    );
    if (saved == true) _load();
  }

  Future<void> _deletePackage(Map<String, dynamic> pkg) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Package'),
        content: Text('Delete "${pkg['name']}" (${pkg['code']})?'),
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
    if (ok == true) {
      await widget.api.deleteBillingPackage(pkg['id']);
      _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Packages & Rates', style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
                      Text('Manage base seat plans, monthly RM rates, setup fees & tax rules',
                          style: TextStyle(color: Colors.grey)),
                    ],
                  ),
                ),
                OutlinedButton.icon(
                  onPressed: _load,
                  icon: const Icon(Icons.refresh),
                  label: const Text('Refresh'),
                ),
                const SizedBox(width: 10),
                FilledButton.icon(
                  onPressed: () => _editPackage(),
                  icon: const Icon(Icons.add),
                  label: const Text('Add Package'),
                ),
              ],
            ),
            const SizedBox(height: 16),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text('Error: $_error', style: const TextStyle(color: Colors.red)),
              ),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _packages.isEmpty
                      ? const Center(child: Text('No billing packages yet. Click "Add Package" to create one.'))
                      : ListView.separated(
                          itemCount: _packages.length,
                          separatorBuilder: (_, _) => const SizedBox(height: 8),
                          itemBuilder: (_, i) {
                            final p = _packages[i];
                            final active = p['active'] != false;
                            return Card(
                              child: ListTile(
                                leading: Icon(
                                  Icons.inventory_2_outlined,
                                  color: active ? Colors.green : Colors.grey,
                                ),
                                title: Text('${p['name']} (${p['code']})',
                                    style: const TextStyle(fontWeight: FontWeight.w600)),
                                subtitle: Text(
                                  'RM ${p['monthly_price_myr']}/mo • Setup RM ${p['setup_fee_myr']} • ${p['seat_limit']} seats • Tax ${p['tax_rate']}% | Block ${p['billing_block_seconds'] ?? 30}s | Fix RM ${p['retail_fixed_rate_myr'] ?? '0.10'} / Mob RM ${p['retail_mobile_rate_myr'] ?? '0.15'}'
                                  '${(p['description'] ?? '').toString().isNotEmpty ? '\n${p['description']}' : ''}',
                                ),
                                isThreeLine: (p['description'] ?? '').toString().isNotEmpty,
                                trailing: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    IconButton(
                                      tooltip: 'Copy Code',
                                      icon: const Icon(Icons.copy, size: 18),
                                      onPressed: () {
                                        Clipboard.setData(ClipboardData(text: p['code'].toString()));
                                        ScaffoldMessenger.of(context).showSnackBar(
                                          SnackBar(content: Text('Copied ${p['code']}')),
                                        );
                                      },
                                    ),
                                    IconButton(
                                      tooltip: 'Edit',
                                      icon: const Icon(Icons.edit),
                                      onPressed: () => _editPackage(p),
                                    ),
                                    IconButton(
                                      tooltip: 'Delete',
                                      icon: const Icon(Icons.delete_outline, color: Colors.red),
                                      onPressed: () => _deletePackage(p),
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
            ),
          ],
        ),
      ),
    );
  }
}
