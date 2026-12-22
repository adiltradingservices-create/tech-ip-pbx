import 'package:flutter/material.dart';
import '../services/pbx_api_service.dart';
import 'outbound_suspended_banner.dart';

class WalletBalanceCard extends StatefulWidget {
  const WalletBalanceCard({
    super.key,
    required this.api,
    required this.tenantCode,
    this.canTopUp = true,
  });

  final PbxApiService api;
  final String tenantCode;
  final bool canTopUp;

  @override
  State<WalletBalanceCard> createState() => _WalletBalanceCardState();
}

class _WalletBalanceCardState extends State<WalletBalanceCard> {
  bool _loading = true;
  String? _error;
  double _balance = 0;
  double _threshold = 10;
  int _blockSec = 30;
  bool _suspended = false;
  List<dynamic> _ledger = const [];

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
      final res = await widget.api.getTenantWallet(widget.tenantCode);
      final tenant = (res['tenant'] as Map?) ?? const {};
      setState(() {
        _balance = (res['balance_myr'] as num?)?.toDouble() ?? 0;
        _threshold = double.tryParse('${tenant['low_balance_threshold_myr']}') ?? 10;
        _blockSec = (tenant['billing_block_seconds'] as num?)?.toInt() ?? 30;
        _suspended = tenant['outbound_suspended'] == true;
        _ledger = (res['ledger'] as List?) ?? const [];
        _loading = false;
      });
    } catch (e) {
      setState(() {
        _error = '$e';
        _loading = false;
      });
    }
  }

  Future<void> _showTopUpDialog() async {
    final amountCtrl = TextEditingController(text: '50');
    final refCtrl = TextEditingController();
    String method = 'FPX';
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text('Top Up Wallet (${widget.tenantCode})'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Wrap(
                spacing: 8,
                children: [10, 50, 100, 200].map((v) {
                  return ActionChip(
                    label: Text('RM $v'),
                    onPressed: () => amountCtrl.text = '$v',
                  );
                }).toList(),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: method,
                decoration: const InputDecoration(
                  labelText: 'Payment Method',
                  border: OutlineInputBorder(),
                ),
                items: const [
                  DropdownMenuItem(value: 'FPX', child: Text('FPX Online Banking')),
                  DropdownMenuItem(value: 'DuitNow', child: Text('DuitNow QR / Transfer')),
                  DropdownMenuItem(value: 'BankTransfer', child: Text('Manual Bank Transfer')),
                  DropdownMenuItem(value: 'Stripe', child: Text('Stripe / Card')),
                  DropdownMenuItem(value: 'Cash', child: Text('Cash')),
                ],
                onChanged: (v) {
                  if (v != null) setDialogState(() => method = v);
                },
              ),
              const SizedBox(height: 10),
              TextField(
                controller: amountCtrl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                  labelText: 'Amount (RM)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: refCtrl,
                decoration: const InputDecoration(
                  labelText: 'Reference / Receipt ID (optional)',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Confirm Top Up'),
            ),
          ],
        ),
      ),
    );

    if (saved != true) return;
    final amount = double.tryParse(amountCtrl.text.trim()) ?? 0;
    if (amount <= 0) return;

    try {
      await widget.api.topUpTenantWallet(
        widget.tenantCode,
        amountMyr: amount,
        referenceId: refCtrl.text.trim(),
        notes: '[$method] Manual top-up via Flutter portal',
      );
      await _load();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Added RM ${amount.toStringAsFixed(2)} to ${widget.tenantCode}')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Top-up failed: $e')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isLow = _balance <= _threshold;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OutboundSuspendedBanner(
          isSuspended: _suspended,
          balanceMyr: _balance,
          thresholdMyr: _threshold,
          onTopUp: widget.canTopUp ? _showTopUpDialog : null,
        ),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Wallet Balance (${widget.tenantCode})',
                            style: Theme.of(context).textTheme.labelMedium,
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'RM ${_balance.toStringAsFixed(2)}',
                            style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                                  fontWeight: FontWeight.w700,
                                  color: isLow ? const Color(0xFFDC2626) : const Color(0xFF059669),
                                ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Billing Block: ${_blockSec}s  •  Low Alert: RM ${_threshold.toStringAsFixed(2)}',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: _load,
                      icon: const Icon(Icons.refresh),
                      tooltip: 'Refresh balance',
                    ),
                    if (widget.canTopUp)
                      FilledButton.icon(
                        onPressed: _showTopUpDialog,
                        icon: const Icon(Icons.add),
                        label: const Text('Top Up'),
                      ),
                  ],
                ),
                if (_loading)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 16),
                    child: LinearProgressIndicator(),
                  ),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(_error!, style: const TextStyle(color: Colors.red)),
                  ),
                if (!_loading && _ledger.isNotEmpty) ...[
                  const Divider(height: 24),
                  Text('Recent Wallet Activity', style: Theme.of(context).textTheme.titleSmall),
                  const SizedBox(height: 8),
                  ..._ledger.take(8).map((row) {
                    final m = row as Map;
                    final isCredit = m['entry_type'] == 'credit';
                    final amt = double.tryParse('${m['amount_myr']}') ?? 0;
                    final after = double.tryParse('${m['balance_after_myr']}') ?? 0;
                    return ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text('${m['notes'] ?? m['reference_id'] ?? m['entry_type']}'),
                      subtitle: Text('${m['created_at']}'.split('.').first),
                      trailing: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            '${isCredit ? '+' : '-'}RM ${amt.toStringAsFixed(2)}',
                            style: TextStyle(
                              fontWeight: FontWeight.w600,
                              color: isCredit ? const Color(0xFF059669) : const Color(0xFFDC2626),
                            ),
                          ),
                          Text(
                            'Bal: RM ${after.toStringAsFixed(2)}',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    );
                  }),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}
