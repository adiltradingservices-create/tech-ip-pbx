import 'package:flutter_webrtc/flutter_webrtc.dart' as rtc;
import 'package:flutter/foundation.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:ui';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:livekit_client/livekit_client.dart';
import '../models/tenant_brand_config.dart';

class LiveKitRoomController {
  VoidCallback? _remoteCloseCallback;
  void attach(VoidCallback cb) => _remoteCloseCallback = cb;
  void detach() => _remoteCloseCallback = null;
  void closeFromRemote({String? reason}) {
    _remoteCloseCallback?.call();
  }
}

class IncomingLiveKitCallScreen extends StatefulWidget {
  final String callerLabel;
  final String roomName;
  final VoidCallback onStopRingtone;
  final LiveKitRoomController? controller;
  final TenantBrandConfig brand;

  const IncomingLiveKitCallScreen({
    super.key,
    required this.callerLabel,
    required this.roomName,
    required this.onStopRingtone,
    this.controller,
    this.brand = const TenantBrandConfig(),
  });

  @override
  State<IncomingLiveKitCallScreen> createState() =>
      _IncomingLiveKitCallScreenState();
}

class _IncomingLiveKitCallScreenState extends State<IncomingLiveKitCallScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulseCtrl;
  Timer? _autoTimeout;
  bool _closed = false;

  @override
  void initState() {
    super.initState();
    widget.controller?.attach(() => _finish(false));
    _pulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    )..repeat(reverse: true);
    _autoTimeout = Timer(const Duration(seconds: 45), () {
      if (mounted) _finish(false);
    });
  }

  void _finish(bool accepted) {
    if (_closed) return;
    _closed = true;
    _autoTimeout?.cancel();
    widget.onStopRingtone();
    if (mounted) Navigator.of(context).pop(accepted);
  }

  @override
  void dispose() {
    widget.controller?.detach();
    _autoTimeout?.cancel();
    _pulseCtrl.dispose();
    widget.onStopRingtone();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cleaned = widget.callerLabel.trim().replaceAll('Ext ', '');
    final initial = cleaned.isNotEmpty ? cleaned[0].toUpperCase() : 'V';
    final accent = widget.brand.primaryColor;
return Scaffold(
      backgroundColor: const Color(0xFF0B1120),
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Color(0xFF0F172A),
              Color(0xFF0B1120),
              Color(0xFF070B14),
            ],
          ),
        ),
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
            child: Column(
              children: [
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.06),
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.12),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.verified_user_rounded,
                          size: 14, color: Color(0xFF10B981)),
                      const SizedBox(width: 7),
                      Flexible(
                        child: Text(
                          '${widget.brand.appName.toUpperCase()} • HD VIDEO',
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.9,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const Spacer(),
                AnimatedBuilder(
                  animation: _pulseCtrl,
                  builder: (_, child) {
                    final scale = 1.0 + (_pulseCtrl.value * 0.05);
                    return Transform.scale(scale: scale, child: child);
                  },
                  child: Container(
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: accent.withValues(alpha: 0.55),
                        width: 2.5,
                      ),
                    ),
                    child: CircleAvatar(
                      radius: 52,
                      backgroundColor: const Color(0xFF1E293B),
                      child: Text(
                        initial,
                        style: const TextStyle(
                          fontSize: 40,
                          fontWeight: FontWeight.w600,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                Text(
                  widget.callerLabel,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 28,
                    fontWeight: FontWeight.w600,
                    letterSpacing: -0.3,
                  ),
                ),
                const SizedBox(height: 8),
                const Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.lock_rounded, size: 13, color: Color(0xFF94A3B8)),
                    SizedBox(width: 5),
                    Text(
                      'End-to-end encrypted video call',
                      style: TextStyle(
                        color: Color(0xFF94A3B8),
                        fontSize: 13.5,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
                const Spacer(),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    _callDecisionButton(
                      icon: Icons.call_end_rounded,
                      label: 'Decline',
                      color: const Color(0xFFEA0038),
                      onTap: () => _finish(false),
                    ),
                    _callDecisionButton(
                      icon: Icons.videocam_rounded,
                      label: 'Accept',
                      color: const Color(0xFF10B981),
                      onTap: () => _finish(true),
                    ),
                  ],
                ),
                const SizedBox(height: 20),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _callDecisionButton({
    required IconData icon,
    required String label,
    required Color color,
    required VoidCallback onTap,
  }) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        InkWell(
          onTap: onTap,
          customBorder: const CircleBorder(),
          child: Container(
            width: 70,
            height: 70,
            decoration: BoxDecoration(
              color: color,
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(
                  color: color.withValues(alpha: 0.4),
                  blurRadius: 18,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: Icon(icon, color: Colors.white, size: 30),
          ),
        ),
        const SizedBox(height: 10),
        Text(
          label,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 13.5,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }
}

class _InCallChatMsg {
  final String sender;
  final String text;
  final bool isMe;
  _InCallChatMsg({required this.sender, required this.text, required this.isMe});
}

class LiveKitCallWindowManager {
  static OverlayEntry? _activeEntry;

  static bool get isCallOpen => _activeEntry != null;

  static void close() {
    _activeEntry?.remove();
    _activeEntry = null;
  }

  static void open(
    BuildContext context, {
    required String url,
    required String token,
    required String roomName,
    required String peerLabel,
    bool isOutgoingCall = false,
    LiveKitRoomController? controller,
    VoidCallback? onHangupSignal,
    required TenantBrandConfig brand,
    VoidCallback? onCallEnded,
  }) {
    close();
    final overlay = Overlay.of(context, rootOverlay: true);
    late OverlayEntry entry;
    entry = OverlayEntry(
      builder: (_) => LiveKitVideoRoomSheet(
        url: url,
        token: token,
        roomName: roomName,
        peerLabel: peerLabel,
        isOutgoingCall: isOutgoingCall,
        controller: controller,
        onHangupSignal: onHangupSignal,
        brand: brand,
        onCloseOverlay: () {
          if (_activeEntry == entry) {
            _activeEntry = null;
          }
          entry.remove();
          onCallEnded?.call();
        },
      ),
    );
    _activeEntry = entry;
    overlay.insert(entry);
  }
}

class LiveKitVideoRoomSheet extends StatefulWidget {
  final String url;
  final String token;
  final String roomName;
  final String peerLabel;
  final bool isOutgoingCall;
  final LiveKitRoomController? controller;
  final VoidCallback? onHangupSignal;
  final TenantBrandConfig brand;
  final VoidCallback? onCloseOverlay;

  const LiveKitVideoRoomSheet({
    super.key,
    required this.url,
    required this.token,
    required this.roomName,
    required this.peerLabel,
    this.isOutgoingCall = false,
    this.controller,
    this.onHangupSignal,
    this.brand = const TenantBrandConfig(),
      this.onCloseOverlay,
  });

  @override
  State<LiveKitVideoRoomSheet> createState() => _LiveKitVideoRoomSheetState();
}

class _LiveKitVideoRoomSheetState extends State<LiveKitVideoRoomSheet>
    with SingleTickerProviderStateMixin {
  Room? _room;
  EventsListener<RoomEvent>? _listener;
  AudioPlayer? _ringbackPlayer;
  Timer? _ringbackTimer;
  Timer? _noAnswerTimer;
  Timer? _callTimer;
  Timer? _hudAutoHideTimer;
  late final AnimationController _ringPulseCtrl;
  final TextEditingController _chatCtrl = TextEditingController();
  final List<_InCallChatMsg> _chatMessages = [];

  bool _connecting = true;
  bool _closing = false;
  String? _error;
  bool _micEnabled = true;
  bool _camEnabled = true;
  bool _speakerOn = true;
  bool _screenShareEnabled = false;
  bool _showMobileMoreOverlay = false;
  List<rtc.DesktopCapturerSource>? _desktopSources;
  Completer<String?>? _sourcePickerCompleter;
  bool _fitContain = false;
  bool _swapPip = false;
  bool _showParticipantsDrawer = false;
  bool _showChatDrawer = false;
  bool _hudVisible = true;
  bool _minimized = false;
  int _unreadChat = 0;
  Offset? _pipOffset;
  CameraPosition _cameraPosition = CameraPosition.front;
  ConnectionQuality _localQuality = ConnectionQuality.excellent;
  int _seconds = 0;

  @override
  void initState() {
    super.initState();
    widget.controller?.attach(() => _closeFromRemote());
    WakelockPlus.enable();
    _ringPulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1300),
    )..repeat(reverse: true);
    _connectRoom();
  }

  void _resetHudTimer() {
    _hudAutoHideTimer?.cancel();
    if (!_hudVisible && mounted) {
      setState(() => _hudVisible = true);
    }
    final hasRemote = (_room?.remoteParticipants.isNotEmpty ?? false);
    if (!hasRemote || _showChatDrawer || _showParticipantsDrawer) return;
    _hudAutoHideTimer = Timer(const Duration(seconds: 4), () {
      if (!mounted) return;
      if (_showChatDrawer || _showParticipantsDrawer) return;
      if (_room?.remoteParticipants.isNotEmpty ?? false) {
        setState(() => _hudVisible = false);
      }
    });
  }

  void _toggleHudVisibility() {
    if (_showChatDrawer || _showParticipantsDrawer) {
      setState(() {
        _showChatDrawer = false;
        _showParticipantsDrawer = false;
        _hudVisible = true;
      });
      _resetHudTimer();
      return;
    }
    setState(() => _hudVisible = !_hudVisible);
    if (_hudVisible) {
      _resetHudTimer();
    } else {
      _hudAutoHideTimer?.cancel();
    }
  }

  Future<void> _closeFromRemote() async {
    if (_closing) return;
    _closing = true;
    _stopRingbackTone();
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) { try { await const MethodChannel('techskoop_pbx/screen_share').invokeMethod('stopForegroundService'); } catch (_) {} }
    await _room?.disconnect();
    if (widget.onCloseOverlay != null) { widget.onCloseOverlay!(); } else if (mounted) { Navigator.of(context).maybePop(); }
  }

  Future<void> _applySpeakerphone(bool enabled) async {
    try {
      await AudioManager.instance.setSpeakerOutputPreferred(enabled);
    } catch (_) {}
  }

  Future<void> _startRingbackTone() async {
    if (!widget.isOutgoingCall) return;
    try {
      _ringbackPlayer = AudioPlayer();
      await _ringbackPlayer!.setReleaseMode(ReleaseMode.stop);
      Future<void> pulseTone() async {
        try {
          await _ringbackPlayer?.play(
            AssetSource('audio/ringback.wav'),
            volume: 0.75,
          );
        } catch (_) {
          SystemSound.play(SystemSoundType.click);
        }
      }

      await pulseTone();
      _ringbackTimer = Timer.periodic(const Duration(seconds: 4), (_) {
        if ((_room?.remoteParticipants.isEmpty ?? true) && mounted) {
          pulseTone();
        } else {
          _stopRingbackTone();
        }
      });

      if ((_room?.remoteParticipants.isNotEmpty ?? false) || _closing) {
        _stopRingbackTone();
        return;
      }
      _noAnswerTimer = Timer(const Duration(seconds: 45), () {
        if (!_closing &&
            (_room?.remoteParticipants.isEmpty ?? true) &&
            _seconds < 40 &&
            mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('No answer from ${widget.peerLabel}')),
          );
          _endCall();
        }
      });
    } catch (_) {}
  }

  void _stopRingbackTone() {
    _ringbackTimer?.cancel();
    _ringbackTimer = null;
    _noAnswerTimer?.cancel();
    _noAnswerTimer = null;
    _ringbackPlayer?.stop();
  }

  Future<void> _connectRoom() async {
    try {
      final room = Room(
        roomOptions: RoomOptions(
          adaptiveStream: true,
          dynacast: true,
          defaultCameraCaptureOptions: CameraCaptureOptions(
            params: const VideoParameters(dimensions: VideoDimensions(1280, 720), encoding: VideoEncoding(maxBitrate: 1200000, maxFramerate: 15)),
          ),
          defaultVideoPublishOptions: VideoPublishOptions(
            simulcast: true,
            videoEncoding: VideoParametersPresets.h720_169.encoding,
          ),
        ),
      );

      _listener = room.createListener()
        ..on<RoomDisconnectedEvent>((_) {
          _stopRingbackTone();
          if (mounted && !_closing) {
            _closing = true;
            if (widget.onCloseOverlay != null) { widget.onCloseOverlay!(); } else { Navigator.of(context).maybePop(); }
          }
        })
        ..on<ParticipantConnectedEvent>((_) async {
          _stopRingbackTone();
          await _applySpeakerphone(_speakerOn);
          if (mounted) {
            setState(() {});
            _resetHudTimer();
          }
        })
        ..on<ParticipantDisconnectedEvent>((_) {
          if (mounted) setState(() => _hudVisible = true);
          if (room.remoteParticipants.isEmpty &&
              !widget.roomName.startsWith('ts_meet_')) {
            _endCall();
          }
        })
        ..on<TrackPublishedEvent>((_) {
          if (mounted) setState(() {});
        })
        ..on<TrackSubscribedEvent>((event) async {
          _stopRingbackTone();
          await _applySpeakerphone(_speakerOn);
          if (event.publication.source == TrackSource.screenShareVideo &&
              !kIsWeb &&
              defaultTargetPlatform == TargetPlatform.android) {
            for (final pub in event.participant.videoTrackPublications) {
              if (pub.source == TrackSource.camera) {
                try { pub.disable(); } catch (_) {}
              }
            }
          }
          if (mounted) {
            setState(() {
              if (event.publication.source == TrackSource.screenShareVideo) {
                _fitContain = true;
              }
            });
            _resetHudTimer();
          }
        })
        ..on<TrackUnsubscribedEvent>((event) {
          if (event.publication.source == TrackSource.screenShareVideo &&
              !kIsWeb &&
              defaultTargetPlatform == TargetPlatform.android) {
            for (final pub in event.participant.videoTrackPublications) {
              if (pub.source == TrackSource.camera) {
                try { pub.enable(); } catch (_) {}
              }
            }
          }
          if (mounted) {
            setState(() {
              if (event.publication.source == TrackSource.screenShareVideo) {
                _fitContain = false;
              }
            });
          }
        })
        ..on<TrackMutedEvent>((_) {
          if (mounted) setState(() {});
        })
        ..on<TrackUnmutedEvent>((_) {
          if (mounted) setState(() {});
        })
        ..on<LocalTrackPublishedEvent>((_) {
          if (mounted) setState(() {});
        })
        ..on<LocalTrackUnpublishedEvent>((event) {
          if (mounted) {
            setState(() {
              if (event.publication.source == TrackSource.screenShareVideo) {
                _screenShareEnabled = false;
              }
            });
          }
        })
        ..on<DataReceivedEvent>((event) {
          try {
            final msg = utf8.decode(event.data);
            final sender = (event.participant?.name.isNotEmpty == true)
                ? event.participant!.name
                : (event.participant?.identity ?? widget.peerLabel);
            if (mounted) {
              setState(() {
                _chatMessages.add(
                  _InCallChatMsg(sender: sender, text: msg, isMe: false),
                );
                if (!_showChatDrawer) {
                  _unreadChat++;
                  _hudVisible = true;
                }
              });
              _resetHudTimer();
            }
          } catch (_) {}
        })
        ..on<ParticipantConnectionQualityUpdatedEvent>((e) {
          if (e.participant == room.localParticipant && mounted) {
            setState(() => _localQuality = e.connectionQuality);
          }
        })
        ..on<ActiveSpeakersChangedEvent>((_) {
          if (mounted) setState(() {});
        });

      await room.connect(widget.url, widget.token);
      await room.localParticipant?.setMicrophoneEnabled(true);
      await room.localParticipant?.setCameraEnabled(true);
      await _applySpeakerphone(true);

      _callTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() => _seconds++);
      });

      if (mounted) {
        setState(() {
          _room = room;
          _connecting = false;
        });
      }

      if (room.remoteParticipants.isEmpty) {
        await _startRingbackTone();
      } else {
        if (room.remoteParticipants.isNotEmpty) { _stopRingbackTone(); }
        _resetHudTimer();
      }
    } catch (e) {
      _stopRingbackTone();
      if (mounted) {
        setState(() {
          _connecting = false;
          _error = e.toString();
        });
      }
    }
  }

  RemoteParticipant? _primaryRemoteParticipant() {
    final remotes = _room?.remoteParticipants.values.toList() ?? const [];
    if (remotes.isEmpty) return null;
    for (final p in remotes) {
      if (p.isSpeaking) return p;
    }
    return remotes.first;
  }

  VideoTrack? _remoteVideoTrack(RemoteParticipant? p) {
    if (p == null) return null;
    for (final pub in p.videoTrackPublications) {
      if (pub.source == TrackSource.screenShareVideo &&
          pub.subscribed &&
          pub.track is VideoTrack) {
        return pub.track as VideoTrack;
      }
    }
    for (final pub in p.videoTrackPublications) {
      if (pub.subscribed && !pub.muted && pub.track is VideoTrack) {
        return pub.track as VideoTrack;
      }
    }
    return null;
  }

  VideoTrack? _localVideoTrack() {
    final pubs = _room?.localParticipant?.videoTrackPublications ?? const [];
    for (final pub in pubs) {
      if (pub.source == TrackSource.camera && pub.track is VideoTrack) {
        return pub.track as VideoTrack;
      }
    }
    return null;
  }

  Future<void> _toggleMic() async {
    final next = !_micEnabled;
    await _room?.localParticipant?.setMicrophoneEnabled(next);
    if (mounted) setState(() => _micEnabled = next);
    _resetHudTimer();
  }

  Future<void> _toggleCam() async {
    final next = !_camEnabled;
    await _room?.localParticipant?.setCameraEnabled(next);
    if (mounted) setState(() => _camEnabled = next);
    _resetHudTimer();
  }

  Future<void> _toggleSpeaker() async {
    final next = !_speakerOn;
    await _applySpeakerphone(next);
    if (mounted) setState(() => _speakerOn = next);
    _resetHudTimer();
  }

  Future<void> _flipCam() async {
    final track = _localVideoTrack();
    if (track is LocalVideoTrack) {
      final next = _cameraPosition == CameraPosition.front
          ? CameraPosition.back
          : CameraPosition.front;
      await track.setCameraPosition(next);
      if (mounted) setState(() => _cameraPosition = next);
    }
    _resetHudTimer();
  }

  Future<String?> _pickDesktopScreenSourceId() async {
    try {
      final sources = await rtc.desktopCapturer.getSources(
        types: [rtc.SourceType.Screen, rtc.SourceType.Window],
      );
      if (sources.isEmpty) return null;
      sources.sort((a, b) {
        if (a.type == b.type) return 0;
        return a.type == rtc.SourceType.Screen ? -1 : 1;
      });
      if (sources.length == 1 || !mounted) return sources.first.id;
      final completer = Completer<String?>();
      setState(() {
        _desktopSources = sources;
        _sourcePickerCompleter = completer;
      });
      return await completer.future;
    } catch (_) {
      return null;
    }
  }

  void _completeDesktopSourcePick(String? id) {
    final c = _sourcePickerCompleter;
    if (mounted) {
      setState(() {
        _desktopSources = null;
        _sourcePickerCompleter = null;
      });
    }
    if (c != null && !c.isCompleted) {
      c.complete(id);
    }
  }

  Future<void> _toggleScreenShare() async {
    final lp = _room?.localParticipant;
    if (lp == null) return;
    final next = !_screenShareEnabled;
    try {
      if (next) {
        String? sourceId;

        if (!kIsWeb &&
            (defaultTargetPlatform == TargetPlatform.windows ||
                defaultTargetPlatform == TargetPlatform.macOS ||
                defaultTargetPlatform == TargetPlatform.linux)) {
          sourceId = await _pickDesktopScreenSourceId();
          if (sourceId == null) return;
        }
        if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
          try {
            const ch = MethodChannel('techskoop_pbx/screen_share');
            await ch.invokeMethod('startForegroundService');
            await Future<void>.delayed(const Duration(milliseconds: 250));
          } catch (_) {}
        }
        await lp.setScreenShareEnabled(
          true,
          screenShareCaptureOptions: ScreenShareCaptureOptions(
            sourceId: sourceId,
            captureScreenAudio: false,
            preferCurrentTab: false,
            params: const VideoParameters(dimensions: VideoDimensions(1280, 720), encoding: VideoEncoding(maxBitrate: 1200000, maxFramerate: 15)),
          ),
        );
      } else {
        if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
          try {
            const ch = MethodChannel('techskoop_pbx/screen_share');
            await ch.invokeMethod('startForegroundService');
            await Future<void>.delayed(const Duration(milliseconds: 250));
          } catch (_) {}
        }
        await lp.setScreenShareEnabled(false);
        if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
          try {
            const ch = MethodChannel('techskoop_pbx/screen_share');
            await ch.invokeMethod('stopForegroundService');
          } catch (_) {}
        }
      }
      if (mounted) setState(() => _screenShareEnabled = next);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Screen share failed: $e')),
        );
      }
    }
    _resetHudTimer();
  }

  Future<void> _sendChatMessage() async {
    final text = _chatCtrl.text.trim();
    if (text.isEmpty) return;
    _chatCtrl.clear();
    try {
      await _room?.localParticipant?.publishData(
        utf8.encode(text),
        reliable: true,
      );
      if (mounted) {
        setState(() {
          _chatMessages
              .add(_InCallChatMsg(sender: 'You', text: text, isMe: true));
        });
      }
    } catch (_) {}
  }

  Future<void> _copyRoomCode() async {
    await Clipboard.setData(ClipboardData(text: widget.roomName));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Meeting Room ID copied: ${widget.roomName}')),
    );
  }

  Future<void> _endCall() async {
    if (_closing) return;
    _closing = true;
    _stopRingbackTone();
    widget.onHangupSignal?.call();
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) { try { await const MethodChannel('techskoop_pbx/screen_share').invokeMethod('stopForegroundService'); } catch (_) {} }
    await _room?.disconnect();
    if (widget.onCloseOverlay != null) { widget.onCloseOverlay!(); } else if (mounted) { Navigator.of(context).maybePop(); }
  }

  void _showMobileMoreSheet(int remoteCount) {
    setState(() {
      _showMobileMoreOverlay = !_showMobileMoreOverlay;
      _hudVisible = true;
    });
  }

  String _formatDuration(int total) {
    final m = (total ~/ 60).toString().padLeft(2, '0');
    final s = (total % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  Color _qualityColor() {
    switch (_localQuality) {
      case ConnectionQuality.excellent:
      case ConnectionQuality.good:
        return const Color(0xFF10B981);
      case ConnectionQuality.poor:
        return const Color(0xFFF59E0B);
      case ConnectionQuality.lost:
        return const Color(0xFFEF4444);
      default:
        return const Color(0xFF38BDF8);
    }
  }

  @override
  void dispose() {
    widget.controller?.detach();
    _stopRingbackTone();
    _ringbackPlayer?.dispose();
    _chatCtrl.dispose();
    _callTimer?.cancel();
    _hudAutoHideTimer?.cancel();
    _ringPulseCtrl.dispose();
    _listener?.dispose();
    _room?.dispose();
    WakelockPlus.disable();
    super.dispose();
  }
  Widget _buildMinimizedTopCallBar(
    BuildContext context,
    VideoTrack? remoteTrack,
    Color accent,
  ) {
    final screen = MediaQuery.of(context).size;
    final cardW = screen.width < 520 ? 250.0 : 360.0;
    final cardH = screen.width < 520 ? 156.0 : 216.0;
    final cur = _pipOffset ?? const Offset(20, 20);
    final rightPos = cur.dx.clamp(10.0, (screen.width - cardW - 10.0).clamp(10.0, 9999.0));
    final bottomPos = cur.dy.clamp(10.0, (screen.height - cardH - 10.0).clamp(10.0, 9999.0));

    return Stack(
      children: [
        Positioned(
          right: rightPos,
          bottom: bottomPos,
          width: cardW,
          height: cardH,
          child: GestureDetector(
            onPanUpdate: (details) {
              setState(() {
                final base = _pipOffset ?? const Offset(20, 20);
                _pipOffset = Offset(
                  base.dx - details.delta.dx,
                  base.dy - details.delta.dy,
                );
              });
            },
            onDoubleTap: () => setState(() => _minimized = false),
            child: Material(
              color: const Color(0xFF0F172A),
              elevation: 20,
              borderRadius: BorderRadius.circular(16),
              clipBehavior: Clip.antiAlias,
              child: Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.24),
                    width: 1.5,
                  ),
                ),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (remoteTrack != null)
                      VideoTrackRenderer(remoteTrack, key: ValueKey('lk_min_'), fit: VideoViewFit.cover)
                    else
                      Container(
                        color: const Color(0xFF1E293B),
                        child: Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              CircleAvatar(
                                radius: 22,
                                backgroundColor: accent.withValues(alpha: 0.25),
                                child: const Icon(Icons.videocam_rounded, color: Colors.white),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                widget.peerLabel,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 12.5,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    Positioned(
                      top: 0,
                      left: 0,
                      right: 0,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              Colors.black.withValues(alpha: 0.75),
                              Colors.transparent,
                            ],
                          ),
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 8,
                              height: 8,
                              decoration: BoxDecoration(
                                color: accent,
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                '${widget.peerLabel} • ${_formatDuration(_seconds)}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            InkWell(
                              onTap: () => setState(() => _minimized = false),
                              child: const Padding(
                                padding: EdgeInsets.all(4),
                                child: Icon(
                                  Icons.open_in_full_rounded,
                                  color: Colors.white,
                                  size: 16,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    Positioned(
                      bottom: 8,
                      left: 0,
                      right: 0,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          _pipBtn(
                            icon: _micEnabled ? Icons.mic_rounded : Icons.mic_off_rounded,
                            bg: _micEnabled ? Colors.black.withValues(alpha: 0.65) : const Color(0xFFDC2626),
                            onTap: _toggleMic,
                          ),
                          const SizedBox(width: 10),
                          _pipBtn(
                            icon: _camEnabled ? Icons.videocam_rounded : Icons.videocam_off_rounded,
                            bg: _camEnabled ? Colors.black.withValues(alpha: 0.65) : const Color(0xFFDC2626),
                            onTap: _toggleCam,
                          ),
                          const SizedBox(width: 10),
                          _pipBtn(
                            icon: Icons.open_in_full_rounded,
                            bg: Colors.black.withValues(alpha: 0.65),
                            onTap: () => setState(() => _minimized = false),
                          ),
                          const SizedBox(width: 10),
                          _pipBtn(
                            icon: Icons.call_end_rounded,
                            bg: const Color(0xFFEF4444),
                            onTap: _endCall,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _pipBtn({
    required IconData icon,
    required Color bg,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: Container(
        width: 32,
        height: 32,
        decoration: BoxDecoration(color: bg, shape: BoxShape.circle),
        child: Icon(icon, color: Colors.white, size: 16),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final primaryRemote = _primaryRemoteParticipant();
    final remoteTrack = _remoteVideoTrack(primaryRemote);
    final localTrack = _localVideoTrack();
    final remoteCount = _room?.remoteParticipants.length ?? 0;
    final remoteIsMuted = primaryRemote != null &&
        primaryRemote.audioTrackPublications.every((t) => t.muted);
    final peerInitial = widget.peerLabel.trim().replaceAll('Ext ', '');
    final accent = widget.brand.primaryColor;

    if (_minimized) {
      return _buildMinimizedTopCallBar(context, remoteTrack, accent);
    }
final mainTrack = _swapPip ? localTrack : remoteTrack;
    final pipTrack = _swapPip ? remoteTrack : localTrack;
    final showPip =
        _swapPip ? (remoteTrack != null) : (localTrack != null && _camEnabled);

    return Scaffold(
      backgroundColor: const Color(0xFF0B1120),
      resizeToAvoidBottomInset: true,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth;
            final height = constraints.maxHeight;
            final isMobile = width < 640;

            final pipWidth = isMobile ? 106.0 : 142.0;
            final pipHeight = isMobile ? 158.0 : 204.0;
            final topInset = _hudVisible ? (isMobile ? 64.0 : 72.0) : 14.0;
            final bottomInset =
                _hudVisible ? (isMobile ? 96.0 : 108.0) : 16.0;

            final minLeft = isMobile ? 12.0 : 20.0;
            final maxLeft = (width - pipWidth - minLeft).clamp(minLeft, width);
            final minTop = topInset + 4.0;
            final maxTop =
                (height - pipHeight - bottomInset).clamp(minTop, height);

            final defaultPip = Offset(maxLeft, minTop);
            final currentPip = _pipOffset ?? defaultPip;
            final clampedPipLeft = currentPip.dx.clamp(minLeft, maxLeft);
            final clampedPipTop = currentPip.dy.clamp(minTop, maxTop);

            return GestureDetector(
              behavior: HitTestBehavior.translucent,
              onTap: _toggleHudVisibility,
              child: Stack(
                children: [
                  // 1. Executive Studio Stage & Main Video Canvas
                  Positioned.fill(
                    child: Container(
                      color: const Color(0xFF0B1120),
                      child: _connecting
                          ? Center(
                              child: Padding(
                                padding: const EdgeInsets.all(24),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    CircularProgressIndicator(color: accent),
                                    const SizedBox(height: 16),
                                    const Text(
                                      'Connecting Enterprise HD Media Room...',
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontSize: 15,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            )
                          : _error != null
                              ? Center(
                                  child: Padding(
                                    padding: const EdgeInsets.all(24),
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        const Icon(Icons.error_outline_rounded,
                                            color: Color(0xFFF87171), size: 42),
                                        const SizedBox(height: 12),
                                        Text(
                                          'Unable to connect HD Video\n$_error',
                                          textAlign: TextAlign.center,
                                          style: const TextStyle(
                                              color: Color(0xFFFCA5A5)),
                                        ),
                                      ],
                                    ),
                                  ),
                                )
                              : mainTrack != null
                                  ? AnimatedPadding(
                                      duration:
                                          const Duration(milliseconds: 220),
                                      curve: Curves.easeOut,
                                      padding: _fitContain
                                          ? EdgeInsets.fromLTRB(
                                              isMobile ? 10 : 18,
                                              topInset,
                                              isMobile ? 10 : 18,
                                              bottomInset,
                                            )
                                          : EdgeInsets.zero,
                                      child: ClipRRect(
                                        borderRadius: BorderRadius.circular(
                                            _fitContain
                                                ? (isMobile ? 16 : 20)
                                                : 0),
                                        child: Container(
                                          decoration: BoxDecoration(
                                            color: const Color(0xFF090E1A),
                                            border: _fitContain
                                                ? Border.all(
                                                    color: (primaryRemote
                                                                ?.isSpeaking ==
                                                            true)
                                                        ? const Color(
                                                            0xFF10B981)
                                                        : Colors.white
                                                            .withValues(
                                                                alpha: 0.12),
                                                    width: (primaryRemote
                                                                ?.isSpeaking ==
                                                            true)
                                                        ? 2.0
                                                        : 1.0,
                                                  )
                                                : null,
                                          ),
                                          child: Stack(
                                            fit: StackFit.expand,
                                            children: [
                                              VideoTrackRenderer(
                                                mainTrack,
                                                key: ValueKey('lk_main_${mainTrack.sid}'),
                                                fit: _fitContain
                                                    ? VideoViewFit.contain
                                                    : VideoViewFit.cover,
                                              ),
                                              Positioned(
                                                left: 12,
                                                bottom: _fitContain
                                                    ? 12
                                                    : bottomInset + 6,
                                                child: _glassPill(
                                                  child: Row(
                                                    mainAxisSize:
                                                        MainAxisSize.min,
                                                    children: [
                                                      Icon(
                                                        (_swapPip
                                                                ? !_micEnabled
                                                                : remoteIsMuted)
                                                            ? Icons
                                                                .mic_off_rounded
                                                            : Icons.mic_rounded,
                                                        size: 14,
                                                        color: (_swapPip
                                                                ? !_micEnabled
                                                                : remoteIsMuted)
                                                            ? const Color(
                                                                0xFFF87171)
                                                            : const Color(
                                                                0xFF10B981),
                                                      ),
                                                      const SizedBox(width: 6),
                                                      Text(
                                                        _swapPip
                                                            ? 'You (Self View)'
                                                            : (primaryRemote
                                                                        ?.name
                                                                        .isNotEmpty ==
                                                                    true
                                                                ? primaryRemote!
                                                                    .name
                                                                : widget
                                                                    .peerLabel),
                                                        style: const TextStyle(
                                                          color: Colors.white,
                                                          fontSize: 12,
                                                          fontWeight:
                                                              FontWeight.w600,
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    )
                                  : Center(
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 24),
                                        child: Column(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            AnimatedBuilder(
                                              animation: _ringPulseCtrl,
                                              builder: (_, child) {
                                                final scale = remoteCount == 0
                                                    ? (1.0 +
                                                        _ringPulseCtrl.value *
                                                            0.05)
                                                    : 1.0;
                                                return Transform.scale(
                                                  scale: scale,
                                                  child: Container(
                                                    padding:
                                                        const EdgeInsets.all(6),
                                                    decoration: BoxDecoration(
                                                      shape: BoxShape.circle,
                                                      border: Border.all(
                                                        color: accent
                                                            .withValues(
                                                                alpha: 0.45),
                                                        width: 2,
                                                      ),
                                                    ),
                                                    child: child,
                                                  ),
                                                );
                                              },
                                              child: CircleAvatar(
                                                radius: isMobile ? 44 : 52,
                                                backgroundColor:
                                                    const Color(0xFF1E293B),
                                                child: Text(
                                                  peerInitial.isNotEmpty
                                                      ? peerInitial[0]
                                                          .toUpperCase()
                                                      : 'V',
                                                  style: TextStyle(
                                                    fontSize:
                                                        isMobile ? 30 : 36,
                                                    color: Colors.white,
                                                    fontWeight: FontWeight.w700,
                                                  ),
                                                ),
                                              ),
                                            ),
                                            const SizedBox(height: 18),
                                            Text(
                                              remoteCount > 0
                                                  ? '${widget.peerLabel} paused camera'
                                                  : 'Calling ${widget.peerLabel}...',
                                              textAlign: TextAlign.center,
                                              style: TextStyle(
                                                color: Colors.white,
                                                fontSize: isMobile ? 20 : 22,
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                            const SizedBox(height: 6),
                                            Text(
                                              remoteCount > 0
                                                  ? 'HD Audio Active • Waiting for remote camera'
                                                  : 'Ringing remote endpoint over encrypted channel...',
                                              textAlign: TextAlign.center,
                                              style: TextStyle(
                                                color: Colors.white
                                                    .withValues(alpha: 0.65),
                                                fontSize: 13,
                                              ),
                                            ),
                                            const SizedBox(height: 16),
                                            OutlinedButton.icon(
                                              style: OutlinedButton.styleFrom(
                                                foregroundColor: Colors.white,
                                                backgroundColor: Colors.white
                                                    .withValues(alpha: 0.05),
                                                side: BorderSide(
                                                  color: Colors.white
                                                      .withValues(alpha: 0.16),
                                                ),
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                        horizontal: 14,
                                                        vertical: 9),
                                                shape: RoundedRectangleBorder(
                                                  borderRadius:
                                                      BorderRadius.circular(22),
                                                ),
                                              ),
                                              onPressed: _copyRoomCode,
                                              icon: const Icon(
                                                  Icons.copy_rounded,
                                                  size: 14),
                                              label: Text(
                                                widget.roomName,
                                                overflow: TextOverflow.ellipsis,
                                                style: const TextStyle(
                                                    fontSize: 12),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                    ),
                  ),

                  // 2. WhatsApp-Pattern Centered Top Header Bar
                  Positioned(
                    top: isMobile ? 8 : 12,
                    left: isMobile ? 10 : 16,
                    right: isMobile ? 10 : 16,
                    child: IgnorePointer(
                      ignoring: !_hudVisible,
                      child: AnimatedOpacity(
                        opacity: _hudVisible ? 1.0 : 0.0,
                        duration: const Duration(milliseconds: 220),
                        child: Row(
                          children: [
                            _headerIconBtn(
                              compact: isMobile,
                              tooltip: 'Minimize Call',
                              icon: Icons.keyboard_arrow_down_rounded,
                              onTap: () => setState(() => _minimized = true),
                            ),
                            Expanded(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    widget.peerLabel,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.w600,
                                      fontSize: isMobile ? 16 : 18,
                                      shadows: const [
                                        Shadow(
                                          color: Colors.black54,
                                          blurRadius: 8,
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const Icon(Icons.lock_rounded,
                                          size: 11, color: Color(0xFF10B981)),
                                      const SizedBox(width: 4),
                                      Text(
                                        remoteCount > 0
                                            ? _formatDuration(_seconds)
                                            : 'Ringing...',
                                        style: TextStyle(
                                          color: Colors.white.withValues(alpha: 0.85),
                                          fontSize: 12,
                                          fontWeight: FontWeight.w500,
                                          fontFeatures: const [
                                            FontFeature.tabularFigures()
                                          ],
                                          shadows: const [
                                            Shadow(
                                              color: Colors.black54,
                                              blurRadius: 6,
                                            ),
                                          ],
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      Icon(Icons.signal_cellular_alt_rounded,
                                          size: 13, color: _qualityColor()),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                            if (isMobile) ...[
                              _headerIconBtn(
                                compact: true,
                                tooltip: 'Flip Camera',
                                icon: Icons.flip_camera_ios_rounded,
                                onTap: _flipCam,
                              ),
                            ] else ...[
                              _headerIconBtn(
                                compact: false,
                                tooltip: _fitContain
                                    ? 'Fill Screen'
                                    : 'Fit Full Frame',
                                icon: _fitContain
                                    ? Icons.fullscreen_rounded
                                    : Icons.fit_screen_rounded,
                                onTap: () {
                                  setState(() => _fitContain = !_fitContain);
                                  _resetHudTimer();
                                },
                              ),
                              if (widget.brand.features.enableInCallChat) ...[
                                const SizedBox(width: 6),
                                _headerIconBtn(
                                  compact: false,
                                  tooltip: 'In-Call Chat',
                                  icon: Icons.chat_bubble_outline_rounded,
                                  badge:
                                      _unreadChat > 0 ? '$_unreadChat' : null,
                                  onTap: () {
                                    setState(() {
                                      _showChatDrawer = !_showChatDrawer;
                                      if (_showChatDrawer) {
                                        _showParticipantsDrawer = false;
                                        _unreadChat = 0;
                                      }
                                    });
                                    _resetHudTimer();
                                  },
                                ),
                              ],
                              const SizedBox(width: 6),
                              _headerIconBtn(
                                compact: false,
                                tooltip: 'Participants (${remoteCount + 1})',
                                icon: Icons.person_add_alt_1_rounded,
                                badge: '${remoteCount + 1}',
                                onTap: () {
                                  setState(() {
                                    _showParticipantsDrawer =
                                        !_showParticipantsDrawer;
                                    if (_showParticipantsDrawer) {
                                      _showChatDrawer = false;
                                    }
                                  });
                                  _resetHudTimer();
                                },
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),

                  // 3. Corner-Snapping & Tap-to-Swap Picture-in-Picture Card
                  if (showPip && pipTrack != null)
                    AnimatedPositioned(
                      duration: const Duration(milliseconds: 180),
                      curve: Curves.easeOut,
                      left: clampedPipLeft,
                      top: clampedPipTop,
                      width: pipWidth,
                      height: pipHeight,
                      child: GestureDetector(
                        onPanUpdate: (details) {
                          setState(() {
                            final base = _pipOffset ?? defaultPip;
                            _pipOffset = Offset(
                              base.dx + details.delta.dx,
                              base.dy + details.delta.dy,
                            );
                          });
                        },
                        onPanEnd: (_) {
                          final cur = _pipOffset ?? defaultPip;
                          final snapLeft =
                              (cur.dx + pipWidth / 2) < (width / 2)
                                  ? minLeft
                                  : maxLeft;
                          final snapTop =
                              (cur.dy + pipHeight / 2) < (height / 2)
                                  ? minTop
                                  : maxTop;
                          setState(() => _pipOffset = Offset(snapLeft, snapTop));
                        },
                        onTap: () => setState(() => _swapPip = !_swapPip),
                        child: Container(
                          decoration: BoxDecoration(
                            borderRadius:
                                BorderRadius.circular(isMobile ? 14 : 16),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.22),
                              width: 1,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.5),
                                blurRadius: 14,
                                offset: const Offset(0, 6),
                              ),
                            ],
                          ),
                          child: ClipRRect(
                            borderRadius:
                                BorderRadius.circular(isMobile ? 13 : 15),
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                VideoTrackRenderer(
                                  pipTrack,
                                  key: ValueKey('lk_pip_${pipTrack.sid}'),
                                  fit: VideoViewFit.cover,
                                ),
                                Positioned(
                                  left: 6,
                                  bottom: 6,
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 7, vertical: 2),
                                    decoration: BoxDecoration(
                                      color:
                                          Colors.black.withValues(alpha: 0.65),
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Text(
                                      _swapPip ? widget.peerLabel : 'You',
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 10,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),

                  // 4. Responsive Participant Roster Drawer
                  if (_showParticipantsDrawer)
                    Positioned(
                      top: topInset,
                      left: isMobile ? 12 : 16,
                      right: isMobile ? 12 : null,
                      width: isMobile ? null : 275,
                      child: _glassPill(
                        padding: const EdgeInsets.all(14),
                        radius: 18,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(child: const Text(
                                  'In This Meeting',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w700,
                                    fontSize: 13,
                                  ),),
                                ),
                                const Spacer(),
                            _headerIconBtn(
                              compact: isMobile,
                              tooltip: 'Minimize to Top Bar (Keep Call Active)',
                              icon: Icons.picture_in_picture_alt_rounded,
                              onTap: () => setState(() => _minimized = true),
                            ),
                            const SizedBox(width: 6),
                                TextButton.icon(
                                  style: TextButton.styleFrom(
                                    foregroundColor: const Color(0xFF7DD3FC),
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 8),
                                    minimumSize: Size.zero,
                                    tapTargetSize:
                                        MaterialTapTargetSize.shrinkWrap,
                                  ),
                                  onPressed: _copyRoomCode,
                                  icon:
                                      const Icon(Icons.copy_rounded, size: 13),
                                  label: const Text('Copy ID',
                                      style: TextStyle(fontSize: 11.5)),
                                ),
                                const SizedBox(width: 8),
                                InkWell(
                                  onTap: () {
                                    setState(
                                        () => _showParticipantsDrawer = false);
                                    _resetHudTimer();
                                  },
                                  child: const Icon(Icons.close,
                                      color: Colors.white70, size: 18),
                                ),
                              ],
                            ),
                            const Divider(color: Colors.white12, height: 14),
                            _rosterTile(
                              name:
                                  '${_room?.localParticipant?.name ?? 'You'} (Host)',
                              micOn: _micEnabled,
                              camOn: _camEnabled,
                            ),
                            for (final p in _room?.remoteParticipants.values ??
                                const <RemoteParticipant>[])
                              _rosterTile(
                                name: p.name.isNotEmpty ? p.name : p.identity,
                                micOn: p.audioTrackPublications
                                    .any((t) => !t.muted),
                                camOn: p.videoTrackPublications
                                    .any((t) => !t.muted),
                              ),
                          ],
                        ),
                      ),
                    ),

                  // 5. Responsive Keyboard-Safe Live In-Call Chat Drawer
                  if (_showChatDrawer)
                    Positioned(
                      top: topInset,
                      left: isMobile ? 12 : 16,
                      right: isMobile ? 12 : null,
                      bottom: bottomInset,
                      width: isMobile ? null : 300,
                      child: _glassPill(
                        padding: const EdgeInsets.all(14),
                        radius: 18,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                const Text(
                                  'In-Meeting Chat',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w700,
                                    fontSize: 13,
                                  ),
                                ),
                                const Spacer(),
                            _headerIconBtn(
                              compact: isMobile,
                              tooltip: 'Minimize to Top Bar (Keep Call Active)',
                              icon: Icons.picture_in_picture_alt_rounded,
                              onTap: () => setState(() => _minimized = true),
                            ),
                            const SizedBox(width: 6),
                                InkWell(
                                  onTap: () {
                                    setState(() => _showChatDrawer = false);
                                    _resetHudTimer();
                                  },
                                  child: const Icon(Icons.close,
                                      color: Colors.white70, size: 18),
                                ),
                              ],
                            ),
                            const Divider(color: Colors.white12, height: 12),
                            Expanded(
                              child: _chatMessages.isEmpty
                                  ? Center(
                                      child: Text(
                                        'Share notes or links during the call',
                                        style: TextStyle(
                                          color: Colors.white
                                              .withValues(alpha: 0.55),
                                          fontSize: 12,
                                        ),
                                      ),
                                    )
                                  : ListView.builder(
                                      itemCount: _chatMessages.length,
                                      itemBuilder: (_, idx) {
                                        final m = _chatMessages[idx];
                                        return Padding(
                                          padding:
                                              const EdgeInsets.only(bottom: 8),
                                          child: Column(
                                            crossAxisAlignment: m.isMe
                                                ? CrossAxisAlignment.end
                                                : CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                m.sender,
                                                style: TextStyle(
                                                  color: Colors.white
                                                      .withValues(alpha: 0.6),
                                                  fontSize: 10,
                                                ),
                                              ),
                                              Container(
                                                margin: const EdgeInsets.only(
                                                    top: 2),
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                        horizontal: 10,
                                                        vertical: 6),
                                                decoration: BoxDecoration(
                                                  color: m.isMe
                                                      ? accent
                                                      : Colors.white.withValues(
                                                          alpha: 0.12),
                                                  borderRadius:
                                                      BorderRadius.circular(12),
                                                ),
                                                child: Text(
                                                  m.text,
                                                  style: const TextStyle(
                                                    color: Colors.white,
                                                    fontSize: 12,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                        );
                                      },
                                    ),
                            ),
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                Expanded(
                                  child: TextField(
                                    controller: _chatCtrl,
                                    onSubmitted: (_) => _sendChatMessage(),
                                    style: const TextStyle(
                                        color: Colors.white, fontSize: 12.5),
                                    decoration: InputDecoration(
                                      isDense: true,
                                      hintText: 'Type message...',
                                      hintStyle: TextStyle(
                                          color: Colors.white
                                              .withValues(alpha: 0.45),
                                          fontSize: 12),
                                      filled: true,
                                      fillColor:
                                          Colors.white.withValues(alpha: 0.08),
                                      border: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(12),
                                        borderSide: BorderSide.none,
                                      ),
                                      contentPadding:
                                          const EdgeInsets.symmetric(
                                              horizontal: 10, vertical: 8),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                IconButton.filled(
                                  style: IconButton.styleFrom(
                                    backgroundColor: accent,
                                  ),
                                  onPressed: _sendChatMessage,
                                  icon:
                                      const Icon(Icons.send_rounded, size: 16),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),

                  // 5b. In-Overlay Desktop Screen/Window Picker (renders ABOVE full-screen video overlay)
                  if (_desktopSources != null)
                    Positioned.fill(
                      child: Container(
                        color: Colors.black.withValues(alpha: 0.72),
                        alignment: Alignment.center,
                        child: Container(
                          width: 440,
                          constraints: const BoxConstraints(maxHeight: 380),
                          margin: const EdgeInsets.all(20),
                          padding: const EdgeInsets.all(20),
                          decoration: BoxDecoration(
                            color: const Color(0xFF0F172A),
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.14),
                            ),
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              const Text(
                                'Choose Screen or Window to Share',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 16,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 12),
                              Flexible(
                                child: ListView.separated(
                                  shrinkWrap: true,
                                  itemCount: _desktopSources!.length,
                                  separatorBuilder: (_, _) => Divider(
                                    color: Colors.white.withValues(alpha: 0.1),
                                  ),
                                  itemBuilder: (_, idx) {
                                    final s = _desktopSources![idx];
                                    final isScreen =
                                        s.type == rtc.SourceType.Screen;
                                    return ListTile(
                                      leading: Icon(
                                        isScreen
                                            ? Icons.desktop_windows_rounded
                                            : Icons.web_asset_rounded,
                                        color: const Color(0xFF38BDF8),
                                      ),
                                      title: Text(
                                        s.name.isNotEmpty
                                            ? s.name
                                            : (isScreen
                                                ? 'Entire Screen'
                                                : 'Window'),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 13.5,
                                        ),
                                      ),
                                      subtitle: Text(
                                        isScreen
                                            ? 'Entire Display'
                                            : 'Application Window',
                                        style: TextStyle(
                                          color: Colors.white
                                              .withValues(alpha: 0.6),
                                          fontSize: 11.5,
                                        ),
                                      ),
                                      onTap: () =>
                                          _completeDesktopSourcePick(s.id),
                                    );
                                  },
                                ),
                              ),
                              const SizedBox(height: 10),
                              Align(
                                alignment: Alignment.centerRight,
                                child: TextButton(
                                  onPressed: () =>
                                      _completeDesktopSourcePick(null),
                                  child: const Text('Cancel'),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),

                  // 5c. In-Overlay Mobile More Sheet (renders ABOVE full-screen video overlay)
                  if (_showMobileMoreOverlay)
                    Positioned.fill(
                      child: GestureDetector(
                        onTap: () => setState(() => _showMobileMoreOverlay = false),
                        child: Container(
                          color: Colors.black.withValues(alpha: 0.55),
                          alignment: Alignment.bottomCenter,
                          child: GestureDetector(
                            onTap: () {},
                            child: Container(
                              width: double.infinity,
                              padding: const EdgeInsets.fromLTRB(16, 12, 16, 22),
                              decoration: const BoxDecoration(
                                color: Color(0xFF111827),
                                borderRadius: BorderRadius.vertical(
                                  top: Radius.circular(22),
                                ),
                              ),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Container(
                                    width: 36,
                                    height: 4,
                                    decoration: BoxDecoration(
                                      color: Colors.white24,
                                      borderRadius: BorderRadius.circular(2),
                                    ),
                                  ),
                                  const SizedBox(height: 12),
                                  if (widget.brand.features.enableScreenShare)
                                    ListTile(
                                      leading: Icon(
                                        _screenShareEnabled
                                            ? Icons.stop_screen_share_rounded
                                            : Icons.present_to_all_rounded,
                                        color: _screenShareEnabled
                                            ? const Color(0xFF38BDF8)
                                            : Colors.white,
                                      ),
                                      title: Text(
                                        _screenShareEnabled
                                            ? 'Stop Screen Share'
                                            : 'Share Screen',
                                        style: const TextStyle(color: Colors.white),
                                      ),
                                      onTap: () {
                                        setState(() => _showMobileMoreOverlay = false);
                                        _toggleScreenShare();
                                      },
                                    ),
                                  if (widget.brand.features.enableInCallChat)
                                    ListTile(
                                      leading: const Icon(
                                        Icons.chat_bubble_outline_rounded,
                                        color: Colors.white,
                                      ),
                                      title: Text(
                                        _unreadChat > 0
                                            ? 'In-Call Chat ($_unreadChat)'
                                            : 'In-Call Chat',
                                        style: const TextStyle(color: Colors.white),
                                      ),
                                      onTap: () {
                                        setState(() {
                                          _showMobileMoreOverlay = false;
                                          _showChatDrawer = true;
                                          _showParticipantsDrawer = false;
                                          _unreadChat = 0;
                                        });
                                        _resetHudTimer();
                                      },
                                    ),
                                  ListTile(
                                    leading: Icon(
                                      _fitContain
                                          ? Icons.fullscreen_rounded
                                          : Icons.fit_screen_rounded,
                                      color: Colors.white,
                                    ),
                                    title: Text(
                                      _fitContain
                                          ? 'Fill Screen (Crop Edges)'
                                          : 'Fit Full Video Frame',
                                      style: const TextStyle(color: Colors.white),
                                    ),
                                    onTap: () {
                                      setState(() {
                                        _showMobileMoreOverlay = false;
                                        _fitContain = !_fitContain;
                                      });
                                      _resetHudTimer();
                                    },
                                  ),
                                  ListTile(
                                    leading: const Icon(
                                      Icons.people_alt_rounded,
                                      color: Colors.white,
                                    ),
                                    title: Text(
                                      'Participants (${remoteCount + 1})',
                                      style: const TextStyle(color: Colors.white),
                                    ),
                                    onTap: () {
                                      setState(() {
                                        _showMobileMoreOverlay = false;
                                        _showParticipantsDrawer = true;
                                        _showChatDrawer = false;
                                      });
                                      _resetHudTimer();
                                    },
                                  ),
                                  ListTile(
                                    leading: const Icon(
                                      Icons.copy_rounded,
                                      color: Color(0xFF7DD3FC),
                                    ),
                                    title: const Text(
                                      'Copy Meeting Room ID',
                                      style: TextStyle(color: Colors.white),
                                    ),
                                    onTap: () {
                                      setState(() => _showMobileMoreOverlay = false);
                                      _copyRoomCode();
                                    },
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),

                  // 6. WhatsApp-Pattern Floating Pill Control Dock
                  Positioned(
                    left: isMobile ? 12 : 16,
                    right: isMobile ? 12 : 16,
                    bottom: isMobile ? 14 : 22,
                    child: IgnorePointer(
                      ignoring: !_hudVisible,
                      child: AnimatedOpacity(
                        opacity: _hudVisible ? 1.0 : 0.0,
                        duration: const Duration(milliseconds: 220),
                        child: Center(
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(40),
                            child: BackdropFilter(
                              filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
                              child: Container(
                                padding: EdgeInsets.symmetric(
                                  horizontal: isMobile ? 14 : 18,
                                  vertical: isMobile ? 10 : 11,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0xFF111827)
                                      .withValues(alpha: 0.90),
                                  borderRadius: BorderRadius.circular(40),
                                  border: Border.all(
                                    color: Colors.white.withValues(alpha: 0.10),
                                  ),
                                ),
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      if (isMobile) ...[
                                        _dockBtn(
                                          compact: true,
                                          icon: Icons.more_horiz_rounded,
                                          label: 'More',
                                          active: _screenShareEnabled ||
                                              _showChatDrawer,
                                          accentColor: accent,
                                          onTap: () =>
                                              _showMobileMoreSheet(remoteCount),
                                        ),
                                        const SizedBox(width: 12),
                                      ],
                                      _dockBtn(
                                        compact: isMobile,
                                        icon: _camEnabled
                                            ? Icons.videocam_rounded
                                            : Icons.videocam_off_rounded,
                                        label: _camEnabled ? 'Video' : 'Off',
                                        danger: !_camEnabled,
                                        onTap: _toggleCam,
                                      ),
                                      const SizedBox(width: 12),
                                      _dockBtn(
                                        compact: isMobile,
                                        icon: _speakerOn
                                            ? Icons.volume_up_rounded
                                            : Icons.hearing_rounded,
                                        label: _speakerOn
                                            ? 'Speaker'
                                            : 'Earpiece',
                                        active: _speakerOn,
                                        accentColor: accent,
                                        onTap: _toggleSpeaker,
                                      ),
                                      const SizedBox(width: 12),
                                      _dockBtn(
                                        compact: isMobile,
                                        icon: _micEnabled
                                            ? Icons.mic_rounded
                                            : Icons.mic_off_rounded,
                                        label: _micEnabled ? 'Mute' : 'Muted',
                                        danger: !_micEnabled,
                                        onTap: _toggleMic,
                                      ),
                                      if (!isMobile) ...[
                                        const SizedBox(width: 12),
                                        _dockBtn(
                                          compact: false,
                                          icon: Icons.flip_camera_ios_rounded,
                                          label: 'Flip',
                                          onTap: _flipCam,
                                        ),
                                        if (widget.brand.features
                                            .enableScreenShare) ...[
                                          const SizedBox(width: 12),
                                          _dockBtn(
                                            compact: false,
                                            icon: _screenShareEnabled
                                                ? Icons
                                                    .stop_screen_share_rounded
                                                : Icons.present_to_all_rounded,
                                            label: _screenShareEnabled
                                                ? 'Stop'
                                                : 'Share',
                                            active: _screenShareEnabled,
                                            accentColor: accent,
                                            onTap: _toggleScreenShare,
                                          ),
                                        ],
                                      ],
                                      const SizedBox(width: 14),
                                      InkWell(
                                        onTap: _endCall,
                                        customBorder: const CircleBorder(),
                                        child: Container(
                                          width: isMobile ? 50 : 54,
                                          height: isMobile ? 50 : 54,
                                          decoration: const BoxDecoration(
                                            color: Color(0xFFEA0038),
                                            shape: BoxShape.circle,
                                          ),
                                          child: const Icon(
                                            Icons.call_end_rounded,
                                            color: Colors.white,
                                            size: 25,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _rosterTile({
    required String name,
    required bool micOn,
    required bool camOn,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          const Icon(Icons.account_circle_rounded,
              color: Color(0xFF93C5FD), size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.white, fontSize: 12),
            ),
          ),
          Icon(
            micOn ? Icons.mic_rounded : Icons.mic_off_rounded,
            size: 14,
            color: micOn ? const Color(0xFF10B981) : const Color(0xFFF87171),
          ),
          const SizedBox(width: 6),
          Icon(
            camOn ? Icons.videocam_rounded : Icons.videocam_off_rounded,
            size: 14,
            color: camOn ? const Color(0xFF10B981) : const Color(0xFFF87171),
          ),
        ],
      ),
    );
  }

  Widget _glassPill({
    required Widget child,
    EdgeInsetsGeometry padding =
        const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
    double radius = 22,
  }) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
        child: Container(
          padding: padding,
          decoration: BoxDecoration(
            color: const Color(0xFF111827).withValues(alpha: 0.80),
            borderRadius: BorderRadius.circular(radius),
            border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
          ),
          child: child,
        ),
      ),
    );
  }

  Widget _headerIconBtn({
    required String tooltip,
    required IconData icon,
    required VoidCallback onTap,
    bool compact = false,
    String? badge,
  }) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(24),
        child: Container(
          padding: EdgeInsets.symmetric(
            horizontal: compact ? 10 : 12,
            vertical: compact ? 9 : 10,
          ),
          decoration: BoxDecoration(
            color: const Color(0xFF111827).withValues(alpha: 0.85),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, color: Colors.white, size: compact ? 20 : 21),
              if (badge != null) ...[
                const SizedBox(width: 5),
                Text(
                  badge,
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: compact ? 11 : 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _dockBtn({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
    bool compact = false,
    bool active = false,
    bool danger = false,
    Color accentColor = const Color(0xFF2563EB),
  }) {
    final bg = danger
        ? Colors.white
        : active
            ? accentColor
            : Colors.white.withValues(alpha: 0.12);
    final fg = danger ? const Color(0xFF0B1120) : Colors.white;
    final size = compact ? 46.0 : 50.0;

    return Tooltip(
      message: label,
      child: InkWell(
        onTap: onTap,
        customBorder: const CircleBorder(),
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            color: bg,
            shape: BoxShape.circle,
          ),
          child: Icon(icon, color: fg, size: compact ? 22 : 24),
        ),
      ),
    );
  }
}
