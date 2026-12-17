import 'package:flutter/material.dart';
import '../services/pbx_api_service.dart';
import '../theme/corporate_theme.dart';

class AutomationsView extends StatefulWidget {
  final PbxApiService api;
  const AutomationsView({super.key, required this.api});

  @override
  State<AutomationsView> createState() => _AutomationsViewState();
}

class _AutomationsViewState extends State<AutomationsView> {
  List<Map<String, dynamic>> _rules = [];
  List<Map<String, dynamic>> _summaries = [];
  Map<String, dynamic>? _lastInvoice;
  bool _loading = true;
  bool _savingRule = false;
  bool _generatingInv = false;

  final _tenantCtrl = TextEditingController(text: 'TSK-PBX');
  final _msgCtrl = TextEditingController(
    text: 'Sorry we missed your call at {{company_name}}. Reply here or let us know a good time to call back.',
  );

  @override
  void initState() {
    super.initState();
    _loadAll();
  }

  @override
  void dispose() {
    _tenantCtrl.dispose();
    _msgCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadAll() async {
    setState(() => _loading = true);
    try {
      final rRes = await widget.api.fetchMissedCallRules();
      final sRes = await widget.api.fetchAiCallSummaries();
      if (!mounted) return;
      setState(() {
        _rules = ((rRes['rules'] as List?) ?? [])
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList();
        _summaries = ((sRes['summaries'] as List?) ?? [])
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList();
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _saveRule() async {
    setState(() => _savingRule = true);
    try {
      await widget.api.saveMissedCallRule({
        'tenant_code': _tenantCtrl.text.trim().toUpperCase(),
        'enabled': true,
        'waha_session': 'default',
        'message_template': _msgCtrl.text.trim(),
        'cooldown_minutes': 30,
      });
      await _loadAll();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Missed-call WhatsApp rule saved.')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Error: $e')));
      }
    } finally {
      if (mounted) setState(() => _savingRule = false);
    }
  }

  Future<void> _runAutoInvoice() async {
    setState(() => _generatingInv = true);
    try {
      final res = await widget.api.generateAutoInvoice(
        _tenantCtrl.text.trim().toUpperCase(),
        sstRate: 8,
      );
      if (!mounted) return;
      setState(() => _lastInvoice = res['invoice'] as Map<String, dynamic>?);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Error: $e')));
      }
    } finally {
      if (mounted) setState(() => _generatingInv = false);
    }
  }

