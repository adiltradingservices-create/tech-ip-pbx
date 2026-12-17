import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../config/api_config.dart';
import '../../core/modules/pbx_module.dart';
import '../../core/theme/hd_theme_tokens.dart';

class CallRecordingModule extends PbxModule {
  @override
  String get id => 'call_recording';

  @override
  String get label => 'Recordings';

  @override
  String get subtitle => 'Encrypted Call Vault & AI Transcripts';

  @override
  IconData get icon => Icons.graphic_eq_rounded;

  @override
  PbxModuleSection get section => PbxModuleSection.workspace;

  @override
  bool isEnabled(PbxModuleContext ctx) {
    return super.isEnabled(ctx) && ctx.brand.features.enableCallRecording;
  }

  @override
  Widget buildPage(BuildContext context, PbxModuleContext ctx) {
    return _CallRecordingScreen(ctx: ctx);
  }
}

class _CallRecordingScreen extends StatefulWidget {
  final PbxModuleContext ctx;
  const _CallRecordingScreen({required this.ctx});

  @override
  State<_CallRecordingScreen> createState() => _CallRecordingScreenState();
}

class _CallRecordingScreenState extends State<_CallRecordingScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  final AudioPlayer _player = AudioPlayer();

  bool _loading = true;
  String _query = '';
  String _directionFilter = 'all';
  String? _playingId;
  bool _isPlaying = false;
  List<dynamic> _recordings = [];

  @override
  void initState() {
    super.initState();
    _player.onPlayerComplete.listen((_) {
      if (mounted) {
        setState(() {
          _isPlaying = false;
          _playingId = null;
        });
      }
    });
    _loadRecordings();
  }

  Future<void> _loadRecordings() async {
    setState(() => _loading = true);
    final remote = await widget.ctx.api.fetchCallRecordings(
      domain: widget.ctx.activeDomain,
    );
    if (!mounted) return;
    setState(() {
      _recordings = remote;
      _loading = false;
    });
  }

  Map<String, dynamic> _asMap(dynamic item) {
    if (item is Map<String, dynamic>) return item;
    if (item is Map) return Map<String, dynamic>.from(item);
    return <String, dynamic>{};
  }

  String _resolveAudioUrl(Map<String, dynamic> rec) {
    final raw = (rec['recording_url'] ??
            rec['audio_url'] ??
            rec['url'] ??
            rec['file_url'] ??
            '')
        .toString()
        .trim();
    if (raw.isEmpty) return '';
    if (raw.startsWith('http://') || raw.startsWith('https://')) return raw;
    final base = ApiConfig.baseUrl.replaceAll(RegExp(r'/(api|v1)/?$'), '');
    return raw.startsWith('/') ? '$base$raw' : '$base/$raw';
  }

  Future<void> _togglePlay(Map<String, dynamic> rec, String id) async {
    final url = _resolveAudioUrl(rec);
    if (url.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No audio file URL attached to this CDR record yet.'),
        ),
      );
      return;
    }
    try {
      if (_playingId == id && _isPlaying) {
        await _player.pause();
        if (mounted) setState(() => _isPlaying = false);
      } else {
        await _player.stop();
        await _player.play(UrlSource(url));
        if (mounted) {
          setState(() {
            _playingId = id;
            _isPlaying = true;
          });
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Playback error: $e')),
        );
      }
    }
  }

  Future<void> _copyRecordingLink(Map<String, dynamic> rec) async {
    final url = _resolveAudioUrl(rec);
    if (url.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: url));
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Recording audio URL copied to clipboard.')),
      );
    }
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _player.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final accent = widget.ctx.brand.primaryColor;
    final allMaps = _recordings.map(_asMap).toList();
    final filtered = allMaps.where((r) {
      final dir = (r['direction'] ?? 'inbound').toString().toLowerCase();
      if (_directionFilter != 'all' && !dir.contains(_directionFilter)) {
        return false;
      }
      if (_query.isEmpty) return true;
      final hay =
          '${r['caller_id_number'] ?? r['from'] ?? ''} ${r['destination_number'] ?? r['to'] ?? ''} ${r['transcript'] ?? r['summary'] ?? ''}'
              .toLowerCase();
      return hay.contains(_query);
    }).toList();

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1120),
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Container(
              padding: const EdgeInsets.all(20),
              decoration: HdThemeTokens.hdCardDecoration(context),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child:
                        Icon(Icons.graphic_eq_rounded, color: accent, size: 26),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Call Recording & AI Transcripts',
                          style: TextStyle(
                            color: HdThemeTokens.textPrimary(context),
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Voice Domain: ${widget.ctx.activeDomain} • ${_recordings.length} archived recordings',
                          style: TextStyle(
                            color: HdThemeTokens.textSecondary(context),
                            fontSize: 12.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Refresh Recordings',
                    onPressed: _loadRecordings,
                    icon: const Icon(Icons.refresh_rounded),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                for (final item in const [
                  ('all', 'All Calls'),
                  ('inbound', 'Inbound'),
                  ('outbound', 'Outbound'),
                ])
                  ChoiceChip(
                    label: Text(item.$2),
                    selected: _directionFilter == item.$1,
                    onSelected: (_) =>
                        setState(() => _directionFilter = item.$1),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _searchCtrl,
              onChanged: (v) =>
                  setState(() => _query = v.trim().toLowerCase()),
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search_rounded),
                hintText:
                    'Search by extension, caller ID, or AI transcript keyword...',
              ),
            ),
            const SizedBox(height: 16),
            if (_loading)
              const Padding(
                padding: EdgeInsets.all(32),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (filtered.isEmpty)
              Container(
                padding: const EdgeInsets.all(24),
                decoration: HdThemeTokens.hdCardDecoration(context),
                child: Text(
                  'No recordings found on ${widget.ctx.activeDomain}. Completed recorded calls from FreeSWITCH appear here automatically.',
                  style: TextStyle(color: HdThemeTokens.textSecondary(context)),
                ),
              )
            else
              for (int i = 0; i < filtered.length; i++)
                _buildRecordingCard(context, filtered[i], i, accent),
          ],
        ),
      ),
    );
  }

  Widget _buildRecordingCard(
    BuildContext context,
    Map<String, dynamic> rec,
    int index,
    Color accent,
  ) {
    final id = (rec['id'] ?? rec['uuid'] ?? 'rec_$index').toString();
    final caller =
        (rec['caller_id_number'] ?? rec['from'] ?? 'Unknown').toString();
    final callee =
        (rec['destination_number'] ?? rec['to'] ?? '').toString();
    final dir = (rec['direction'] ?? 'inbound').toString();
    final duration = (rec['duration'] ?? rec['billsec'] ?? 0).toString();
    final created =
        (rec['start_stamp'] ?? rec['created_at'] ?? '').toString();
    final transcript =
        (rec['transcript'] ?? rec['summary'] ?? '').toString();
    final playingThis = _playingId == id && _isPlaying;
    final hasAudio = _resolveAudioUrl(rec).isNotEmpty;

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: HdThemeTokens.hdCardDecoration(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              IconButton.filledTonal(
                onPressed: () => _togglePlay(rec, id),
                icon: Icon(
                  playingThis ? Icons.pause_rounded : Icons.play_arrow_rounded,
                  color: accent,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      callee.isNotEmpty ? '$caller -> $callee' : caller,
                      style: TextStyle(
                        color: HdThemeTokens.textPrimary(context),
                        fontWeight: FontWeight.w700,
                        fontSize: 14.5,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${dir.toUpperCase()} • ${duration}s${created.isNotEmpty ? ' • $created' : ''}',
                      style: TextStyle(
                        color: HdThemeTokens.textSecondary(context),
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              if (hasAudio)
                IconButton(
                  tooltip: 'Copy Audio URL',
                  onPressed: () => _copyRecordingLink(rec),
                  icon: const Icon(Icons.link_rounded, size: 20),
                ),
            ],
          ),
          if (transcript.isNotEmpty) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                'AI Summary: $transcript',
                style: TextStyle(
                  color: HdThemeTokens.textPrimary(context),
                  fontSize: 12.5,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}