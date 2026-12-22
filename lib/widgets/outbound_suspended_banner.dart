import 'package:flutter/material.dart';

class OutboundSuspendedBanner extends StatelessWidget {
  const OutboundSuspendedBanner({
    super.key,
    required this.isSuspended,
    this.balanceMyr,
    this.thresholdMyr,
    this.onTopUp,
  });

  final bool isSuspended;
  final double? balanceMyr;
  final double? thresholdMyr;
  final VoidCallback? onTopUp;

  @override
  Widget build(BuildContext context) {
    if (!isSuspended) return const SizedBox.shrink();

    final balanceText = balanceMyr != null
        ? 'Current balance: RM ${balanceMyr!.toStringAsFixed(2)}.'
        : 'Your wallet balance has reached RM 0.00.';

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: const Color(0xFFFEF2F2),
        border: Border.all(color: const Color(0xFFFCA5A5)),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          const Icon(
            Icons.phone_disabled_rounded,
            color: Color(0xFFDC2626),
            size: 22,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'Outbound calling is suspended',
                  style: TextStyle(
                    color: Color(0xFF991B1B),
                    fontWeight: FontWeight.w600,
                    fontSize: 14,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '$balanceText Top up your wallet to resume outbound calls automatically.',
                  style: const TextStyle(
                    color: Color(0xFFB91C1C),
                    fontSize: 13,
                  ),
                ),
              ],
            ),
          ),
          if (onTopUp != null) ...[
            const SizedBox(width: 12),
            FilledButton.icon(
              onPressed: onTopUp,
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFFDC2626),
                foregroundColor: Colors.white,
              ),
              icon: const Icon(Icons.account_balance_wallet_outlined, size: 18),
              label: const Text('Top Up'),
            ),
          ],
        ],
      ),
    );
  }
}
