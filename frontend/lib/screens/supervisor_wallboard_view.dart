import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/pbx_api_service.dart';
import '../theme/corporate_theme.dart';

class SupervisorWallboardView extends StatefulWidget {
  final PbxApiService api;
  final List<dynamic> extensions;
  final String? sipDomain;

  const SupervisorWallboardView({
    super.key,
    required this.api,
    this.extensions = const [],
    this.sipDomain,
  });

  @override
  State<SupervisorWallboardView> createState() => _SupervisorWallboardViewState();
}

class _SupervisorWallboardViewState extends State<SupervisorWallboardView> {
  Timer? _refreshTimer;
  bool _loading = true;
  String _selectedDisposition = 'All';
  List<JsonMap> _activeCalls = [];
  JsonMap _summary = const {
    'total_logged_calls': 0,
    'total_duration_seconds': 0,
    'avg_duration_seconds': 0,
    'inbound_count': 0,
    'outbound_count': 0,
  };
  List<JsonMap> _dispositions = [];
  List<JsonMap> _recentNotes = [];

  @override
  void initState() {
    super.initState();
    _loadWallboardData();
    _refreshTimer = Timer.periodic(const Duration(seconds: 6), (_) {
      if (mounted) _loadWallboardData(silent: true);
    });
  }

  String? _errorMessage;

