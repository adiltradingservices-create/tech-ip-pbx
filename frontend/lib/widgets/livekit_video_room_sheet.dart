import 'dart:async';
import 'dart:convert';
import 'dart:ui';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:livekit_client/livekit_client.dart';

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

  const IncomingLiveKitCallScreen({
    super.key,
    required this.callerLabel,
    required this.roomName,
    required this.onStopRingtone,
    this.controller,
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

    return Scaffold(
      backgroundColor: const Color(0xFF050811),
      body: Container(
        decoration: const BoxDecoration(
          gradient: RadialGradient(
            center: Alignment(0, -0.2),
            radius: 1.15,
            colors: [
              Color(0xFF172E54),
              Color(0xFF0A1222),
              Color(0xFF050811),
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
                      color: const Color(0xFF38BDF8).withValues(alpha: 0.35),
                    ),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.verified_user_rounded,
                          size: 14, color: Color(0xFF38BDF8)),
                      SizedBox(width: 7),
                      Flexible(
                        child: Text(
                          'TECHSKOOP ENTERPRISE HD VIDEO',
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: Color(0xFFE0F2FE),
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 1.0,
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
                    final scale = 1.0 + (_pulseCtrl.value * 0.07);
                    final spread = 10.0 + (_pulseCtrl.value * 20.0);
                    return Transform.scale(
                      scale: scale,
                      child: Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: const Color(0xFF38BDF8)
                                .withValues(alpha: 0.35),
                            width: 1.5,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: const Color(0xFF2563EB)
                                  .withValues(alpha: 0.45),
                              blurRadius: spread * 2.0,
                              spreadRadius: spread / 2,
                            ),
                          ],
                        ),
                        child: child,
                      ),
                    );
                  },
                  child: CircleAvatar(
                    radius: 52,
                    backgroundColor: const Color(0xFF1E3A8A),
                    child: Text(
                      initial,
                      style: const TextStyle(
                        fontSize: 38,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 24),
                Text(
                  widget.callerLabel,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 28,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.4,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Incoming End-to-End Encrypted 720p Video Call',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.72),
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const Spacer(),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    _callDecisionButton(
                      icon: Icons.call_end_rounded,
                      label: 'Decline',
                      color: const Color(0xFFDC2626),
                      onTap: () => _finish(false),
                    ),
                    _callDecisionButton(
                      icon: Icons.videocam_rounded,
                      label: 'Accept Video',
                      color: const Color(0xFF16A34A),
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
            width: 72,
            height: 72,
            decoration: BoxDecoration(
              color: color,
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(
                  color: color.withValues(alpha: 0.48),
                  blurRadius: 20,
                  offset: const Offset(0, 8),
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

class LiveKitVideoRoomSheet extends StatefulWidget {
  final String url;
  final String token;
  final String roomName;
  final String peerLabel;
  final bool isOutgoingCall;
  final LiveKitRoomController? controller;
  final VoidCallback? onHangupSignal;

  const LiveKitVideoRoomSheet({
    super.key,
    required this.url,
    required this.token,
    required this.roomName,
    required this.peerLabel,
    this.isOutgoingCall = false,
    this.controller,
    this.onHangupSignal,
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
  bool _fitContain = true;
  bool _swapPip = false;
  bool _showParticipantsDrawer = false;
  bool _showChatDrawer = false;
  int _unreadChat = 0;
  Offset? _pipOffset;
  CameraPosition _cameraPosition = CameraPosition.front;
  ConnectionQuality _localQuality = ConnectionQuality.excellent;
  int _seconds = 0;

  @override
  void initState() {
    super.initState();
    widget.controller?.attach(() => _closeFromRemote());
    _ringPulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1300),
    )..repeat(reverse: true);
    _connectRoom();
  }

  Future<void> _closeFromRemote() async {
    if (_closing) return;
    _closing = true;
    _stopRingbackTone();
    await _room?.disconnect();
    if (mounted) Navigator.of(context).maybePop();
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

      _noAnswerTimer = Timer(const Duration(seconds: 45), () {
        if ((_room?.remoteParticipants.isEmpty ?? true) && mounted) {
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
        roomOptions: const RoomOptions(
          adaptiveStream: true,
          dynacast: true,
          defaultCameraCaptureOptions: CameraCaptureOptions(
            params: VideoParametersPresets.h720_169,
          ),
        ),
      );

      _listener = room.createListener()
        ..on<RoomDisconnectedEvent>((_) {
          _stopRingbackTone();
          if (mounted && !_closing) {
            _closing = true;
            Navigator.of(context).maybePop();
          }
        })
        ..on<ParticipantConnectedEvent>((_) async {
          _stopRingbackTone();
          await _applySpeakerphone(_speakerOn);
          if (mounted) setState(() {});
        })
        ..on<ParticipantDisconnectedEvent>((_) {
          if (mounted) setState(() {});
          if (room.remoteParticipants.isEmpty &&
              !widget.roomName.startsWith('ts_meet_')) {
            _endCall();
          }
        })
        ..on<TrackSubscribedEvent>((_) async {
          _stopRingbackTone();
          await _applySpeakerphone(_speakerOn);
          if (mounted) setState(() {});
        })
        ..on<TrackUnsubscribedEvent>((_) {
          if (mounted) setState(() {});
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
                if (!_showChatDrawer) _unreadChat++;
              });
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
  }

  Future<void> _toggleCam() async {
    final next = !_camEnabled;
    await _room?.localParticipant?.setCameraEnabled(next);
    if (mounted) setState(() => _camEnabled = next);
  }

  Future<void> _toggleSpeaker() async {
    final next = !_speakerOn;
    await _applySpeakerphone(next);
    if (mounted) setState(() => _speakerOn = next);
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
  }

  Future<void> _toggleScreenShare() async {
    final next = !_screenShareEnabled;
    await _room?.localParticipant?.setScreenShareEnabled(next);
    if (mounted) setState(() => _screenShareEnabled = next);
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
          _chatMessages.add(_InCallChatMsg(sender: 'You', text: text, isMe: true));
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
    await _room?.disconnect();
    if (mounted) Navigator.of(context).maybePop();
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
    _ringPulseCtrl.dispose();
    _listener?.dispose();
    _room?.dispose();
    super.dispose();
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

    final mainTrack = _swapPip ? localTrack : remoteTrack;
    final pipTrack = _swapPip ? remoteTrack : localTrack;
    final showPip =
        _swapPip ? (remoteTrack != null) : (localTrack != null && _camEnabled);

    return Scaffold(
      backgroundColor: const Color(0xFF050811),
      resizeToAvoidBottomInset: true,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth;
            final height = constraints.maxHeight;
            final isMobile = width < 640;

            final pipWidth = isMobile ? 96.0 : 132.0;
            final pipHeight = isMobile ? 138.0 : 184.0;
            final topInset = isMobile ? 60.0 : 70.0;
            final bottomInset = isMobile ? 96.0 : 110.0;

            final defaultPip = Offset(
              (width - pipWidth - (isMobile ? 12.0 : 22.0)).clamp(8.0, width),
              topInset + 4.0,
            );
            final currentPip = _pipOffset ?? defaultPip;
            final clampedPipLeft = currentPip.dx.clamp(
              8.0,
              (width - pipWidth - 8.0).clamp(8.0, width),
            );
            final clampedPipTop = currentPip.dy.clamp(
              topInset,
              (height - pipHeight - bottomInset).clamp(topInset, height),
            );

            return Stack(
              children: [
                // 1. Executive Studio Stage & Main Video Canvas
                Positioned.fill(
                  child: Container(
                    decoration: const BoxDecoration(
                      gradient: RadialGradient(
                        center: Alignment(0, -0.15),
                        radius: 1.2,
                        colors: [
                          Color(0xFF152847),
                          Color(0xFF0B1221),
                          Color(0xFF050811),
                        ],
                      ),
                    ),
                    child: _connecting
                        ? const Center(
                            child: Padding(
                              padding: EdgeInsets.all(24),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  CircularProgressIndicator(
                                      color: Color(0xFF38BDF8)),
                                  SizedBox(height: 16),
                                  Text(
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
                                ? Padding(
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
                                              ? (isMobile ? 18 : 22)
                                              : 0),
                                      child: Container(
                                        decoration: BoxDecoration(
                                          color: const Color(0xFF090E1A),
                                          border: _fitContain
                                              ? Border.all(
                                                  color: (primaryRemote
                                                              ?.isSpeaking ==
                                                          true)
                                                      ? const Color(0xFF38BDF8)
                                                      : Colors.white.withValues(
                                                          alpha: 0.14),
                                                  width: (primaryRemote
                                                              ?.isSpeaking ==
                                                          true)
                                                      ? 2.2
                                                      : 1.0,
                                                )
                                              : null,
                                        ),
                                        child: Stack(
                                          fit: StackFit.expand,
                                          children: [
                                            VideoTrackRenderer(
                                              mainTrack,
                                              fit: _fitContain
                                                  ? VideoViewFit.contain
                                                  : VideoViewFit.cover,
                                            ),
                                            Positioned(
                                              left: 12,
                                              bottom: _fitContain
                                                  ? 12
                                                  : bottomInset + 8,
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
                                                              0xFF34D399),
                                                    ),
                                                    const SizedBox(width: 6),
                                                    Text(
                                                      _swapPip
                                                          ? 'You (Self View)'
                                                          : (primaryRemote?.name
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
                                                          0.06)
                                                  : 1.0;
                                              final glow = remoteCount == 0
                                                  ? (8.0 +
                                                      _ringPulseCtrl.value *
                                                          18.0)
                                                  : 4.0;
                                              return Transform.scale(
                                                scale: scale,
                                                child: Container(
                                                  padding:
                                                      const EdgeInsets.all(7),
                                                  decoration: BoxDecoration(
                                                    shape: BoxShape.circle,
                                                    border: Border.all(
                                                      color: const Color(
                                                              0xFF38BDF8)
                                                          .withValues(
                                                              alpha: 0.35),
                                                      width: 1.5,
                                                    ),
                                                    boxShadow: [
                                                      BoxShadow(
                                                        color: const Color(
                                                                0xFF2563EB)
                                                            .withValues(
                                                                alpha: 0.45),
                                                        blurRadius: glow * 2.0,
                                                        spreadRadius: glow / 2,
                                                      ),
                                                    ],
                                                  ),
                                                  child: child,
                                                ),
                                              );
                                            },
                                            child: CircleAvatar(
                                              radius: isMobile ? 44 : 52,
                                              backgroundColor:
                                                  const Color(0xFF1E3A8A),
                                              child: Text(
                                                peerInitial.isNotEmpty
                                                    ? peerInitial[0]
                                                        .toUpperCase()
                                                    : 'V',
                                                style: TextStyle(
                                                  fontSize: isMobile ? 30 : 36,
                                                  color: Colors.white,
                                                  fontWeight: FontWeight.w800,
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
                                              fontSize: isMobile ? 19 : 22,
                                              fontWeight: FontWeight.w800,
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
                                                  .withValues(alpha: 0.68),
                                              fontSize: 13,
                                            ),
                                          ),
                                          const SizedBox(height: 16),
                                          OutlinedButton.icon(
                                            style: OutlinedButton.styleFrom(
                                              foregroundColor:
                                                  const Color(0xFF7DD3FC),
                                              backgroundColor: Colors.white
                                                  .withValues(alpha: 0.04),
                                              side: BorderSide(
                                                color: Colors.white
                                                    .withValues(alpha: 0.18),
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
                                            icon: const Icon(Icons.copy_rounded,
                                                size: 14),
                                            label: Text(
                                              widget.roomName,
                                              overflow: TextOverflow.ellipsis,
                                              style:
                                                  const TextStyle(fontSize: 12),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                  ),
                ),

                // 2. Responsive Top Corporate Telemetry Header (Zero Overflow on Mobile)
                Positioned(
                  top: isMobile ? 8 : 12,
                  left: isMobile ? 10 : 16,
                  right: isMobile ? 10 : 16,
                  child: Row(
                    children: [
                      Flexible(
                        child: _glassPill(
                          padding: EdgeInsets.symmetric(
                            horizontal: isMobile ? 9 : 12,
                            vertical: 6,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 6, vertical: 2),
                                decoration: BoxDecoration(
                                  gradient: const LinearGradient(
                                    colors: [
                                      Color(0xFF2563EB),
                                      Color(0xFF0284C7)
                                    ],
                                  ),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  isMobile ? 'HD' : 'HD 720p',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 10,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              const Icon(Icons.lock_rounded,
                                  size: 12, color: Color(0xFF34D399)),
                              const SizedBox(width: 5),
                              Flexible(
                                child: Text(
                                  '${widget.peerLabel} • ${_formatDuration(_seconds)}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w700,
                                    fontSize: isMobile ? 11.5 : 12.5,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures()
                                    ],
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              Icon(Icons.signal_cellular_alt_rounded,
                                  size: 14, color: _qualityColor()),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      _headerIconBtn(
                        compact: isMobile,
                        tooltip: _fitContain
                            ? 'Switch to Fullscreen Fill'
                            : 'Switch to Fit Frame (No Crop)',
                        icon: _fitContain
                            ? Icons.fullscreen_rounded
                            : Icons.fit_screen_rounded,
                        onTap: () => setState(() => _fitContain = !_fitContain),
                      ),
                      const SizedBox(width: 6),
                      _headerIconBtn(
                        compact: isMobile,
                        tooltip: 'In-Call Chat',
                        icon: Icons.chat_bubble_outline_rounded,
                        badge: _unreadChat > 0 ? '$_unreadChat' : null,
                        onTap: () => setState(() {
                          _showChatDrawer = !_showChatDrawer;
                          if (_showChatDrawer) {
                            _showParticipantsDrawer = false;
                            _unreadChat = 0;
                          }
                        }),
                      ),
                      const SizedBox(width: 6),
                      _headerIconBtn(
                        compact: isMobile,
                        tooltip: 'Participants (${remoteCount + 1})',
                        icon: Icons.people_alt_rounded,
                        badge: '${remoteCount + 1}',
                        onTap: () => setState(() {
                          _showParticipantsDrawer = !_showParticipantsDrawer;
                          if (_showParticipantsDrawer) _showChatDrawer = false;
                        }),
                      ),
                      if (!isMobile) ...[
                        const SizedBox(width: 6),
                        _headerIconBtn(
                          compact: false,
                          tooltip: 'Copy Meeting Invite ID',
                          icon: Icons.ios_share_rounded,
                          onTap: _copyRoomCode,
                        ),
                      ],
                    ],
                  ),
                ),

                // 3. Draggable & Tap-to-Swap Picture-in-Picture Card
                if (showPip && pipTrack != null)
                  Positioned(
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
                      onTap: () => setState(() => _swapPip = !_swapPip),
                      child: Container(
                        decoration: BoxDecoration(
                          borderRadius:
                              BorderRadius.circular(isMobile ? 14 : 18),
                          border: Border.all(
                            color:
                                const Color(0xFF38BDF8).withValues(alpha: 0.45),
                            width: 1.5,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.55),
                              blurRadius: 16,
                              offset: const Offset(0, 6),
                            ),
                          ],
                        ),
                        child: ClipRRect(
                          borderRadius:
                              BorderRadius.circular(isMobile ? 12.5 : 16.5),
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              VideoTrackRenderer(
                                pipTrack,
                                fit: VideoViewFit.cover,
                              ),
                              Positioned(
                                left: 6,
                                bottom: 6,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 7, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: Colors.black.withValues(alpha: 0.65),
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
                              const Text(
                                'In This Meeting',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 13,
                                ),
                              ),
                              const Spacer(),
                              TextButton.icon(
                                style: TextButton.styleFrom(
                                  foregroundColor: const Color(0xFF7DD3FC),
                                  padding:
                                      const EdgeInsets.symmetric(horizontal: 8),
                                  minimumSize: Size.zero,
                                  tapTargetSize:
                                      MaterialTapTargetSize.shrinkWrap,
                                ),
                                onPressed: _copyRoomCode,
                                icon: const Icon(Icons.copy_rounded, size: 13),
                                label: const Text('Copy ID',
                                    style: TextStyle(fontSize: 11.5)),
                              ),
                              const SizedBox(width: 8),
                              InkWell(
                                onTap: () => setState(
                                    () => _showParticipantsDrawer = false),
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
                              InkWell(
                                onTap: () =>
                                    setState(() => _showChatDrawer = false),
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
                                        color:
                                            Colors.white.withValues(alpha: 0.55),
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
                                              margin:
                                                  const EdgeInsets.only(top: 2),
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                      horizontal: 10,
                                                      vertical: 6),
                                              decoration: BoxDecoration(
                                                color: m.isMe
                                                    ? const Color(0xFF2563EB)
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
                                    contentPadding: const EdgeInsets.symmetric(
                                        horizontal: 10, vertical: 8),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              IconButton.filled(
                                style: IconButton.styleFrom(
                                  backgroundColor: const Color(0xFF2563EB),
                                ),
                                onPressed: _sendChatMessage,
                                icon: const Icon(Icons.send_rounded, size: 16),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),

                // 6. Responsive Floating Glass Corporate Control Dock
                Positioned(
                  left: isMobile ? 8 : 16,
                  right: isMobile ? 8 : 16,
                  bottom: isMobile ? 12 : 20,
                  child: Center(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(isMobile ? 24 : 30),
                      child: BackdropFilter(
                        filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
                        child: Container(
                          padding: EdgeInsets.symmetric(
                            horizontal: isMobile ? 8 : 14,
                            vertical: isMobile ? 8 : 10,
                          ),
                          decoration: BoxDecoration(
                            color:
                                const Color(0xFF0F172A).withValues(alpha: 0.88),
                            borderRadius:
                                BorderRadius.circular(isMobile ? 24 : 30),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.16),
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.5),
                                blurRadius: 24,
                                offset: const Offset(0, 8),
                              ),
                            ],
                          ),
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                _dockBtn(
                                  compact: isMobile,
                                  icon: _micEnabled
                                      ? Icons.mic_rounded
                                      : Icons.mic_off_rounded,
                                  label: _micEnabled ? 'Mute' : 'Unmute',
                                  danger: !_micEnabled,
                                  onTap: _toggleMic,
                                ),
                                SizedBox(width: isMobile ? 6 : 8),
                                _dockBtn(
                                  compact: isMobile,
                                  icon: _camEnabled
                                      ? Icons.videocam_rounded
                                      : Icons.videocam_off_rounded,
                                  label: _camEnabled ? 'Camera' : 'Cam Off',
                                  danger: !_camEnabled,
                                  onTap: _toggleCam,
                                ),
                                SizedBox(width: isMobile ? 6 : 8),
                                _dockBtn(
                                  compact: isMobile,
                                  icon: _speakerOn
                                      ? Icons.volume_up_rounded
                                      : Icons.hearing_rounded,
                                  label: _speakerOn ? 'Speaker' : 'Earpiece',
                                  active: _speakerOn,
                                  onTap: _toggleSpeaker,
                                ),
                                SizedBox(width: isMobile ? 6 : 8),
                                _dockBtn(
                                  compact: isMobile,
                                  icon: Icons.cameraswitch_rounded,
                                  label: 'Flip',
                                  onTap: _flipCam,
                                ),
                                SizedBox(width: isMobile ? 6 : 8),
                                _dockBtn(
                                  compact: isMobile,
                                  icon: _screenShareEnabled
                                      ? Icons.stop_screen_share_rounded
                                      : Icons.present_to_all_rounded,
                                  label: _screenShareEnabled ? 'Stop' : 'Share',
                                  active: _screenShareEnabled,
                                  onTap: _toggleScreenShare,
                                ),
                                SizedBox(width: isMobile ? 8 : 12),
                                FilledButton.icon(
                                  style: FilledButton.styleFrom(
                                    backgroundColor: const Color(0xFFDC2626),
                                    foregroundColor: Colors.white,
                                    padding: EdgeInsets.symmetric(
                                      horizontal: isMobile ? 12 : 16,
                                      vertical: isMobile ? 11 : 14,
                                    ),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(18),
                                    ),
                                  ),
                                  onPressed: _endCall,
                                  icon: const Icon(Icons.call_end_rounded,
                                      size: 18),
                                  label: const Text(
                                    'End',
                                    style:
                                        TextStyle(fontWeight: FontWeight.w700),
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
              ],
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
            color: micOn ? const Color(0xFF34D399) : const Color(0xFFF87171),
          ),
          const SizedBox(width: 6),
          Icon(
            camOn ? Icons.videocam_rounded : Icons.videocam_off_rounded,
            size: 14,
            color: camOn ? const Color(0xFF34D399) : const Color(0xFFF87171),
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
            color: const Color(0xFF0F172A).withValues(alpha: 0.78),
            borderRadius: BorderRadius.circular(radius),
            border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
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
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: EdgeInsets.symmetric(
            horizontal: compact ? 8 : 10,
            vertical: compact ? 7 : 8,
          ),
          decoration: BoxDecoration(
            color: const Color(0xFF0F172A).withValues(alpha: 0.78),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, color: Colors.white, size: compact ? 16 : 18),
              if (badge != null) ...[
                const SizedBox(width: 4),
                Text(
                  badge,
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: compact ? 10.5 : 11.5,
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
  }) {
    final bg = danger
        ? const Color(0xFFDC2626).withValues(alpha: 0.25)
        : active
            ? const Color(0xFF2563EB)
            : Colors.white.withValues(alpha: 0.08);
    final fg = danger ? const Color(0xFFFCA5A5) : Colors.white;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: EdgeInsets.symmetric(
          horizontal: compact ? 8 : 11,
          vertical: compact ? 7 : 8,
        ),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: danger
                ? const Color(0xFFEF4444).withValues(alpha: 0.5)
                : Colors.white.withValues(alpha: 0.08),
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: fg, size: compact ? 18 : 20),
            const SizedBox(height: 2),
            Text(
              label,
              style: TextStyle(
                color: fg,
                fontSize: compact ? 9.5 : 10.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}