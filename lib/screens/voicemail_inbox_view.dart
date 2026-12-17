import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import '../services/pbx_api_service.dart';
import '../services/sip_webrtc_service.dart';
import '../theme/corporate_theme.dart';

class VoicemailInboxView extends StatefulWidget {
  final PbxApiService api;
  final SipWebRtcService sipService;
  final String sipDomain;
  final String extensionNumber;
  final VoidCallback? onCallStarted;

  const VoicemailInboxView({
    super.key,
    required this.api,
    required this.sipService,
    required this.sipDomain,
    required this.extensionNumber,
    this.onCallStarted,
  });

  @override
  State<VoicemailInboxView> createState() => _VoicemailInboxViewState();
}

class _VoicemailInboxViewState extends State<VoicemailInboxView> {
  AudioPlayer? _player;
  List<JsonMap> _messages = [];
  bool _loading = true;
  String? _playingId;
  bool _isPlaying = false;

  @override
  void initState() {
    super.initState();
    _loadVoicemails();
  }

  AudioPlayer _ensurePlayer() {
    if (_player == null) {
      final p = AudioPlayer();
      p.onPlayerComplete.listen((_) {
        if (mounted) {
          setState(() {
            _isPlaying = false;
            _playingId = null;
          });
        }
      });
      _player = p;
    }
    return _player!;
  }

  Future<void> _loadVoicemails() async {
    setState(() => _loading = true);
    final items = await widget.api.fetchVoicemails(
      sipDomain: widget.sipDomain,
      extension: widget.extensionNumber,
    );
    if (mounted) {
      setState(() {
        _messages = items;
        _loading = false;
      });
    }
  }

  Future<void> _togglePlay(Map<String, dynamic> vm) async {
    final id = vm['id']?.toString() ?? vm['uuid']?.toString() ?? '';
    final url = vm['audio_url']?.toString() ?? '';

    if (url.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('No audio stream URL — dialing *97 mailbox...'),
          ),
        );
      }
      widget.sipService.dial('*97');
      widget.onCallStarted?.call();
      return;
    }

    try {
      final player = _ensurePlayer();
      if (_playingId == id && _isPlaying) {
        await player.pause();
        setState(() => _isPlaying = false);
        return;
      }

      await player.stop();
      await player.play(UrlSource(url));
      setState(() {
        _playingId = id;
        _isPlaying = true;
      });
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Audio player error: $e'),
          ),
        );
      }
    }
  }

  Future<void> _deleteMessage(String id, int index) async {
    final removed = _messages[index];
    setState(() => _messages.removeAt(index));
    final ok = await widget.api.deleteVoicemail(id);
    if (!ok && mounted) {
      setState(() => _messages.insert(index, removed));
    }
  }

  @override
  void dispose() {
    _player?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Icon(
                  Icons.voicemail_rounded,
                  size: 18,
                  color: CorporateTheme.brandCyan,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Visual Voicemail (Ext ${widget.extensionNumber})',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                      color: CorporateTheme.textPrimary(context),
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Refresh Voicemails',
                  visualDensity: VisualDensity.compact,
                  onPressed: _loadVoicemails,
                  icon: const Icon(Icons.refresh_rounded, size: 18),
                ),
                FilledButton.tonalIcon(
                  style: FilledButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                  ),
                  onPressed: () {
                    widget.sipService.dial('*97');
                    widget.onCallStarted?.call();
                  },
                  icon: const Icon(Icons.dialpad, size: 15),
                  label: const Text('*97 Box', style: TextStyle(fontSize: 12)),
                ),
              ],
            ),
            const Divider(height: 16),
            if (_loading)
              const Expanded(
                child: Center(child: CircularProgressIndicator()),
              )
            else if (_messages.isEmpty)
              Expanded(
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.mark_email_read_outlined,
                        size: 38,
                        color: CorporateTheme.textSecondary(context),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'No new voicemails in Visual Inbox',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: CorporateTheme.textPrimary(context),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Tap *97 Box above to access audio prompts',
                        style: TextStyle(
                          fontSize: 12,
                          color: CorporateTheme.textSecondary(context),
                        ),
                      ),
                    ],
                  ),
                ),
              )
            else
              Expanded(
                child: ListView.separated(
                  itemCount: _messages.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (context, idx) {
                    final vm = _messages[idx];
                    final id = vm['id']?.toString() ??
                        vm['uuid']?.toString() ??
                        '$idx';
                    final caller =
                        vm['caller_id_number']?.toString() ?? 'Unknown';
                    final callerName =
                        vm['caller_id_name']?.toString() ?? caller;
                    final duration = vm['duration_seconds']?.toString() ?? '0';
                    final createdAt = vm['created_at']?.toString() ?? 'Recent';
                    final isThisPlaying = _playingId == id && _isPlaying;

                    return Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: CorporateTheme.subtleFill(context),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: CorporateTheme.borderColor(context),
                        ),
                      ),
                      child: Row(
                        children: [
                          IconButton.filled(
                            visualDensity: VisualDensity.compact,
                            style: IconButton.styleFrom(
                              backgroundColor: CorporateTheme.brandBlue,
                            ),
                            onPressed: () => _togglePlay(vm),
                            icon: Icon(
                              isThisPlaying
                                  ? Icons.pause_rounded
                                  : Icons.play_arrow_rounded,
                              size: 20,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  callerName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 13,
                                    color: CorporateTheme.textPrimary(context),
                                  ),
                                ),
                                Text(
                                  '$caller • ${duration}s • $createdAt',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11,
                                    color:
                                        CorporateTheme.textSecondary(context),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            tooltip: 'Call Back $caller',
                            visualDensity: VisualDensity.compact,
                            onPressed: () {
                              widget.sipService.dial(caller);
                              widget.onCallStarted?.call();
                            },
                            icon: const Icon(
                              Icons.call,
                              size: 18,
                              color: Color(0xFF16A34A),
                            ),
                          ),
                          IconButton(
                            tooltip: 'Delete Voicemail',
                            visualDensity: VisualDensity.compact,
                            onPressed: () => _deleteMessage(id, idx),
                            icon: const Icon(
                              Icons.delete_outline,
                              size: 18,
                              color: CorporateTheme.slate500,
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }
}