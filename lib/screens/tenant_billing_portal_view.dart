import 'tenant_account_dashboard_view.dart';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/tenant_brand_config.dart';
import '../services/pbx_api_service.dart';
import '../theme/corporate_theme.dart';
import '../widgets/wallet_balance_card.dart';

class TenantBillingPortalView extends StatefulWidget {
  final PbxApiService api;
  final Map<String, dynamic> profile;
  final String activeDomain;
  final TenantBrandConfig brand;
  final int activeExtensionCount;
  final VoidCallback? onBillingUpdated;

  const TenantBillingPortalView({
    super.key,
    required this.api,
    required this.profile,
    required this.activeDomain,
    required this.brand,
    this.activeExtensionCount = 0,
    this.onBillingUpdated,
  });

  @override
  State<TenantBillingPortalView> createState() =>
      _TenantBillingPortalViewState();
}

class _TenantBillingPortalViewState extends State<TenantBillingPortalView> {
  bool _loading = true;
  bool _processing = false;
  Map<String, dynamic>? _tenantRecord;
  Map<String, dynamic>? _latestInvoice;
  double _walletBalanceMyr = 0.00;
  String _selectedTopUpMethod = 'fpx';
  double _selectedTopUpAmount = 100.0;

  String get _tenantCode =>
      (widget.profile['tenant_code'] ??
              widget.profile['code'] ??
              widget.activeDomain.split('.').first)
          .toString()
          .trim();

  @override
  void initState() {
    super.initState();
    _loadBillingState();
  }