  Future<void> _loadWallboardData({bool silent = false}) async {
    if (!silent && mounted) {
      setState(() {
        _loading = true;
        _errorMessage = null;
      });
    }

    try {
      final results = await Future.wait<dynamic>([
        widget.api.fetchLiveActiveCalls().timeout(const Duration(seconds: 8)),
        widget.api
            .fetchCallAnalytics(sipDomain: widget.sipDomain)
            .timeout(const Duration(seconds: 8)),
      ]);

      final callsResp = (results[0] as Map?)?.cast<String, dynamic>() ??
          <String, dynamic>{};
      final analyticsResp = (results[1] as Map?)?.cast<String, dynamic>() ??
          <String, dynamic>{};

      final activeField = callsResp['active_calls'];
      final rawCalls = (callsResp['calls'] as List<dynamic>?) ??
          (activeField is List<dynamic> ? activeField : null) ??
          (callsResp['rows'] as List<dynamic>?) ??
          const [];
      final parsedCalls = rawCalls.whereType<JsonMap>().toList();

      final summaryMap =
          (analyticsResp['summary'] as Map?)?.cast<String, dynamic>() ??
              <String, dynamic>{};
      final dispList =
          ((analyticsResp['dispositions'] as List<dynamic>?) ?? const [])
              .whereType<JsonMap>()
              .toList();
      final recentList =
          ((analyticsResp['recent_dispositions'] as List<dynamic>?) ?? const [])
              .whereType<JsonMap>()
              .toList();

      if (mounted) {
        setState(() {
          _activeCalls = parsedCalls;
          _summary = summaryMap;
          _dispositions = dispList;
          _recentNotes = recentList;
          _errorMessage = null;
        });
      }
    } catch (e) {
      if (!silent && mounted) {
        setState(() {
          _errorMessage = 'Unable to load wallboard telemetry: $e';
        });
      }
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  List<String> _availableDispositionFilters() {
    final set = <String>{'All'};
    for (final d in _dispositions) {
      final tag = d['disposition']?.toString().trim();
      if (tag != null && tag.isNotEmpty) set.add(tag);
    }
    for (final item in _recentNotes) {
      final tag = item['disposition']?.toString().trim();
      if (tag != null && tag.isNotEmpty) set.add(tag);
    }
    return set.toList();
  }

  List<JsonMap> _filteredRows() {
    if (_selectedDisposition == 'All') return _recentNotes;
    return _recentNotes
        .where((item) =>
            (item['disposition']?.toString() ?? '') == _selectedDisposition)
        .toList();
  }

  String _csvEscape(Object? val) {
    final s = (val ?? '').toString().replaceAll('"', '""');
    return '"$s"';
  }

  String _buildCsv(List<JsonMap> rows) {
    final buffer = StringBuffer();
    buffer.writeln(
      'logged_at,sip_domain,extension,peer,direction,duration_seconds,disposition,contact_name,notes',
    );
    for (final r in rows) {
      buffer.writeln([
        _csvEscape(r['logged_at']),
        _csvEscape(r['sip_domain'] ?? widget.sipDomain ?? ''),
        _csvEscape(r['extension']),
        _csvEscape(r['peer']),
        _csvEscape(r['direction']),
        _csvEscape(r['duration_seconds'] ?? 0),
        _csvEscape(r['disposition']),
        _csvEscape(r['contact_name']),
        _csvEscape(r['notes']),
      ].join(','));
    }
    return buffer.toString();
  }

  Future<void> _exportCsv() async {
    final rows = _filteredRows();
    final csv = _buildCsv(rows);
    await Clipboard.setData(ClipboardData(text: csv));
    if (!mounted) return;

    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          'CSV Exported (${rows.length} ${rows.length == 1 ? 'row' : 'rows'})',
        ),
        content: SizedBox(
          width: 520,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'CSV data has been copied to your clipboard. You can also select and copy it below:',
                style: TextStyle(fontSize: 12),
              ),
              const SizedBox(height: 10),
              Container(
                constraints: const BoxConstraints(maxHeight: 240),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: CorporateTheme.subtleFill(ctx),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: CorporateTheme.borderColor(ctx)),
                ),
                child: SingleChildScrollView(
                  child: SelectableText(
                    csv,
                    style: const TextStyle(fontFamily: 'monospace', fontSize: 11),
                  ),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton.icon(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: csv));
              if (ctx.mounted) {
                ScaffoldMessenger.of(ctx).showSnackBar(
                  const SnackBar(content: Text('CSV copied to clipboard')),
                );
              }
            },
            icon: const Icon(Icons.copy_rounded, size: 16),
            label: const Text('Copy Again'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Done'),
          ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final onlineCount = widget.extensions
        .where((e) =>
            e is Map &&
            (e['registration_status']?.toString().toLowerCase() ==
                'registered'))
        .length;
    final totalCount = widget.extensions.length;
    final totalLogged = (_summary['total_logged_calls'] as num?)?.toInt() ?? 0;
    final avgDuration =
        (_summary['avg_duration_seconds'] as num?)?.toInt() ?? 0;
    final filters = _availableDispositionFilters();
    final filteredRows = _filteredRows();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Icon(
              Icons.analytics_rounded,
              size: 19,
              color: CorporateTheme.brandCyan,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Supervisor Live Wallboard & CRM Analytics',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  color: CorporateTheme.textPrimary(context),
                ),
              ),
            ),
            FilledButton.tonalIcon(
              onPressed: _exportCsv,
              icon: const Icon(Icons.download_rounded, size: 17),
              label: const Text('Export CSV'),
            ),
            const SizedBox(width: 6),
            TextButton.icon(
              onPressed: _loadWallboardData,
              icon: const Icon(Icons.refresh_rounded, size: 17),
              label: const Text('Refresh'),
            ),
          ],
        ),
        const SizedBox(height: 10),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final tag in filters) ...[
                ChoiceChip(
                  label: Text(tag),
                  selected: _selectedDisposition == tag,
                  onSelected: (selected) {
                    if (selected) {
                      setState(() => _selectedDisposition = tag);
                    }
                  },
                ),
                const SizedBox(width: 8),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
        if (_loading)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 24),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (_errorMessage != null)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: Text(
              _errorMessage!,
              style: const TextStyle(color: Colors.redAccent, fontSize: 12.5),
            ),
          )
        else ...[
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              _WallboardKpiTile(
                label: 'Active Live Calls',
                value: '${_activeCalls.length}',
                accent: const Color(0xFF0EA5E9),
                icon: Icons.call_split_rounded,
              ),
              _WallboardKpiTile(
                label: 'Registered Extensions',
                value: '$onlineCount / $totalCount',
                accent: const Color(0xFF10B981),
                icon: Icons.phonelink_ring_rounded,
              ),
              _WallboardKpiTile(
                label: 'Logged CRM Calls',
                value: '$totalLogged',
                accent: const Color(0xFF2563EB),
                icon: Icons.assignment_turned_in_rounded,
              ),
              _WallboardKpiTile(
                label: 'Avg Call Duration',
                value: '${avgDuration}s',
                accent: const Color(0xFFF59E0B),
                icon: Icons.timelapse_rounded,
              ),
            ],
          ),
          const SizedBox(height: 16),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Live Active Channels (FreeSWITCH)',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                      color: CorporateTheme.textPrimary(context),
                    ),
                  ),
                  const Divider(height: 18),
                  if (_activeCalls.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      child: Text(
                        'No active calls on the switch right now.',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: CorporateTheme.textSecondary(context),
                        ),
                      ),
                    )
                  else
                    for (final call in _activeCalls)
                      ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        leading: const CircleAvatar(
                          radius: 16,
                          backgroundColor: Color(0xFFDBEAFE),
                          child: Icon(
                            Icons.graphic_eq_rounded,
                            size: 17,
                            color: CorporateTheme.brandBlue,
                          ),
                        ),
                        title: Text(
                          '${call['cid_num'] ?? call['caller_id_number'] ?? call['from'] ?? 'Channel'} -> ${call['dest'] ?? call['destination_number'] ?? call['to'] ?? 'PBX'}',
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        subtitle: Text(
                          '${call['callstate'] ?? call['state'] ?? 'ACTIVE'} • ${call['duration'] ?? 'live'}',
                          style: const TextStyle(fontSize: 11.5),
                        ),
                      ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'CRM Call Disposition Breakdown',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                      color: CorporateTheme.textPrimary(context),
                    ),
                  ),
                  const Divider(height: 18),
                  if (_dispositions.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: Text(
                        'No call dispositions logged yet. Complete a call and save notes to populate analytics.',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: CorporateTheme.textSecondary(context),
                        ),
                      ),
                    )
                  else
                    for (final d in _dispositions) ...[
                      Builder(
                        builder: (context) {
                          final tag =
                              d['disposition']?.toString() ?? 'General';
                          final count = (d['count'] as num?)?.toInt() ?? 0;
                          final ratio = totalLogged > 0
                              ? (count / totalLogged).clamp(0.0, 1.0)
                              : 0.0;
                          final isDimmed = _selectedDisposition != 'All' &&
                              _selectedDisposition != tag;
                          return Opacity(
                            opacity: isDimmed ? 0.45 : 1.0,
                            child: Padding(
                              padding: const EdgeInsets.only(bottom: 10),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceBetween,
                                    children: [
                                      Text(
                                        tag,
                                        style: const TextStyle(
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      Text(
                                        '$count',
                                        style: const TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 5),
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(8),
                                    child: LinearProgressIndicator(
                                      value: ratio,
                                      minHeight: 7,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    ],
                  const Divider(height: 18),
                  Text(
                    _selectedDisposition == 'All'
                        ? 'Recent Agent Call Notes'
                        : 'Call Notes — $_selectedDisposition',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      color: CorporateTheme.textPrimary(context),
                    ),
                  ),
                  const SizedBox(height: 8),
                  if (filteredRows.isEmpty)
                    Text(
                      'No call notes match "$_selectedDisposition".',
                      style: TextStyle(
                        fontSize: 12,
                        color: CorporateTheme.textSecondary(context),
                      ),
                    )
                  else
                    for (final item in filteredRows.take(10))
                      ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          '${item['contact_name'] ?? item['peer'] ?? 'Caller'} • ${item['disposition'] ?? 'Note'}',
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 12.5,
                          ),
                        ),
                        subtitle: Text(
                          (item['notes']?.toString().isNotEmpty == true)
                              ? item['notes'].toString()
                              : 'Logged (${item['duration_seconds'] ?? 0}s)',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 11.5),
                        ),
                      ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _WallboardKpiTile extends StatelessWidget {
  final String label;
  final String value;
  final Color accent;
  final IconData icon;

  const _WallboardKpiTile({
    required this.label,
    required this.value,
    required this.accent,
    required this.icon,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 210,
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, color: accent, size: 20),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      value,
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: CorporateTheme.textPrimary(context),
                      ),
                    ),
                    Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        color: CorporateTheme.textSecondary(context),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
