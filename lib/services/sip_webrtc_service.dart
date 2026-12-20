import 'dart:async';
import 'dart:convert';
import 'dart:io' if (dart.library.js_interop) 'web_process_stub.dart';
import 'package:flutter/foundation.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sip_ua/sip_ua.dart';

typedef IceServerMap = Map<String, String>;

class CallLogEntry {
  final String id;
  final String peer;
  final String direction; // 'inbound' | 'outbound'
  final String disposition; // 'answered' | 'missed' | 'failed'
  final DateTime startedAt;
  final int durationSeconds;

  const CallLogEntry({
    required this.id,
    required this.peer,
    required this.direction,
    required this.disposition,
    required this.startedAt,
    required this.durationSeconds,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'peer': peer,
        'direction': direction,
        'disposition': disposition,
        'startedAt': startedAt.toIso8601String(),
        'durationSeconds': durationSeconds,
      };

  factory CallLogEntry.fromJson(Map<String, dynamic> json) => CallLogEntry(
        id: (json['id'] ?? '').toString(),
        peer: (json['peer'] ?? 'Unknown').toString(),
        direction: (json['direction'] ?? 'outbound').toString(),
        disposition: (json['disposition'] ?? 'answered').toString(),
        startedAt: DateTime.tryParse((json['startedAt'] ?? '').toString()) ??
            DateTime.now(),
        durationSeconds: (json['durationSeconds'] as num?)?.toInt() ?? 0,
      );
}

class SipWebRtcService extends ChangeNotifier implements SipUaHelperListener {
  final SIPUAHelper _helper = SIPUAHelper();
  Timer? _wssKeepAliveTimer;
  final FlutterLocalNotificationsPlugin _notifications =
      FlutterLocalNotificationsPlugin();
  static const int _incomingCallNotifId = 1001;
  static const String _callLogsStorageKey = 'techskoop_pbx_call_logs_v1';
  bool _notifInitialized = false;
  AudioPlayer? _ringPlayer;
  bool _ringContextReady = false;
  Process? _windowsRingProcess;
  Timer? _ringTimer;

  RegistrationStateEnum registrationState = RegistrationStateEnum.NONE;
  Call? activeCall;
  CallStateEnum? callState;
  bool isMuted = false;
  bool isOnHold = false;
  bool isSpeakerOn = false;
  String statusMessage = 'Offline (No Extension Bound)';
  String remoteIdentity = '';
  bool isIncomingCall = false;
  bool isBusyInExternalCall = false;
  bool isOutgoingRinging = false;
  bool isCallConnected = false;
  String callStatusLabel = '';

  final RTCVideoRenderer localRenderer = RTCVideoRenderer();
  final RTCVideoRenderer remoteRenderer = RTCVideoRenderer();
  bool _renderersInitialized = false;
  MediaStream? _localMediaStream;
  MediaStream? _remoteMediaStream;
  MediaStream? _screenShareStream;
  bool isVideoCall = false;
  bool isCameraMuted = false;
  bool isScreenSharing = false;
  bool get hasLocalVideo =>
      _localMediaStream != null &&
      _localMediaStream!.getVideoTracks().isNotEmpty;
  bool get hasRemoteVideo =>
      _remoteMediaStream != null &&
      _remoteMediaStream!.getVideoTracks().isNotEmpty;

  Future<void> ensureVideoRenderers() async {
    if (_renderersInitialized) return;
    await localRenderer.initialize();
    await remoteRenderer.initialize();
    _renderersInitialized = true;
  }

  final List<CallLogEntry> _callHistory = [];
  List<CallLogEntry> get callHistory => List.unmodifiable(_callHistory);

  DateTime? _currentCallStart;
  DateTime? _currentCallAnsweredAt;
  String _currentCallDirection = 'outbound';
  String _currentCallPeer = '';
  bool _currentCallRecorded = false;
  String? _transferredToPeer;
  int _callGeneration = 0;

  SipWebRtcService() {
    _helper.addSipUaHelperListener(this);
    _initNotifications();
    _loadCallHistory();
  }