  Future<void> _loadBillingState() async {
    setState(() => _loading = true);
    try {
      final tenants =
          await widget.api.fetchTenants().catchError((_) => <dynamic>[]);
      Map<String, dynamic>? matched;
      for (final t in tenants) {
        if (t is Map) {
          final m = Map<String, dynamic>.from(t);
          final code = (m['code'] ?? '').toString().trim();
          final domain = (m['sip_domain'] ?? '').toString().trim();
          if (code == _tenantCode || domain == widget.activeDomain) {
            matched = m;
            break;
          }
        }
      }

      Map<String, dynamic>? inv;
      if (_tenantCode.isNotEmpty) {
        try {
          final invRes = await widget.api.fetchMyInvoisDocument(_tenantCode);
          if (invRes['myinvois'] is Map) {
            inv = Map<String, dynamic>.from(invRes['myinvois'] as Map);
          }
        } catch (_) {}
      }

      double realWalletBal = 0.00;
      if (_tenantCode.isNotEmpty) {
        try {
          final wRes = await widget.api.getTenantWallet(_tenantCode);
          realWalletBal = (wRes['balance_myr'] as num?)?.toDouble() ?? 0.00;
        } catch (_) {}
      }
      final rawBal = realWalletBal;

      if (!mounted) return;
      setState(() {
        _tenantRecord = matched;
        _latestInvoice = inv;
        _walletBalanceMyr = double.tryParse(rawBal.toString()) ?? 25.00;
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _upgradeOrRenewPlan(String planTier, int defaultSeats) async {
    setState(() => _processing = true);
    try {
      final res = await widget.api.activateTenantPlan(
        tenantCode: _tenantCode,
        planTier: planTier,
        provider: _selectedTopUpMethod,
        seatCount: defaultSeats,
      );
      await _loadBillingState();
      widget.onBillingUpdated?.call();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Plan updated to ${planTier.toUpperCase()} (${_selectedTopUpMethod.toUpperCase()})',
          ),
        ),
      );
      if (res['myinvois'] is Map) {
        _showMyInvoisModal(Map<String, dynamic>.from(res['myinvois'] as Map));
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
      );
    } finally {
      if (mounted) setState(() => _processing = false);
    }
  }

  Future<void> _submitWalletTopUp() async {
    setState(() => _processing = true);
    try {
      await widget.api.topUpTenantWallet(
        _tenantCode,
        amountMyr: _selectedTopUpAmount,
        referenceId:
            '${_selectedTopUpMethod}_${DateTime.now().millisecondsSinceEpoch}',
        notes:
            'Wallet top-up via ${_selectedTopUpMethod.toUpperCase()} (Billing Portal)',
      );
      await _loadBillingState();
      widget.onBillingUpdated?.call();
      if (!mounted) return;
      setState(() => _processing = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Wallet topped up by MYR ${_selectedTopUpAmount.toStringAsFixed(2)} via ${_selectedTopUpMethod.toUpperCase()}',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _processing = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
      );
    }
  }

  void _showMyInvoisModal(Map<String, dynamic> invoice) {
    final prettyJson = const JsonEncoder.withIndent('  ').convert(invoice);
    final totals = (invoice['totals'] as Map?) ?? {};
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Row(
          children: [
            const Icon(Icons.receipt_long_rounded,
                color: CorporateTheme.brandCyan),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'LHDN MyInvois â€¢ ${invoice['invoice_number'] ?? 'Receipt'}',
                style: const TextStyle(fontSize: 16),
              ),
            ),
          ],
        ),
        content: SizedBox(
          width: 500,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Total Payable: MYR ${totals['total_payable_myr'] ?? '0.00'} (incl. 8% SST)',
                  style: const TextStyle(
                    color: Color(0xFF047857),
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFF0F172A),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: SelectableText(
                    prettyJson,
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 11.5,
                      color: Color(0xFFE2E8F0),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton.icon(
            onPressed: () {
              Clipboard.setData(ClipboardData(text: prettyJson));
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('MyInvois JSON copied.')),
              );
            },
            icon: const Icon(Icons.copy_rounded, size: 16),
            label: const Text('Copy JSON'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Done'),
          ),
        ],
      ),
    );
  }

  void _openTenantDashboard(Map<String, dynamic> tenant) {
    final code = (tenant['code'] ?? tenant['tenant_code'] ?? '').toString();
    if (code.isEmpty) return;
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => TenantAccountDashboardView(
          api: widget.api,
          tenantCode: code,
          companyName: tenant['company_name']?.toString(),
        ),
      ),
    );
  }
  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }

    final meta = (_tenantRecord?['metadata_json'] as Map?) ?? {};
    final activeTier = (meta['plan_tier'] ??
            widget.profile['plan_tier'] ??
            'growth_pro')
        .toString()
        .toUpperCase();
    final seatLimit =
        int.tryParse((_tenantRecord?['extension_count'] ?? 10).toString()) ??
            10;
    final status = (_tenantRecord?['status'] ?? 'Live').toString();

    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          WalletBalanceCard(
            api: widget.api,
            tenantCode: _tenantCode,
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Subscription Plan, Prepaid Call Wallet & e-Invoices',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    SizedBox(height: 4),
                    Text(
                      'Manage your Cloud PBX tier, SIP trunk call credits, FPX/Stripe top-ups, and LHDN MyInvois receipts.',
                      style: TextStyle(
                        fontSize: 13,
                        color: CorporateTheme.slate500,
                      ),
                    ),
                  ],
                ),
              ),
              OutlinedButton.icon(
                onPressed: _loadBillingState,
                icon: const Icon(Icons.refresh_rounded, size: 18),
                label: const Text('Refresh'),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Wrap(
            spacing: 14,
            runSpacing: 14,
            children: [
              _summaryCard(
                title: 'Active Subscription',
                value: activeTier,
                subtitle: 'Status: $status â€¢ ${widget.activeDomain}',
                color: const Color(0xFF1D4ED8),
                icon: Icons.workspace_premium_rounded,
              ),
              _summaryCard(
                title: 'Prepaid Call Wallet',
                value: 'MYR ${_walletBalanceMyr.toStringAsFixed(2)}',
                subtitle: 'PSTN & International SIP Trunk Credit',
                color: _walletBalanceMyr < 10
                    ? const Color(0xFFDC2626)
                    : const Color(0xFF059669),
                icon: Icons.account_balance_wallet_rounded,
              ),
              _summaryCard(
                title: 'Licensed Extensions',
                value: '${widget.activeExtensionCount} / $seatLimit',
                subtitle: 'Active SIP & Softphone Seats',
                color: CorporateTheme.brandCyan,
                icon: Icons.dialpad_rounded,
              ),
            ],
          ),
          const SizedBox(height: 22),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Row(
                    children: [
                      Icon(Icons.bolt_rounded, color: Color(0xFF059669)),
                      SizedBox(width: 8),
                      Text(
                        'Instant Prepaid Call Wallet Top-Up',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'Credits apply immediately to outbound local/mobile/IDD calls with automated CDR per-second billing.',
                    style: TextStyle(
                      fontSize: 12.5,
                      color: CorporateTheme.slate500,
                    ),
                  ),
                  const SizedBox(height: 14),
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: [50.0, 100.0, 250.0, 500.0].map((amt) {
                      final selected = _selectedTopUpAmount == amt;
                      return ChoiceChip(
                        label: Text('MYR ${amt.toInt()}'),
                        selected: selected,
                        onSelected: (_) =>
                            setState(() => _selectedTopUpAmount = amt),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 14),
                  Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      SizedBox(
                        width: 240,
                        child: DropdownButtonFormField<String>(
                          initialValue: _selectedTopUpMethod,
                          decoration: const InputDecoration(
                            labelText: 'Payment Method',
                            isDense: true,
                          ),
                          items: const [
                            DropdownMenuItem(
                              value: 'fpx',
                              child: Text('FPX / DuitNow Online Banking'),
                            ),
                            DropdownMenuItem(
                              value: 'stripe',
                              child: Text('Visa / Mastercard (Stripe)'),
                            ),
                          ],
                          onChanged: (v) {
                            if (v != null) {
                              setState(() => _selectedTopUpMethod = v);
                            }
                          },
                        ),
                      ),
                      FilledButton.icon(
                        onPressed: _processing ? null : _submitWalletTopUp,
                        icon: const Icon(Icons.add_card_rounded, size: 18),
                        label: Text(
                          _processing
                              ? 'Processing...'
                              : 'Top Up MYR ${_selectedTopUpAmount.toStringAsFixed(2)}',
                        ),
                      ),
                      if (_latestInvoice != null)
                        OutlinedButton.icon(
                          onPressed: () => _showMyInvoisModal(_latestInvoice!),
                          icon: const Icon(Icons.receipt_long_rounded, size: 18),
                          label: const Text('Latest LHDN MyInvois'),
                        ),
                      if (_tenantCode.isNotEmpty)
                        OutlinedButton.icon(
                          onPressed: () => _openTenantDashboard({'code': _tenantCode}),
                          icon: const Icon(Icons.analytics_outlined, size: 18),
                          label: const Text('Live Telemetry'),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 22),
          const Text(
            'Commercial SaaS Plans (Upgrade or Renew Anytime)',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 14,
            runSpacing: 14,
            children: [
              _planCard(
                tierCode: 'starter',
                title: 'Starter Cloud',
                price: 'RM 99 / mo',
                seats: 5,
                features: const [
                  'Up to 5 SIP Extensions',
                  'Multi-Level IVR & Ring Groups',
                  'Mobile, Desktop & Web Softphone',
                  'Standard Call Logs & Voicemail',
                ],
                isCurrent: activeTier == 'STARTER',
              ),
              _planCard(
                tierCode: 'growth_pro',
                title: 'Growth Pro',
                price: 'RM 249 / mo',
                seats: 20,
                features: const [
                  'Up to 20 SIP Extensions',
                  'HD Video & Screen Share',
                  'Call Recording & Supervisor Wallboard',
                  'AI Receptionist & WhatsApp Omnichannel',
                ],
                isCurrent: activeTier == 'GROWTH_PRO',
              ),
              _planCard(
                tierCode: 'enterprise',
                title: 'Enterprise White-Label',
                price: 'RM 599 / mo',
                seats: 100,
                features: const [
                  'Up to 100 SIP Extensions',
                  'Custom Brand Studio & Custom Domain',
                  'Dedicated SIP Trunk & Priority Routing',
                  'Automated LHDN MyInvois & Webhook API',
                ],
                isCurrent: activeTier == 'ENTERPRISE',
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _summaryCard({
    required String title,
    required String value,
    required String subtitle,
    required Color color,
    required IconData icon,
  }) {
    return SizedBox(
      width: 280,
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(icon, color: color, size: 20),
                  const SizedBox(width: 8),
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: CorporateTheme.slate500,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                value,
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  color: color,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                subtitle,
                style: const TextStyle(
                  fontSize: 12,
                  color: CorporateTheme.slate500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _planCard({
    required String tierCode,
    required String title,
    required String price,
    required int seats,
    required List<String> features,
    required bool isCurrent,
  }) {
    return SizedBox(
      width: 290,
      child: Card(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(
            color: isCurrent
                ? const Color(0xFF1D4ED8)
                : Colors.grey.withValues(alpha: 0.2),
            width: isCurrent ? 2 : 1,
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      title,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  if (isCurrent)
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 2),
                      decoration: BoxDecoration(
                        color: const Color(0xFFDBEAFE),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: const Text(
                        'CURRENT',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF1E40AF),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                price,
                style: const TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 12),
              for (final f in features)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Row(
                    children: [
                      const Icon(Icons.check_circle_rounded,
                          size: 16, color: Color(0xFF059669)),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(f, style: const TextStyle(fontSize: 12.5)),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: _processing
                      ? null
                      : () => _upgradeOrRenewPlan(tierCode, seats),
                  child: Text(isCurrent ? 'Renew Plan' : 'Select & Activate'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
