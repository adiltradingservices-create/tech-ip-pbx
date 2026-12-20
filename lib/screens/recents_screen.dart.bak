import 'package:flutter/material.dart';
import 'package:sip_ua/sip_ua.dart';
import '../services/pbx_api_service.dart';
import '../services/sip_webrtc_service.dart';
import '../theme/corporate_theme.dart';

class RecentsScreen extends StatefulWidget {
  final SipWebRtcService sipService;
  final PbxApiService? api;
  final String? myExtension;
  final String? domain;
  final VoidCallback onCallStarted;

  const RecentsScreen({
    super.key,
    required this.sipService,
    this.api,
    this.myExtension,
    this.domain,
    required this.onCallStarted,
  });

  @override
  State<RecentsScreen> createState() => _RecentsScreenState();
}

class _RecentsScreenState extends State<RecentsScreen> {
  bool _missedOnly = false;
  bool _syncing = false;
  List<CallLogEntry> _remoteLogs = [];

  @override
  void initState() {
    super.initState();
    _syncServerCdrs();
  }

  Future<void> _syncServerCdrs() async {
    final api = widget.api;
    if (api == null || _syncing) return;
    if (mounted) setState(() => _syncing = true);
    try {
      final raw = await api.fetchCallRecordings(domain: widget.domain);
      final myExt = (widget.myExtension ?? '').trim();
      final parsed = <CallLogEntry>[];

      for (final item in raw) {
        if (item is! Map) continue;
        final m = Map<String, dynamic>.from(item);
        final caller = (m['caller_id_number'] ??
                m['caller'] ??
                m['src'] ??
                m['from'] ??
                '')
            .toString()
            .trim();
        final dest = (m['destination_number'] ??
                m['callee'] ??
                m['dst'] ??
                m['to'] ??
                '')
            .toString()
            .trim();
        final rawDir = (m['direction'] ?? '').toString().toLowerCase();

        // Filter to calls involving this extension when myExtension is set
        if (myExt.isNotEmpty &&
            caller != myExt &&
            dest != myExt &&
            !caller.endsWith(myExt) &&
            !dest.endsWith(myExt)) {
          continue;
        }

        final isInbound = rawDir == 'inbound' ||
            (myExt.isNotEmpty && dest == myExt && caller != myExt);
        final peer = isInbound
            ? (caller.isNotEmpty ? caller : dest)
            : (dest.isNotEmpty ? dest : caller);
        if (peer.isEmpty) continue;

        final dur = int.tryParse(
                (m['billsec'] ?? m['duration'] ?? m['duration_seconds'] ?? '0')
                    .toString()) ??
            0;
        final statusStr =
            (m['disposition'] ?? m['hangup_cause'] ?? m['status'] ?? '')
                .toString()
                .toLowerCase();
        final isMissed = dur <= 0 &&
            (statusStr.contains('miss') ||
                statusStr.contains('no_answer') ||
                statusStr.contains('cancel') ||
                statusStr.contains('busy') ||
                isInbound);

        final tsRaw =
            (m['start_stamp'] ?? m['created_at'] ?? m['timestamp'] ?? '')
                .toString();
        final startedAt = DateTime.tryParse(tsRaw) ?? DateTime.now();

        parsed.add(
          CallLogEntry(
            id: (m['uuid'] ?? m['id'] ?? '${peer}_${startedAt.millisecondsSinceEpoch}')
                .toString(),
            peer: peer,
            direction: isInbound ? 'inbound' : 'outbound',
            disposition: isMissed ? 'missed' : (dur > 0 ? 'answered' : 'ended'),
            startedAt: startedAt,
            durationSeconds: dur < 0 ? 0 : dur,
          ),
        );
      }

      if (mounted) {
        setState(() => _remoteLogs = parsed);
      }
    } catch (_) {
    } finally {
      if (mounted) setState(() => _syncing = false);
    }
  }

  List<CallLogEntry> _mergedLogs(List<CallLogEntry> localLogs) {
    final combined = <CallLogEntry>[...localLogs];
    for (final remote in _remoteLogs) {
      final alreadyExists = combined.any((local) =>
          local.peer == remote.peer &&
          local.direction == remote.direction &&
          (local.startedAt.difference(remote.startedAt).inSeconds).abs() < 30);
      if (!alreadyExists) {
        combined.add(remote);
      }
    }
    combined.sort((a, b) => b.startedAt.compareTo(a.startedAt));
    return combined;
  }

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
        final allLogs = _mergedLogs(sip.callHistory);
        final logs = _missedOnly
            ? allLogs.where((c) => c.disposition == 'missed').toList()
            : allLogs;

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
                      IconButton(
                        tooltip: 'Sync Recent Calls',
                        onPressed: _syncing ? null : _syncServerCdrs,
                        icon: _syncing
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Icon(Icons.sync_rounded, size: 19),
                      ),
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
                  child: RefreshIndicator(
                    onRefresh: _syncServerCdrs,
                    child: logs.isEmpty
                        ? ListView(
                            children: [
                              const SizedBox(height: 80),
                              Center(
                                child: Text(
                                  _syncing
                                      ? 'Syncing call history...'
                                      : (_missedOnly
                                          ? 'No missed calls recorded'
                                          : 'No recent calls yet'),
                                  style: const TextStyle(
                                    color: CorporateTheme.slate500,
                                    fontSize: 15,
                                  ),
                                ),
                              ),
                            ],
                          )
                        : ListView.separated(
                            padding: EdgeInsets.fromLTRB(pad, 4, pad, pad + 24),
                            itemCount: logs.length,
                            separatorBuilder: (_, _) =>
                                const SizedBox(height: 8),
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
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}