  Future<void> _loadCallHistory() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_callLogsStorageKey);
      if (raw == null || raw.isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        _callHistory
          ..clear()
          ..addAll(
            decoded.whereType().map(
                  (e) => CallLogEntry.fromJson(Map<String, dynamic>.from(e)),
                ),
          );
        notifyListeners();
      }
    } catch (e) {
      debugPrint('Failed loading call history: $e');
    }
  }

  Future<void> _persistCallHistory() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final encoded =
          jsonEncode(_callHistory.take(100).map((e) => e.toJson()).toList());
      await prefs.setString(_callLogsStorageKey, encoded);
    } catch (e) {
      debugPrint('Failed saving call history: $e');
    }
  }

  Future<void> clearCallHistory() async {
    _callHistory.clear();
    notifyListeners();
    await _persistCallHistory();
  }

  void _finalizeCurrentCallLog(String fallbackDisposition) {
    if (_currentCallRecorded || _currentCallStart == null) return;
    _currentCallRecorded = true;
    final answered = _currentCallAnsweredAt != null;
    final duration = answered
        ? DateTime.now().difference(_currentCallAnsweredAt!).inSeconds
        : 0;
    final disposition = answered ? 'answered' : fallbackDisposition;

    _callHistory.insert(
      0,
      CallLogEntry(
        id: DateTime.now().microsecondsSinceEpoch.toString(),
        peer: _currentCallPeer.isNotEmpty ? _currentCallPeer : 'Unknown',
        direction: _currentCallDirection,
        disposition: disposition,
        startedAt: _currentCallStart!,
        durationSeconds: duration < 0 ? 0 : duration,
      ),
    );
    _persistCallHistory();
  }

  void _resetCallState() {
    _callGeneration++;
    unawaited(_resetAudioRouting());
    unawaited(_clearVideoStreams());
    activeCall = null;
    isMuted = false;
    isOnHold = false;
    isIncomingCall = false;
    isOutgoingRinging = false;
    isCallConnected = false;
    callStatusLabel = '';
    remoteIdentity = '';
    _transferredToPeer = null;
    _currentCallStart = null;
    _currentCallAnsweredAt = null;
  }

  Future<void> _initNotifications() async {
    if (_notifInitialized) return;
    try {
      const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
      const windowsInit = WindowsInitializationSettings(
        appName: 'Techskoop Cloud PBX',
        appUserModelId: 'my.techskoop.techskoop_cloud_pbx',
        guid: 'd49b0314-ee7a-4626-bf79-97cdb8a991bb',
      );
      const initSettings = InitializationSettings(
        android: androidInit,
        windows: windowsInit,
      );
      await _notifications.initialize(settings: initSettings);

      final androidPlugin =
          _notifications.resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>();
      await androidPlugin?.requestNotificationsPermission();
      await androidPlugin?.requestFullScreenIntentPermission();
      const incomingChannel = AndroidNotificationChannel(
        'techskoop_incoming_calls_v3',
        'Incoming Calls (Ringtone)',
        description: 'High-priority incoming SIP/WebRTC voice calls',
        importance: Importance.max,
        playSound: true,
      );
      await androidPlugin?.createNotificationChannel(incomingChannel);
      _notifInitialized = true;
    } catch (e) {
      debugPrint('Notification init skipped: $e');
    }
  }

  void _startRingLoop() {
    _stopRingLoop();
    _playSingleRingPulse();
    _ringTimer = Timer.periodic(const Duration(milliseconds: 1500), (_) {
      if (!isIncomingCall) {
        _stopRingLoop();
        return;
      }
      _playSingleRingPulse();
    });
  }

  void _playSingleRingPulse() {
    try {
      SystemSound.play(SystemSoundType.alert);
    } catch (_) {}

    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      unawaited(() async {
        try {
          _ringPlayer ??= AudioPlayer();
          if (!_ringContextReady) {
            await _ringPlayer!.setAudioContext(
              AudioContext(
                android: const AudioContextAndroid(
                  isSpeakerphoneOn: true,
                  stayAwake: true,
                  contentType: AndroidContentType.sonification,
                  usageType: AndroidUsageType.notificationRingtone,
                  audioFocus: AndroidAudioFocus.gainTransient,
                ),
              ),
            );
            _ringContextReady = true;
          }
          await _ringPlayer!.stop();
          await _ringPlayer!.play(AssetSource('sounds/ringtone.wav'));
        } catch (_) {}
      }());
    }

    if (!kIsWeb && Platform.isWindows) {
      try {
        const psCmd =
            r'$f = @("C:\Windows\Media\Ring01.wav","C:\Windows\Media\Windows Ringin.wav","C:\Windows\Media\Alarm01.wav") | Where-Object { Test-Path $_ } | Select-Object -First 1; '
            r'if ($f) { (New-Object System.Media.SoundPlayer $f).PlaySync() } else { [console]::beep(880, 450) }';
        Process.start(
          'powershell',
          [
            '-NoProfile',
            '-NonInteractive',
            '-WindowStyle',
            'Hidden',
            '-Command',
            psCmd,
          ],
        ).then((proc) {
          _windowsRingProcess = proc;
        });
      } catch (e) {
        debugPrint('Windows ringtone pulse error: $e');
      }
    }
  }

  void _stopRingLoop() {
    _ringTimer?.cancel();
    _ringTimer = null;
    try {
      _windowsRingProcess?.kill();
    } catch (_) {}
    _windowsRingProcess = null;
  }

  Future<void> _startIncomingAlert(String caller) async {
    _startRingLoop();
    await _initNotifications();
    try {
      final androidDetails = AndroidNotificationDetails(
        'techskoop_incoming_calls_v3',
        'Incoming Calls (Ringtone)',
        channelDescription: 'High-priority incoming SIP/WebRTC voice calls',
        importance: Importance.max,
        priority: Priority.max,
        category: AndroidNotificationCategory.call,
        fullScreenIntent: true,
        ongoing: true,
        autoCancel: false,
        playSound: true,
        audioAttributesUsage: AudioAttributesUsage.notificationRingtone,
        additionalFlags: Int32List.fromList(<int>[4]),
      );
      const windowsDetails = WindowsNotificationDetails();
      final details = NotificationDetails(
        android: androidDetails,
        windows: windowsDetails,
      );
      await _notifications.show(
        id: _incomingCallNotifId,
        title: 'Incoming Call',
        body: caller.isNotEmpty ? 'Call from $caller' : 'Incoming PBX Call',
        notificationDetails: details,
      );
    } catch (e) {
      debugPrint('Incoming call notification error: $e');
    }
  }

  Future<void> _stopIncomingAlert() async {
    _stopRingLoop();
    try {
      await _notifications.cancel(id: _incomingCallNotifId);
    } catch (_) {}
  }

  List<IceServerMap> _normalizeIceServers(dynamic rawList) {
    final result = <IceServerMap>[];
    if (rawList is! List) return result;

    for (final item in rawList) {
      if (item is! Map) continue;
      final rawUrls = item['urls'] ?? item['url'];
      final urls = rawUrls is List
          ? rawUrls.map((u) => u.toString()).toList()
          : (rawUrls != null ? [rawUrls.toString()] : <String>[]);

      for (final u in urls) {
        if (u.toLowerCase().startsWith('turns:')) continue;
        final entry = <String, String>{
          'url': u,
          'urls': u,
        };
        if (item['username'] != null) {
          entry['username'] = item['username'].toString();
        }
        if (item['credential'] != null) {
          entry['credential'] = item['credential'].toString();
        }
        result.add(entry);
      }
    }
    return result;
  }

  String? _activeSessionKey;

  void connectFromProvisionedConfig({
    required Map<String, dynamic> webrtcConfig,
    required Map<String, dynamic> extensionAuth,
  }) {
    final wssUrl = webrtcConfig['wss_url'].toString().trim();
    final sipDomain = webrtcConfig['sip_domain'].toString().trim();
    final iceServers = _normalizeIceServers(webrtcConfig['ice_servers']);

    final extNumber = extensionAuth['extension_number'].toString().trim();
    final sipPassword = extensionAuth['sip_password'].toString().trim();
    final displayName =
        (extensionAuth['display_name'] ?? extNumber).toString().trim();

    if (wssUrl.isEmpty ||
        sipDomain.isEmpty ||
        extNumber.isEmpty ||
        sipPassword.isEmpty) {
      return;
    }

    final sessionKey =
        '$wssUrl|$sipDomain|$extNumber|$sipPassword|$displayName';
    final alreadyLive = _activeSessionKey == sessionKey &&
        registrationState == RegistrationStateEnum.REGISTERED;
    if (alreadyLive) {
      return;
    }
    if (_activeSessionKey != null) {
      try {
        _helper.stop();
      } catch (_) {}
      registrationState = RegistrationStateEnum.NONE;
    }
    _activeSessionKey = sessionKey;

    final settings = UaSettings()
      ..transportType = TransportType.WS
      ..webSocketUrl = wssUrl
      ..uri = 'sip:$extNumber@$sipDomain'
      ..authorizationUser = extNumber
      ..password = sipPassword
      ..displayName = displayName
      ..userAgent = 'TechskoopCloudPBX/1.0'
      ..dtmfMode = DtmfMode.RFC2833
      ..sessionTimers = false
      ..iceServers = iceServers
      ..iceTransportPolicy = IceTransportPolicy.ALL
      ..iceGatheringTimeout = 2500;

    statusMessage = 'Connecting WSS...';
    notifyListeners();
    _helper.start(settings);
    _wssKeepAliveTimer?.cancel();
    _wssKeepAliveTimer = Timer.periodic(const Duration(seconds: 20), (_) {
      if (registrationState == RegistrationStateEnum.REGISTERED) {
        try {
          _helper.register();
        } catch (_) {}
      }
    });
  }

  Future<MediaStream?> _acquireCallMediaStream({required bool video}) async {
    try {
      final stream = await navigator.mediaDevices.getUserMedia(<String, dynamic>{
        'audio': true,
        'video': video
            ? <String, dynamic>{
                'facingMode': 'user',
                'width': <String, dynamic>{'ideal': 1280},
                'height': <String, dynamic>{'ideal': 720},
              }
            : false,
      });
      if (video) {
        _localMediaStream = stream;
        if (_renderersInitialized) {
          localRenderer.srcObject = stream;
        }
      }
      return stream;
    } catch (e) {
      debugPrint('getUserMedia(video: $video) error: $e');
      return null;
    }
  }

  Future<void> dial(String targetNumber, {bool video = false}) async {
    final clean = targetNumber.trim();
    if (clean.isEmpty) return;
    _callGeneration++;
    _transferredToPeer = null;
    MediaStream? preStream;
    if (video) {
      await ensureVideoRenderers();
      preStream = await _acquireCallMediaStream(video: true);
    }
    final effectiveVideo =
        video && (preStream != null && preStream.getVideoTracks().isNotEmpty);
    isIncomingCall = false;
    isOutgoingRinging = false;
    isCallConnected = false;
    isOnHold = false;
    isVideoCall = effectiveVideo;
    isCameraMuted = false;
    isScreenSharing = false;
    callStatusLabel = effectiveVideo ? 'Video Calling...' : 'Calling...';
    remoteIdentity = clean;
    _currentCallStart = DateTime.now();
    _currentCallAnsweredAt = null;
    _currentCallDirection = 'outbound';
    _currentCallPeer = clean;
    _currentCallRecorded = false;
    await _helper.call(
      clean,
      voiceOnly: !effectiveVideo,
      mediaStream: preStream,
      customOptions: <String, dynamic>{
        'rtcOfferConstraints': <String, dynamic>{
          'mandatory': <String, dynamic>{
            'OfferToReceiveAudio': true,
            'OfferToReceiveVideo': effectiveVideo,
          },
          'optional': <dynamic>[],
        },
      },
    );
    notifyListeners();
  }

  Future<void> answer({bool video = false}) async {
    unawaited(_stopIncomingAlert());
    MediaStream? preStream;
    if (video) {
      await ensureVideoRenderers();
      preStream = await _acquireCallMediaStream(video: true);
    }
    final effectiveVideo =
        video && (preStream != null && preStream.getVideoTracks().isNotEmpty);
    isVideoCall = effectiveVideo;
    isCameraMuted = false;
    isScreenSharing = false;
    final opts = _helper.buildCallOptions(!effectiveVideo);
    opts['rtcAnswerConstraints'] = <String, dynamic>{
      'mandatory': <String, dynamic>{
        'OfferToReceiveAudio': true,
        'OfferToReceiveVideo': effectiveVideo,
      },
      'optional': <dynamic>[],
    };
    if (preStream != null) {
      opts['mediaStream'] = preStream;
    }
    try {
      activeCall?.answer(opts);
    } catch (e) {
      debugPrint('SIP answer error: $e');
    }
    notifyListeners();
  }

  void toggleCameraMute() {
    final tracks =
        _localMediaStream?.getVideoTracks() ?? const <MediaStreamTrack>[];
    if (tracks.isEmpty) return;
    isCameraMuted = !isCameraMuted;
    for (final t in tracks) {
      t.enabled = !isCameraMuted;
    }
    notifyListeners();
  }

  Future<void> switchCamera() async {
    final tracks =
        _localMediaStream?.getVideoTracks() ?? const <MediaStreamTrack>[];
    if (tracks.isEmpty || kIsWeb) return;
    try {
      await Helper.switchCamera(tracks.first);
    } catch (e) {
      debugPrint('Switch camera error: $e');
    }
  }

  Future<void> toggleScreenShare() async {
    final pc = activeCall?.peerConnection;
    if (pc == null) return;
    await ensureVideoRenderers();

    if (isScreenSharing) {
      await _stopScreenShareAndRestoreCamera();
      notifyListeners();
      return;
    }

    try {
      final displayStream =
          await navigator.mediaDevices.getDisplayMedia(<String, dynamic>{
        'video': true,
        'audio': false,
      });
      final screenTracks = displayStream.getVideoTracks();
      if (screenTracks.isEmpty) return;

      final screenTrack = screenTracks.first;
      _screenShareStream = displayStream;
      isScreenSharing = true;
      isVideoCall = true;
      localRenderer.srcObject = displayStream;

      final senders = await pc.getSenders();
      RTCRtpSender? videoSender;
      for (final s in senders) {
        if (s.track?.kind == 'video') {
          videoSender = s;
          break;
        }
      }
      if (videoSender != null) {
        await videoSender.replaceTrack(screenTrack);
      } else {
        await pc.addTrack(screenTrack, displayStream);
      }

      screenTrack.onEnded = () async {
        await _stopScreenShareAndRestoreCamera();
        notifyListeners();
      };
      notifyListeners();
    } catch (e) {
      debugPrint('Screen share error: $e');
    }
  }

  Future<void> _stopScreenShareAndRestoreCamera() async {
    try {
      _screenShareStream?.getTracks().forEach((t) => t.stop());
      await _screenShareStream?.dispose();
    } catch (_) {}
    _screenShareStream = null;
    isScreenSharing = false;

    final pc = activeCall?.peerConnection;
    final camTracks =
        _localMediaStream?.getVideoTracks() ?? const <MediaStreamTrack>[];
    if (pc != null && camTracks.isNotEmpty) {
      final senders = await pc.getSenders();
      for (final s in senders) {
        if (s.track?.kind == 'video') {
          await s.replaceTrack(camTracks.first);
          break;
        }
      }
      localRenderer.srcObject = _localMediaStream;
    } else if (_renderersInitialized) {
      localRenderer.srcObject = null;
    }
  }

  Future<void> _clearVideoStreams() async {
    try {
      _screenShareStream?.getTracks().forEach((t) => t.stop());
      await _screenShareStream?.dispose();
    } catch (_) {}
    _screenShareStream = null;
    try {
      _localMediaStream?.getTracks().forEach((t) => t.stop());
      await _localMediaStream?.dispose();
    } catch (_) {}
    _localMediaStream = null;
    _remoteMediaStream = null;
    isVideoCall = false;
    isCameraMuted = false;
    isScreenSharing = false;
    if (_renderersInitialized) {
      try {
        localRenderer.srcObject = null;
        remoteRenderer.srcObject = null;
      } catch (_) {}
    }
  }

  void _terminateSipCall(Call? call, {required bool wasIncomingUnanswered}) {
    if (call == null) return;
    try {
      final dynamic session = call.session;
      if (session == null) {
        debugPrint('SIP session is null; skipping terminate()');
        return;
      }
      if (wasIncomingUnanswered) {
        session.terminate(<String, dynamic>{
          'status_code': 487,
          'reason_phrase': 'Request Terminated',
          'extraHeaders': <String>[],
        });
      } else {
        session.terminate(<String, dynamic>{
          'extraHeaders': <String>[],
        });
      }
    } catch (e, st) {
      debugPrint('SIP session.terminate error: $e\n$st');
    }
  }

  void hangup() {
    unawaited(_stopIncomingAlert());
    final call = activeCall;
    final peer = remoteIdentity.contains('@')
        ? remoteIdentity.split('@').first.trim()
        : remoteIdentity.trim();
    final transferPeer = _transferredToPeer?.trim() ?? '';
    final wasIncomingUnanswered = isIncomingCall && !isCallConnected;

    debugPrint(
      'SIP hangup triggered: peer=$peer transferPeer=$transferPeer incomingUnanswered=$wasIncomingUnanswered',
    );
    _terminateSipCall(call, wasIncomingUnanswered: wasIncomingUnanswered);

    // Out-of-band fallback signal so mobile/transferred leg closes immediately
    final targets = <String>{
      if (peer.isNotEmpty) peer,
      if (transferPeer.isNotEmpty) transferPeer,
    };
    for (final target in targets) {
      try {
        _helper.sendMessage(target, jsonEncode({'type': 'sip_hangup'}));
      } catch (_) {}
    }

    _finalizeCurrentCallLog(wasIncomingUnanswered ? 'missed' : 'unanswered');
    _resetCallState();
    notifyListeners();
  }

  void toggleMute() {
    if (activeCall == null) return;
    try {
      if (isMuted) {
        activeCall!.unmute(true, false);
        isMuted = false;
      } else {
        activeCall!.mute(true, false);
        isMuted = true;
      }
    } catch (e) {
      debugPrint('Toggle mute error: $e');
    }
    notifyListeners();
  }

  void toggleHold() {
    if (activeCall == null) return;
    try {
      if (isOnHold) {
        activeCall!.unhold();
        isOnHold = false;
        callStatusLabel = 'In Call';
      } else {
        activeCall!.hold();
        isOnHold = true;
        callStatusLabel = 'On Hold';
      }
    } catch (e) {
      debugPrint('Toggle hold error: $e');
    }
    notifyListeners();
  }

  Future<void> toggleSpeakerphone() async {
    isSpeakerOn = !isSpeakerOn;
    try {
      if (!kIsWeb) {
        await Helper.setSpeakerphoneOn(isSpeakerOn);
      }
    } catch (e) {
      debugPrint('Speakerphone toggle error: $e');
    }
    notifyListeners();
  }

  String? selectedAudioOutputId;

  Future<List<MediaDeviceInfo>> getAudioOutputDevices() async {
    try {
      final devices = await navigator.mediaDevices.enumerateDevices();
      return devices.where((d) => d.kind == 'audiooutput').toList();
    } catch (e) {
      debugPrint('Enumerate audio outputs error: $e');
      return const [];
    }
  }

  Future<void> selectAudioOutput(String deviceId, {String? label}) async {
    try {
      await Helper.selectAudioOutput(deviceId);
      selectedAudioOutputId = deviceId;
      isSpeakerOn = (label ?? '').toLowerCase().contains('speaker');
      notifyListeners();
    } catch (e) {
      debugPrint('Select audio output error: $e');
    }
  }

  void blindTransfer(String targetExtension) {
    final clean = targetExtension.trim();
    if (activeCall == null || clean.isEmpty) return;
    _transferredToPeer = clean;
    try {
      activeCall!.refer(clean);
    } catch (e) {
      debugPrint('Blind transfer error: $e');
    }
  }

  void sendDtmf(String tone) {
    try {
      activeCall?.sendDTMF(tone);
    } catch (e) {
      debugPrint('Send DTMF error: $e');
    }
  }

  Future<void> _applyCurrentSpeakerRoute() async {
    try {
      if (!kIsWeb) {
        await Helper.setSpeakerphoneOn(isSpeakerOn);
      }
    } catch (e) {
      debugPrint('Apply speaker route error: $e');
    }
  }

  Future<void> _resetAudioRouting() async {
    isSpeakerOn = false;
    try {
      if (!kIsWeb) {
        await Helper.setSpeakerphoneOn(false);
      }
    } catch (_) {}
  }

  @override
  void registrationStateChanged(RegistrationState state) {
    registrationState = state.state ?? RegistrationStateEnum.NONE;
    if (registrationState == RegistrationStateEnum.REGISTERED) {
      statusMessage = 'Registered (WSS)';
    } else if (registrationState == RegistrationStateEnum.REGISTRATION_FAILED) {
      final reason = state.cause?.cause ?? 'Forbidden';
      statusMessage = 'Registration Failed: $reason';
    } else {
      statusMessage = registrationState.name;
    }
    notifyListeners();
  }

  @override
  void callStateChanged(Call call, CallState state) {
    activeCall = call;
    callState = state.state;

    if (call.remote_identity != null && call.remote_identity!.isNotEmpty) {
      remoteIdentity = call.remote_identity!;
      _currentCallPeer = remoteIdentity;
    }

    final bool inbound =
        (call.direction?.toString() ?? '').toUpperCase().contains('INCOMING');
    final bool wasIncoming = isIncomingCall;
    final int gen = _callGeneration;
    debugPrint(
      'SIP callStateChanged: dir=${call.direction} state=${state.state.name} gen=$gen',
    );

    if (state.state == CallStateEnum.STREAM && state.stream != null) {
      final stream = state.stream!;
      final orig = (state.originator?.toString() ?? '').toLowerCase();
      final isLocal = orig.contains('local');
      debugPrint(
        'SIP STREAM event: orig=$orig isLocal=$isLocal audioTracks=${stream.getAudioTracks().length} videoTracks=${stream.getVideoTracks().length}',
      );
      ensureVideoRenderers().then((_) {
        if (gen != _callGeneration || activeCall == null) return;
        if (isLocal) {
          _localMediaStream = stream;
          if (!isScreenSharing) {
            localRenderer.srcObject = stream;
          }
          if (stream.getVideoTracks().isNotEmpty) {
            isVideoCall = true;
          }
        } else {
          if (stream.getVideoTracks().isNotEmpty) {
            _remoteMediaStream = stream;
            isVideoCall = true;
            remoteRenderer.srcObject = stream;
          } else {
            _remoteMediaStream ??= stream;
            remoteRenderer.srcObject ??= stream;
          }
        }
        notifyListeners();
      });
    }

    if (state.state == CallStateEnum.STREAM ||
        state.state == CallStateEnum.CALL_INITIATION) {
      if (_currentCallStart == null) {
        _currentCallStart = DateTime.now();
        _currentCallAnsweredAt = null;
        _currentCallDirection = inbound ? 'inbound' : 'outbound';
        _currentCallPeer = remoteIdentity;
        _currentCallRecorded = false;
      }
      if (inbound) {
        isIncomingCall = true;
        isOutgoingRinging = false;
        callStatusLabel = 'Incoming Call';
        if (!wasIncoming && !isBusyInExternalCall) {
          unawaited(_startIncomingAlert(remoteIdentity));
        }
      } else {
        isIncomingCall = false;
        callStatusLabel = 'Calling...';
      }
    } else if (state.state == CallStateEnum.PROGRESS) {
      if (inbound) {
        isIncomingCall = true;
        isOutgoingRinging = false;
        callStatusLabel = 'Incoming Call';
        if (!wasIncoming && !isBusyInExternalCall) {
          unawaited(_startIncomingAlert(remoteIdentity));
        }
      } else {
        isIncomingCall = false;
        isOutgoingRinging = true;
        callStatusLabel = 'Ringing...';
      }
    } else if (state.state == CallStateEnum.CONFIRMED) {
      unawaited(_stopIncomingAlert());
      _currentCallAnsweredAt ??= DateTime.now();
      isIncomingCall = false;
      isOutgoingRinging = false;
      isCallConnected = true;
      callStatusLabel = isOnHold ? 'On Hold' : 'In Call';
      unawaited(_applyCurrentSpeakerRoute());
    } else if (state.state == CallStateEnum.ACCEPTED) {
      unawaited(_stopIncomingAlert());
      if (inbound) {
        _currentCallAnsweredAt ??= DateTime.now();
        isIncomingCall = false;
        isOutgoingRinging = false;
        isCallConnected = true;
        callStatusLabel = isOnHold ? 'On Hold' : 'In Call';
        unawaited(_applyCurrentSpeakerRoute());
      }
    } else if (state.state == CallStateEnum.HOLD) {
      isOnHold = true;
      callStatusLabel = 'On Hold';
    } else if (state.state == CallStateEnum.UNHOLD) {
      isOnHold = false;
      callStatusLabel = 'In Call';
    } else if (state.state == CallStateEnum.ENDED ||
        state.state == CallStateEnum.FAILED) {
      unawaited(_stopIncomingAlert());
      _finalizeCurrentCallLog(
        inbound
            ? 'missed'
            : (state.state == CallStateEnum.FAILED ? 'failed' : 'unanswered'),
      );
      _resetCallState();
    } else {
      callStatusLabel = state.state.name;
    }
    notifyListeners();
  }

  void Function(Map<String, dynamic> payload)? onLiveKitSignal;

  Future<void> startExternalRingAlert({
    required String callerLabel,
    String subtitle = 'Incoming HD Video Call',
  }) async {
    await _startIncomingAlert(callerLabel);
  }

  void stopExternalRingAlert() {
    unawaited(_stopIncomingAlert());
  }

  void sendLiveKitSignal(String targetExtension, Map<String, dynamic> payload) {
    final clean = targetExtension.trim();
    if (clean.isEmpty) return;
    try {
      _helper.sendMessage(clean, jsonEncode(payload));
    } catch (e) {
      debugPrint('sendLiveKitSignal error: $e');
    }
  }

  @override
  void transportStateChanged(TransportState state) {}

  @override
  void onNewMessage(SIPMessageRequest msg) {
    final raw = (msg.request?.body ?? '').toString().trim();
    if (!raw.startsWith('{')) return;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic> &&
          decoded['type']?.toString() == 'sip_hangup') {
        debugPrint('Received remote sip_hangup fallback signal');
        if (activeCall != null) {
          unawaited(_stopIncomingAlert());
          final wasIncomingUnanswered = isIncomingCall && !isCallConnected;
          _terminateSipCall(
            activeCall,
            wasIncomingUnanswered: wasIncomingUnanswered,
          );
          _finalizeCurrentCallLog(wasIncomingUnanswered ? 'missed' : 'ended');
          _resetCallState();
          notifyListeners();
        }
        return;
      }
      if (decoded is Map<String, dynamic> &&
          decoded['type']?.toString().startsWith('livekit_') == true) {
        final sigType = decoded['type']?.toString() ?? '';
        final fromExt = decoded['from']?.toString() ?? 'Unknown';
        if (sigType == 'livekit_invite' && !isBusyInExternalCall) {
          unawaited(_startIncomingAlert('Ext $fromExt (HD Video)'));
        } else if (sigType == 'livekit_decline' || sigType == 'livekit_hangup') {
          unawaited(_stopIncomingAlert());
          if (activeCall != null && !isCallConnected) {
            _resetCallState();
            notifyListeners();
          }
        }
        onLiveKitSignal?.call(decoded);
      }
    } catch (_) {}
  }

  @override
  void onNewNotify(Notify ntf) {}

  @override
  void onNewReinvite(ReInvite event) {}

  @override
  void dispose() {
    _wssKeepAliveTimer?.cancel();
    unawaited(_stopIncomingAlert());
    unawaited(_clearVideoStreams());
    if (_renderersInitialized) {
      localRenderer.dispose();
      remoteRenderer.dispose();
    }
    _helper.removeSipUaHelperListener(this);
    super.dispose();
  }
}