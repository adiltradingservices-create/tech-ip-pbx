import 'package:flutter/material.dart';
import 'package:sip_ua/sip_ua.dart';
import '../core/theme/hd_theme_tokens.dart';
import '../services/pbx_api_service.dart';
import '../services/sip_webrtc_service.dart';

class RecentsScreen extends StatefulWidget {
  final SipWebRtcService sipService;
  final PbxApiService? api;
  final String? myExtension;
  final String? domain;
  final VoidCallback onCallStarted;
  final void Function(String phone)? onWhatsAppReply;

  const RecentsScreen({
    super.key,
    required this.sipService,
    this.api,
    this.myExtension,
    this.domain,
    required this.onCallStarted,
    this.onWhatsAppReply,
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
            id: (m['uuid'] ??
                    m['id'] ??
                    '${peer}_${startedAt.millisecondsSinceEpoch}')
                .toString(),
            peer: peer,
            direction: isInbound ? 'inbound' : 'outbound',
            disposition: isMissed ? 'missed' : (dur > 0 ? 'answered' : 'ended'),
            startedAt: startedAt,
            durationSeconds: dur < 0 ? 0 : dur,
          ),
        );
      }

      if (mounted) setState(() => _remoteLogs = parsed);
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
      if (!alreadyExists) combined.add(remote);
    }
    combined.sort((a, b) => b.startedAt.compareTo(a.startedAt));
    return combined;
  }

  String _formatDuration(int totalSeconds) {
    if (totalSeconds <= 0) return '';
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
    if (isToday) return '$hh:$mm';
    return '${dt.day.toString().padLeft(2, '0')}/${dt.month.toString().padLeft(2, '0')} $hh:$mm';
  }

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    final textPrimary = HdThemeTokens.textPrimary(context);
    final textSecondary = HdThemeTokens.textSecondary(context);
    final hairline = HdThemeTokens.hairlineBorder(context);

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
                // Clean WhatsApp-style filter pill row
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 10, 6),
                  child: Row(
                    children: [
                      _pillFilter(
                        context: context,
                        label: 'All',
                        selected: !_missedOnly,
                        accent: accent,
                        onTap: () => setState(() => _missedOnly = false),
                      ),
                      const SizedBox(width: 8),
                      _pillFilter(
                        context: context,
                        label: 'Missed',
                        selected: _missedOnly,
                        accent: HdThemeTokens.crimsonAlert,
                        onTap: () => setState(() => _missedOnly = true),
                      ),
                      const Spacer(),
                      IconButton(
                        tooltip: 'Sync Calls',
                        onPressed: _syncing ? null : _syncServerCdrs,
                        icon: _syncing
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            : Icon(Icons.sync_rounded,
                                size: 20, color: textSecondary),
                      ),
                      if (sip.callHistory.isNotEmpty)
                        IconButton(
                          tooltip: 'Clear Local History',
                          onPressed: sip.clearCallHistory,
                          icon: Icon(Icons.delete_outline_rounded,
                              size: 20, color: textSecondary),
                        ),
                    ],
                  ),
                ),
                Divider(height: 1, color: hairline),
                Expanded(
                  child: RefreshIndicator(
                    onRefresh: _syncServerCdrs,
                    child: logs.isEmpty
                        ? ListView(
                            children: [
                              const SizedBox(height: 90),
                              Icon(Icons.call_outlined,
                                  size: 44,
                                  color: textSecondary.withValues(alpha: 0.45)),
                              const SizedBox(height: 12),
                              Center(
                                child: Text(
                                  _syncing
                                      ? 'Syncing call history...'
                                      : (_missedOnly
                                          ? 'No missed calls'
                                          : 'No recent calls yet'),
                                  style: TextStyle(
                                    color: textSecondary,
                                    fontSize: 15,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ),
                            ],
                          )
                        : ListView.separated(
                            padding: const EdgeInsets.only(bottom: 92),
                            itemCount: logs.length,
                            separatorBuilder: (_, _) => Divider(
                              height: 1,
                              indent: 72,
                              color: hairline,
                            ),
                            itemBuilder: (context, index) {
                              final item = logs[index];
                              final isMissed = item.disposition == 'missed';
                              final isInbound = item.direction == 'inbound';
                              final dur = _formatDuration(item.durationSeconds);
                              final initial = item.peer.trim().isNotEmpty
                                  ? item.peer.trim()[0].toUpperCase()
                                  : '#';

                              return ListTile(
                                contentPadding: const EdgeInsets.symmetric(
                                    horizontal: 16, vertical: 4),
                                onTap: isRegistered && sip.activeCall == null
                                    ? () {
                                        sip.dial(item.peer);
                                        widget.onCallStarted();
                                      }
                                    : null,
                                leading: CircleAvatar(
                                  radius: 22,
                                  backgroundColor: isMissed
                                      ? HdThemeTokens.crimsonAlert
                                          .withValues(alpha: 0.14)
                                      : accent.withValues(alpha: 0.14),
                                  child: Text(
                                    initial,
                                    style: TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 15,
                                      color: isMissed
                                          ? HdThemeTokens.crimsonAlert
                                          : accent,
                                    ),
                                  ),
                                ),
                                title: Text(
                                  item.peer,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 15.5,
                                    fontWeight: FontWeight.w600,
                                    color: isMissed
                                        ? HdThemeTokens.crimsonAlert
                                        : textPrimary,
                                  ),
                                ),
                                subtitle: Row(
                                  children: [
                                    Icon(
                                      isInbound
                                          ? (isMissed
                                              ? Icons.call_missed_rounded
                                              : Icons.call_received_rounded)
                                          : Icons.call_made_rounded,
                                      size: 15,
                                      color: isMissed
                                          ? HdThemeTokens.crimsonAlert
                                          : HdThemeTokens.emeraldLive,
                                    ),
                                    const SizedBox(width: 5),
                                    Text(
                                      '${_formatTimestamp(item.startedAt)}${dur.isNotEmpty ? ' • $dur' : ''}',
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        color: textSecondary,
                                      ),
                                    ),
                                  ],
                                ),
                                trailing: IconButton(
                                  tooltip: 'Call ${item.peer}',
                                  icon: Icon(
                                    Icons.call_outlined,
                                    color: isRegistered
                                        ? HdThemeTokens.emeraldLive
                                        : textSecondary.withValues(alpha: 0.4),
                                    size: 22,
                                  ),
                                  onPressed:
                                      isRegistered && sip.activeCall == null
                                          ? () {
                                              sip.dial(item.peer);
                                              widget.onCallStarted();
                                            }
                                          : null,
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

  Widget _pillFilter({
    required BuildContext context,
    required String label,
    required bool selected,
    required Color accent,
    required VoidCallback onTap,
  }) {
    final bg = selected
        ? accent.withValues(alpha: 0.16)
        : HdThemeTokens.subtleBg(context);
    final fg = selected ? accent : HdThemeTokens.textSecondary(context);

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            color: fg,
          ),
        ),
      ),
    );
  }
}