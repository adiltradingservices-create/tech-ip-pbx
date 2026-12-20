import 'dart:async';
import 'dart:io' show Platform;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../models/tenant_brand_config.dart';
import '../services/sip_webrtc_service.dart';

class ActiveAudioCallStage extends StatefulWidget {
  final SipWebRtcService sip;
  final String peerName;
  final String peerNumber;
  final String? crmCompany;
  final String? crmLastNote;
  final bool isIncomingRinging;
  final bool isConnected;
  final bool isRecording;
  final bool warmTransferActive;
  final TenantBrandConfig brand;
  final VoidCallback onMinimize;
  final VoidCallback onAnswer;
  final VoidCallback onHangup;
  final VoidCallback onToggleRecord;
  final VoidCallback onParkCall;
  final VoidCallback onTransfer;
  final VoidCallback? onUpgradeVideo;
  final VoidCallback? onSelectAudioOutput;
  final VoidCallback? onMergeWarmTransfer;
  final VoidCallback? onCancelWarmTransfer;

  const ActiveAudioCallStage({
    super.key,
    required this.sip,
    required this.peerName,
    required this.peerNumber,
    this.crmCompany,
    this.crmLastNote,
    required this.isIncomingRinging,
    required this.isConnected,
    this.isRecording = false,
    this.warmTransferActive = false,
    this.brand = const TenantBrandConfig(),
    required this.onMinimize,
    required this.onAnswer,
    required this.onHangup,
    required this.onToggleRecord,
    required this.onParkCall,
    required this.onTransfer,
    this.onUpgradeVideo,
    this.onSelectAudioOutput,
    this.onMergeWarmTransfer,
    this.onCancelWarmTransfer,
  });

  @override
  State<ActiveAudioCallStage> createState() => _ActiveAudioCallStageState();
}

