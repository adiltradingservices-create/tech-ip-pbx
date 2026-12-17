import 'package:flutter/material.dart';
import 'package:sip_ua/sip_ua.dart';
import '../services/sip_webrtc_service.dart';
import '../theme/corporate_theme.dart';

class RecentsScreen extends StatefulWidget {
  final SipWebRtcService sipService;
  final VoidCallback onCallStarted;

  const RecentsScreen({
    super.key,
    required this.sipService,
    required this.onCallStarted,
  });

  @override
  State<RecentsScreen> createState() => _RecentsScreenState();
}

class _RecentsScreenState extends State<RecentsScreen> {
  bool _missedOnly = false;

  String _formatDuration(int totalSeconds) {
    if (totalSeconds <= 0) return '0s';
    final m = totalSeconds ~/ 60;
    final s = totalSeconds % 60;
    return m > 0 ? '${m}m ${s}s' : '${s}s';
  }

  String _formatTimestamp(DateTime dt) {
    final now = DateTime.now();
    final isToday =
        dt.year == now.year && dt.month == now.month && dt.day == now.day;
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    if (isToday) return 'Today $hh:$mm';
    return '${dt.day.toString().padLeft(2, '0')}/${dt.month.toString().padLeft(2, '0')} $hh:$mm';
  }

  @override
  Widget build(BuildContext context) {
    final pad = CorporateTheme.pagePadding(context);

    return AnimatedBuilder(
      animation: widget.sipService,
      builder: (context, _) {
        final sip = widget.sipService;
        final isRegistered =
            sip.registrationState == RegistrationStateEnum.REGISTERED;
        final logs = _missedOnly
            ? sip.callHistory
                .where((c) => c.disposition == 'missed')
                .toList()
            : sip.callHistory;

        return Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: Column(
              children: [
                Padding(
                  padding: EdgeInsets.fromLTRB(pad, pad, pad, 8),
                  child: Row(
                    children: [
                      FilterChip(
                        label: const Text('All Calls'),
                        selected: !_missedOnly,
                        onSelected: (_) => setState(() => _missedOnly = false),
                      ),
                      const SizedBox(width: 8),
                      FilterChip(
                        label: const Text('Missed'),
                        selected: _missedOnly,
                        onSelected: (_) => setState(() => _missedOnly = true),
                      ),
                      const Spacer(),
                      if (sip.callHistory.isNotEmpty)
                        TextButton.icon(
                          onPressed: sip.clearCallHistory,
                          icon: const Icon(Icons.delete_outline, size: 18),
                          label: const Text('Clear'),
                        ),
                    ],
                  ),
                ),
                Expanded(
                  child: logs.isEmpty
                      ? Center(
                          child: Text(
                            _missedOnly
                                ? 'No missed calls recorded'
                                : 'No recent calls yet',
                            style: const TextStyle(
                              color: CorporateTheme.slate500,
                              fontSize: 15,
                            ),
                          ),
                        )
                      : ListView.separated(
                          padding: EdgeInsets.fromLTRB(pad, 4, pad, pad + 24),
                          itemCount: logs.length,
                          separatorBuilder: (_, _) => const SizedBox(height: 8),
                          itemBuilder: (context, index) {
                            final item = logs[index];
                            final isMissed = item.disposition == 'missed';
                            final isInbound = item.direction == 'inbound';

                            return Card(
                              child: ListTile(
                                leading: CircleAvatar(
                                  backgroundColor: isMissed
                                      ? const Color(0xFFFEE2E2)
                                      : const Color(0xFFEFF6FF),
                                  foregroundColor: isMissed
                                      ? Colors.red.shade700
                                      : CorporateTheme.brandBlue,
                                  child: Icon(
                                    isInbound
                                        ? (isMissed
                                            ? Icons.call_missed
                                            : Icons.call_received)
                                        : Icons.call_made,
                                  ),
                                ),
                                title: Text(
                                  item.peer,
                                  style: TextStyle(
                                    fontWeight: FontWeight.w600,
                                    color: isMissed
                                        ? Colors.red.shade700
                                        : CorporateTheme.slate900,
                                  ),
                                ),
                                subtitle: Text(
                                  '${_formatTimestamp(item.startedAt)} • ${item.disposition.toUpperCase()}${item.durationSeconds > 0 ? ' (${_formatDuration(item.durationSeconds)})' : ''}',
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: CorporateTheme.slate500,
                                  ),
                                ),
                                trailing: IconButton(
                                  tooltip: 'Call ${item.peer}',
                                  icon: const Icon(Icons.call),
                                  color: isRegistered
                                      ? CorporateTheme.brandBlue
                                      : CorporateTheme.slate500,
                                  onPressed: isRegistered &&
                                          sip.activeCall == null
                                      ? () {
                                          sip.dial(item.peer);
                                          widget.onCallStarted();
                                        }
                                      : null,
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
      },
    );
  }
}