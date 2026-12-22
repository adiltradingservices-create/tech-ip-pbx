import 'package:flutter/material.dart';
import '../services/pbx_api_service.dart';
import '../theme/corporate_theme.dart';
import '../widgets/outbound_suspended_banner.dart';

class TenantAccountDashboardView extends StatefulWidget {
  final PbxApiService api;
  final String tenantCode;
  final String? companyName;

  const TenantAccountDashboardView({
    super.key,
    required this.api,
    required this.tenantCode,
    this.companyName,
  });

  @override
  State<TenantAccountDashboardView> createState() => _TenantAccountDashboardViewState();
}

class _TenantAccountDashboardViewState extends State<TenantAccountDashboardView> {
  Map<String, dynamic>? _data;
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
      try {
        await widget.api.syncExtensionRegistrations();
      } catch (_) {}
      final res = await widget.api.getTenantTelemetry(widget.tenantCode);
      if (!mounted) return;
      setState(() {
        _data = res;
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

  Widget _kpiCard(String label, String value, IconData icon, Color color, {String? sub}) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE2E8F0)),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF0F172A).withValues(alpha: 0.03),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: color, size: 22),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  value,
                  style: const TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF0F172A),
                  ),
                ),
                Text(
                  label,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: CorporateTheme.slate500,
                  ),
                ),
                if (sub != null)
                  Text(
                    sub,
                    style: const TextStyle(fontSize: 11, color: Color(0xFF94A3B8)),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _sectionCard({required String title, required Widget child}) {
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
            child: Text(
              title,
              style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w800,
                color: Color(0xFF0F172A),
              ),
            ),
          ),
          const Divider(height: 1, color: Color(0xFFE2E8F0)),
          child,
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tenant = Map<String, dynamic>.from((_data?['tenant'] as Map?) ?? {});
    final telemetry = Map<String, dynamic>.from((_data?['telemetry'] as Map?) ?? {});
    final exts = ((_data?['extensions'] as List?) ?? [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    final dids = ((_data?['dids'] as List?) ?? [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    final invoices = ((_data?['invoices'] as List?) ?? [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();

    final title = tenant['company_name']?.toString() ?? widget.companyName ?? widget.tenantCode;
    final sipDomain = tenant['sip_domain']?.toString() ?? '-';
    final isOutboundSuspended = tenant['outbound_suspended'] == true;
    final walletBal = double.tryParse(
      (tenant['wallet_balance_myr'] ?? telemetry['wallet_balance_myr'] ?? '').toString(),
    );
    final lowThreshold = double.tryParse(
      (tenant['low_balance_threshold_myr'] ?? '').toString(),
    );
    final billingBlock = tenant['billing_block_seconds']?.toString();

    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        backgroundColor: Colors.white,
        foregroundColor: const Color(0xFF0F172A),
        elevation: 0,
        surfaceTintColor: Colors.white,
        bottom: const PreferredSize(
          preferredSize: Size.fromHeight(1),
          child: Divider(height: 1, color: Color(0xFFE2E8F0)),
        ),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: Color(0xFF0F172A)),
            ),
            Text(
              '${widget.tenantCode} • $sipDomain${billingBlock != null ? ' • ${billingBlock}s block' : ''}',
              style: const TextStyle(fontSize: 12, color: CorporateTheme.slate500),
            ),
          ],
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: OutlinedButton.icon(
              onPressed: _load,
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
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(child: Text('Error: $_error', style: const TextStyle(color: Colors.red)))
              : RefreshIndicator(
                  onRefresh: _load,
                  child: ListView(
                    padding: const EdgeInsets.all(20),
                    children: [
                      OutboundSuspendedBanner(
                        isSuspended: isOutboundSuspended,
                        balanceMyr: walletBal,
                        thresholdMyr: lowThreshold,
                      ),
                      LayoutBuilder(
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
                            children: [
                              SizedBox(
                                width: itemWidth,
                                child: _kpiCard(
                                  'Online / Total',
                                  '${telemetry['online_extensions'] ?? 0} / ${telemetry['total_extensions'] ?? exts.length}',
                                  Icons.phonelink_ring_rounded,
                                  const Color(0xFF16A34A),
                                  sub: 'Live SIP registrations',
                                ),
                              ),
                              SizedBox(
                                width: itemWidth,
                                child: _kpiCard(
                                  'Offline',
                                  '${telemetry['offline_extensions'] ?? 0}',
                                  Icons.portable_wifi_off_rounded,
                                  CorporateTheme.slate500,
                                  sub: 'Disconnected seats',
                                ),
                              ),
                              SizedBox(
                                width: itemWidth,
                                child: _kpiCard(
                                  'Active DIDs',
                                  '${telemetry['active_dids'] ?? dids.length}',
                                  Icons.dialpad_rounded,
                                  const Color(0xFF2563EB),
                                  sub: 'Assigned numbers',
                                ),
                              ),
                              SizedBox(
                                width: itemWidth,
                                child: _kpiCard(
                                  'Recent Invoices',
                                  '${invoices.length}',
                                  Icons.receipt_long_rounded,
                                  const Color(0xFFD97706),
                                  sub: 'Billing records',
                                ),
                              ),
                            ],
                          );
                        },
                      ),
                      const SizedBox(height: 18),
                      _sectionCard(
                        title: 'SIP Extensions (${exts.length})',
                        child: exts.isEmpty
                            ? const Padding(
                                padding: EdgeInsets.all(18),
                                child: Text('No extensions provisioned.', style: TextStyle(color: CorporateTheme.slate500)),
                              )
                            : Column(
                                children: exts.asMap().entries.map((entry) {
                                  final i = entry.key;
                                  final e = entry.value;
                                  final online = e['registration_status'] == 'Registered';
                                  return Column(
                                    children: [
                                      if (i > 0) const Divider(height: 1, color: Color(0xFFF1F5F9)),
                                      ListTile(
                                        contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 6),
                                        leading: Container(
                                          width: 38,
                                          height: 38,
                                          alignment: Alignment.center,
                                          decoration: BoxDecoration(
                                            color: online
                                                ? const Color(0xFFDCFCE7)
                                                : const Color(0xFFF1F5F9),
                                            borderRadius: BorderRadius.circular(10),
                                          ),
                                          child: Text(
                                            e['extension_number']?.toString() ?? '',
                                            style: TextStyle(
                                              fontWeight: FontWeight.w800,
                                              fontSize: 13,
                                              color: online
                                                  ? const Color(0xFF15803D)
                                                  : CorporateTheme.slate500,
                                            ),
                                          ),
                                        ),
                                        title: Text(
                                          '${e['extension_number']} — ${e['display_name'] ?? 'Extension'}',
                                          style: const TextStyle(fontWeight: FontWeight.w700, color: Color(0xFF0F172A)),
                                        ),
                                        subtitle: Text(
                                          '${e['sip_domain'] ?? sipDomain} • ${(e['device_type']?.toString() ?? 'SIP/WebRTC').replaceAll('FusionPBX Endpoint', 'Cloud PBX Endpoint')}',
                                          style: const TextStyle(fontSize: 12.5, color: CorporateTheme.slate500),
                                        ),
                                        trailing: Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                                          decoration: BoxDecoration(
                                            color: online
                                                ? const Color(0xFFDCFCE7)
                                                : const Color(0xFFF1F5F9),
                                            borderRadius: BorderRadius.circular(999),
                                          ),
                                          child: Text(
                                            online ? 'Registered' : 'Offline',
                                            style: TextStyle(
                                              fontSize: 12,
                                              fontWeight: FontWeight.w700,
                                              color: online
                                                  ? const Color(0xFF15803D)
                                                  : CorporateTheme.slate500,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  );
                                }).toList(),
                              ),
                      ),
                      const SizedBox(height: 18),
                      _sectionCard(
                        title: 'Assigned DIDs (${dids.length})',
                        child: dids.isEmpty
                            ? const Padding(
                                padding: EdgeInsets.all(18),
                                child: Text('No DIDs assigned yet.', style: TextStyle(color: CorporateTheme.slate500)),
                              )
                            : Column(
                                children: dids.asMap().entries.map((entry) {
                                  final i = entry.key;
                                  final d = entry.value;
                                  return Column(
                                    children: [
                                      if (i > 0) const Divider(height: 1, color: Color(0xFFF1F5F9)),
                                      ListTile(
                                        contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 4),
                                        leading: const Icon(Icons.phone_in_talk_rounded, color: Color(0xFF2563EB)),
                                        title: Text(d['did_number']?.toString() ?? '-',
                                            style: const TextStyle(fontWeight: FontWeight.w700, color: Color(0xFF0F172A))),
                                        subtitle: Text('${d['provider'] ?? 'Carrier'} → ${d['route_target'] ?? 'Default'}',
                                            style: const TextStyle(fontSize: 12.5, color: CorporateTheme.slate500)),
                                        trailing: Text('RM ${d['monthly_rate_myr'] ?? '0'}/mo',
                                            style: const TextStyle(fontWeight: FontWeight.w700, color: Color(0xFF0F172A))),
                                      ),
                                    ],
                                  );
                                }).toList(),
                              ),
                      ),
                      const SizedBox(height: 18),
                      _sectionCard(
                        title: 'Recent Invoices (${invoices.length})',
                        child: invoices.isEmpty
                            ? const Padding(
                                padding: EdgeInsets.all(18),
                                child: Text('No invoices recorded yet.', style: TextStyle(color: CorporateTheme.slate500)),
                              )
                            : Column(
                                children: invoices.asMap().entries.map((entry) {
                                  final i = entry.key;
                                  final inv = entry.value;
                                  return Column(
                                    children: [
                                      if (i > 0) const Divider(height: 1, color: Color(0xFFF1F5F9)),
                                      ListTile(
                                        contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 4),
                                        leading: const Icon(Icons.description_outlined, color: Color(0xFFD97706)),
                                        title: Text(inv['invoice_no']?.toString() ?? 'Invoice #${inv['id']}',
                                            style: const TextStyle(fontWeight: FontWeight.w700, color: Color(0xFF0F172A))),
                                        subtitle: Text('Status: ${inv['status'] ?? '-'} • Due: ${inv['due_date'] ?? '-'}',
                                            style: const TextStyle(fontSize: 12.5, color: CorporateTheme.slate500)),
                                        trailing: Text('RM ${inv['total_myr'] ?? '0.00'}',
                                            style: const TextStyle(fontWeight: FontWeight.w800, color: Color(0xFF0F172A))),
                                      ),
                                    ],
                                  );
                                }).toList(),
                              ),
                      ),
                    ],
                  ),
                ),
    );
  }
}