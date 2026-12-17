import 'package:shared_preferences/shared_preferences.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:sip_ua/sip_ua.dart';
import '../models/tenant_brand_config.dart';
import '../services/pbx_api_service.dart';
import '../services/sip_webrtc_service.dart';
import '../widgets/active_audio_call_screen.dart';
import '../widgets/livekit_video_room_sheet.dart';
import '../theme/corporate_theme.dart';
import 'recents_screen.dart';
import 'voicemail_inbox_view.dart';

class SoftphoneScreen extends StatefulWidget {
  final PbxApiService api;
  final SipWebRtcService sipService;
  final Map<String, dynamic>? extensionAuth;
  final List<dynamic> extensions;
  final VoidCallback? onSyncRequested;
  final TenantBrandConfig brandConfig;
  final bool isExtensionUser;
  final void Function(Map<String, dynamic>)? onExtensionChanged;

  const SoftphoneScreen({
    super.key,
    required this.api,
    required this.sipService,
    this.extensionAuth,
    this.extensions = const [],
    this.onSyncRequested,
    this.brandConfig = const TenantBrandConfig(),
    this.isExtensionUser = false,
    this.onExtensionChanged,
  });

  @override
  State<SoftphoneScreen> createState() => _SoftphoneScreenState();
}

class _SoftphoneScreenState extends State<SoftphoneScreen>
    with SingleTickerProviderStateMixin {
  final _dialController = TextEditingController();
  final _wssCtrl = TextEditingController(text: 'wss://pbx.techskoop.my:7443');
  final _domainCtrl =
      TextEditingController(text: 'pbx.techskoop.my');
  final _extCtrl = TextEditingController();
  final _passCtrl = TextEditingController();
  final _webhookCtrl = TextEditingController();

  late final AnimationController _pulseCtrl;
  Timer? _callTicker;
  int _elapsedSeconds = 0;
  bool _showInCallKeypad = false;
  bool _callMinimized = false;
  bool _isRecordingCall = false;
  bool _warmTransferActive = false;
  String _presence = 'Available';
  bool _dndEnabled = false;
  int _mobileSubTab = 0; // 0 = Keypad, 1 = Recents, 2 = Directory, 3 = V-Mail

  bool _wasCallConnected = false;
  String _lastConnectedPeer = '';
  String _lastCallDirection = 'outbound';
  int _lastConnectedDuration = 0;
  String? _lookedUpPeer;
  Map<String, dynamic>? _callerCrmInfo;


  Future<void> _openLiveKitRoom({
    required String roomName,
    required String peerLabel,
    String? notifyExtension,
    bool isOutgoingCall = false,
  }) async {
    final myExt = _extCtrl.text.trim().isNotEmpty ? _extCtrl.text.trim() : '101';
    final res = await widget.api.requestLiveKitToken(
      roomName: roomName,
      participantIdentity: myExt,
      participantName: 'Ext $myExt',
    );
    final token = (res['token'] ?? '').toString();
    final url = (res['url'] ?? 'wss://livekit.techskoop.my').toString();
    if (token.isEmpty) throw Exception('Empty LiveKit token returned');

    if (notifyExtension != null && notifyExtension.isNotEmpty) {
      widget.sipService.sendLiveKitSignal(notifyExtension, {
        'type': 'livekit_invite',
        'room': roomName,
        'from': myExt,
      });
    }

    final ctrl = LiveKitRoomController();
    _activeLiveKitController = ctrl;
    _activeLiveKitRoom = roomName;
    widget.sipService.isBusyInExternalCall = true;
    if (!mounted) return;
    LiveKitCallWindowManager.open(
      context,
      url: url,
      token: token,
      roomName: roomName,
      peerLabel: peerLabel,
      isOutgoingCall: isOutgoingCall,
      controller: ctrl,
      brand: widget.brandConfig,
      onHangupSignal: (notifyExtension != null && notifyExtension.isNotEmpty)
          ? () {
              widget.sipService.sendLiveKitSignal(notifyExtension, {
                'type': 'livekit_hangup',
                'room': roomName,
                'from': myExt,
              });
            }
          : null,
      onCallEnded: () {
        widget.sipService.isBusyInExternalCall = false;
        if (_activeLiveKitRoom == roomName) {
          _activeLiveKitController = null;
          _activeLiveKitRoom = null;
        }
      },
    );
  }

  Future<void> _startLiveKitVideoCall(String targetExt) async {
    final cleanTarget = targetExt.trim();
    if (cleanTarget.isEmpty) return;
    final myExt = _extCtrl.text.trim().isNotEmpty ? _extCtrl.text.trim() : '101';
    final roomName = 'ts_vid_${myExt}_${cleanTarget}_${DateTime.now().millisecondsSinceEpoch}';
    try {
      await _openLiveKitRoom(
        roomName: roomName,
        peerLabel: 'Ext $cleanTarget',
        notifyExtension: cleanTarget,
        isOutgoingCall: true,
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('HD Video error: $e')),
      );
    }
  }

  Future<void> _upgradeActiveCallToLiveKitVideo(SipWebRtcService sip) async {
    final rawPeer = sip.remoteIdentity.trim();
    final peer = rawPeer.contains('@') ? rawPeer.split('@').first.trim() : rawPeer;
    if (peer.isEmpty) return;
    final myExt = _extCtrl.text.trim().isNotEmpty ? _extCtrl.text.trim() : '101';
    final roomName = 'ts_esc_${myExt}_${peer}_${DateTime.now().millisecondsSinceEpoch}';
    try {
      // Open LiveKit room and send invite FIRST while SIP audio remains alive
      await _openLiveKitRoom(
        roomName: roomName,
        peerLabel: 'Ext $peer',
        notifyExtension: peer,
        isOutgoingCall: true,
      );
      // Gracefully end the legacy SIP audio leg once LiveKit HD Video room is open
      await Future<void>.delayed(const Duration(milliseconds: 600));
      if (sip.activeCall != null) {
        sip.hangup();
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Video upgrade error: $e')),
      );
    }
  }

  Future<void> _showVideoMeetingHubDialog() async {
    final roomCtrl = TextEditingController();
    final myExt = _extCtrl.text.trim().isNotEmpty ? _extCtrl.text.trim() : '101';
    final action = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.video_call_rounded, color: Color(0xFF2563EB)),
            SizedBox(width: 8),
            Text('HD Video Meeting Room'),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Start an instant multi-party LiveKit HD video room or enter an existing Room ID to join.',
              style: TextStyle(fontSize: 13),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: roomCtrl,
              decoration: const InputDecoration(
                labelText: 'Room ID (leave blank for instant room)',
                hintText: 'e.g. ts_meet_101_...',
                prefixIcon: Icon(Icons.meeting_room_rounded),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton.icon(
            onPressed: () => Navigator.of(ctx).pop('go'),
            icon: const Icon(Icons.videocam_rounded, size: 18),
            label: const Text('Launch Room'),
          ),
        ],
      ),
    );
    if (action != 'go' || !mounted) return;
    final customRoom = roomCtrl.text.trim().replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '');
    final roomName = customRoom.isNotEmpty
        ? customRoom
        : 'ts_meet_${myExt}_${DateTime.now().millisecondsSinceEpoch}';
    try {
      await _openLiveKitRoom(
        roomName: roomName,
        peerLabel: 'Meeting ($roomName)',
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Meeting room error: $e')),
      );
    }
  }

  Future<void> _handleIncomingLiveKitSignal(Map<String, dynamic> payload) async {
    final type = payload['type']?.toString() ?? '';
    final roomName = payload['room']?.toString() ?? '';
    final fromExt = payload['from']?.toString() ?? 'Unknown';
    if (roomName.isEmpty || !mounted) return;

    if (type == 'livekit_decline' || type == 'livekit_hangup') {
      widget.sipService.stopExternalRingAlert();
      if (_activeLiveKitRoom == roomName) {
        _activeLiveKitController?.closeFromRemote(reason: type);
        if (type == 'livekit_decline' && mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Ext $fromExt declined the video call')),
          );
        }
      }
      return;
    }

    if (type != 'livekit_invite') return;

    if (LiveKitCallWindowManager.isCallOpen || _activeLiveKitRoom != null) {
      if (_activeLiveKitRoom != roomName) {
        final myExtBusy = _extCtrl.text.trim().isNotEmpty ? _extCtrl.text.trim() : '102';
        widget.sipService.sendLiveKitSignal(fromExt, {
          'type': 'livekit_decline',
          'room': roomName,
          'from': myExtBusy,
          'reason': 'busy',
        });
      }
      return;
    }

    // Seamless in-call audio -> video escalation: auto-bridge without re-ringing or dropping the call
    final cleanFrom = fromExt.contains('@') ? fromExt.split('@').first.trim() : fromExt.trim();
    final activeRemote = widget.sipService.remoteIdentity.trim();
    final cleanActiveRemote = activeRemote.contains('@')
        ? activeRemote.split('@').first.trim()
        : activeRemote;
    if (roomName.startsWith('ts_esc_') &&
        widget.sipService.activeCall != null &&
        cleanActiveRemote == cleanFrom) {
      try {
        await _openLiveKitRoom(
          roomName: roomName,
          peerLabel: 'Ext $cleanFrom',
          notifyExtension: cleanFrom,
        );
        await Future<void>.delayed(const Duration(milliseconds: 500));
        if (widget.sipService.activeCall != null) {
          widget.sipService.hangup();
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Video escalation error: $e')),
          );
        }
      }
      return;
    }

    await widget.sipService.startExternalRingAlert(
      callerLabel: 'Ext $fromExt',
      subtitle: 'Incoming HD Video Call',
    );
    if (!mounted) return;
    final incomingCtrl = LiveKitRoomController();
    _activeLiveKitController = incomingCtrl;
    _activeLiveKitRoom = roomName;
    bool? accept;
    try {
      accept = await Navigator.of(context).push<bool>(
        MaterialPageRoute(
          fullscreenDialog: true,
          builder: (_) => IncomingLiveKitCallScreen(
            callerLabel: 'Ext $fromExt',
            roomName: roomName,
            onStopRingtone: widget.sipService.stopExternalRingAlert,
            controller: incomingCtrl,
          ),
        ),
      );
    } finally {
      if (_activeLiveKitRoom == roomName) {
        _activeLiveKitController = null;
        _activeLiveKitRoom = null;
      }
    }
    widget.sipService.stopExternalRingAlert();

    final myExt = _extCtrl.text.trim().isNotEmpty ? _extCtrl.text.trim() : '102';
    if (accept != true) {
      widget.sipService.sendLiveKitSignal(fromExt, {
        'type': 'livekit_decline',
        'room': roomName,
        'from': myExt,
      });
      return;
    }

    try {
      await _openLiveKitRoom(
        roomName: roomName,
        peerLabel: 'Ext $fromExt',
        notifyExtension: fromExt,
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to join video room: $e')),
      );
    }
  }
  LiveKitRoomController? _activeLiveKitController;
  String? _activeLiveKitRoom;

  static const _dialKeys = [
    {'digit': '1', 'sub': ''},
    {'digit': '2', 'sub': 'ABC'},
    {'digit': '3', 'sub': 'DEF'},
    {'digit': '4', 'sub': 'GHI'},
    {'digit': '5', 'sub': 'JKL'},
    {'digit': '6', 'sub': 'MNO'},
    {'digit': '7', 'sub': 'PQRS'},
    {'digit': '8', 'sub': 'TUV'},
    {'digit': '9', 'sub': 'WXYZ'},
    {'digit': '*', 'sub': ''},
    {'digit': '0', 'sub': '+'},
    {'digit': '#', 'sub': ''},
  ];

  void _syncAuthFields() {
    final ext = widget.extensionAuth;
    if (ext != null) {
      if (ext['extension_number'] != null &&
          ext['extension_number'].toString().isNotEmpty) {
        _extCtrl.text = ext['extension_number'].toString();
      }
      if (ext['sip_domain'] != null &&
          ext['sip_domain'].toString().isNotEmpty) {
        _domainCtrl.text = ext['sip_domain'].toString();
      }
      if (ext['sip_password'] != null &&
          ext['sip_password'].toString().isNotEmpty) {
        _passCtrl.text = ext['sip_password'].toString();
      }
    } else if (_passCtrl.text.isEmpty && widget.extensions.isNotEmpty) {
      for (final item in widget.extensions) {
        if (item is Map &&
            item['extension_number']?.toString() == _extCtrl.text.trim()) {
          if (item['sip_domain'] != null) {
            _domainCtrl.text = item['sip_domain'].toString();
          }
          if (item['sip_password'] != null) {
            _passCtrl.text = item['sip_password'].toString();
          }
          break;
        }
      }
    }
  }

  @override
  void didUpdateWidget(covariant SoftphoneScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.extensionAuth != oldWidget.extensionAuth ||
        widget.extensions != oldWidget.extensions) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _syncAuthFields();
      });
    }
  }

  @override
  void initState() {
    super.initState();
    _syncAuthFields();
    widget.api.getCrmWebhookUrl().then((u) {
      if (mounted) _webhookCtrl.text = u;
    });
    widget.sipService.onLiveKitSignal = _handleIncomingLiveKitSignal;
    _pulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    )..repeat(reverse: true);
    _callTicker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      final sip = widget.sipService;

      if (sip.activeCall != null &&
          sip.remoteIdentity.isNotEmpty &&
          _lookedUpPeer != sip.remoteIdentity) {
        _lookedUpPeer = sip.remoteIdentity;
        widget.api.lookupCallerCrm(sip.remoteIdentity).then((info) {
          if (mounted) setState(() => _callerCrmInfo = info);
        });
      } else if (sip.activeCall == null && _lookedUpPeer != null) {
        _lookedUpPeer = null;
        _callerCrmInfo = null;
      }

      if (sip.isCallConnected) {
        setState(() {
          _elapsedSeconds++;
          _wasCallConnected = true;
          _lastConnectedPeer = sip.remoteIdentity;
          _lastCallDirection = sip.isIncomingCall ? 'inbound' : 'outbound';
          _lastConnectedDuration = _elapsedSeconds;
        });
      } else {
        if (_wasCallConnected && sip.activeCall == null) {
          final peer = _lastConnectedPeer;
          final dir = _lastCallDirection;
          final dur = _lastConnectedDuration;
          _wasCallConnected = false;
          _lastConnectedDuration = 0;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && peer.isNotEmpty) {
              _showPostCallDispositionDialog(
                peer: peer,
                direction: dir,
                durationSeconds: dur,
              );
            }
          });
        }
        if (_elapsedSeconds != 0 ||
            _showInCallKeypad ||
            _isRecordingCall ||
            _warmTransferActive) {
          setState(() {
            _elapsedSeconds = 0;
            _showInCallKeypad = false;
            _isRecordingCall = false;
            _warmTransferActive = false;
          });
        }
      }
    });
  }

  String _formatTimer(int secs) {
    final m = (secs ~/ 60).toString().padLeft(2, '0');
    final s = (secs % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  Future<void> _sendDtmfSequence(String sequence, {int gapMs = 140}) async {
    for (int i = 0; i < sequence.length; i++) {
      widget.sipService.sendDtmf(sequence[i]);
      if (i < sequence.length - 1) {
        await Future<void>.delayed(Duration(milliseconds: gapMs));
      }
    }
  }

  void _toggleCallRecording() {
    widget.sipService.sendDtmf('*');
    Future<void>.delayed(const Duration(milliseconds: 140), () {
      widget.sipService.sendDtmf('2');
    });
    setState(() => _isRecordingCall = !_isRecordingCall);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          _isRecordingCall
              ? 'Call recording started (*2)'
              : 'Call recording stopped (*2)',
        ),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  void _parkActiveCall() {
    widget.sipService.blindTransfer('*5900');
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Parking call into Valet Park (*5900)...'),
      ),
    );
  }

  void _toggleServerDnd(bool enabled, {String? customPresence}) {
    setState(() {
      _dndEnabled = enabled;
      _presence = customPresence ?? (enabled ? 'Do Not Disturb' : 'Available');
    });
    if (widget.sipService.registrationState ==
            RegistrationStateEnum.REGISTERED &&
        widget.sipService.activeCall == null) {
      widget.sipService.dial(enabled ? '*78' : '*79');
    }
  }

  Future<void> _connectManualSip() async {
    final extNum = _extCtrl.text.trim();
    final sipPass = _passCtrl.text.trim();
    final domain = _domainCtrl.text.trim();
    if (widget.isExtensionUser) return;
    final wss = _wssCtrl.text.trim();
    if (extNum.isEmpty || sipPass.isEmpty || domain.isEmpty || wss.isEmpty) {
      return;
    }

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('techskoop_bound_extension', extNum);
    await prefs.setString('techskoop_bound_domain', domain);

    final nextAuth = <String, dynamic>{
      'extension_number': extNum,
      'sip_password': sipPass,
      'sip_domain': domain,
      'display_name': 'Ext $extNum',
    };

    widget.onExtensionChanged?.call(nextAuth);

    widget.sipService.connectFromProvisionedConfig(
      webrtcConfig: {
        'wss_url': wss,
        'sip_domain': domain,
        'ice_servers': [
          {
            'urls': ['stun:stun.l.google.com:19302']
          }
        ],
      },
      extensionAuth: nextAuth,
    );
  }

  void _pressDigit(String digit) {
    if (widget.sipService.activeCall != null) {
      widget.sipService.sendDtmf(digit);
    } else {
      setState(() {
        _dialController.text += digit;
      });
    }
  }

  Future<void> _showNetworkSelfTestDialog() async {
    final sw = Stopwatch()..start();
    final boot = await widget.api.fetchBootstrap();
    sw.stop();
    final rttMs = sw.elapsedMilliseconds;
    final isReg =
        widget.sipService.registrationState == RegistrationStateEnum.REGISTERED;
    final hasIce = boot.iceServers.isNotEmpty;
    final mos = !isReg
        ? '1.0 (Offline)'
        : (rttMs < 150
            ? '4.4 / 5.0 (HD Voice Ready)'
            : (rttMs < 350 ? '4.0 / 5.0 (Good)' : '3.3 / 5.0 (High Latency)'));

    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Row(
          children: [
            Icon(Icons.network_check_rounded, color: CorporateTheme.brandCyan),
            SizedBox(width: 10),
            Text('Network & Echo Self-Test'),
          ],
        ),
        content: SizedBox(
          width: 400,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  isReg ? Icons.check_circle : Icons.error_outline,
                  color: isReg ? Colors.green : Colors.redAccent,
                ),
                title: const Text('SIP / WebRTC WSS Registration'),
                subtitle: Text(
                  isReg
                      ? 'Registered on ${boot.sipDomain} (${boot.wssUrl})'
                      : widget.sipService.statusMessage,
                ),
              ),
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  rttMs < 400 ? Icons.speed : Icons.warning_amber_rounded,
                  color: rttMs < 400 ? Colors.green : Colors.orange,
                ),
                title: Text('API & Bootstrap Latency: $rttMs ms'),
                subtitle: Text('Estimated Call Quality (MOS): $mos'),
              ),
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  hasIce ? Icons.security : Icons.warning_amber_rounded,
                  color: hasIce ? Colors.green : Colors.orange,
                ),
                title: const Text('STUN / TURN NAT Traversal'),
                subtitle: Text(
                  hasIce
                      ? '${boot.iceServers.length} ICE server(s) active'
                      : 'No ICE servers configured',
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Close'),
          ),
          FilledButton.icon(
            onPressed: !isReg
                ? null
                : () {
                    Navigator.of(ctx).pop();
                    _dialController.text = '*9196';
                    widget.sipService.dial('*9196');
                  },
            icon: const Icon(Icons.hearing_rounded, size: 18),
            label: const Text('Dial *9196 Echo Test'),
          ),
        ],
      ),
    );
  }

  Future<void> _showSipProvisionSheet() async {
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Row(
          children: [
            Icon(Icons.settings_ethernet, color: CorporateTheme.brandBlue),
            SizedBox(width: 10),
            Text('SIP / WSS & CRM Settings'),
          ],
        ),
        content: SizedBox(
          width: 420,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: _domainCtrl,
                  decoration: const InputDecoration(labelText: 'SIP Domain'),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _extCtrl,
                        decoration:
                            const InputDecoration(labelText: 'Extension'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: _passCtrl,
                        obscureText: true,
                        decoration:
                            const InputDecoration(labelText: 'SIP Password'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _wssCtrl,
                  decoration:
                      const InputDecoration(labelText: 'WSS Server URL'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _webhookCtrl,
                  decoration: const InputDecoration(
                    labelText: 'CRM Call Log Webhook URL (Optional)',
                    hintText: 'https://your-crm.com/api/pbx-webhook',
                  ),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),
          FilledButton.icon(
            onPressed: () {
              widget.api.saveCrmWebhookUrl(_webhookCtrl.text);
              _connectManualSip();
              Navigator.pop(ctx);
            },
            icon: const Icon(Icons.sync, size: 18),
            label: const Text('Save & Re-Register'),
          ),
        ],
      ),
    );
  }

  Future<void> _showPostCallDispositionDialog({
    required String peer,
    required String direction,
    required int durationSeconds,
  }) async {
    final notesCtrl = TextEditingController();
    final contactCtrl = TextEditingController(
      text: _callerCrmInfo?['contact_name']?.toString() ?? '',
    );
    String selectedTag = 'Sales Inquiry';
    const tags = [
      'Sales Inquiry',
      'Technical Support',
      'Follow-Up Required',
      'Resolved',
      'Voicemail Left',
    ];

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: Row(
            children: [
              const Icon(
                Icons.assignment_turned_in_rounded,
                color: CorporateTheme.brandCyan,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Log Call • $peer (${durationSeconds}s)',
                  style: const TextStyle(fontSize: 16),
                ),
              ),
            ],
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final t in tags)
                      ChoiceChip(
                        label: Text(t, style: const TextStyle(fontSize: 12)),
                        selected: selectedTag == t,
                        onSelected: (_) => setDlgState(() => selectedTag = t),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: contactCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Contact / Company Name (Optional)',
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: notesCtrl,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    labelText: 'Call Summary & Action Items',
                    hintText: 'e.g. Requested quotation for 16-channel CCTV...',
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Skip'),
            ),
            FilledButton.icon(
              onPressed: () async {
                await widget.api.submitCallDisposition(
                  peer: peer,
                  direction: direction,
                  durationSeconds: durationSeconds,
                  disposition: selectedTag,
                  notes: notesCtrl.text,
                  contactName: contactCtrl.text,
                  sipDomain: widget.extensionAuth?['sip_domain']?.toString() ??
                      _domainCtrl.text.trim(),
                  extension:
                      widget.extensionAuth?['extension_number']?.toString() ??
                          _extCtrl.text.trim(),
                );
                if (ctx.mounted) Navigator.pop(ctx);
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('Call logged as $selectedTag')),
                  );
                }
              },
              icon: const Icon(Icons.check, size: 18),
              label: const Text('Save to CRM'),
            ),
          ],
        ),
      ),
    );
    notesCtrl.dispose();
    contactCtrl.dispose();
  }

  void _openVisualVoicemailModal() {
    final extNum = widget.extensionAuth?['extension_number']?.toString() ??
        _extCtrl.text.trim();
    final dom = widget.extensionAuth?['sip_domain']?.toString() ??
        _domainCtrl.text.trim();
    showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        child: SizedBox(
          width: 460,
          height: 480,
          child: VoicemailInboxView(
            api: widget.api,
            sipService: widget.sipService,
            sipDomain: dom,
            extensionNumber: extNum,
            onCallStarted: () => Navigator.pop(ctx),
          ),
        ),
      ),
    );
  }

  Future<void> _showTransferDialog() async {
    final transferCtrl = TextEditingController();
    bool isWarm = false;

    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: const Text('Transfer Active Call'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(
                    value: false,
                    label: Text('Blind'),
                    icon: Icon(Icons.phone_forwarded, size: 16),
                  ),
                  ButtonSegment(
                    value: true,
                    label: Text('Attended (Warm)'),
                    icon: Icon(Icons.support_agent, size: 16),
                  ),
                ],
                selected: {isWarm},
                onSelectionChanged: (s) =>
                    setDialogState(() => isWarm = s.first),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: transferCtrl,
                autofocus: true,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(
                  labelText: 'Target Extension or Number',
                  hintText: 'e.g. 102',
                  prefixIcon: Icon(Icons.dialpad),
                ),
              ),
              if (isWarm) ...[
                const SizedBox(height: 10),
                const Text(
                  'Speaks with target first (*4). Press 0 during consultation for 3-way conference or # to cancel.',
                  style:
                      TextStyle(fontSize: 11.5, color: CorporateTheme.slate500),
                ),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, {
                'target': transferCtrl.text.trim(),
                'warm': isWarm,
              }),
              child: Text(isWarm ? 'Consult Target' : 'Transfer Now'),
            ),
          ],
        ),
      ),
    );
    transferCtrl.dispose();

    final target = result?['target']?.toString() ?? '';
    final warm = result?['warm'] == true;
    if (target.isEmpty) return;

    if (warm) {
      setState(() => _warmTransferActive = true);
      await _sendDtmfSequence('*4');
      await Future<void>.delayed(const Duration(milliseconds: 500));
      await _sendDtmfSequence(target);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Consulting $target (*4)... Tap Merge (0) or Cancel (#) on call stage.',
            ),
          ),
        );
      }
    } else {
      widget.sipService.blindTransfer(target);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Blind transferring call to $target...')),
        );
      }
    }
  }

  Future<void> _showAudioOutputPicker(
    BuildContext context,
    SipWebRtcService sip,
  ) async {
    final devices = await sip.getAudioOutputDevices();
    if (!context.mounted) return;

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Row(
          children: [
            Icon(Icons.headphones_rounded, color: CorporateTheme.brandCyan),
            SizedBox(width: 8),
            Text('Select Audio Output'),
          ],
        ),
        content: SizedBox(
          width: 360,
          child: devices.isEmpty
              ? const Text(
                  'No alternate output devices reported by this browser or OS. Default system output is active.',
                  style: TextStyle(fontSize: 13),
                )
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final d in devices)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(
                          d.deviceId == sip.selectedAudioOutputId
                              ? Icons.radio_button_checked
                              : Icons.radio_button_unchecked,
                          color: d.deviceId == sip.selectedAudioOutputId
                              ? CorporateTheme.brandCyan
                              : null,
                        ),
                        title: Text(
                          d.label.isNotEmpty
                              ? d.label
                              : 'Output ()',
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        onTap: () async {
                          await sip.selectAudioOutput(
                            d.deviceId,
                            label: d.label,
                          );
                          if (ctx.mounted) Navigator.pop(ctx);
                        },
                      ),
                  ],
                ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    _pulseCtrl.dispose();
    _callTicker?.cancel();
    _dialController.dispose();
    _wssCtrl.dispose();
    _domainCtrl.dispose();
    _extCtrl.dispose();
    _passCtrl.dispose();
    _webhookCtrl.dispose();
    super.dispose();
  }

  Color _presenceColor(String state) {
    switch (state) {
      case 'Available':
        return const Color(0xFF10B981);
      case 'Busy':
        return const Color(0xFFEF4444);
      case 'Do Not Disturb':
        return const Color(0xFFDC2626);
      default:
        return const Color(0xFFF59E0B);
    }
  }

  @override
  Widget build(BuildContext context) {
    final compact = CorporateTheme.isCompactPhone(context);
    final pad = CorporateTheme.pagePadding(context);

    return AnimatedBuilder(
      animation: widget.sipService,
      builder: (context, _) {
        final sip = widget.sipService;
        final isRegistered =
            sip.registrationState == RegistrationStateEnum.REGISTERED;
        final inCall = sip.activeCall != null;
        if (!inCall && _callMinimized) {
          _callMinimized = false;
        }
        final isRingingInbound = inCall && sip.isIncomingCall;
        final isConnectedCall = inCall && sip.isCallConnected;

        if (inCall && !_callMinimized) {
          final peer = sip.remoteIdentity.isEmpty
              ? 'Unknown Caller'
              : sip.remoteIdentity;
          final contactName =
              _callerCrmInfo?['contact_name']?.toString() ?? peer;
          final companyName =
              _callerCrmInfo?['company']?.toString() ??
              _callerCrmInfo?['last_tag']?.toString();
          final lastNote = _callerCrmInfo?['last_note']?.toString();

          return ActiveAudioCallStage(
            sip: sip,
            peerName: contactName,
            peerNumber: peer,
            crmCompany: companyName,
            crmLastNote: lastNote,
            isIncomingRinging: isRingingInbound,
            isConnected: isConnectedCall,
            isRecording: _isRecordingCall,
            warmTransferActive: _warmTransferActive,
            onMinimize: () => setState(() => _callMinimized = true),
            onAnswer: () => sip.answer(),
            onHangup: sip.hangup,
            onToggleRecord: widget.brandConfig.features.enableCallRecording
                ? _toggleCallRecording
                : () {},
            onParkCall: widget.brandConfig.features.enableCallPark
                ? _parkActiveCall
                : () {},
            onTransfer: _showTransferDialog,
            onUpgradeVideo: widget.brandConfig.features.enableHdVideo
                ? () => _upgradeActiveCallToLiveKitVideo(sip)
                : () {},
            onSelectAudioOutput: () => _showAudioOutputPicker(context, sip),
            onMergeWarmTransfer: () {
              sip.sendDtmf('0');
              setState(() => _warmTransferActive = false);
            },
            onCancelWarmTransfer: () {
              sip.sendDtmf('#');
              setState(() => _warmTransferActive = false);
            },
          );
        }
        final displayExt =
            widget.extensionAuth?['extension_number']?.toString() ??
                _extCtrl.text;
        final displayName =
            widget.extensionAuth?['display_name']?.toString() ??
                'Extension $displayExt';
        final domain = widget.extensionAuth?['sip_domain']?.toString() ??
            _domainCtrl.text;

        return LayoutBuilder(
          builder: (context, constraints) {
            final isThreePane = constraints.maxWidth >= 920;
            final isTwoPane =
                constraints.maxWidth >= 680 && constraints.maxWidth < 920;

            final centerDialer = Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildExecutiveLineBar(
                  displayExt: displayExt,
                  displayName: displayName,
                  domain: domain,
                  statusMessage: sip.statusMessage,
                  isRegistered: isRegistered,
                ),
                const SizedBox(height: 12),
                if (inCall)
                  _buildActiveCallStage(
                    context,
                    sip,
                    isRingingInbound: isRingingInbound,
                    isConnectedCall: isConnectedCall,
                  )
                else
                  _buildRecentDialedStrip(context, sip, isRegistered),
                  _buildDialerCard(
                    context,
                    sip,
                    isRegistered: isRegistered,
                    compact: compact,
                    availableHeight: constraints.maxHeight,
                  ),
              ],
            );

            if (isThreePane) {
              return Padding(
                padding: EdgeInsets.all(pad),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      flex: 3,
                      child: SingleChildScrollView(
                        child: _buildTeamBlfPane(
                          context,
                          sip,
                          myExt: displayExt,
                          isRegistered: isRegistered,
                          canTransfer: isConnectedCall,
                        ),
                      ),
                    ),
                    const SizedBox(width: 18),
                    SizedBox(
                      width: 400,
                      child: SingleChildScrollView(child: centerDialer),
                    ),
                    const SizedBox(width: 18),
                    Expanded(
                      flex: 3,
                      child: SingleChildScrollView(
                        child: _buildRightConsolePane(
                          context,
                          sip,
                          isRegistered: isRegistered,
                        ),
                      ),
                    ),
                  ],
                ),
              );
            }

            if (isTwoPane) {
              return Padding(
                padding: EdgeInsets.all(pad),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 390,
                      child: SingleChildScrollView(child: centerDialer),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: SingleChildScrollView(
                        child: _buildTeamBlfPane(
                          context,
                          sip,
                          myExt: displayExt,
                          isRegistered: isRegistered,
                          canTransfer: isConnectedCall,
                        ),
                      ),
                    ),
                  ],
                ),
              );
            }

            if (inCall) {
              return Padding(
                padding: EdgeInsets.fromLTRB(pad, 10, pad, 14),
                child: Column(
                  children: [
                    _buildExecutiveLineBar(
                      displayExt: displayExt,
                      displayName: displayName,
                      domain: domain,
                      statusMessage: sip.statusMessage,
                      isRegistered: isRegistered,
                    ),
                    const SizedBox(height: 12),
                    Expanded(
                      child: SingleChildScrollView(
                        child: _buildActiveCallStage(
                          context,
                          sip,
                          isRingingInbound: isRingingInbound,
                          isConnectedCall: isConnectedCall,
                        ),
                      ),
                    ),
                  ],
                ),
              );
            }

            return Padding(
              padding: EdgeInsets.fromLTRB(pad, 10, pad, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildExecutiveLineBar(
                    displayExt: displayExt,
                    displayName: displayName,
                    domain: domain,
                    statusMessage: sip.statusMessage,
                    isRegistered: isRegistered,
                  ),
                  const SizedBox(height: 10),
                  _buildMobileSoftphoneSwitcher(context, sip),
                  const SizedBox(height: 10),
                  Expanded(
                    child: _mobileSubTab == 0
                        ? _buildFullHeightMobileDialer(
                            context,
                            sip,
                            isRegistered: isRegistered,
                            compact: compact,
                          )
                        : _mobileSubTab == 1
                            ? RecentsScreen(
                                sipService: sip,
                                api: widget.api,
                                myExtension: displayExt,
                                domain: _domainCtrl.text.trim(),
                                onCallStarted: () =>
                                    setState(() => _mobileSubTab = 0),
                              )
                            : _mobileSubTab == 2
                                ? SingleChildScrollView(
                                    child: _buildTeamBlfPane(
                                      context,
                                      sip,
                                      myExt: displayExt,
                                      isRegistered: isRegistered,
                                      canTransfer: isConnectedCall,
                                      onActionComplete: () =>
                                          setState(() => _mobileSubTab = 0),
                                    ),
                                  )
                                : VoicemailInboxView(
                                    api: widget.api,
                                    sipService: sip,
                                    sipDomain: domain,
                                    extensionNumber: displayExt,
                                    onCallStarted: () =>
                                        setState(() => _mobileSubTab = 0),
                                  ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildMobileSoftphoneSwitcher(
    BuildContext context,
    SipWebRtcService sip,
  ) {
    final missedCount =
        sip.callHistory.where((c) => c.disposition == 'missed').length;

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: CorporateTheme.cardColor(context),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: CorporateTheme.borderColor(context)),
      ),
      child: Row(
        children: [
          _SubTabChip(
            icon: Icons.dialpad_rounded,
            label: 'Keypad',
            selected: _mobileSubTab == 0,
            onTap: () => setState(() => _mobileSubTab = 0),
          ),
          _SubTabChip(
            icon: Icons.history_rounded,
            label: missedCount > 0 ? 'Recents ($missedCount)' : 'Recents',
            selected: _mobileSubTab == 1,
            onTap: () => setState(() => _mobileSubTab = 1),
          ),
          _SubTabChip(
            icon: Icons.people_alt_rounded,
            label: 'Directory',
            selected: _mobileSubTab == 2,
            onTap: () => setState(() => _mobileSubTab = 2),
          ),
          _SubTabChip(
            icon: Icons.voicemail_rounded,
            label: 'V-Mail',
            selected: _mobileSubTab == 3,
            onTap: () => setState(() => _mobileSubTab = 3),
          ),
        ],
      ),
    );
  }

  Widget _buildRecentDialedStrip(BuildContext context, SipWebRtcService sip, bool isRegistered) {
    final recentCalls = sip.callHistory
        .where((c) => c.peer.trim().isNotEmpty)
        .take(6)
        .toList();
    if (recentCalls.isEmpty) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Recent Dialed',
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: CorporateTheme.slate500,
            ),
          ),
          const SizedBox(height: 6),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: recentCalls.map((entry) {
                final target = entry.peer.trim();
                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ActionChip(
                    avatar: Icon(
                      entry.direction == 'inbound'
                          ? Icons.call_received_rounded
                          : Icons.call_made_rounded,
                      size: 15,
                    ),
                    label: Text(
                      target,
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                    ),
                    onPressed: () {
                      _dialController.text = target;
                      if (isRegistered) {
                        sip.dial(target, video: false);
                      }
                      setState(() {});
                    },
                  ),
                );
              }).toList(),
            ),
          ),
        ],
      ),
    );
  }
  Widget _buildExecutiveLineBar({
    required String displayExt,
    required String displayName,
    required String domain,
    required String statusMessage,
    required bool isRegistered,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        gradient: CorporateTheme.brandGradient,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF1E3A8A).withValues(alpha: 0.22),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Row(
        children: [
          Stack(
            clipBehavior: Clip.none,
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Center(
                  child: Text(
                    displayExt,
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w800,
                      fontSize: 14,
                    ),
                  ),
                ),
              ),
              Positioned(
                right: -2,
                bottom: -2,
                child: Container(
                  width: 12,
                  height: 12,
                  decoration: BoxDecoration(
                    color: _presenceColor(_presence),
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: const Color(0xFF0B192C),
                      width: 2,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  displayName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                    fontSize: 14,
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  '$statusMessage • $domain',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.78),
                    fontSize: 11,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          StatusBadge(label: isRegistered ? 'Online' : 'Offline'),
          const SizedBox(width: 4),
          IconButton(
            tooltip: 'Instant HD Video Meeting / Join Room',
            visualDensity: VisualDensity.compact,
            onPressed: _showVideoMeetingHubDialog,
            icon: Icon(
              Icons.video_call_rounded,
              color: Colors.white.withValues(alpha: 0.95),
              size: 21,
            ),
          ),
          IconButton(
            tooltip: '1-Tap Network & Echo Self-Test (*9196)',
            visualDensity: VisualDensity.compact,
            onPressed: _showNetworkSelfTestDialog,
            icon: Icon(
              Icons.network_check_rounded,
              color: Colors.white.withValues(alpha: 0.9),
              size: 19,
            ),
          ),
          IconButton(
            tooltip: 'SIP / WSS & CRM Settings',
            visualDensity: VisualDensity.compact,
            onPressed: _showSipProvisionSheet,
            icon: Icon(
              Icons.tune_rounded,
              color: Colors.white.withValues(alpha: 0.9),
              size: 19,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTeamBlfPane(
    BuildContext context,
    SipWebRtcService sip, {
    required String myExt,
    required bool isRegistered,
    required bool canTransfer,
    VoidCallback? onActionComplete,
  }) {
    final activeDomain =
        widget.extensionAuth?['sip_domain']?.toString() ??
            _domainCtrl.text.trim();
    final filteredExts = widget.extensions.where((item) {
      if (item is! Map) return false;
      final itemDomain = item['sip_domain']?.toString() ?? '';
      return itemDomain.isEmpty || itemDomain == activeDomain;
    }).toList();

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(
                  Icons.hub_rounded,
                  size: 18,
                  color: CorporateTheme.brandCyan,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Team Directory & BLF',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                      color: CorporateTheme.textPrimary(context),
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Refresh Team Presence',
                  visualDensity: VisualDensity.compact,
                  onPressed: widget.onSyncRequested,
                  icon: const Icon(Icons.sync_rounded, size: 18),
                ),
              ],
            ),
            const Divider(height: 18),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                    ),
                    onPressed: widget.brandConfig.features.enableCallPark && isRegistered && sip.activeCall == null
                        ? () => sip.dial('5901')
                        : null,
                    icon: const Icon(Icons.local_parking, size: 16),
                    label: const Text(
                      'Park 1',
                      style: TextStyle(fontSize: 12),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                    ),
                    onPressed: widget.brandConfig.features.enableCallPark && isRegistered && sip.activeCall == null
                        ? () => sip.dial('5902')
                        : null,
                    icon: const Icon(Icons.local_parking, size: 16),
                    label: const Text(
                      'Park 2',
                      style: TextStyle(fontSize: 12),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                    ),
                    onPressed: _openVisualVoicemailModal,
                    icon: const Icon(Icons.voicemail, size: 16),
                    label: const Text(
                      'V-Mail',
                      style: TextStyle(fontSize: 12),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (filteredExts.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 20),
                child: Center(
                  child: Text(
                    'No colleagues provisioned yet',
                    style: TextStyle(
                      fontSize: 12,
                      color: CorporateTheme.textSecondary(context),
                    ),
                  ),
                ),
              )
            else
              ListView.separated(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: filteredExts.length,
                separatorBuilder: (_, _) => const SizedBox(height: 8),
                itemBuilder: (context, idx) {
                  final e = filteredExts[idx];
                  final extNum = e['extension_number']?.toString() ?? '';
                  final name = e['display_name']?.toString() ?? extNum;
                  final status =
                      e['registration_status']?.toString() ?? 'Offline';
                  final isOnline = status.toLowerCase() == 'registered';
                  final isSelf = extNum == myExt;

                  return Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: CorporateTheme.subtleFill(context),
                      borderRadius: BorderRadius.circular(12),
                      border:
                          Border.all(color: CorporateTheme.borderColor(context)),
                    ),
                    child: Row(
                      children: [
                        Stack(
                          clipBehavior: Clip.none,
                          children: [
                            CircleAvatar(
                              radius: 18,
                              backgroundColor: isOnline
                                  ? const Color(0xFFDBEAFE)
                                  : const Color(0xFFE2E8F0),
                              child: Text(
                                extNum,
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                  color: isOnline
                                      ? CorporateTheme.brandBlue
                                      : CorporateTheme.slate700,
                                ),
                              ),
                            ),
                            Positioned(
                              right: -1,
                              bottom: -1,
                              child: Container(
                                width: 10,
                                height: 10,
                                decoration: BoxDecoration(
                                  color: isOnline
                                      ? const Color(0xFF10B981)
                                      : const Color(0xFF94A3B8),
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: Colors.white,
                                    width: 1.5,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                isSelf ? '$name (You)' : name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: CorporateTheme.textPrimary(context),
                                ),
                              ),
                              Text(
                                isOnline
                                    ? 'Available • Ext $extNum'
                                    : 'Offline • Ext $extNum',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: CorporateTheme.textSecondary(context),
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (canTransfer && !isSelf)
                          IconButton.filledTonal(
                            visualDensity: VisualDensity.compact,
                            tooltip: 'Transfer Call to $extNum',
                            onPressed: () {
                              sip.blindTransfer(extNum);
                              onActionComplete?.call();
                            },
                            icon: const Icon(Icons.phone_forwarded, size: 17),
                          )
                        else if (!isSelf) ...[
                          IconButton.filled(
                            visualDensity: VisualDensity.compact,
                            style: IconButton.styleFrom(
                              backgroundColor: const Color(0xFF16A34A),
                            ),
                            tooltip: 'Voice Call $name',
                            onPressed: isRegistered && sip.activeCall == null
                                ? () {
                                    sip.dial(extNum, video: false);
                                    onActionComplete?.call();
                                  }
                                : null,
                            icon: const Icon(Icons.call, size: 17),
                          ),
                          const SizedBox(width: 6),
                          IconButton.filled(
                            visualDensity: VisualDensity.compact,
                            style: IconButton.styleFrom(
                              backgroundColor: const Color(0xFF2563EB),
                            ),
                            tooltip: 'HD Video Call $name',
                            onPressed: isRegistered && sip.activeCall == null
                                ? () {
                                    _startLiveKitVideoCall(extNum);
                                    onActionComplete?.call();
                                  }
                                : null,
                            icon: const Icon(Icons.videocam_rounded, size: 17),
                          ),
                        ],
                      ],
                    ),
                  );
                },
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildRightConsolePane(
    BuildContext context,
    SipWebRtcService sip, {
    required bool isRegistered,
  }) {
    final recentCalls = sip.callHistory.take(6).toList();

    return Column(
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(
                      Icons.verified_user_outlined,
                      size: 18,
                      color: CorporateTheme.brandCyan,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'Agent Presence & PBX Sync',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                        color: CorporateTheme.textPrimary(context),
                      ),
                    ),
                  ],
                ),
                const Divider(height: 18),
                DropdownButtonFormField<String>(
                  isExpanded: true,
                  initialValue: _presence,
                  decoration: const InputDecoration(
                    labelText: 'Active Status',
                    isDense: true,
                  ),
                  items: const [
                    DropdownMenuItem(
                      value: 'Available',
                      child: Text('Available (All Devices)'),
                    ),
                    DropdownMenuItem(
                      value: 'Busy',
                      child: Text('Busy / In Meeting'),
                    ),
                    DropdownMenuItem(
                      value: 'Away',
                      child: Text('Away (Forward to Mobile)'),
                    ),
                    DropdownMenuItem(
                      value: 'Do Not Disturb',
                      child: Text('Do Not Disturb (*78 Server Sync)'),
                    ),
                  ],
                  onChanged: (val) {
                    if (val != null) {
                      _toggleServerDnd(
                        val == 'Do Not Disturb',
                        customPresence: val,
                      );
                    }
                  },
                ),
                const SizedBox(height: 10),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  title: const Text(
                    'Server Do Not Disturb (*78 / *79)',
                    style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                  ),
                  subtitle: const Text(
                    'Syncs DND state directly with FusionPBX',
                    style: TextStyle(fontSize: 11),
                  ),
                  value: _dndEnabled,
                  onChanged: (v) => _toggleServerDnd(v),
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
                Row(
                  children: [
                    const Icon(
                      Icons.history_rounded,
                      size: 18,
                      color: CorporateTheme.brandCyan,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Recent Call Activity',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                          color: CorporateTheme.textPrimary(context),
                        ),
                      ),
                    ),
                    if (sip.callHistory.isNotEmpty)
                      TextButton(
                        onPressed: sip.clearCallHistory,
                        child: const Text('Clear'),
                      ),
                  ],
                ),
                const Divider(height: 18),
                if (recentCalls.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 18),
                    child: Center(
                      child: Text(
                        'No calls recorded yet',
                        style: TextStyle(
                          fontSize: 12,
                          color: CorporateTheme.textSecondary(context),
                        ),
                      ),
                    ),
                  )
                else
                  for (final c in recentCalls)
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(
                        c.direction == 'inbound'
                            ? (c.disposition == 'missed'
                                ? Icons.call_missed
                                : Icons.call_received)
                            : Icons.call_made,
                        size: 18,
                        color: c.disposition == 'missed'
                            ? Colors.red
                            : CorporateTheme.brandCyan,
                      ),
                      title: Text(
                        c.peer,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      subtitle: Text(
                        '${c.disposition.toUpperCase()} • ${c.durationSeconds}s',
                        style: const TextStyle(fontSize: 11),
                      ),
                      trailing: IconButton(
                        tooltip: 'Redial ${c.peer}',
                        icon: const Icon(Icons.call, size: 18),
                        onPressed: isRegistered && sip.activeCall == null
                            ? () => sip.dial(c.peer)
                            : null,
                      ),
                    ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildActiveCallStage(
    BuildContext context,
    SipWebRtcService sip, {
    required bool isRingingInbound,
    required bool isConnectedCall,
  }) {
    final peer =
        sip.remoteIdentity.isEmpty ? 'Unknown Caller' : sip.remoteIdentity;
    return Material(
      color: const Color(0xFF059669),
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: () => setState(() => _callMinimized = false),
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(
            children: [
              const Icon(Icons.call_rounded, color: Colors.white, size: 18),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  isRingingInbound
                      ? 'Incoming Call: $peer — Tap to Open'
                      : isConnectedCall
                          ? 'In Call: $peer (${_formatTimer(_elapsedSeconds)}) — Tap to Return'
                          : 'Calling $peer — Tap to Return',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                    fontSize: 12.5,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(),
                tooltip: 'End Call',
                onPressed: sip.hangup,
                icon: const Icon(Icons.call_end_rounded,
                    color: Colors.white, size: 18),
              ),
            ],
          ),
        ),
      ),
    );
  }
  Widget _buildFullHeightMobileDialer(
    BuildContext context,
    SipWebRtcService sip, {
    required bool isRegistered,
    required bool compact,
  }) {
    final rows = [
      _dialKeys.sublist(0, 3),
      _dialKeys.sublist(3, 6),
      _dialKeys.sublist(6, 9),
      _dialKeys.sublist(9, 12),
    ];

    return Card(
      child: Padding(
        padding: EdgeInsets.all(compact ? 12 : 16),
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              decoration: BoxDecoration(
                color: CorporateTheme.subtleFill(context),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: CorporateTheme.borderColor(context)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _dialController,
                      readOnly: compact,
                      showCursor: true,
                      onChanged: (_) => setState(() {}),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: compact ? 24 : 28,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.8,
                        color: CorporateTheme.textPrimary(context),
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                      decoration: InputDecoration(
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        filled: false,
                        hintText: 'Enter extension or number',
                        hintStyle: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w500,
                          letterSpacing: 0,
                          color: CorporateTheme.textSecondary(context),
                        ),
                      ),
                    ),
                  ),
                  if (_dialController.text.isNotEmpty)
                    IconButton(
                      tooltip: 'Backspace',
                      onPressed: () {
                        final t = _dialController.text;
                        if (t.isNotEmpty) {
                          setState(() {
                            _dialController.text = t.substring(0, t.length - 1);
                          });
                        }
                      },
                      icon: Icon(
                        Icons.backspace_outlined,
                        color: CorporateTheme.textPrimary(context),
                      ),
                    ),
                ],
                ),
                ),
                const SizedBox(height: 10),
            for (int r = 0; r < rows.length; r++) ...[
              Expanded(
                child: Row(
                  children: [
                    for (int c = 0; c < rows[r].length; c++) ...[
                      Expanded(
                        child: Material(
                          color: CorporateTheme.subtleFill(context),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                            side: BorderSide(
                              color: CorporateTheme.borderColor(context),
                            ),
                          ),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(14),
                            onTap: () => _pressDigit(rows[r][c]['digit']!),
                            child: Center(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    rows[r][c]['digit']!,
                                    style: TextStyle(
                                      fontSize: compact ? 21 : 24,
                                      fontWeight: FontWeight.w700,
                                      color:
                                          CorporateTheme.textPrimary(context),
                                      height: 1.1,
                                    ),
                                  ),
                                  if (rows[r][c]['sub']!.isNotEmpty)
                                    Text(
                                      rows[r][c]['sub']!,
                                      style: TextStyle(
                                        fontSize: 9,
                                        fontWeight: FontWeight.w700,
                                        letterSpacing: 1.0,
                                        color: CorporateTheme.textSecondary(
                                            context),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                      if (c < 2) const SizedBox(width: 8),
                    ],
                  ],
                ),
              ),
              if (r < rows.length - 1) const SizedBox(height: 8),
            ],
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: SizedBox(
                    height: 52,
                    child: Row(
                      children: [
                        Expanded(
                          child: SizedBox(
                            height: 52,
                            child: FilledButton(
                              style: FilledButton.styleFrom(
                                backgroundColor: const Color(0xFF16A34A),
                                disabledBackgroundColor: const Color(0xFFCBD5E1),
                                padding: const EdgeInsets.symmetric(horizontal: 10),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(15),
                                ),
                              ),
                              onPressed:
                                  isRegistered && _dialController.text.trim().isNotEmpty
                                      ? () => sip.dial(_dialController.text, video: false)
                                      : null,
                              child: const Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(Icons.call, size: 19),
                                  SizedBox(width: 6),
                                  Flexible(
                                    child: Text(
                                      'Call',
                                      maxLines: 1,
                                      softWrap: false,
                                      overflow: TextOverflow.fade,
                                      style: TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: SizedBox(
                            height: 52,
                            child: FilledButton(
                              style: FilledButton.styleFrom(
                                backgroundColor: const Color(0xFF2563EB),
                                disabledBackgroundColor: const Color(0xFFCBD5E1),
                                padding: const EdgeInsets.symmetric(horizontal: 10),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(15),
                                ),
                              ),
                              onPressed:
                                  isRegistered && _dialController.text.trim().isNotEmpty
                                      ? () => _startLiveKitVideoCall(_dialController.text)
                                      : null,
                              child: const Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(Icons.videocam_rounded, size: 19),
                                  SizedBox(width: 6),
                                  Flexible(
                                    child: Text(
                                      'Video',
                                      maxLines: 1,
                                      softWrap: false,
                                      overflow: TextOverflow.fade,
                                      style: TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                SizedBox(
                  height: 52,
                  child: FilledButton.tonal(
                    style: FilledButton.styleFrom(
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(15),
                      ),
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                    ),
                    onPressed: _openVisualVoicemailModal,
                    child: const Icon(Icons.voicemail_rounded, size: 22),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDialerCard(
    BuildContext context,
    SipWebRtcService sip, {
    required bool isRegistered,
    required bool compact,
    required double availableHeight,
  }) {
    final tightHeight = availableHeight < 680;
    final keyAspect = compact ? 2.05 : (tightHeight ? 2.15 : 1.9);

    return Card(
      child: Padding(
        padding: EdgeInsets.all(compact || tightHeight ? 14 : 16),
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
              decoration: BoxDecoration(
                color: CorporateTheme.subtleFill(context),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: CorporateTheme.borderColor(context)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _dialController,
                      readOnly: compact,
                      showCursor: true,
                      onChanged: (_) => setState(() {}),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: compact ? 21 : 24,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.6,
                        color: CorporateTheme.textPrimary(context),
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                      decoration: InputDecoration(
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        filled: false,
                        hintText: 'Enter extension or number',
                        hintStyle: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w500,
                          letterSpacing: 0,
                          color: CorporateTheme.textSecondary(context),
                        ),
                      ),
                    ),
                  ),
                  if (_dialController.text.isNotEmpty)
                    IconButton(
                      tooltip: 'Backspace',
                      visualDensity: VisualDensity.compact,
                      icon: Icon(
                        Icons.backspace_outlined,
                        color: CorporateTheme.textPrimary(context),
                      ),
                      onPressed: () {
                        final t = _dialController.text;
                        if (t.isNotEmpty) {
                          setState(() {
                            _dialController.text = t.substring(0, t.length - 1);
                          });
                        }
                      },
                    ),
                ],
              ),
            ),
            SizedBox(height: tightHeight ? 10 : 12),
            GridView.count(
              crossAxisCount: 3,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 8,
              crossAxisSpacing: 8,
              childAspectRatio: keyAspect,
              children: [
                for (final k in _dialKeys)
                  Material(
                    color: CorporateTheme.subtleFill(context),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                      side: BorderSide(
                        color: CorporateTheme.borderColor(context),
                      ),
                    ),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap: () => _pressDigit(k['digit']!),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            k['digit']!,
                            style: TextStyle(
                              fontSize: compact ? 19 : 20,
                              fontWeight: FontWeight.w700,
                              color: CorporateTheme.textPrimary(context),
                              height: 1.1,
                            ),
                          ),
                          if (k['sub']!.isNotEmpty)
                            Text(
                              k['sub']!,
                              style: TextStyle(
                                fontSize: 8.5,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 1.0,
                                color: CorporateTheme.textSecondary(context),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
            SizedBox(height: tightHeight ? 12 : 14),
            Row(
              children: [
                Expanded(
                  flex: 3,
                  child: SizedBox(
                    height: 48,
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF16A34A),
                        disabledBackgroundColor: const Color(0xFFCBD5E1),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      onPressed:
                          isRegistered && _dialController.text.trim().isNotEmpty
                              ? () => sip.dial(_dialController.text, video: false)
                              : null,
                      icon: const Icon(Icons.call, size: 19),
                      label: const Text(
                        'Call',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  flex: 2,
                  child: SizedBox(
                    height: 48,
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF2563EB),
                        disabledBackgroundColor: const Color(0xFFCBD5E1),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      onPressed:
                          isRegistered && _dialController.text.trim().isNotEmpty
                              ? () => _startLiveKitVideoCall(_dialController.text)
                              : null,
                      icon: const Icon(Icons.videocam_rounded, size: 19),
                      label: const Text(
                        'Video',
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                SizedBox(
                  height: 48,
                  child: FilledButton.tonal(
                    style: FilledButton.styleFrom(
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                    ),
                    onPressed: _openVisualVoicemailModal,
                    child: const Icon(Icons.voicemail_rounded, size: 20),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _SubTabChip extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _SubTabChip({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
          decoration: BoxDecoration(
            gradient: selected
                ? const LinearGradient(
                    colors: [CorporateTheme.brandBlue, CorporateTheme.brandCyan],
                  )
                : null,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 15,
                color: selected
                    ? Colors.white
                    : CorporateTheme.textPrimary(context),
              ),
              const SizedBox(width: 5),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                    color: selected
                        ? Colors.white
                        : CorporateTheme.textPrimary(context),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
