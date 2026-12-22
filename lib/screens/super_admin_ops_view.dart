import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/pbx_api_service.dart';
import '../widgets/wallet_balance_card.dart';
import '../theme/corporate_theme.dart';
import 'tenant_account_dashboard_view.dart';

class SuperAdminOpsView extends StatefulWidget {
  final PbxApiService api;
  final VoidCallback? onTenantsUpdated;

  const SuperAdminOpsView({
    super.key,
    required this.api,
    this.onTenantsUpdated,
  });

  @override
  State<SuperAdminOpsView> createState() => _SuperAdminOpsViewState();
}

class _SuperAdminOpsViewState extends State<SuperAdminOpsView>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  bool _loading = true;
  bool _healing = false;
  bool _savingProfile = false;
  String? _error;
  String _searchQuery = '';
  String _docFilter = 'All';

  Map<String, dynamic> _telemetry = {};
  List<String> _lastHealActions = [];

  Map<String, dynamic> _companyProfile = {};
  List<dynamic> _customers = [];
  List<dynamic> _quotations = [];
  List<dynamic> _invoices = [];
  List<dynamic> _adjustments = [];
  List<dynamic> _payments = [];
  String _selectedWalletTenant = 'TSK-PBX';
  Map<String, dynamic> _summary = {};

  // Editable Company Profile Controllers
  final _legalNameCtrl = TextEditingController();
  final _ssmCtrl = TextEditingController();
  final _oldRegCtrl = TextEditingController();
  final _tinCtrl = TextEditingController();
  final _sstNoCtrl = TextEditingController();
  final _msicCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _bankNameCtrl = TextEditingController();
  final _bankAccCtrl = TextEditingController();
  final _addressCtrl = TextEditingController();
  final _cityCtrl = TextEditingController();
  final _stateCtrl = TextEditingController();
  final _postcodeCtrl = TextEditingController();
  bool _sstRegistered = false;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 6, vsync: this);
    _loadAll();
  }

  @override
  void dispose() {
    _tabController.dispose();
    for (final c in [
      _legalNameCtrl, _ssmCtrl, _oldRegCtrl, _tinCtrl, _sstNoCtrl,
      _msicCtrl, _emailCtrl, _phoneCtrl, _bankNameCtrl, _bankAccCtrl,
      _addressCtrl, _cityCtrl, _stateCtrl, _postcodeCtrl,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  void _syncProfileControllers() {
    _legalNameCtrl.text = (_companyProfile['legal_name'] ?? 'Techskoop SDN BHD').toString();
    _ssmCtrl.text = (_companyProfile['ssm_reg_no'] ?? '202501016216').toString();
    _oldRegCtrl.text = (_companyProfile['old_reg_no'] ?? '1617630-U').toString();
    _tinCtrl.text = (_companyProfile['tin_no'] ?? '').toString();
    _sstNoCtrl.text = (_companyProfile['sst_reg_no'] ?? 'NA').toString();
    _msicCtrl.text = (_companyProfile['msic_code'] ?? '61909').toString();
    _emailCtrl.text = (_companyProfile['email'] ?? 'contact@techskoop.my').toString();
    _phoneCtrl.text = (_companyProfile['phone'] ?? '0129444583').toString();
    _bankNameCtrl.text = (_companyProfile['bank_name'] ?? '').toString();
    _bankAccCtrl.text = (_companyProfile['bank_account_no'] ?? '').toString();
    _addressCtrl.text = (_companyProfile['address_line1'] ?? '').toString();
    _cityCtrl.text = (_companyProfile['city'] ?? '').toString();
    _stateCtrl.text = (_companyProfile['state'] ?? 'Selangor').toString();
    _postcodeCtrl.text = (_companyProfile['postcode'] ?? '').toString();
    _sstRegistered = _companyProfile['sst_registered'] == true;
  }

  Map<String, dynamic> _cdrTotals = {};
  List<dynamic> _cdrRecent = [];
  bool _cdrLoaded = false;
  bool _cdrBusy = false;

  Future<void> _loadCdrBilling() async {
    if (_cdrBusy) return;
    setState(() {
      _cdrBusy = true;
      _cdrLoaded = true;
    });
    try {
      final res = await widget.api.getCdrBillingSummary();
      if (!mounted) return;
      setState(() {
        _cdrTotals = (res['totals'] is Map) ? Map<String, dynamic>.from(res['totals'] as Map) : {};
        _cdrRecent = (res['recent'] is List) ? (res['recent'] as List) : [];
      });
    } catch (e) {
      if (mounted) _snack(e.toString(), error: true);
    } finally {
      if (mounted) setState(() => _cdrBusy = false);
    }
  }

  Future<void> _runCdrBilling({required bool dryRun}) async {
    if (_cdrBusy) return;
    setState(() => _cdrBusy = true);
    try {
      final r = await widget.api.runCdrBilling(dryRun: dryRun, limit: 250);
      if (!mounted) return;
      final label = dryRun ? 'Dry-Run' : 'Live Rating';
      _snack(
        '$label: scanned ${r['scanned'] ?? 0}, rated ${r['rated'] ?? 0}, '
        'retail RM ${r['total_retail_myr'] ?? 0}, margin RM ${r['total_margin_myr'] ?? 0}',
      );
      if (!dryRun) {
        final res = await widget.api.getCdrBillingSummary();
        if (mounted) {
          setState(() {
            _cdrTotals = (res['totals'] is Map) ? Map<String, dynamic>.from(res['totals'] as Map) : {};
            _cdrRecent = (res['recent'] is List) ? (res['recent'] as List) : [];
          });
        }
      }
    } catch (e) {
      if (mounted) _snack(e.toString(), error: true);
    } finally {
      if (mounted) setState(() => _cdrBusy = false);
    }
  }

  Widget _buildCdrRatingCard() {
    if (!_cdrLoaded) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_cdrLoaded) _loadCdrBilling();
      });
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Expanded(
              child: Text(
                'CDR Rating & Margin (Outbound Billing)',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
              ),
            ),
            IconButton(
              tooltip: 'Refresh CDR Summary',
              onPressed: _cdrBusy ? null : _loadCdrBilling,
              icon: const Icon(Icons.refresh_rounded, size: 19),
            ),
            const SizedBox(width: 6),
            OutlinedButton.icon(
              onPressed: _cdrBusy ? null : () => _runCdrBilling(dryRun: true),
              icon: const Icon(Icons.science_outlined, size: 16),
              label: const Text('Dry-Run'),
            ),
            const SizedBox(width: 8),
            FilledButton.icon(
              onPressed: _cdrBusy ? null : () => _runCdrBilling(dryRun: false),
              icon: const Icon(Icons.play_arrow_rounded, size: 18),
              label: const Text('Rate Now'),
            ),
          ],
        ),
        const SizedBox(height: 12),
        _responsiveKpiGrid([
          _kpi(
            'Rated Calls',
            '${_cdrTotals['rated_calls'] ?? 0}',
            '${_cdrTotals['total_raw_billsec'] ?? 0}s raw -> ${_cdrTotals['total_billed_seconds'] ?? 0}s billed',
            const Color(0xFF2563EB),
            Icons.call_made_rounded,
          ),
          _kpi(
            'Wholesale Cost',
            'RM ${_cdrTotals['total_wholesale_myr'] ?? '0.0000'}',
            'Carrier cost',
            const Color(0xFFD97706),
            Icons.trending_down_rounded,
          ),
          _kpi(
            'Retail Charge',
            'RM ${_cdrTotals['total_retail_myr'] ?? '0.0000'}',
            'Billed to wallet',
            const Color(0xFF059669),
            Icons.payments_rounded,
          ),
          _kpi(
            'Gross Margin',
            'RM ${_cdrTotals['total_margin_myr'] ?? '0.0000'}',
            'Retail - Wholesale',
            CorporateTheme.brandCyan,
            Icons.show_chart_rounded,
          ),
        ]),
        if (_cdrRecent.isNotEmpty) ...[
          const SizedBox(height: 12),
          Card(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: DataTable(
                columnSpacing: 16,
                horizontalMargin: 12,
                columns: const [
                  DataColumn(label: Text('Tenant')),
                  DataColumn(label: Text('Destination')),
                  DataColumn(label: Text('Type')),
                  DataColumn(label: Text('Raw / Billed')),
                  DataColumn(label: Text('Wholesale')),
                  DataColumn(label: Text('Retail')),
                  DataColumn(label: Text('Margin')),
                ],
                rows: _cdrRecent.map((raw) {
                  final r = Map<String, dynamic>.from(raw as Map);
                  return DataRow(cells: [
                    DataCell(Text('${r['tenant_code'] ?? ''}')),
                    DataCell(Text('${r['destination_number'] ?? ''}')),
                    DataCell(Text('${r['destination_type'] ?? 'fixed'}'.toUpperCase())),
                    DataCell(Text('${r['raw_billsec'] ?? 0}s -> ${r['billed_seconds'] ?? 0}s (${r['billing_block_seconds'] ?? 30}s)')),
                    DataCell(Text('RM ${r['wholesale_cost_myr'] ?? '0.0000'}')),
                    DataCell(Text('RM ${r['retail_charge_myr'] ?? '0.0000'}')),
                    DataCell(Text('RM ${r['margin_myr'] ?? '0.0000'}')),
                  ]);
                }).toList(),
              ),
            ),
          ),
        ],
      ],
    );
  }

  Future<void> _loadAll() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await Future.wait([
        widget.api.fetchOpsTelemetry(),
        widget.api.fetchGrowthFunnel().catchError((_) => <String, dynamic>{}),
        widget.api.fetchCompanyProfile().catchError((_) => <String, dynamic>{}),
        widget.api.fetchAccountsCustomers().catchError((_) => <String, dynamic>{}),
        widget.api.fetchQuotations().catchError((_) => <String, dynamic>{}),
        widget.api.fetchInvoices().catchError((_) => <String, dynamic>{}),
        widget.api.fetchAdjustments().catchError((_) => <String, dynamic>{}),
        widget.api.fetchPayments().catchError((_) => <String, dynamic>{}),
        widget.api.fetchAccountsSummary().catchError((_) => <String, dynamic>{}),
      ]);
      if (!mounted) return;
      setState(() {
        _telemetry = results[0];
        _companyProfile = (results[2]['profile'] as Map?)?.cast<String, dynamic>() ?? {};
        _customers = (results[3]['customers'] as List<dynamic>?) ?? [];
        _quotations = (results[4]['quotations'] as List<dynamic>?) ?? [];
        _invoices = (results[5]['invoices'] as List<dynamic>?) ?? [];
        _adjustments = (results[6]['adjustments'] as List<dynamic>?) ?? [];
        _payments = (results[7]['payments'] as List<dynamic>?) ?? [];
        _summary = results[8];
        _syncProfileControllers();
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  void _snack(String msg, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: error ? const Color(0xFFB91C1C) : null,
      ),
    );
  }

  Future<void> _saveCompanyProfile() async {
    setState(() => _savingProfile = true);
    try {
      await widget.api.saveCompanyProfile({
        'legal_name': _legalNameCtrl.text.trim(),
        'ssm_reg_no': _ssmCtrl.text.trim(),
        'old_reg_no': _oldRegCtrl.text.trim(),
        'tin_no': _tinCtrl.text.trim(),
        'sst_reg_no': _sstNoCtrl.text.trim(),
        'sst_registered': _sstRegistered,
        'msic_code': _msicCtrl.text.trim(),
        'email': _emailCtrl.text.trim(),
        'phone': _phoneCtrl.text.trim(),
        'bank_name': _bankNameCtrl.text.trim(),
        'bank_account_no': _bankAccCtrl.text.trim(),
        'address_line1': _addressCtrl.text.trim(),
        'city': _cityCtrl.text.trim(),
        'state': _stateCtrl.text.trim(),
        'postcode': _postcodeCtrl.text.trim(),
      });
      await _loadAll();
      _snack('Company profile & SST settings saved to PostgreSQL.');
    } catch (e) {
      _snack(e.toString().replaceFirst('Exception: ', ''), error: true);
    } finally {
      if (mounted) setState(() => _savingProfile = false);
    }
  }

  Future<void> _runSelfHeal() async {
    setState(() => _healing = true);
    try {
      final res = await widget.api.triggerSelfHealSweep();
      final actions = ((res['actions'] as List<dynamic>?) ?? [])
          .map((e) => e.toString())
          .toList();
      if (!mounted) return;
      setState(() {
        _healing = false;
        _lastHealActions = actions;
      });
      await _loadAll();
      widget.onTenantsUpdated?.call();
    } catch (e) {
      if (!mounted) return;
      setState(() => _healing = false);
      _snack(e.toString().replaceFirst('Exception: ', ''), error: true);
    }
  }

  // ---------- MULTI-LINE QUOTATION BUILDER ----------
  Future<void> _showAdvancedQuoteDialog() async {
    final companyCtrl = TextEditingController();
    final tenantCtrl = TextEditingController();
    final emailCtrl = TextEditingController();
    final validUntilCtrl = TextEditingController(
      text: DateTime.now().add(const Duration(days: 14)).toIso8601String().split('T').first,
    );
    final notesCtrl = TextEditingController(text: 'Payment Terms: Net 14 Days. Prices in MYR.');

    final lineItems = [
      {'desc': 'Cloud IP PBX Subscription (Growth Pro)', 'qty': 1.0, 'unit_price': 249.0, 'tax_rate': 8},
      {'desc': 'SIP Trunk / DID Monthly Rental', 'qty': 1.0, 'unit_price': 50.0, 'tax_rate': 6},
    ];

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) {
          double sub = 0, t6 = 0, t8 = 0;
          for (final it in lineItems) {
            final line = (it['qty'] as double) * (it['unit_price'] as double);
            sub += line;
            if (_sstRegistered) {
              if (it['tax_rate'] == 6) t6 += line * 0.06;
              if (it['tax_rate'] == 8) t8 += line * 0.08;
            }
          }
          final grand = sub + t6 + t8;

          return AlertDialog(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
            title: const Row(
              children: [
                Icon(Icons.request_quote_rounded, color: CorporateTheme.brandCyan),
                SizedBox(width: 8),
                Text('Create Commercial Quotation'),
              ],
            ),
            content: SizedBox(
              width: 720,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          flex: 2,
                          child: TextField(
                            controller: companyCtrl,
                            decoration: const InputDecoration(labelText: 'Customer Legal Name *', isDense: true),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextField(
                            controller: tenantCtrl,
                            decoration: const InputDecoration(labelText: 'Tenant Code', isDense: true),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          flex: 2,
                          child: TextField(
                            controller: emailCtrl,
                            decoration: const InputDecoration(labelText: 'Contact Email', isDense: true),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextField(
                            controller: validUntilCtrl,
                            decoration: const InputDecoration(labelText: 'Valid Until (YYYY-MM-DD)', isDense: true),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        const Expanded(
                          child: Text('Line Items', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
                        ),
                        TextButton.icon(
                          onPressed: () {
                            setDlg(() {
                              lineItems.add({'desc': 'New Service / Hardware', 'qty': 1.0, 'unit_price': 0.0, 'tax_rate': 0});
                            });
                          },
                          icon: const Icon(Icons.add_circle_outline_rounded, size: 18),
                          label: const Text('Add Line'),
                        ),
                      ],
                    ),
                    for (int i = 0; i < lineItems.length; i++)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Row(
                          children: [
                            Expanded(
                              flex: 3,
                              child: TextFormField(
                                initialValue: lineItems[i]['desc'].toString(),
                                decoration: const InputDecoration(labelText: 'Description', isDense: true),
                                onChanged: (v) => lineItems[i]['desc'] = v,
                              ),
                            ),
                            const SizedBox(width: 8),
                            SizedBox(
                              width: 70,
                              child: TextFormField(
                                initialValue: lineItems[i]['qty'].toString(),
                                keyboardType: TextInputType.number,
                                decoration: const InputDecoration(labelText: 'Qty', isDense: true),
                                onChanged: (v) => setDlg(() => lineItems[i]['qty'] = double.tryParse(v) ?? 1.0),
                              ),
                            ),
                            const SizedBox(width: 8),
                            SizedBox(
                              width: 110,
                              child: TextFormField(
                                initialValue: lineItems[i]['unit_price'].toString(),
                                keyboardType: TextInputType.number,
                                decoration: const InputDecoration(labelText: 'Unit RM', isDense: true),
                                onChanged: (v) => setDlg(() => lineItems[i]['unit_price'] = double.tryParse(v) ?? 0.0),
                              ),
                            ),
                            const SizedBox(width: 8),
                            SizedBox(
                              width: 115,
                              child: DropdownButtonFormField<int>(
                                initialValue: lineItems[i]['tax_rate'] as int,
                                decoration: const InputDecoration(labelText: 'SST', isDense: true),
                                items: const [
                                  DropdownMenuItem(value: 0, child: Text('0%')),
                                  DropdownMenuItem(value: 6, child: Text('6% Tel')),
                                  DropdownMenuItem(value: 8, child: Text('8% IT')),
                                ],
                                onChanged: (v) {
                                  if (v != null) setDlg(() => lineItems[i]['tax_rate'] = v);
                                },
                              ),
                            ),
                            IconButton(
                              onPressed: lineItems.length > 1 ? () => setDlg(() => lineItems.removeAt(i)) : null,
                              icon: const Icon(Icons.delete_outline_rounded, color: Color(0xFFDC2626), size: 20),
                            ),
                          ],
                        ),
                      ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: notesCtrl,
                      maxLines: 2,
                      decoration: const InputDecoration(labelText: 'Terms & Conditions / Notes', isDense: true),
                    ),
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF8FAFC),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: const Color(0xFFE2E8F0)),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            _sstRegistered ? 'SST Registered Mode (6% / 8% active)' : 'Non-SST Mode (0% tax applied)',
                            style: const TextStyle(fontSize: 12, color: CorporateTheme.slate500),
                          ),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text('Subtotal: RM ${sub.toStringAsFixed(2)}'),
                              if (_sstRegistered) Text('SST 6%: RM ${t6.toStringAsFixed(2)} | SST 8%: RM ${t8.toStringAsFixed(2)}', style: const TextStyle(fontSize: 12)),
                              Text('Grand Total: RM ${grand.toStringAsFixed(2)}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16, color: Color(0xFF059669))),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
              FilledButton.icon(
                onPressed: () async {
                  if (companyCtrl.text.trim().isEmpty) {
                    _snack('Customer Legal Name is required.', error: true);
                    return;
                  }
                  try {
                    await widget.api.createQuotation({
                      'company_name': companyCtrl.text.trim(),
                      'tenant_code': tenantCtrl.text.trim().isEmpty ? null : tenantCtrl.text.trim(),
                      'contact_email': emailCtrl.text.trim().isEmpty ? null : emailCtrl.text.trim(),
                      'valid_until': validUntilCtrl.text.trim().isEmpty ? null : validUntilCtrl.text.trim(),
                      'notes': notesCtrl.text.trim(),
                      'items': lineItems,
                    });
                    if (ctx.mounted) Navigator.pop(ctx);
                    await _loadAll();
                    _snack('Commercial quotation created.');
                  } catch (e) {
                    _snack(e.toString().replaceFirst('Exception: ', ''), error: true);
                  }
                },
                icon: const Icon(Icons.save_rounded, size: 18),
                label: const Text('Save Quotation'),
              ),
            ],
          );
        },
      ),
    );
    for (final c in [companyCtrl, tenantCtrl, emailCtrl, validUntilCtrl, notesCtrl]) {
      c.dispose();
    }
  }

  Future<void> _showAddCustomerDialog() async {
    final codeCtrl = TextEditingController();
    final nameCtrl = TextEditingController();
    final brnCtrl = TextEditingController();
    final tinCtrl = TextEditingController(text: 'EI00000000010');
    final sstCtrl = TextEditingController(text: 'NA');
    final emailCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    final termsCtrl = TextEditingController(text: '14');

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: const Text('Add / Update Customer Tax Profile'),
        content: SizedBox(
          width: 460,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(controller: codeCtrl, decoration: const InputDecoration(labelText: 'Tenant Code *', hintText: 'e.g. TEN-88530')),
                const SizedBox(height: 8),
                TextField(controller: nameCtrl, decoration: const InputDecoration(labelText: 'Legal Company Name *')),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(child: TextField(controller: brnCtrl, decoration: const InputDecoration(labelText: 'BRN / SSM / MyKad'))),
                    const SizedBox(width: 8),
                    Expanded(child: TextField(controller: tinCtrl, decoration: const InputDecoration(labelText: 'LHDN TIN'))),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(child: TextField(controller: sstCtrl, decoration: const InputDecoration(labelText: 'SST Reg No.'))),
                    const SizedBox(width: 8),
                    Expanded(child: TextField(controller: termsCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Payment Terms (Days)'))),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(child: TextField(controller: emailCtrl, decoration: const InputDecoration(labelText: 'Billing Email'))),
                    const SizedBox(width: 8),
                    Expanded(child: TextField(controller: phoneCtrl, decoration: const InputDecoration(labelText: 'Phone'))),
                  ],
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            onPressed: () async {
              if (codeCtrl.text.trim().isEmpty || nameCtrl.text.trim().isEmpty) return;
              try {
                await widget.api.saveAccountsCustomer({
                  'tenant_code': codeCtrl.text.trim(),
                  'legal_name': nameCtrl.text.trim(),
                  'id_number': brnCtrl.text.trim(),
                  'tin_no': tinCtrl.text.trim(),
                  'sst_reg_no': sstCtrl.text.trim(),
                  'email': emailCtrl.text.trim(),
                  'phone': phoneCtrl.text.trim(),
                  'payment_terms_days': int.tryParse(termsCtrl.text.trim()) ?? 14,
                });
                if (ctx.mounted) Navigator.pop(ctx);
                await _loadAll();
                _snack('Customer tax profile saved.');
              } catch (e) {
                _snack(e.toString().replaceFirst('Exception: ', ''), error: true);
              }
            },
            child: const Text('Save Customer'),
          ),
        ],
      ),
    );
    for (final c in [codeCtrl, nameCtrl, brnCtrl, tinCtrl, sstCtrl, emailCtrl, phoneCtrl, termsCtrl]) {
      c.dispose();
    }
  }

  Future<void> _showCreateAdjustmentDialog(Map<String, dynamic> invoice) async {
    String docType = '02';
    final reasonCtrl = TextEditingController();
    final amountCtrl = TextEditingController();
    final taxCtrl = TextEditingController(text: '0.00');

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          title: Text('Issue Adjustment • ${invoice['invoice_no']}'),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: docType,
                  decoration: const InputDecoration(labelText: 'LHDN Document Type'),
                  items: const [
                    DropdownMenuItem(value: '02', child: Text('02 â€” Credit Note (reduce balance)')),
                    DropdownMenuItem(value: '03', child: Text('03 â€” Debit Note (add charge)')),
                    DropdownMenuItem(value: '04', child: Text('04 â€” Refund Note')),
                  ],
                  onChanged: (v) {
                    if (v != null) setDlg(() => docType = v);
                  },
                ),
                const SizedBox(height: 10),
                TextField(controller: reasonCtrl, decoration: const InputDecoration(labelText: 'Reason / Audit Note')),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(child: TextField(controller: amountCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Subtotal (MYR)'))),
                    const SizedBox(width: 10),
                    Expanded(child: TextField(controller: taxCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'SST (MYR)'))),
                  ],
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            FilledButton(
              onPressed: () async {
                final sub = double.tryParse(amountCtrl.text.trim()) ?? 0;
                if (reasonCtrl.text.trim().isEmpty || sub <= 0) return;
                try {
                  await widget.api.createAdjustment({
                    'myinvois_type_code': docType,
                    'invoice_id': invoice['id'],
                    'original_invoice_no': invoice['invoice_no'],
                    'tenant_code': invoice['tenant_code'],
                    'reason': reasonCtrl.text.trim(),
                    'subtotal_myr': sub,
                    'tax_myr': double.tryParse(taxCtrl.text.trim()) ?? 0,
                  });
                  if (ctx.mounted) Navigator.pop(ctx);
                  await _loadAll();
                  _snack('Adjustment note issued.');
                } catch (e) {
                  _snack(e.toString().replaceFirst('Exception: ', ''), error: true);
                }
              },
              child: const Text('Issue Note'),
            ),
          ],
        ),
      ),
    );
    reasonCtrl.dispose();
    amountCtrl.dispose();
    taxCtrl.dispose();
  }

  Future<void> _showRecordPaymentDialog(Map<String, dynamic> invoice) async {
    String method = 'FPX';
    final amountCtrl = TextEditingController(
      text: (invoice['balance_due_myr'] ?? invoice['total_myr'] ?? '0').toString(),
    );
    final refCtrl = TextEditingController();

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          title: Text('Record Payment • ${invoice['invoice_no']}'),
          content: SizedBox(
            width: 400,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: method,
                  decoration: const InputDecoration(labelText: 'Payment Method'),
                  items: const [
                    DropdownMenuItem(value: 'FPX', child: Text('FPX Online Banking')),
                    DropdownMenuItem(value: 'DuitNow', child: Text('DuitNow QR / Transfer')),
                    DropdownMenuItem(value: 'Stripe', child: Text('Stripe Card')),
                    DropdownMenuItem(value: 'BankTransfer', child: Text('Manual Bank Transfer')),
                    DropdownMenuItem(value: 'Cash', child: Text('Cash')),
                  ],
                  onChanged: (v) {
                    if (v != null) setDlg(() => method = v);
                  },
                ),
                const SizedBox(height: 10),
                TextField(controller: amountCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Amount Paid (MYR)')),
                const SizedBox(height: 10),
                TextField(controller: refCtrl, decoration: const InputDecoration(labelText: 'Bank / Gateway Reference')),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            FilledButton.icon(
              onPressed: () async {
                final amt = double.tryParse(amountCtrl.text.trim()) ?? 0;
                if (amt <= 0) return;
                try {
                  await widget.api.recordPayment({
                    'invoice_id': invoice['id'],
                    'tenant_code': invoice['tenant_code'],
                    'method': method,
                    'reference_no': refCtrl.text.trim(),
                    'amount_myr': amt,
                  });
                  if (ctx.mounted) Navigator.pop(ctx);
                  await _loadAll();
                  _snack('Payment recorded & invoice balance updated.');
                } catch (e) {
                  _snack(e.toString().replaceFirst('Exception: ', ''), error: true);
                }
              },
              icon: const Icon(Icons.check_circle_rounded, size: 18),
              label: const Text('Record Payment'),
            ),
          ],
        ),
      ),
    );
    amountCtrl.dispose();
    refCtrl.dispose();
  }

  Future<void> _showActivatePlanDialog(Map<String, dynamic> tenant) async {
    final code = tenant['code']?.toString() ?? '';
    final company = tenant['company_name']?.toString() ?? code;
    final currentMeta = (tenant['metadata_json'] as Map?) ?? {};
    String selectedTier = currentMeta['plan_tier']?.toString() ?? 'growth_pro';
    String selectedProvider = 'fpx';
    final seatsCtrl = TextEditingController(text: (tenant['extension_count'] ?? 10).toString());

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          title: Text('Plan & Whitelist: $company'),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: selectedTier,
                  decoration: const InputDecoration(labelText: 'Commercial SaaS Tier'),
                  items: const [
                    DropdownMenuItem(value: 'starter', child: Text('Starter Cloud (RM 99/mo)')),
                    DropdownMenuItem(value: 'growth_pro', child: Text('Growth Pro (RM 249/mo)')),
                    DropdownMenuItem(value: 'enterprise', child: Text('Enterprise White-Label (RM 599/mo)')),
                  ],
                  onChanged: (v) {
                    if (v != null) setDlg(() => selectedTier = v);
                  },
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue: selectedProvider,
                  decoration: const InputDecoration(labelText: 'Settlement'),
                  items: const [
                    DropdownMenuItem(value: 'fpx', child: Text('FPX / DuitNow')),
                    DropdownMenuItem(value: 'stripe', child: Text('Stripe')),
                    DropdownMenuItem(value: 'manual', child: Text('Manual Bank Transfer')),
                    DropdownMenuItem(value: 'trial', child: Text('14-Day Free Trial')),
                  ],
                  onChanged: (v) {
                    if (v != null) setDlg(() => selectedProvider = v);
                  },
                ),
                const SizedBox(height: 10),
                TextField(controller: seatsCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Licensed SIP Seats')),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            FilledButton(
              onPressed: () async {
                try {
                  final res = await widget.api.activateTenantPlan(
                    tenantCode: code,
                    planTier: selectedTier,
                    provider: selectedProvider,
                    seatCount: int.tryParse(seatsCtrl.text.trim()) ?? 10,
                  );
                  if (ctx.mounted) Navigator.pop(ctx);
                  await _loadAll();
                  widget.onTenantsUpdated?.call();
                  if (mounted && res['myinvois'] is Map) {
                    _showJsonModal('LHDN MyInvois', Map<String, dynamic>.from(res['myinvois'] as Map));
                  }
                } catch (e) {
                  _snack(e.toString().replaceFirst('Exception: ', ''), error: true);
                }
              },
              child: const Text('Activate'),
            ),
          ],
        ),
      ),
    );
    seatsCtrl.dispose();
  }

  void _showJsonModal(String title, Map<String, dynamic> data) {
    final pretty = const JsonEncoder.withIndent('  ').convert(data);
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Text(title),
        content: SizedBox(
          width: 560,
          child: SingleChildScrollView(
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(color: const Color(0xFF0F172A), borderRadius: BorderRadius.circular(10)),
              child: SelectableText(pretty, style: const TextStyle(fontFamily: 'monospace', fontSize: 11.5, color: Color(0xFFE2E8F0))),
            ),
          ),
        ),
        actions: [
          TextButton.icon(
            onPressed: () {
              Clipboard.setData(ClipboardData(text: pretty));
              _snack('Copied to clipboard.');
            },
            icon: const Icon(Icons.copy_rounded, size: 16),
            label: const Text('Copy JSON'),
          ),
          FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close')),
        ],
      ),
    );
  }

  Widget _responsiveKpiGrid(List<Widget> items) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final cols = constraints.maxWidth >= 900
            ? 4
            : constraints.maxWidth >= 560
                ? 2
                : 1;
        final itemWidth = (constraints.maxWidth - (12 * (cols - 1))) / cols;
        return Wrap(
          spacing: 12,
          runSpacing: 12,
          children: items.map((w) => SizedBox(width: itemWidth, child: w)).toList(),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(_error!, style: const TextStyle(color: Color(0xFFB91C1C))),
            const SizedBox(height: 12),
            FilledButton(onPressed: _loadAll, child: const Text('Retry')),
          ],
        ),
      );
    }

    final tenants = (_telemetry['tenants'] as List<dynamic>?) ?? [];

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
          child: Row(
            children: [
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Corporate Accounts & Billing Workbench', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
                    SizedBox(height: 2),
                    Text('Malaysia SST (0% / 6% / 8%) • LHDN MyInvois Ready • Multi-Line Quotations • PostgreSQL Live Ledger', style: TextStyle(fontSize: 12.5, color: CorporateTheme.slate500)),
                  ],
                ),
              ),
              OutlinedButton.icon(onPressed: _loadAll, icon: const Icon(Icons.refresh_rounded, size: 18), label: const Text('Refresh')),
              const SizedBox(width: 8),
              FilledButton.icon(onPressed: _healing ? null : _runSelfHeal, icon: const Icon(Icons.health_and_safety_rounded, size: 18), label: Text(_healing ? 'Healing...' : 'Self-Heal')),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: TabBar(
            controller: _tabController,
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            tabs: const [
              Tab(icon: Icon(Icons.dns_rounded, size: 18), text: 'Accounts & Switch'),
              Tab(icon: Icon(Icons.people_alt_rounded, size: 18), text: 'Customers'),
              Tab(icon: Icon(Icons.request_quote_rounded, size: 18), text: 'Quotations'),
              Tab(icon: Icon(Icons.receipt_long_rounded, size: 18), text: 'Invoices & Notes'),
              Tab(icon: Icon(Icons.payments_rounded, size: 18), text: 'Payments'),
              Tab(icon: Icon(Icons.settings_rounded, size: 18), text: 'Reports & Settings'),
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: TabBarView(
            controller: _tabController,
            children: [
              _buildAccountsTab(tenants),
              _buildCustomersTab(),
              _buildQuotationsTab(),
              _buildInvoicesTab(),
              _buildPaymentsTab(),
              _buildReportsAndSettingsTab(),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildAccountsTab(List<dynamic> tenants) {
    final switchHealth = (_telemetry['switch_health'] as Map?) ?? {};
    final connected = switchHealth['connected'] == true;
    final activeCalls = _telemetry['active_calls'] ?? 0;
    final exts = (_telemetry['extensions'] as Map?) ?? {};
    final onlineExts = exts['Registered'] ?? 0;
    final offlineExts = exts['Offline'] ?? 0;
    final openJobs = _telemetry['open_ops_jobs'] ?? 0;

    final filtered = tenants.where((raw) {
      if (_searchQuery.isEmpty) return true;
      final t = raw as Map<String, dynamic>;
      return '${t['company_name']} ${t['code']} ${t['sip_domain']}'.toLowerCase().contains(_searchQuery.toLowerCase());
    }).toList();

    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _responsiveKpiGrid([
            _kpi('Switch & ESL', connected ? 'ONLINE' : 'STANDBY', switchHealth['vps_ip']?.toString() ?? 'pbx.techskoop.my', connected ? const Color(0xFF059669) : const Color(0xFFD97706), Icons.dns_rounded),
            _kpi('Active Calls', '$activeCalls', 'Active cloud channels', CorporateTheme.brandCyan, Icons.phone_in_talk_rounded),
            _kpi('SIP Endpoints', '$onlineExts / ${onlineExts + offlineExts}', '$offlineExts offline', const Color(0xFF2563EB), Icons.devices_rounded),
            _kpi('Alerts', '$openJobs', 'Dunning & trunk events', openJobs == 0 ? const Color(0xFF059669) : const Color(0xFFDC2626), Icons.notifications_active_rounded),
          ]),
          if (_lastHealActions.isNotEmpty) ...[
            const SizedBox(height: 14),
            Card(child: Padding(padding: const EdgeInsets.all(14), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [const Text('Self-Heal Report', style: TextStyle(fontWeight: FontWeight.w700)), for (final a in _lastHealActions) Text('• $a')]))),
          ],
      const SizedBox(height: 18),
      if (filtered.isNotEmpty) ...[
          Row(
            children: [
              const Text(
                'Selected Tenant Wallet:',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 480),
                child: DropdownButtonFormField<String>(
                  initialValue: filtered.any((raw) => raw['code']?.toString() == _selectedWalletTenant)
                      ? _selectedWalletTenant
                      : ((filtered.first as Map)['code']?.toString() ?? 'TSK-PBX'),
                  isDense: true,
                    isExpanded: true,
                  decoration: const InputDecoration(
                    border: OutlineInputBorder(),
                    contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  ),
                  items: [
                    for (final raw in filtered)
                      DropdownMenuItem<String>(
                        value: raw['code']?.toString() ?? '',
                        child: Text(
                          '${raw['code'] ?? ''} — ${raw['company_name'] ?? ''}',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: (v) {
                    if (v != null && v.isNotEmpty) {
                      setState(() => _selectedWalletTenant = v);
                    }
                  },
                ),
              ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          WalletBalanceCard(
            key: ValueKey(_selectedWalletTenant),
            api: widget.api,
            tenantCode: _selectedWalletTenant,
            canTopUp: true,
          ),
        ],
      const SizedBox(height: 18),
      Row(
        children: [
          const Expanded(child: Text('Commercial Tenant Accounts', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700))),
              SizedBox(width: 240, child: TextField(decoration: const InputDecoration(hintText: 'Search tenant...', prefixIcon: Icon(Icons.search_rounded, size: 18), isDense: true), onChanged: (v) => setState(() => _searchQuery = v))),
            ],
          ),
          const SizedBox(height: 10),
          Card(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: DataTable(
                columnSpacing: 16,
                horizontalMargin: 12,
                columns: const [
                  DataColumn(label: Text('Tenant')),
                  DataColumn(label: Text('Code')),
                  DataColumn(label: Text('SIP Domain')),
                  DataColumn(label: Text('Status / Tier')),
                  DataColumn(label: Text('Seats')),
                  DataColumn(label: Text('Actions')),
                ],
                rows: filtered.map((raw) {
                  final t = raw as Map<String, dynamic>;
                  final code = t['code']?.toString() ?? '';
                  final status = t['status']?.toString() ?? 'Setup';
                  final tier = ((t['metadata_json'] as Map?)?['plan_tier']?.toString() ?? 'growth_pro').toUpperCase();
                  return DataRow(cells: [
                    DataCell(Text(t['company_name']?.toString() ?? code, style: const TextStyle(fontWeight: FontWeight.w700))),
                    DataCell(Text(code)),
                    DataCell(Text(t['sip_domain']?.toString() ?? '')),
                    DataCell(_badge('$status • $tier', status == 'Live')),
                    DataCell(Text('${t['extension_count'] ?? 0}')),
                    DataCell(Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          tooltip: 'LHDN MyInvois',
                          visualDensity: VisualDensity.compact,
                          onPressed: () async {
                            try {
                              final r = await widget.api.fetchMyInvoisDocument(code);
                              if (r['myinvois'] is Map) {
                                _showJsonModal('LHDN MyInvois • $code', Map<String, dynamic>.from(r['myinvois'] as Map));
                              }
                            } catch (e) {
                              _snack(e.toString(), error: true);
                            }
                          },
                          icon: const Icon(Icons.receipt_long_rounded, size: 19),
                        ),
                        IconButton(
                          tooltip: 'Live Telemetry Dashboard',
                          visualDensity: VisualDensity.compact,
                          onPressed: () => Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => TenantAccountDashboardView(
                                api: widget.api,
                                tenantCode: code,
                                companyName: t['company_name']?.toString(),
                              ),
                            ),
                          ),
                          icon: const Icon(Icons.analytics_outlined, size: 19),
                        ),
                        const SizedBox(width: 4),
                        IconButton(
                          tooltip: 'Carrier Billing Mode & Block',
                          visualDensity: VisualDensity.compact,
                          onPressed: () => _showCarrierBillingModeDialog(t),
                          icon: const Icon(Icons.settings_phone_rounded, size: 19),
                        ),
                        IconButton.filled(
                          tooltip: 'Manage Tenant Plan',
                          visualDensity: VisualDensity.compact,
                          onPressed: () => _showActivatePlanDialog(t),
                          icon: const Icon(Icons.tune_rounded, size: 18),
                        ),
                      ],
                    )),
                  ]);
                }).toList(),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCustomersTab() {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            const Expanded(child: Text('Customer Tax Directory (BRN / TIN / SST / Terms)', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700))),
            FilledButton.icon(onPressed: _showAddCustomerDialog, icon: const Icon(Icons.person_add_rounded, size: 18), label: const Text('Add / Edit Customer')),
          ]),
          const SizedBox(height: 12),
          Card(
            child: _customers.isEmpty
                ? const Padding(padding: EdgeInsets.all(28), child: Center(child: Text('No corporate customer tax profiles yet. Click "Add / Edit Customer".')))
                : SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: DataTable(
                      columnSpacing: 16,
                      horizontalMargin: 12,
                      columns: const [
                        DataColumn(label: Text('Code')),
                        DataColumn(label: Text('Legal Name')),
                        DataColumn(label: Text('BRN / ID')),
                        DataColumn(label: Text('LHDN TIN')),
                        DataColumn(label: Text('SST No.')),
                        DataColumn(label: Text('Terms')),
                      ],
                      rows: _customers.map((raw) {
                        final c = raw as Map<String, dynamic>;
                        return DataRow(cells: [
                          DataCell(Text(c['tenant_code']?.toString() ?? '')),
                          DataCell(Text(c['legal_name']?.toString() ?? '', style: const TextStyle(fontWeight: FontWeight.w700))),
                          DataCell(Text(c['id_number']?.toString() ?? '-')),
                          DataCell(Text(c['tin_no']?.toString() ?? '-')),
                          DataCell(Text(c['sst_reg_no']?.toString() ?? 'NA')),
                          DataCell(Text('Net ${c['payment_terms_days'] ?? 14}')),
                        ]);
                      }).toList(),
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildQuotationsTab() {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            const Expanded(child: Text('Commercial Quotations (Multi-Line + SST 0%/6%/8%)', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700))),
            FilledButton.icon(onPressed: _showAdvancedQuoteDialog, icon: const Icon(Icons.add_rounded, size: 18), label: const Text('New Multi-Line Quote')),
          ]),
          const SizedBox(height: 12),
          Card(
            child: _quotations.isEmpty
                ? const Padding(padding: EdgeInsets.all(28), child: Center(child: Text('No quotations yet. Click "New Multi-Line Quote" to create your first proposal.')))
                : SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: DataTable(
                      columnSpacing: 16,
                      horizontalMargin: 12,
                      columns: const [
                        DataColumn(label: Text('Quote No')),
                        DataColumn(label: Text('Customer')),
                        DataColumn(label: Text('Status')),
                        DataColumn(label: Text('Subtotal')),
                        DataColumn(label: Text('SST')),
                        DataColumn(label: Text('Total (MYR)')),
                        DataColumn(label: Text('Actions')),
                      ],
                      rows: _quotations.map((raw) {
                        final q = raw as Map<String, dynamic>;
                        final status = q['status']?.toString() ?? 'Draft';
                        return DataRow(cells: [
                          DataCell(Text(q['quote_no']?.toString() ?? '', style: const TextStyle(fontWeight: FontWeight.w700))),
                          DataCell(Text(q['company_name']?.toString() ?? '')),
                          DataCell(_badge(status, status == 'Converted')),
                          DataCell(Text('RM ${q['subtotal_myr']}')),
                          DataCell(Text('RM ${q['total_tax_myr']}')),
                          DataCell(Text('RM ${q['total_myr']}', style: const TextStyle(fontWeight: FontWeight.w800))),
                          DataCell(Row(children: [
                            OutlinedButton.icon(onPressed: () => _showJsonModal('Quotation ${q['quote_no']}', q), icon: const Icon(Icons.visibility_rounded, size: 15), label: const Text('View')),
                            const SizedBox(width: 6),
                            if (status != 'Converted')
                              FilledButton.icon(
                                onPressed: () async {
                                  try {
                                    await widget.api.convertQuotationToInvoice(int.parse(q['id'].toString()), tenantCode: q['tenant_code']?.toString());
                                    await _loadAll();
                                    _snack('Converted to Tax Invoice (01).');
                                  } catch (e) { _snack(e.toString(), error: true); }
                                },
                                icon: const Icon(Icons.transform_rounded, size: 15),
                                label: const Text('Convert'),
                              ),
                          ])),
                        ]);
                      }).toList(),
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildInvoicesTab() {
    final filtered = _invoices.where((raw) {
      if (_docFilter == 'All') return true;
      return (raw as Map<String, dynamic>)['status']?.toString() == _docFilter;
    }).toList();

    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            const Expanded(child: Text('Tax Invoices (01)', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700))),
            for (final f in ['All', 'Unpaid', 'Partial', 'Paid'])
              Padding(
                padding: const EdgeInsets.only(left: 6),
                child: ChoiceChip(label: Text(f), selected: _docFilter == f, onSelected: (_) => setState(() => _docFilter = f)),
              ),
          ]),
          const SizedBox(height: 10),
          Card(
            child: filtered.isEmpty
                ? const Padding(padding: EdgeInsets.all(24), child: Center(child: Text('No invoices match this filter.')))
                : SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: DataTable(
                      columnSpacing: 16,
                      horizontalMargin: 12,
                      columns: const [
                        DataColumn(label: Text('Invoice No')),
                        DataColumn(label: Text('Customer')),
                        DataColumn(label: Text('Status')),
                        DataColumn(label: Text('Total')),
                        DataColumn(label: Text('Paid')),
                        DataColumn(label: Text('Credited')),
                        DataColumn(label: Text('Balance')),
                        DataColumn(label: Text('Actions')),
                      ],
                      rows: filtered.map((raw) {
                        final inv = raw as Map<String, dynamic>;
                        final status = inv['status']?.toString() ?? 'Unpaid';
                        return DataRow(cells: [
                          DataCell(Text(inv['invoice_no']?.toString() ?? '', style: const TextStyle(fontWeight: FontWeight.w700))),
                          DataCell(Text(inv['company_name']?.toString() ?? '')),
                          DataCell(_badge(status, status == 'Paid')),
                          DataCell(Text('RM ${inv['total_myr']}')),
                          DataCell(Text('RM ${inv['paid_myr']}')),
                          DataCell(Text('RM ${inv['credited_myr']}')),
                          DataCell(Text('RM ${inv['balance_due_myr']}', style: const TextStyle(fontWeight: FontWeight.w800))),
                          DataCell(Row(children: [
                            OutlinedButton(onPressed: () => _showCreateAdjustmentDialog(inv), child: const Text('CN/DN')),
                            const SizedBox(width: 6),
                            FilledButton(onPressed: status == 'Paid' ? null : () => _showRecordPaymentDialog(inv), child: const Text('Pay')),
                          ])),
                        ]);
                      }).toList(),
                    ),
                  ),
          ),
          const SizedBox(height: 18),
          const Text('Credit Notes (02), Debit Notes (03) & Refund Notes (04)', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
          const SizedBox(height: 10),
          Card(
            child: _adjustments.isEmpty
                ? const Padding(padding: EdgeInsets.all(18), child: Center(child: Text('No adjustment notes issued yet.')))
                : SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: DataTable(
                      columnSpacing: 16,
                      horizontalMargin: 12,
                      columns: const [
                        DataColumn(label: Text('Doc No')),
                        DataColumn(label: Text('Type')),
                        DataColumn(label: Text('Ref Invoice')),
                        DataColumn(label: Text('Reason')),
                        DataColumn(label: Text('Total (MYR)')),
                      ],
                      rows: _adjustments.map((raw) {
                        final a = raw as Map<String, dynamic>;
                        return DataRow(cells: [
                          DataCell(Text(a['doc_no']?.toString() ?? '', style: const TextStyle(fontWeight: FontWeight.w700))),
                          DataCell(Text('Type ${a['myinvois_type_code']}')),
                          DataCell(Text(a['original_invoice_no']?.toString() ?? '-')),
                          DataCell(Text(a['reason']?.toString() ?? '')),
                          DataCell(Text('RM ${a['total_myr']}')),
                        ]);
                      }).toList(),
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildPaymentsTab() {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Payments Ledger (FPX / DuitNow / Stripe / Bank / Cash)', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
          const SizedBox(height: 12),
          Card(
            child: _payments.isEmpty
                ? const Padding(padding: EdgeInsets.all(24), child: Center(child: Text('No payments recorded yet.')))
                : SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: DataTable(
                      columnSpacing: 16,
                      horizontalMargin: 12,
                      columns: const [
                        DataColumn(label: Text('Payment No')),
                        DataColumn(label: Text('Tenant')),
                        DataColumn(label: Text('Method')),
                        DataColumn(label: Text('Reference')),
                        DataColumn(label: Text('Amount (MYR)')),
                      ],
                      rows: _payments.map((raw) {
                        final p = raw as Map<String, dynamic>;
                        return DataRow(cells: [
                          DataCell(Text(p['payment_no']?.toString() ?? '', style: const TextStyle(fontWeight: FontWeight.w700))),
                          DataCell(Text(p['tenant_code']?.toString() ?? '')),
                          DataCell(Text(p['method']?.toString() ?? '')),
                          DataCell(Text(p['reference_no']?.toString() ?? '-')),
                          DataCell(Text('RM ${p['amount_myr']}', style: const TextStyle(fontWeight: FontWeight.w800, color: Color(0xFF059669)))),
                        ]);
                      }).toList(),
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildReportsAndSettingsTab() {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('SST-02 & Accounts Receivable Summary', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
          const SizedBox(height: 12),
          _responsiveKpiGrid([
            _kpi('Total Billed', 'RM ${_summary['total_billed_myr'] ?? '0.00'}', '${_summary['total_invoices'] ?? 0} active invoices', const Color(0xFF2563EB), Icons.receipt_rounded),
            _kpi('Total Collected', 'RM ${_summary['total_collected_myr'] ?? '0.00'}', 'Verified payments', const Color(0xFF059669), Icons.account_balance_wallet_rounded),
            _kpi('AR Receivable', 'RM ${_summary['total_receivable_myr'] ?? '0.00'}', 'Outstanding balance', const Color(0xFFDC2626), Icons.pending_actions_rounded),
            _kpi('SST (6% + 8%)', 'RM ${_summary['total_sst_myr'] ?? '0.00'}', '6%: RM ${_summary['total_sst_6_myr'] ?? '0.00'} | 8%: RM ${_summary['total_sst_8_myr'] ?? '0.00'}', CorporateTheme.brandCyan, Icons.percent_rounded),
          ]),
          const SizedBox(height: 22),
          _buildCdrRatingCard(),
          const SizedBox(height: 22),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Expanded(
                        child: Text('Frontend Customization: Supplier Profile & SST Settings (LHDN MyInvois)', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                      ),
                      Switch(
                        value: _sstRegistered,
                        onChanged: (v) => setState(() => _sstRegistered = v),
                      ),
                      Text(_sstRegistered ? 'SST Registered' : 'Non-SST (0%)', style: const TextStyle(fontWeight: FontWeight.w700)),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    children: [
                      _field(_legalNameCtrl, 'Legal Company Name', 280),
                      _field(_ssmCtrl, 'SSM Reg No. (12-digit)', 200),
                      _field(_oldRegCtrl, 'Old Reg No.', 160),
                      _field(_tinCtrl, 'LHDN TIN No.', 200),
                      _field(_sstNoCtrl, 'SST Reg No.', 200),
                      _field(_msicCtrl, 'MSIC Code', 140),
                      _field(_emailCtrl, 'Billing Email', 240),
                      _field(_phoneCtrl, 'Phone', 180),
                      _field(_bankNameCtrl, 'Bank Name', 220),
                      _field(_bankAccCtrl, 'Bank Account No.', 220),
                      _field(_addressCtrl, 'Street Address', 340),
                      _field(_cityCtrl, 'City', 180),
                      _field(_stateCtrl, 'State', 180),
                      _field(_postcodeCtrl, 'Postcode', 140),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Align(
                    alignment: Alignment.centerRight,
                    child: FilledButton.icon(
                      onPressed: _savingProfile ? null : _saveCompanyProfile,
                      icon: const Icon(Icons.save_rounded, size: 18),
                      label: Text(_savingProfile ? 'Saving...' : 'Save Company & SST Settings'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _field(TextEditingController ctrl, String label, double width) {
    return SizedBox(
      width: width,
      child: TextField(controller: ctrl, decoration: InputDecoration(labelText: label, isDense: true)),
    );
  }

  Widget _badge(String label, bool positive) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: positive ? const Color(0xFFDCFCE7) : const Color(0xFFFEF3C7), borderRadius: BorderRadius.circular(999)),
      child: Text(label, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: positive ? const Color(0xFF166534) : const Color(0xFF92400E))),
    );
  }

  Widget _kpi(String title, String value, String subtitle, Color color, IconData icon) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, color: color, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    title,
                    style: const TextStyle(fontSize: 12.5, color: CorporateTheme.slate500, fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(value, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: color)),
            const SizedBox(height: 4),
            Text(subtitle, style: const TextStyle(fontSize: 12, color: CorporateTheme.slate500)),
          ],
        ),
      ),
    );
  }

  Future<void> _showCarrierBillingModeDialog(Map<String, dynamic> tenant) async {
    final code = tenant['code']?.toString() ?? '';
    final company = tenant['company_name']?.toString() ?? code;
    String mode = (tenant['carrier_billing_mode']?.toString() ?? 'master_ip_auth');
    if (mode != 'master_ip_auth' && mode != 'tenant_sip_creds') {
      mode = 'master_ip_auth';
    }
    final blockCtrl = TextEditingController(
      text: (tenant['billing_block_seconds'] ?? 30).toString(),
    );

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text('Carrier Billing â€” $company ($code)'),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  isExpanded: true,
                  initialValue: mode,
                  decoration: const InputDecoration(
                    labelText: 'Carrier Auth / Billing Mode',
                    border: OutlineInputBorder(),
                  ),
                  items: const [
                    DropdownMenuItem(
                      value: 'master_ip_auth',
                      child: Text('Master IP Auth (Single Billing Account)'),
                    ),
                    DropdownMenuItem(
                      value: 'tenant_sip_creds',
                      child: Text('Per-Tenant SIP Credentials (Separate Billing)'),
                    ),
                  ],
                  onChanged: (v) {
                    if (v != null) setD(() => mode = v);
                  },
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: blockCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Billing Block (seconds, e.g. 20 / 30 / 60)',
                    border: OutlineInputBorder(),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () async {
                try {
                  final block = int.tryParse(blockCtrl.text.trim()) ?? 30;
                  await widget.api.updateTenantBillingMode(code, {
                    'carrier_billing_mode': mode,
                    'billing_block_seconds': block < 1 ? 1 : block,
                  });
                  if (ctx.mounted) Navigator.pop(ctx, true);
                } catch (e) {
                  _snack(e.toString(), error: true);
                }
              },
              child: const Text('Save Billing Mode'),
            ),
          ],
        ),
      ),
    );

    if (saved == true) {
      await _loadAll();
      _snack('Updated carrier billing mode for $code');
    }
  }
}