  Widget _card({required String title, String? subtitle, required Widget child}) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE2E8F0)),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF0F172A).withValues(alpha: 0.03),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF0F172A),
                  ),
                ),
                if (subtitle != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: const TextStyle(fontSize: 12.5, color: CorporateTheme.slate500),
                  ),
                ],
              ],
            ),
          ),
          const Divider(height: 1, color: Color(0xFFE2E8F0)),
          Padding(
            padding: const EdgeInsets.all(18),
            child: child,
          ),
        ],
      ),
    );
  }

  InputDecoration _inputDecoration(String label, {String? hint}) {
    return InputDecoration(
      labelText: label,
      hintText: hint,
      filled: true,
      fillColor: const Color(0xFFF8FAFC),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: Color(0xFFCBD5E1)),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: Color(0xFFCBD5E1)),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: Color(0xFF2563EB), width: 1.5),
      ),
    );
  }

  Widget _badge(String text, Color bg, Color fg) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        text,
        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: fg),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        backgroundColor: const Color(0xFFF8FAFC),
        appBar: AppBar(
          backgroundColor: Colors.white,
          foregroundColor: const Color(0xFF0F172A),
          elevation: 0,
          surfaceTintColor: Colors.white,
          title: const Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Automations & AI Suite',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF0F172A),
                ),
              ),
              Text(
                'Missed-Call WhatsApp, Auto-Invoice (SST) & AI Call Summaries',
                style: TextStyle(fontSize: 12, color: CorporateTheme.slate500),
              ),
            ],
          ),
          actions: [
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: OutlinedButton.icon(
                onPressed: _loadAll,
                icon: const Icon(Icons.refresh_rounded, size: 17),
                label: const Text('Refresh'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: const Color(0xFF2563EB),
                  side: const BorderSide(color: Color(0xFFCBD5E1)),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
              ),
            ),
          ],
          bottom: const PreferredSize(
            preferredSize: Size.fromHeight(49),
            child: Column(
              children: [
                TabBar(
                  labelColor: Color(0xFF2563EB),
                  unselectedLabelColor: CorporateTheme.slate500,
                  indicatorColor: Color(0xFF2563EB),
                  indicatorWeight: 2.5,
                  labelStyle: TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                  tabs: [
                    Tab(icon: Icon(Icons.chat_outlined, size: 19), text: 'Missed-Call WA'),
                    Tab(icon: Icon(Icons.receipt_long_outlined, size: 19), text: 'Auto-Invoice'),
                    Tab(icon: Icon(Icons.auto_awesome_outlined, size: 19), text: 'AI Summaries'),
                  ],
                ),
                Divider(height: 1, color: Color(0xFFE2E8F0)),
              ],
            ),
          ),
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : TabBarView(
                children: [
                  // TAB 1: Missed-Call -> WhatsApp Auto-Reply
                  ListView(
                    padding: const EdgeInsets.all(20),
                    children: [
                      _card(
                        title: 'Configure Missed-Call Auto-Reply',
                        subtitle: 'Send an automatic branded WhatsApp message via WAHA when a call goes unanswered.',
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            TextField(
                              controller: _tenantCtrl,
                              decoration: _inputDecoration('Tenant Code', hint: 'e.g. TSK-PBX'),
                            ),
                            const SizedBox(height: 14),
                            TextField(
                              controller: _msgCtrl,
                              maxLines: 3,
                              decoration: _inputDecoration(
                                'WhatsApp Message Template',
                                hint: 'Use {{company_name}} to auto-insert the tenant name',
                              ),
                            ),
                            const SizedBox(height: 14),
                            FilledButton.icon(
                              onPressed: _savingRule ? null : _saveRule,
                              icon: const Icon(Icons.save_rounded, size: 18),
                              label: Text(_savingRule ? 'Saving...' : 'Save Missed-Call Rule'),
                              style: FilledButton.styleFrom(
                                backgroundColor: const Color(0xFF2563EB),
                                padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 18),
                      _card(
                        title: 'Active Rules (${_rules.length})',
                        child: _rules.isEmpty
                            ? const Text(
                                'No missed-call auto-reply rules configured yet.',
                                style: TextStyle(color: CorporateTheme.slate500),
                              )
                            : Column(
                                children: _rules.asMap().entries.map((entry) {
                                  final i = entry.key;
                                  final r = entry.value;
                                  final enabled = r['enabled'] != false;
                                  return Column(
                                    children: [
                                      if (i > 0) const Divider(height: 16, color: Color(0xFFF1F5F9)),
                                      ListTile(
                                        contentPadding: EdgeInsets.zero,
                                        leading: Container(
                                          width: 38,
                                          height: 38,
                                          decoration: BoxDecoration(
                                            color: const Color(0xFFDCFCE7),
                                            borderRadius: BorderRadius.circular(10),
                                          ),
                                          child: const Icon(Icons.mark_chat_read_outlined,
                                              color: Color(0xFF15803D), size: 20),
                                        ),
                                        title: Text(
                                          r['tenant_code']?.toString() ?? '',
                                          style: const TextStyle(
                                              fontWeight: FontWeight.w700, color: Color(0xFF0F172A)),
                                        ),
                                        subtitle: Text(
                                          r['message_template']?.toString() ?? '',
                                          style: const TextStyle(
                                              fontSize: 12.5, color: CorporateTheme.slate500),
                                        ),
                                        trailing: _badge(
                                          enabled ? 'Enabled' : 'Paused',
                                          enabled ? const Color(0xFFDCFCE7) : const Color(0xFFF1F5F9),
                                          enabled ? const Color(0xFF15803D) : CorporateTheme.slate500,
                                        ),
                                      ),
                                    ],
                                  );
                                }).toList(),
                              ),
                      ),
                    ],
                  ),

                  // TAB 2: Auto-Invoice (Malaysia SST 8%)
                  ListView(
                    padding: const EdgeInsets.all(20),
                    children: [
                      _card(
                        title: 'Generate Monthly SST Invoice',
                        subtitle: 'Calculates seat count from live extensions and prepares an LHDN MyInvois-ready draft.',
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            TextField(
                              controller: _tenantCtrl,
                              decoration: _inputDecoration('Tenant Code', hint: 'e.g. TSK-PBX'),
                            ),
                            const SizedBox(height: 14),
                            FilledButton.icon(
                              onPressed: _generatingInv ? null : _runAutoInvoice,
                              icon: const Icon(Icons.calculate_outlined, size: 18),
                              label: Text(_generatingInv
                                  ? 'Generating...'
                                  : 'Generate Monthly SST Invoice (8%)'),
                              style: FilledButton.styleFrom(
                                backgroundColor: const Color(0xFF2563EB),
                                padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (_lastInvoice != null) ...[
                        const SizedBox(height: 18),
                        _card(
                          title: '${_lastInvoice!['invoice_no']}',
                          subtitle: '${_lastInvoice!['company_name']} (${_lastInvoice!['tenant_code']})',
                          child: Column(
                            children: [
                              _invoiceRow('Provisioned Seats',
                                  '${_lastInvoice!['seats']} × RM ${_lastInvoice!['unit_price_myr']}'),
                              const Divider(height: 20, color: Color(0xFFF1F5F9)),
                              _invoiceRow('Subtotal', 'RM ${_lastInvoice!['subtotal_myr']}'),
                              const SizedBox(height: 8),
                              _invoiceRow('SST (${_lastInvoice!['sst_rate_pct']}%)',
                                  'RM ${_lastInvoice!['tax_myr']}'),
                              const Divider(height: 20, color: Color(0xFFE2E8F0)),
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  const Text('Total Due',
                                      style: TextStyle(
                                          fontSize: 15,
                                          fontWeight: FontWeight.w800,
                                          color: Color(0xFF0F172A))),
                                  Text(
                                    'RM ${_lastInvoice!['total_myr']}',
                                    style: const TextStyle(
                                      fontSize: 18,
                                      fontWeight: FontWeight.w800,
                                      color: Color(0xFF2563EB),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),

                  // TAB 3: AI Call Summaries
                  ListView(
                    padding: const EdgeInsets.all(20),
                    children: [
                      _card(
                        title: 'AI Call Summaries (${_summaries.length})',
                        subtitle: 'Recent transcribed calls, sentiment tags, and follow-up items.',
                        child: _summaries.isEmpty
                            ? const Text(
                                'No AI call summaries recorded yet.',
                                style: TextStyle(color: CorporateTheme.slate500),
                              )
                            : Column(
                                children: _summaries.asMap().entries.map((entry) {
                                  final i = entry.key;
                                  final s = entry.value;
                                  final sentiment = s['sentiment']?.toString() ?? 'Neutral';
                                  final isPos = sentiment.toLowerCase() == 'positive';
                                  return Column(
                                    children: [
                                      if (i > 0) const Divider(height: 16, color: Color(0xFFF1F5F9)),
                                      ListTile(
                                        contentPadding: EdgeInsets.zero,
                                        leading: Container(
                                          width: 38,
                                          height: 38,
                                          decoration: BoxDecoration(
                                            color: const Color(0xFFDBEAFE),
                                            borderRadius: BorderRadius.circular(10),
                                          ),
                                          child: const Icon(Icons.record_voice_over_outlined,
                                              color: Color(0xFF2563EB), size: 20),
                                        ),
                                        title: Row(
                                          children: [
                                            Text(
                                              s['caller_number']?.toString() ?? '-',
                                              style: const TextStyle(
                                                  fontWeight: FontWeight.w700,
                                                  color: Color(0xFF0F172A)),
                                            ),
                                            const SizedBox(width: 8),
                                            _badge(
                                              sentiment,
                                              isPos
                                                  ? const Color(0xFFDCFCE7)
                                                  : const Color(0xFFF1F5F9),
                                              isPos
                                                  ? const Color(0xFF15803D)
                                                  : CorporateTheme.slate500,
                                            ),
                                          ],
                                        ),
                                        subtitle: Padding(
                                          padding: const EdgeInsets.only(top: 4),
                                          child: Text(
                                            s['summary_text']?.toString() ?? '',
                                            style: const TextStyle(
                                                fontSize: 12.5, color: CorporateTheme.slate500),
                                          ),
                                        ),
                                        trailing: Text(
                                          '${s['duration_sec'] ?? 0}s',
                                          style: const TextStyle(
                                              fontWeight: FontWeight.w700,
                                              color: CorporateTheme.slate500),
                                        ),
                                      ),
                                    ],
                                  );
                                }).toList(),
                              ),
                      ),
                    ],
                  ),
                ],
              ),
      ),
    );
  }

  Widget _invoiceRow(String label, String value) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label, style: const TextStyle(color: CorporateTheme.slate500, fontSize: 13.5)),
        Text(value,
            style: const TextStyle(
                color: Color(0xFF0F172A), fontWeight: FontWeight.w700, fontSize: 13.5)),
      ],
    );
  }
}
