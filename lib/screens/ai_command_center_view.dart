import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/pbx_api_service.dart';

class AiCommandCenterView extends StatefulWidget {
  final PbxApiService api;
  const AiCommandCenterView({super.key, required this.api});

  @override
  State<AiCommandCenterView> createState() => _AiCommandCenterViewState();
}

class _AiCommandCenterViewState extends State<AiCommandCenterView>
    with SingleTickerProviderStateMixin {
  late TabController _tabs;
  bool _loading = true;
  bool _running = false;
  bool _savingIntegrations = false;
  String? _error;

  Map<String, dynamic> _status = {};
  Map<String, dynamic> _cycle = {};
  Map<String, dynamic> _integrationStatus = {};
  Map<String, dynamic>? _lastQuoteResult;

  final _companyCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _seatsCtrl = TextEditingController(text: '10');

  final Map<String, TextEditingController> _intCtrls = {
    'GEMINI_API_KEY': TextEditingController(),
    'GEMINI_MODEL': TextEditingController(),
    'WHATSAPP_TOKEN': TextEditingController(),
    'WHATSAPP_PHONE_NUMBER_ID': TextEditingController(),
    'WHATSAPP_BUSINESS_ACCOUNT_ID': TextEditingController(),
    'META_VERIFY_TOKEN': TextEditingController(),
    'SMTP_HOST': TextEditingController(),
    'SMTP_PORT': TextEditingController(),
    'SMTP_USER': TextEditingController(),
    'SMTP_PASS': TextEditingController(),
    'SMTP_FROM': TextEditingController(),
    'TOYYIB_SECRET_KEY': TextEditingController(),
    'TOYYIB_CATEGORY_CODE': TextEditingController(),
    'STRIPE_SECRET_KEY': TextEditingController(),
    'STRIPE_WEBHOOK_SECRET': TextEditingController(),
  };

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: 5, vsync: this);
    _loadAll();
  }

  @override
  void dispose() {
    _tabs.dispose();
    _companyCtrl.dispose();
    _emailCtrl.dispose();
    _phoneCtrl.dispose();
    _seatsCtrl.dispose();
    for (final c in _intCtrls.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _loadAll() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await Future.wait([
        widget.api.getAutopilotStatus(),
        widget.api.getAutopilotIntegrations(),
      ]);
      if (!mounted) return;
      setState(() {
        _status = results[0];
        _integrationStatus = (results[1]['integrations'] as Map?)?.cast<String, dynamic>() ?? {};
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

  Future<void> _runCycle() async {
    setState(() {
      _running = true;
      _error = null;
    });
    try {
      final res = await widget.api.runAutopilotCycle();
      final st = await widget.api.getAutopilotStatus();
      if (!mounted) return;
      setState(() {
        _cycle = res;
        _status = st;
        _running = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('AI Autopilot cycle completed.')),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _running = false;
      });
    }
  }

  Future<void> _saveIntegrations() async {
    final payload = <String, dynamic>{};
    for (final entry in _intCtrls.entries) {
      final val = entry.value.text.trim();
      if (val.isNotEmpty) {
        payload[entry.key] = val;
      }
    }
    if (payload.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Enter at least one new key or value to save.')),
      );
      return;
    }

    setState(() => _savingIntegrations = true);
    try {
      final res = await widget.api.saveAutopilotIntegrations(payload);
      for (final k in payload.keys) {
        _intCtrls[k]?.clear();
      }
      await _loadAll();
      if (!mounted) return;
      setState(() => _savingIntegrations = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Saved ${res['count'] ?? payload.length} integration setting(s) live.')),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _savingIntegrations = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Error: $e')));
    }
  }

  Future<void> _generateQuote() async {
    final company = _companyCtrl.text.trim();
    if (company.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Enter a company name first.')),
      );
      return;
    }
    setState(() => _running = true);
    try {
      final res = await widget.api.autopilotLeadToQuote(
        companyName: company,
        contactEmail: _emailCtrl.text.trim().isEmpty ? null : _emailCtrl.text.trim(),
        phone: _phoneCtrl.text.trim().isEmpty ? null : _phoneCtrl.text.trim(),
        seatCount: int.tryParse(_seatsCtrl.text.trim()) ?? 10,
      );
      final st = await widget.api.getAutopilotStatus();
      if (!mounted) return;
      setState(() {
        _lastQuoteResult = res;
        _status = st;
        _running = false;
      });
      _companyCtrl.clear();
      _emailCtrl.clear();
      _phoneCtrl.clear();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('AI Quotation created & saved to PostgreSQL.')),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _running = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Error: $e')));
    }
  }

  void _copy(String text, String label) {
    Clipboard.setData(ClipboardData(text: text));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('$label copied to clipboard.')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final integrations = (_status['integrations'] as Map?) ?? {};
    final queue = (_status['queue'] as Map?) ?? {};
    final mode = (_status['mode'] ?? 'autonomous-rules').toString();
    final model = (_status['model'] ?? 'gemini-3.8-flash').toString();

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
                  const Text(
                    'AI Operations Command Center',
                    style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
                  ),
                  Text(
                    'Mode: $mode  •  Model: $model  •  Marketing → Sales → Billing → Ops',
                    style: TextStyle(fontSize: 13, color: Colors.grey.shade600),
                  ),
                ],
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  OutlinedButton.icon(
                    onPressed: _loading ? null : _loadAll,
                    icon: const Icon(Icons.refresh, size: 18),
                    label: const Text('Refresh'),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.icon(
                    onPressed: _running ? null : _runCycle,
                    icon: _running
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                          )
                        : const Icon(Icons.auto_awesome, size: 18),
                    label: const Text('Run AI Cycle'),
                  ),
                ],
              ),
            ],
          ),
        ),
        TabBar(
          controller: _tabs,
          isScrollable: true,
          tabs: const [
            Tab(icon: Icon(Icons.auto_awesome), text: 'AI Copilot'),
            Tab(icon: Icon(Icons.campaign), text: 'Marketing'),
            Tab(icon: Icon(Icons.trending_up), text: 'Sales & Leads'),
            Tab(icon: Icon(Icons.build_circle), text: 'Operations'),
            Tab(icon: Icon(Icons.settings_input_component), text: 'Integrations'),
          ],
        ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.all(12),
            child: Text('Error: $_error', style: const TextStyle(color: Colors.red)),
          ),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : TabBarView(
                  controller: _tabs,
                  children: [
                    _buildCopilotTab(integrations, queue),
                    _buildMarketingTab(),
                    _buildSalesTab(),
                    _buildOperationsTab(),
                    _buildIntegrationsTab(),
                  ],
                ),
        ),
      ],
    );
  }

  Widget _kpiCard(String title, String value, String subtitle, Color color) {
    return Container(
      width: 210,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.grey.shade200),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: TextStyle(fontSize: 12, color: Colors.grey.shade600)),
          const SizedBox(height: 6),
          Text(value, style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: color)),
          const SizedBox(height: 4),
          Text(subtitle, style: TextStyle(fontSize: 11, color: Colors.grey.shade500)),
        ],
      ),
    );
  }

  Widget _buildCopilotTab(Map integrations, Map queue) {
    final actions = (_cycle['actions'] as List?) ?? [];
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            _kpiCard('Open Quotes', '${queue['open_quotes'] ?? 0}', 'Active pipeline', Colors.indigo),
            _kpiCard('Unpaid Invoices', '${queue['unpaid_invoices'] ?? 0}', 'RM ${queue['unpaid_balance_myr'] ?? '0.00'}', Colors.orange.shade800),
            _kpiCard('Overdue', '${queue['overdue_invoices'] ?? 0}', 'Needs dunning', Colors.red.shade700),
            _kpiCard(
              'Gemini LLM',
              integrations['llm_configured'] == true ? 'ONLINE' : 'OFFLINE',
              integrations['llm_configured'] == true ? 'Live AI generation' : 'Rule-based fallback',
              integrations['llm_configured'] == true ? Colors.green.shade700 : Colors.grey,
            ),
          ],
        ),
        const SizedBox(height: 20),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Automation Channels', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  children: [
                    _chip('Gemini AI', integrations['llm_configured'] == true),
                    _chip('WhatsApp API', integrations['whatsapp_configured'] == true),
                    _chip('SMTP Email', integrations['smtp_configured'] == true),
                    _chip('Payment Gateway', integrations['payment_gateway_configured'] == true),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Latest Autonomous Cycle Log', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                const SizedBox(height: 8),
                if (actions.isEmpty)
                  const Text('Click "Run AI Cycle" to scan overdue invoices, quote follow-ups, and generate a daily marketing post.')
                else
                  ...actions.map((a) => ListTile(
                        dense: true,
                        leading: const Icon(Icons.check_circle_outline, color: Colors.blue),
                        title: Text(a.toString()),
                      )),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _chip(String label, bool active) {
    return Chip(
      avatar: Icon(
        active ? Icons.check_circle : Icons.pending_outlined,
        size: 16,
        color: active ? Colors.green : Colors.grey,
      ),
      label: Text('$label: ${active ? 'Connected' : 'Pending Key'}'),
    );
  }

  Widget _buildMarketingTab() {
    final draft = (_cycle['marketing_draft'] as Map?) ?? {};
    final caption = draft['caption']?.toString() ?? '';
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('AI Daily Marketing Draft', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
                const SizedBox(height: 6),
                Text('Channel: ${draft['channel'] ?? 'WhatsApp / LinkedIn / TikTok'}',
                    style: TextStyle(color: Colors.grey.shade600)),
                const SizedBox(height: 16),
                if (caption.isEmpty)
                  const Text('No draft generated yet. Click "Run AI Cycle" above to generate a fresh post with Gemini 3.8 Flash.')
                else ...[
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: Colors.blue.shade50,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(caption, style: const TextStyle(fontSize: 15, height: 1.4)),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      FilledButton.icon(
                        onPressed: () => _copy(caption, 'Marketing post'),
                        icon: const Icon(Icons.copy, size: 18),
                        label: const Text('Copy Caption'),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton.icon(
                        onPressed: _running ? null : _runCycle,
                        icon: const Icon(Icons.refresh, size: 18),
                        label: const Text('Regenerate'),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildSalesTab() {
    final quote = (_lastQuoteResult?['quotation'] as Map?) ?? {};
    final followUp = _lastQuoteResult?['follow_up_message']?.toString() ?? '';
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Lead → Instant AI Quotation', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    SizedBox(width: 260, child: TextField(controller: _companyCtrl, decoration: const InputDecoration(labelText: 'Company Name *', border: OutlineInputBorder()))),
                    SizedBox(width: 220, child: TextField(controller: _emailCtrl, decoration: const InputDecoration(labelText: 'Contact Email', border: OutlineInputBorder()))),
                    SizedBox(width: 180, child: TextField(controller: _phoneCtrl, decoration: const InputDecoration(labelText: 'Phone / WhatsApp', border: OutlineInputBorder()))),
                    SizedBox(width: 120, child: TextField(controller: _seatsCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'SIP Seats', border: OutlineInputBorder()))),
                  ],
                ),
                const SizedBox(height: 14),
                FilledButton.icon(
                  onPressed: _running ? null : _generateQuote,
                  icon: const Icon(Icons.auto_awesome),
                  label: const Text('Generate AI Quote'),
                ),
              ],
            ),
          ),
        ),
        if (followUp.isNotEmpty) ...[
          const SizedBox(height: 16),
          Card(
            color: Colors.green.shade50,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Created: ${quote['quote_no']}  •  Tier: ${_lastQuoteResult?['recommended_tier']}  •  Total: RM ${quote['total_myr']}',
                      style: const TextStyle(fontWeight: FontWeight.bold)),
                  const SizedBox(height: 8),
                  Text(followUp),
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    onPressed: () => _copy(followUp, 'WhatsApp follow-up'),
                    icon: const Icon(Icons.copy, size: 16),
                    label: const Text('Copy Follow-Up Message'),
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildOperationsTab() {
    final followUps = (_cycle['follow_up_quotes'] as List?) ?? [];
    final dunning = (_cycle['dunning_invoices'] as List?) ?? [];
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Dunning & Overdue Invoice Queue', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                const SizedBox(height: 8),
                if (dunning.isEmpty)
                  const Text('No overdue or due-soon invoices in the latest cycle.')
                else
                  ...dunning.map((inv) {
                    final m = inv as Map;
                    return ListTile(
                      dense: true,
                      leading: const Icon(Icons.warning_amber, color: Colors.orange),
                      title: Text('${m['invoice_no']} — ${m['company_name']}'),
                      subtitle: Text('Balance: RM ${m['balance_due_myr']}  •  Due: ${m['due_date']}'),
                    );
                  }),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Quote Follow-Up Queue (> 24h)', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                const SizedBox(height: 8),
                if (followUps.isEmpty)
                  const Text('No quotes waiting for follow-up yet.')
                else
                  ...followUps.map((q) {
                    final m = q as Map;
                    return ListTile(
                      dense: true,
                      leading: const Icon(Icons.schedule, color: Colors.indigo),
                      title: Text('${m['quote_no']} — ${m['company_name']}'),
                      subtitle: Text('RM ${m['total_myr']}  •  Valid until: ${m['valid_until']}'),
                    );
                  }),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _intField(String key, String label, {bool obscure = false}) {
    final info = (_integrationStatus[key] as Map?) ?? {};
    final configured = info['configured'] == true;
    final masked = info['masked']?.toString() ?? '';
    return SizedBox(
      width: 300,
      child: TextField(
        controller: _intCtrls[key],
        obscureText: obscure,
        decoration: InputDecoration(
          labelText: label,
          hintText: configured ? 'Configured: $masked' : 'Not set yet',
          border: const OutlineInputBorder(),
          suffixIcon: Icon(
            configured ? Icons.check_circle : Icons.radio_button_unchecked,
            color: configured ? Colors.green : Colors.grey,
            size: 18,
          ),
        ),
      ),
    );
  }

  Widget _buildIntegrationsTab() {
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('API Keys & Service Integrations', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
                    FilledButton.icon(
                      onPressed: _savingIntegrations ? null : _saveIntegrations,
                      icon: _savingIntegrations
                          ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                          : const Icon(Icons.save, size: 18),
                      label: const Text('Save Integrations'),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  'Leave a field blank to keep its existing value. Saved keys update live in PostgreSQL & Node.js memory.',
                  style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                ),
                const SizedBox(height: 18),
                const Text('Meta / WhatsApp Cloud API', style: TextStyle(fontWeight: FontWeight.w600)),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    _intField('WHATSAPP_TOKEN', 'WhatsApp Permanent Token', obscure: true),
                    _intField('WHATSAPP_PHONE_NUMBER_ID', 'Phone Number ID'),
                    _intField('WHATSAPP_BUSINESS_ACCOUNT_ID', 'Business Account ID'),
                    _intField('META_VERIFY_TOKEN', 'Webhook Verify Token', obscure: true),
                  ],
                ),
                const SizedBox(height: 18),
                const Text('SMTP Email Server', style: TextStyle(fontWeight: FontWeight.w600)),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    _intField('SMTP_HOST', 'SMTP Host (e.g. smtp.gmail.com)'),
                    _intField('SMTP_PORT', 'SMTP Port (465 / 587)'),
                    _intField('SMTP_USER', 'SMTP Username'),
                    _intField('SMTP_PASS', 'SMTP App Password', obscure: true),
                    _intField('SMTP_FROM', 'From Address'),
                  ],
                ),
                const SizedBox(height: 18),
                const Text('Payment Gateways (ToyyibPay & Stripe)', style: TextStyle(fontWeight: FontWeight.w600)),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    _intField('TOYYIB_SECRET_KEY', 'ToyyibPay Secret Key', obscure: true),
                    _intField('TOYYIB_CATEGORY_CODE', 'ToyyibPay Category Code'),
                    _intField('STRIPE_SECRET_KEY', 'Stripe Secret Key', obscure: true),
                    _intField('STRIPE_WEBHOOK_SECRET', 'Stripe Webhook Secret', obscure: true),
                  ],
                ),
                const SizedBox(height: 18),
                const Text('Gemini AI', style: TextStyle(fontWeight: FontWeight.w600)),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    _intField('GEMINI_API_KEY', 'Gemini API Key', obscure: true),
                    _intField('GEMINI_MODEL', 'Gemini Model (gemini-3.8-flash)'),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}