class _ActiveAudioCallStageState extends State<ActiveAudioCallStage>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulseCtrl;
  Timer? _ticker;
  int _elapsedSeconds = 0;
  bool _showKeypad = false;
  String _dtmfBuffer = '';

  static const _keys = [
    {'d': '1', 's': ''},
    {'d': '2', 's': 'ABC'},
    {'d': '3', 's': 'DEF'},
    {'d': '4', 's': 'GHI'},
    {'d': '5', 's': 'JKL'},
    {'d': '6', 's': 'MNO'},
    {'d': '7', 's': 'PQRS'},
    {'d': '8', 's': 'TUV'},
    {'d': '9', 's': 'WXYZ'},
    {'d': '*', 's': ''},
    {'d': '0', 's': '+'},
    {'d': '#', 's': ''},
  ];

  @override
  void initState() {
    super.initState();
    _pulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    )..repeat(reverse: true);
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (widget.isConnected && mounted) {
        setState(() => _elapsedSeconds++);
      }
    });
  }

  @override
  void didUpdateWidget(covariant ActiveAudioCallStage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.isConnected && widget.isConnected) {
      _elapsedSeconds = 0;
    }
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _pulseCtrl.dispose();
    super.dispose();
  }

  String _formatTimer(int total) {
    final m = (total ~/ 60).toString().padLeft(2, '0');
    final s = (total % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final sip = widget.sip;
    final accent = widget.brand.primaryColor;
    final displayTitle = widget.peerName.trim().isNotEmpty
        ? widget.peerName.trim()
        : (widget.peerNumber.isNotEmpty ? widget.peerNumber : 'Unknown Caller');
    final initial = displayTitle
        .replaceAll('Ext ', '')
        .trim()
        .characters
        .firstOrNull
        ?.toUpperCase() ??
        'U';

    final statusLabel = widget.isIncomingRinging
        ? 'Incoming Enterprise Voice Call'
        : sip.isOnHold
            ? 'Call On Hold'
            : widget.isConnected
                ? 'HD Voice • ${_formatTimer(_elapsedSeconds)}'
                : 'Calling...';

    final useDesktopAudioPicker = kIsWeb || Platform.isWindows;

    return Container(
      decoration: const BoxDecoration(
        color: Color(0xFF0B1120),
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
        child: LayoutBuilder(
          builder: (context, constraints) {
            final isCompact = constraints.maxWidth < 420;
            final maxStageWidth = constraints.maxWidth > 540 ? 460.0 : constraints.maxWidth;

            return Center(
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: maxStageWidth),
                child: Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: isCompact ? 18 : 24,
                    vertical: 12,
                  ),
                  child: SingleChildScrollView(
                    child: Column(
                    children: [
                      // 1. Minimalist Enterprise Top Telemetry Bar
                      Row(
                        children: [
                          IconButton(
                            tooltip: 'Minimize Call',
                            onPressed: widget.onMinimize,
                            style: IconButton.styleFrom(
                              backgroundColor: Colors.white.withValues(alpha: 0.06),
                              foregroundColor: Colors.white,
                            ),
                            icon: const Icon(Icons.keyboard_arrow_down_rounded, size: 24),
                          ),
                          const SizedBox(height: 20),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.06),
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(
                                color: Colors.white.withValues(alpha: 0.08),
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.lock_rounded,
                                  size: 13,
                                  color: widget.isConnected
                                      ? const Color(0xFF10B981)
                                      : const Color(0xFF38BDF8),
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  statusLabel,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    fontFeatures: [FontFeature.tabularFigures()],
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 20),
                          Container(
                            padding: const EdgeInsets.all(9),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.06),
                              shape: BoxShape.circle,
                            ),
                            child: Icon(
                              Icons.signal_cellular_alt_rounded,
                              size: 16,
                              color: widget.isConnected
                                  ? const Color(0xFF10B981)
                                  : Colors.white54,
                            ),
                          ),
                        ],
                      ),

                      const SizedBox(height: 20),

                      // 2. Centered Caller Identity Stage
                      AnimatedBuilder(
                        animation: _pulseCtrl,
                        builder: (_, child) {
                          final activePulse = !widget.isConnected;
                          final scale = activePulse ? (1.0 + _pulseCtrl.value * 0.05) : 1.0;
                          return Transform.scale(scale: scale, child: child);
                        },
                        child: Container(
                          width: isCompact ? 88 : 104,
                          height: isCompact ? 88 : 104,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: const Color(0xFF1E293B),
                            border: Border.all(
                              color: widget.isConnected
                                  ? const Color(0xFF10B981).withValues(alpha: 0.45)
                                  : accent.withValues(alpha: 0.55),
                              width: 2,
                            ),
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            initial,
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: isCompact ? 34 : 40,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 18),
                      Text(
                        displayTitle,
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: isCompact ? 24 : 28,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.4,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        widget.crmCompany != null && widget.crmCompany!.isNotEmpty
                            ? '${widget.peerNumber} • ${widget.crmCompany}'
                            : widget.peerNumber,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.65),
                          fontSize: 13.5,
                          fontWeight: FontWeight.w500,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      if (widget.crmLastNote != null &&
                          widget.crmLastNote!.trim().isNotEmpty) ...[
                        const SizedBox(height: 10),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.05),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.08),
                            ),
                          ),
                          child: Text(
                            widget.crmLastNote!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.75),
                              fontSize: 12,
                            ),
                          ),
                        ),
                      ],

                      if (widget.warmTransferActive && widget.isConnected) ...[
                        const SizedBox(height: 14),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            FilledButton.icon(
                              style: FilledButton.styleFrom(
                                backgroundColor: const Color(0xFF10B981),
                                foregroundColor: Colors.white,
                              ),
                              onPressed: widget.onMergeWarmTransfer,
                              icon: const Icon(Icons.call_merge_rounded, size: 17),
                              label: const Text('Merge 3-Way'),
                            ),
                            const SizedBox(width: 10),
                            OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(
                                foregroundColor: Colors.white,
                                side: BorderSide(
                                  color: Colors.white.withValues(alpha: 0.25),
                                ),
                              ),
                              onPressed: widget.onCancelWarmTransfer,
                              icon: const Icon(Icons.undo_rounded, size: 17),
                              label: const Text('Cancel'),
                            ),
                          ],
                        ),
                      ],

                      const SizedBox(height: 20),

                      // 3. Incoming Ringing Decision OR 3x2 Ergonomic UCaaS Control Grid
                      if (widget.isIncomingRinging) ...[
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                          children: [
                            _roundCallAction(
                              icon: Icons.call_end_rounded,
                              label: 'Decline',
                              bg: const Color(0xFFDC2626),
                              size: 68,
                              onTap: widget.onHangup,
                            ),
                            _roundCallAction(
                              icon: Icons.call_rounded,
                              label: 'Answer',
                              bg: const Color(0xFF16A34A),
                              size: 68,
                              onTap: widget.onAnswer,
                            ),
                          ],
                        ),
                      ] else if (_showKeypad) ...[
                        // Clean In-Call DTMF Pad
                        Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: const Color(0xFF111827),
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.08),
                            ),
                          ),
                          child: Column(
                            children: [
                              Row(
                                children: [
                                  const SizedBox(width: 36),
                                  Expanded(
                                    child: Text(
                                      _dtmfBuffer.isEmpty ? 'Enter Digits' : _dtmfBuffer,
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        color: _dtmfBuffer.isEmpty
                                            ? Colors.white38
                                            : Colors.white,
                                        fontSize: 18,
                                        fontWeight: FontWeight.w700,
                                        letterSpacing: 2.0,
                                        fontFeatures: const [
                                          FontFeature.tabularFigures()
                                        ],
                                      ),
                                    ),
                                  ),
                                  TextButton(
                                    onPressed: () => setState(() => _showKeypad = false),
                                    child: const Text('Hide'),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              GridView.builder(
                                shrinkWrap: true,
                                physics: const NeverScrollableScrollPhysics(),
                                itemCount: _keys.length,
                                gridDelegate:
                                    const SliverGridDelegateWithFixedCrossAxisCount(
                                  crossAxisCount: 3,
                                  mainAxisSpacing: 8,
                                  crossAxisSpacing: 8,
                                  childAspectRatio: 2.2,
                                ),
                                itemBuilder: (_, i) {
                                  final k = _keys[i];
                                  return InkWell(
                                    onTap: () {
                                      final d = k['d']!;
                                      sip.sendDtmf(d);
                                      setState(() => _dtmfBuffer += d);
                                    },
                                    borderRadius: BorderRadius.circular(12),
                                    child: Container(
                                      decoration: BoxDecoration(
                                        color: const Color(0xFF1E293B),
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                      alignment: Alignment.center,
                                      child: Text(
                                        k['d']!,
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 20,
                                          fontWeight: FontWeight.w600,
                                          fontFeatures: [
                                            FontFeature.tabularFigures()
                                          ],
                                        ),
                                      ),
                                    ),
                                  );
                                },
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 22),
                        _roundCallAction(
                          icon: Icons.call_end_rounded,
                          label: 'End Call',
                          bg: const Color(0xFFDC2626),
                          size: 66,
                          onTap: widget.onHangup,
                        ),
                      ] else ...[
                        // Standard 3x2 Multinational Control Matrix
                        GridView.count(
                          crossAxisCount: 3,
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          mainAxisSpacing: 14,
                          crossAxisSpacing: 14,
                          childAspectRatio: isCompact ? 1.18 : 1.32,
                          children: [
                            _gridControlTile(
                              icon: sip.isMuted
                                  ? Icons.mic_off_rounded
                                  : Icons.mic_rounded,
                              label: sip.isMuted ? 'Unmute' : 'Mute',
                              active: sip.isMuted,
                              activeColor: const Color(0xFFDC2626),
                              onTap: sip.toggleMute,
                            ),
                            _gridControlTile(
                              icon: Icons.dialpad_rounded,
                              label: 'Keypad',
                              enabled: widget.isConnected,
                              onTap: () => setState(() => _showKeypad = true),
                            ),
                            _gridControlTile(
                              icon: useDesktopAudioPicker
                                  ? Icons.headphones_rounded
                                  : (sip.isSpeakerOn
                                      ? Icons.volume_up_rounded
                                      : Icons.hearing_rounded),
                              label: useDesktopAudioPicker
                                  ? 'Audio'
                                  : (sip.isSpeakerOn ? 'Speaker' : 'Earpiece'),
                              active: !useDesktopAudioPicker && sip.isSpeakerOn,
                              activeColor: accent,
                              onTap: useDesktopAudioPicker
                                  ? (widget.onSelectAudioOutput ?? () {})
                                  : sip.toggleSpeakerphone,
                            ),
                            _gridControlTile(
                              icon: sip.isOnHold
                                  ? Icons.play_arrow_rounded
                                  : Icons.pause_rounded,
                              label: sip.isOnHold ? 'Resume' : 'Hold',
                              enabled: widget.isConnected,
                              active: sip.isOnHold,
                              activeColor: const Color(0xFFD97706),
                              onTap: sip.toggleHold,
                            ),
                            _gridControlTile(
                              icon: Icons.phone_forwarded_rounded,
                              label: 'Transfer',
                              enabled: widget.isConnected,
                              onTap: widget.onTransfer,
                            ),
                            _gridControlTile(
                              icon: Icons.videocam_rounded,
                              label: 'Video',
                              enabled: widget.isConnected &&
                                  widget.brand.features.enableHdVideo &&
                                  widget.onUpgradeVideo != null,
                              activeColor: accent,
                              onTap: widget.onUpgradeVideo ?? () {},
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        // Secondary Compact Action Strip (Record / Park)
                        if (widget.isConnected &&
                            (widget.brand.features.enableCallRecording ||
                                widget.brand.features.enableCallPark))
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              if (widget.brand.features.enableCallRecording)
                                _secondaryPill(
                                  icon: Icons.fiber_manual_record_rounded,
                                  label: widget.isRecording ? 'Recording' : 'Record',
                                  active: widget.isRecording,
                                  activeColor: const Color(0xFFDC2626),
                                  onTap: widget.onToggleRecord,
                                ),
                              if (widget.brand.features.enableCallRecording &&
                                  widget.brand.features.enableCallPark)
                                const SizedBox(width: 10),
                              if (widget.brand.features.enableCallPark)
                                _secondaryPill(
                                  icon: Icons.local_parking_rounded,
                                  label: 'Park Call',
                                  onTap: widget.onParkCall,
                                ),
                            ],
                          ),
                        const SizedBox(height: 22),
                        _roundCallAction(
                          icon: Icons.call_end_rounded,
                          label: 'End Call',
                          bg: const Color(0xFFDC2626),
                          size: 66,
                          onTap: widget.onHangup,
                        ),
                      ],
                      const SizedBox(height: 10),
                    ],
                  ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _gridControlTile({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
    bool enabled = true,
    bool active = false,
    Color activeColor = const Color(0xFF2563EB),
  }) {
    final bg = active
        ? activeColor
        : Colors.white.withValues(alpha: enabled ? 0.06 : 0.025);
    final fg = enabled ? Colors.white : Colors.white30;

    return InkWell(
      onTap: enabled ? onTap : null,
      borderRadius: BorderRadius.circular(18),
      child: Container(
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: active
                ? activeColor
                : Colors.white.withValues(alpha: enabled ? 0.08 : 0.03),
          ),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, color: fg, size: 24),
            const SizedBox(height: 7),
            Text(
              label,
              style: TextStyle(
                color: fg,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _secondaryPill({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
    bool active = false,
    Color activeColor = const Color(0xFF2563EB),
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
        decoration: BoxDecoration(
          color: active
              ? activeColor.withValues(alpha: 0.22)
              : Colors.white.withValues(alpha: 0.05),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: active
                ? activeColor
                : Colors.white.withValues(alpha: 0.10),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 14,
              color: active ? activeColor : Colors.white70,
            ),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                color: active ? Colors.white : Colors.white70,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _roundCallAction({
    required IconData icon,
    required String label,
    required Color bg,
    required double size,
    required VoidCallback onTap,
  }) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        InkWell(
          onTap: onTap,
          customBorder: const CircleBorder(),
          child: Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              color: bg,
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(
                  color: bg.withValues(alpha: 0.35),
                  blurRadius: 16,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: Icon(icon, color: Colors.white, size: 28),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          label,
          style: const TextStyle(
            color: Colors.white70,
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }
}
