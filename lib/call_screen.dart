import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:agora_rtc_engine/agora_rtc_engine.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:geolocator/geolocator.dart';
import 'package:permission_handler/permission_handler.dart';
import 'api/dio_client.dart';

class CallScreen extends StatefulWidget {
  final int orderId;
  final bool isProvider;

  const CallScreen({super.key, required this.orderId, this.isProvider = false});

  static final Set<int> _enteredOrderIdsCache = <int>{};

  static Future<String> _storageKey() async {
    const storage = FlutterSecureStorage();
    final uid = await storage.read(key: 'user_id') ?? 'anon';
    return 'entered_live_orders_$uid';
  }

  /// 记录当前用户已进入过该订单的直播间（内存 + 本地持久化）
  static Future<void> markOrderEntered(int orderId) async {
    _enteredOrderIdsCache.add(orderId);
    try {
      const storage = FlutterSecureStorage();
      final key = await _storageKey();
      final raw = await storage.read(key: key);
      final Set<int> ids = {..._enteredOrderIdsCache};
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          for (final item in decoded) {
            if (item is int) ids.add(item);
          }
        }
      }
      await storage.write(key: key, value: jsonEncode(ids.toList()));
    } catch (e) {
      debugPrint('⚠️ [CallScreen] Failed to save entered order cache: $e');
    }
  }

  /// 获取当前用户已进入过直播间的订单 ID 集合
  static Future<Set<int>> getEnteredOrderIds() async {
    final Set<int> ids = {..._enteredOrderIdsCache};
    try {
      const storage = FlutterSecureStorage();
      final key = await _storageKey();
      final raw = await storage.read(key: key);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          for (final item in decoded) {
            if (item is int) ids.add(item);
          }
        }
      }
      _enteredOrderIdsCache.addAll(ids);
    } catch (e) {
      debugPrint('⚠️ [CallScreen] Failed to load entered order cache: $e');
    }
    return ids;
  }

  /// 登出时清理内存缓存
  static void clearEnteredCache() {
    _enteredOrderIdsCache.clear();
  }

  @override
  State<CallScreen> createState() => _CallScreenState();
}

enum _OnSiteStatus {
  locating,
  verified,
  nearTarget,
  offSite,
  noTarget,
  stale,
}

class _CallScreenState extends State<CallScreen> {
  int? _remoteUid;
  bool _localUserJoined = false;
  RtcEngine? _engine;
  String? _channelName;
  int? _dataStreamId;

  // Call controls
  bool _isMuted = false;
  bool _showGpsDetails = false;

  // --- Watermark 1: Server-anchored Anti-Tamper Timestamp & Session Code ---
  DateTime _serverBaseUtc = DateTime.now().toUtc();
  final Stopwatch _sessionStopwatch = Stopwatch();
  Timer? _clockTimer;
  String _verificationCode = '';
  bool _isServerClockSynced = false;

  // --- Watermark 2: Real-Time On-Site GPS Distance Verification ---
  double? _targetLat;
  double? _targetLng;
  String? _targetAddress;

  // Broadcaster's live GPS telemetry (owned by provider, streamed to consumer)
  double? _hostLat;
  double? _hostLng;
  double? _hostAccuracyM;
  bool _hostGpsMocked = false;
  double? _distanceMeters;
  DateTime? _lastGpsUpdateUtc;
  String? _gpsError;

  StreamSubscription<Position>? _positionSub;
  Timer? _gpsBroadcastTimer;

  static const double _verifiedRadiusM = 150.0;
  static const double _nearRadiusM = 500.0;
  static const int _gpsStaleSeconds = 20;

  @override
  void initState() {
    super.initState();
    _verificationCode = 'LE-${widget.orderId}';
    _sessionStopwatch.start();
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
    CallScreen.markOrderEntered(widget.orderId);
    _initAgora();
  }

  DateTime get _verifiedNowUtc => _serverBaseUtc.add(_sessionStopwatch.elapsed);

  String _formatUtcTimestamp(DateTime dt) {
    final u = dt.toUtc();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${u.year}-${two(u.month)}-${two(u.day)} '
        '${two(u.hour)}:${two(u.minute)}:${two(u.second)} UTC';
  }

  String _formatElapsed(Duration d) {
    String two(int n) => n.toString().padLeft(2, '0');
    final h = d.inHours;
    final m = d.inMinutes.remainder(60);
    final s = d.inSeconds.remainder(60);
    if (h > 0) return '${two(h)}:${two(m)}:${two(s)}';
    return '${two(m)}:${two(s)}';
  }

  String _formatDistance(double meters) {
    if (meters < 1000) {
      return '${meters.round()}m';
    }
    return '${(meters / 1000).toStringAsFixed(2)} km';
  }

  _OnSiteStatus get _onSiteStatus {
    if (_targetLat == null || _targetLng == null) {
      return _OnSiteStatus.noTarget;
    }
    if (_hostLat == null || _hostLng == null || _distanceMeters == null) {
      return _OnSiteStatus.locating;
    }
    if (!widget.isProvider && _lastGpsUpdateUtc != null) {
      final age = _verifiedNowUtc.difference(_lastGpsUpdateUtc!).inSeconds;
      if (age > _gpsStaleSeconds) {
        return _OnSiteStatus.stale;
      }
    }
    if (_distanceMeters! <= _verifiedRadiusM) {
      return _OnSiteStatus.verified;
    }
    if (_distanceMeters! <= _nearRadiusM) {
      return _OnSiteStatus.nearTarget;
    }
    return _OnSiteStatus.offSite;
  }

  Future<void> _initAgora() async {
    await [Permission.microphone, Permission.camera].request();

    final data = await DioClient().getRtcToken(widget.orderId);
    if (data == null) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Unable to fetch call token')),
        );
        Navigator.pop(context);
      }
      return;
    }

    final String appId = data['app_id'];
    final String? token = data['token'] as String?;
    final String channelName = data['channel_name'];
    final String userAccount = data['uid'];

    if (token == null || token.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('This order is not ready for a video call')),
        );
        Navigator.pop(context);
      }
      return;
    }

    // Parse server-provided verification metadata
    final rawLat = data['target_lat'];
    final rawLng = data['target_lng'];
    final rawAddress = data['target_address'] as String?;
    final rawServerTime = data['server_time_utc'] as String?;
    final rawCode = data['verification_code'] as String?;

    DateTime parsedServerUtc = DateTime.now().toUtc();
    bool synced = false;
    if (rawServerTime != null && rawServerTime.isNotEmpty) {
      final parsed = DateTime.tryParse(rawServerTime);
      if (parsed != null) {
        parsedServerUtc = parsed.toUtc();
        synced = true;
      }
    }

    if (mounted) {
      setState(() {
        _channelName = channelName;
        _targetLat = rawLat is num ? rawLat.toDouble() : null;
        _targetLng = rawLng is num ? rawLng.toDouble() : null;
        _targetAddress = (rawAddress != null && rawAddress.trim().isNotEmpty)
            ? rawAddress.trim()
            : null;
        _serverBaseUtc = parsedServerUtc;
        _sessionStopwatch
          ..reset()
          ..start();
        _isServerClockSynced = synced;
        if (rawCode != null && rawCode.isNotEmpty) {
          _verificationCode = rawCode;
        }
      });
    }

    final engine = createAgoraRtcEngine();
    _engine = engine;
    await engine.initialize(RtcEngineContext(
      appId: appId,
      channelProfile: ChannelProfileType.channelProfileCommunication,
    ));

    engine.registerEventHandler(
      RtcEngineEventHandler(
        onError: (ErrorCodeType err, String msg) {
          debugPrint('❌ [Agora Error] $err: $msg');
        },
        onConnectionStateChanged: (
          RtcConnection connection,
          ConnectionStateType state,
          ConnectionChangedReasonType reason,
        ) {
          debugPrint('📡 [Agora Connection] State: ${state.name}, Reason: ${reason.name}');
        },
        onJoinChannelSuccess: (RtcConnection connection, int elapsed) async {
          debugPrint('✅ [Agora] Local user joined: ${connection.localUid}');
          if (mounted) {
            setState(() => _localUserJoined = true);
          }
          if (widget.isProvider) {
            await _setupDataStream();
            _startHostGpsTracking();
          }
        },
        onUserJoined: (RtcConnection connection, int remoteUid, int elapsed) {
          debugPrint('👤 [Agora] Remote user joined: $remoteUid');
          if (mounted) {
            setState(() => _remoteUid = remoteUid);
          }
          // Immediately push latest GPS snapshot when viewer joins
          if (widget.isProvider) {
            _broadcastHostGps();
          }
        },
        onUserOffline: (RtcConnection connection, int remoteUid, UserOfflineReasonType reason) {
          debugPrint('👋 [Agora] Remote user offline: $remoteUid');
          if (mounted) {
            setState(() => _remoteUid = null);
          }
        },
        onStreamMessage: (
          RtcConnection connection,
          int remoteUid,
          int streamId,
          Uint8List data,
          int length,
          int sentTs,
        ) {
          _handleIncomingStreamMessage(data);
        },
      ),
    );

    await engine.enableVideo();

    if (widget.isProvider) {
      await engine.startPreview();
      // Broadcaster defaults to rear camera for on-site inspection
      await engine.switchCamera();
    } else {
      await engine.muteLocalVideoStream(true);
    }

    await engine.joinChannelWithUserAccount(
      token: token,
      channelId: channelName,
      userAccount: userAccount,
    );

    try {
      await DioClient().dio.post('/orders/${widget.orderId}/live-join');
    } catch (e) {
      debugPrint('❌ [API] live-join failed: $e');
    }
  }

  Future<void> _setupDataStream() async {
    final engine = _engine;
    if (engine == null || _dataStreamId != null) return;
    try {
      final streamId = await engine.createDataStream(
        const DataStreamConfig(syncWithAudio: false, ordered: true),
      );
      _dataStreamId = streamId;
      debugPrint('📡 [Agora] Created GPS verification DataStream id=$streamId');
    } catch (e) {
      debugPrint('⚠️ [Agora] Failed to create DataStream: $e');
    }
  }

  Future<void> _startHostGpsTracking() async {
    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        if (mounted) setState(() => _gpsError = 'Location services disabled');
        return;
      }

      LocationPermission perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
      }
      if (perm == LocationPermission.denied ||
          perm == LocationPermission.deniedForever) {
        if (mounted) setState(() => _gpsError = 'Location permission denied');
        return;
      }

      // Immediate initial GPS fix
      try {
        final pos = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.best,
          ),
        );
        _applyHostPosition(pos);
      } catch (e) {
        debugPrint('⚠️ [GPS] Initial fix failed: $e');
      }

      // Continuous GPS updates as the inspector walks around the property/car
      _positionSub?.cancel();
      _positionSub = Geolocator.getPositionStream(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.best,
          distanceFilter: 5,
        ),
      ).listen(
        _applyHostPosition,
        onError: (Object err) {
          debugPrint('⚠️ [GPS] Position stream error: $err');
        },
      );

      // Periodic heartbeat broadcast every 4s so viewer always has fresh proof
      _gpsBroadcastTimer?.cancel();
      _gpsBroadcastTimer = Timer.periodic(const Duration(seconds: 4), (_) {
        _broadcastHostGps();
      });
    } catch (e) {
      debugPrint('⚠️ [GPS] Failed to start host GPS tracking: $e');
      if (mounted) setState(() => _gpsError = 'GPS unavailable');
    }
  }

  void _applyHostPosition(Position pos) {
    double? dist;
    if (_targetLat != null && _targetLng != null) {
      dist = Geolocator.distanceBetween(
        pos.latitude,
        pos.longitude,
        _targetLat!,
        _targetLng!,
      );
    }

    if (mounted) {
      setState(() {
        _hostLat = pos.latitude;
        _hostLng = pos.longitude;
        _hostAccuracyM = pos.accuracy;
        _hostGpsMocked = pos.isMocked;
        _distanceMeters = dist;
        _lastGpsUpdateUtc = _verifiedNowUtc;
        _gpsError = null;
      });
    }
    _broadcastHostGps();
  }

  Future<void> _broadcastHostGps() async {
    final engine = _engine;
    if (!widget.isProvider || engine == null || _hostLat == null || _hostLng == null) {
      return;
    }
    if (_dataStreamId == null) {
      await _setupDataStream();
    }
    if (_dataStreamId == null) return;

    try {
      final payload = jsonEncode({
        't': 'gps',
        'lat': double.parse(_hostLat!.toStringAsFixed(6)),
        'lng': double.parse(_hostLng!.toStringAsFixed(6)),
        'acc': _hostAccuracyM?.round(),
        'mock': _hostGpsMocked,
        'ts': _verifiedNowUtc.millisecondsSinceEpoch,
      });
      final bytes = Uint8List.fromList(utf8.encode(payload));
      await engine.sendStreamMessage(
        streamId: _dataStreamId!,
        data: bytes,
        length: bytes.length,
      );
    } catch (e) {
      debugPrint('⚠️ [Agora] Failed to broadcast GPS telemetry: $e');
    }
  }

  void _handleIncomingStreamMessage(Uint8List data) {
    try {
      final decoded = jsonDecode(utf8.decode(data));
      if (decoded is! Map<String, dynamic> || decoded['t'] != 'gps') return;

      final lat = (decoded['lat'] as num?)?.toDouble();
      final lng = (decoded['lng'] as num?)?.toDouble();
      final acc = (decoded['acc'] as num?)?.toDouble();
      final mocked = decoded['mock'] == true;
      if (lat == null || lng == null) return;

      // Viewer computes distance locally against server-authoritative target coords
      double? dist;
      if (_targetLat != null && _targetLng != null) {
        dist = Geolocator.distanceBetween(lat, lng, _targetLat!, _targetLng!);
      }

      if (mounted) {
        setState(() {
          _hostLat = lat;
          _hostLng = lng;
          _hostAccuracyM = acc;
          _hostGpsMocked = mocked;
          _distanceMeters = dist;
          _lastGpsUpdateUtc = _verifiedNowUtc;
          _gpsError = null;
        });
      }
    } catch (e) {
      debugPrint('⚠️ [Agora] Failed to parse stream message: $e');
    }
  }

  Future<void> _toggleMute() async {
    final next = !_isMuted;
    setState(() => _isMuted = next);
    await _engine?.muteLocalAudioStream(next);
  }

  Future<void> _switchCamera() async {
    await _engine?.switchCamera();
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    _gpsBroadcastTimer?.cancel();
    _positionSub?.cancel();
    _sessionStopwatch.stop();
    _disposeEngine();
    super.dispose();
  }

  Future<void> _disposeEngine() async {
    try {
      await DioClient().dio.post('/orders/${widget.orderId}/live-leave');
    } catch (e) {
      debugPrint('❌ [API] live-leave failed: $e');
    }
    final engine = _engine;
    _engine = null;
    if (engine != null) {
      await engine.leaveChannel();
      await engine.release();
    }
  }

  @override
  Widget build(BuildContext context) {
    final nowUtc = _verifiedNowUtc;
    final utcStamp = _formatUtcTimestamp(nowUtc);
    final elapsedStr = _formatElapsed(_sessionStopwatch.elapsed);

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          // 1. Fullscreen Remote Video (or Provider Self-Preview when waiting)
          Center(child: _remoteVideo()),

          // 2. Subtle Translucent Anti-Tamper Diagonal Watermark across video
          _buildAntiTamperBackdropWatermark(utcStamp),

          // 3. Top Verification HUD: GPS Distance Badge + Live Anti-Tamper Timestamp
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Watermark #1: Real-time GPS On-Site Distance Verification
                      Expanded(child: _buildGpsVerificationBadge()),
                      const SizedBox(width: 8),
                      // Watermark #2: Live Anti-Tamper UTC Timestamp & Session Code
                      _buildTimestampProofBadge(utcStamp, elapsedStr),
                    ],
                  ),
                  if (_showGpsDetails) ...[
                    const SizedBox(height: 8),
                    _buildGpsTelemetryDrawer(),
                  ],
                ],
              ),
            ),
          ),

          // 4. Local PIP Preview (bottom-right, above controls, never overlaps HUD)
          if (widget.isProvider)
            Positioned(
              right: 16,
              bottom: 122,
              child: SizedBox(
                width: 108,
                height: 152,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: Container(
                    decoration: BoxDecoration(
                      color: Colors.grey[900],
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.28),
                        width: 1.5,
                      ),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: _localUserJoined && _engine != null
                        ? AgoraVideoView(
                            controller: VideoViewController(
                              rtcEngine: _engine!,
                              canvas: const VideoCanvas(uid: 0),
                            ),
                          )
                        : const Center(
                            child: CircularProgressIndicator(
                              color: Colors.white,
                              strokeWidth: 2,
                            ),
                          ),
                  ),
                ),
              ),
            ),

          // 5. Bottom Control Bar
          Align(
            alignment: Alignment.bottomCenter,
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.only(bottom: 24.0),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    _buildControlCircle(
                      icon: _isMuted ? Icons.mic_off_rounded : Icons.mic_rounded,
                      bgColor: _isMuted
                          ? Colors.white
                          : Colors.black.withValues(alpha: 0.55),
                      iconColor: _isMuted ? Colors.black : Colors.white,
                      onTap: _toggleMute,
                    ),
                    const SizedBox(width: 24),
                    GestureDetector(
                      onTap: () => Navigator.pop(context),
                      child: Container(
                        width: 64,
                        height: 64,
                        decoration: const BoxDecoration(
                          color: Color(0xFFEF4444),
                          shape: BoxShape.circle,
                          boxShadow: [
                            BoxShadow(
                              color: Color(0x66EF4444),
                              blurRadius: 16,
                              offset: Offset(0, 6),
                            ),
                          ],
                        ),
                        child: const Icon(
                          Icons.call_end_rounded,
                          color: Colors.white,
                          size: 30,
                        ),
                      ),
                    ),
                    if (widget.isProvider) ...[
                      const SizedBox(width: 24),
                      _buildControlCircle(
                        icon: Icons.cameraswitch_rounded,
                        bgColor: Colors.black.withValues(alpha: 0.55),
                        iconColor: Colors.white,
                        onTap: _switchCamera,
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildControlCircle({
    required IconData icon,
    required Color bgColor,
    required Color iconColor,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 50,
        height: 50,
        decoration: BoxDecoration(
          color: bgColor,
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white.withValues(alpha: 0.22)),
        ),
        child: Icon(icon, color: iconColor, size: 22),
      ),
    );
  }

  /// Watermark #1: Live GPS On-Site Distance Verification Badge
  Widget _buildGpsVerificationBadge() {
    final status = _onSiteStatus;

    Color accentColor;
    IconData badgeIcon;
    String headline;
    String subtitle;

    switch (status) {
      case _OnSiteStatus.verified:
        accentColor = const Color(0xFF10B981); // Verified Emerald
        badgeIcon = Icons.verified_rounded;
        final accStr = _hostAccuracyM != null ? ' · ±${_hostAccuracyM!.round()}m' : '';
        headline = 'ON-SITE VERIFIED';
        subtitle = '${_formatDistance(_distanceMeters!)} from target$accStr';
        break;
      case _OnSiteStatus.nearTarget:
        accentColor = const Color(0xFFF59E0B); // Amber
        badgeIcon = Icons.my_location_rounded;
        headline = 'NEAR TARGET';
        subtitle = '${_formatDistance(_distanceMeters!)} from target';
        break;
      case _OnSiteStatus.offSite:
        accentColor = const Color(0xFFEF4444); // Alert Red
        badgeIcon = Icons.warning_amber_rounded;
        headline = 'OFF-SITE ALERT';
        subtitle = '${_formatDistance(_distanceMeters!)} away from target';
        break;
      case _OnSiteStatus.stale:
        accentColor = const Color(0xFFF59E0B);
        badgeIcon = Icons.gps_off_rounded;
        final age = _lastGpsUpdateUtc != null
            ? _verifiedNowUtc.difference(_lastGpsUpdateUtc!).inSeconds
            : 0;
        headline = 'GPS SIGNAL STALE';
        subtitle = 'Last verified ${age}s ago (${_formatDistance(_distanceMeters!)})';
        break;
      case _OnSiteStatus.noTarget:
        accentColor = const Color(0xFF60A5FA);
        badgeIcon = Icons.location_on_rounded;
        headline = 'LIVE GPS ACTIVE';
        subtitle = _hostLat != null
            ? '${_hostLat!.toStringAsFixed(4)}, ${_hostLng!.toStringAsFixed(4)}'
            : (_gpsError ?? 'Acquiring broadcaster GPS...');
        break;
      case _OnSiteStatus.locating:
        accentColor = const Color(0xFF60A5FA);
        badgeIcon = Icons.gps_fixed_rounded;
        headline = 'VERIFYING GPS...';
        subtitle = _gpsError ??
            (widget.isProvider
                ? 'Locking your on-site coordinates'
                : 'Waiting for inspector GPS signal');
        break;
    }

    return GestureDetector(
      onTap: () => setState(() => _showGpsDetails = !_showGpsDetails),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.62),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: accentColor.withValues(alpha: 0.72),
            width: 1.2,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(badgeIcon, color: accentColor, size: 15),
                const SizedBox(width: 5),
                Flexible(
                  child: Text(
                    headline,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: accentColor,
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.4,
                    ),
                  ),
                ),
                if (_hostGpsMocked) ...[
                  const SizedBox(width: 4),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                    decoration: BoxDecoration(
                      color: const Color(0xFFEF4444).withValues(alpha: 0.25),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: const Text(
                      'MOCK',
                      style: TextStyle(
                        color: Color(0xFFFCA5A5),
                        fontSize: 9,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
                const SizedBox(width: 2),
                Icon(
                  _showGpsDetails
                      ? Icons.keyboard_arrow_up_rounded
                      : Icons.keyboard_arrow_down_rounded,
                  color: Colors.white60,
                  size: 14,
                ),
              ],
            ),
            const SizedBox(height: 2),
            Text(
              subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
            if (_targetAddress != null) ...[
              const SizedBox(height: 2),
              Text(
                _targetAddress!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.68),
                  fontSize: 10,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// Expandable GPS Telemetry Details Drawer
  Widget _buildGpsTelemetryDrawer() {
    final ageStr = _lastGpsUpdateUtc != null
        ? '${_verifiedNowUtc.difference(_lastGpsUpdateUtc!).inSeconds}s ago'
        : '—';
    final hostCoord = (_hostLat != null && _hostLng != null)
        ? '${_hostLat!.toStringAsFixed(5)}, ${_hostLng!.toStringAsFixed(5)}'
        : 'Pending';
    final targetCoord = (_targetLat != null && _targetLng != null)
        ? '${_targetLat!.toStringAsFixed(5)}, ${_targetLng!.toStringAsFixed(5)}'
        : 'Not set';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.72),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.white.withValues(alpha: 0.16)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _telemetryRow('Inspector GPS', hostCoord),
          const SizedBox(height: 3),
          _telemetryRow('Target GPS', targetCoord),
          const SizedBox(height: 3),
          _telemetryRow(
            'Accuracy / Sync',
            '${_hostAccuracyM != null ? "±${_hostAccuracyM!.round()}m" : "—"} · $ageStr',
          ),
          const SizedBox(height: 3),
          _telemetryRow(
            'Clock Source',
            _isServerClockSynced ? 'Server UTC Verified' : 'Device UTC',
          ),
        ],
      ),
    );
  }

  Widget _telemetryRow(String label, String value) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: TextStyle(
            color: Colors.white.withValues(alpha: 0.65),
            fontSize: 11,
          ),
        ),
        Text(
          value,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 11,
            fontWeight: FontWeight.w600,
            fontFeatures: [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }

  /// Watermark #2: Live Anti-Tamper UTC Timestamp + Session Proof Code
  Widget _buildTimestampProofBadge(String utcStamp, String elapsedStr) {
    final bool pulseOn = _sessionStopwatch.elapsed.inSeconds.isEven;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.62),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.22),
          width: 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              AnimatedOpacity(
                opacity: pulseOn ? 1.0 : 0.35,
                duration: const Duration(milliseconds: 450),
                child: Container(
                  width: 7,
                  height: 7,
                  decoration: const BoxDecoration(
                    color: Color(0xFFEF4444),
                    shape: BoxShape.circle,
                  ),
                ),
              ),
              const SizedBox(width: 5),
              Text(
                'LIVE $elapsedStr',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.4,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
          const SizedBox(height: 3),
          Text(
            utcStamp,
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.9),
              fontSize: 10,
              fontWeight: FontWeight.w600,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(height: 2),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                _isServerClockSynced
                    ? Icons.lock_clock_rounded
                    : Icons.schedule_rounded,
                size: 11,
                color: const Color(0xFF10B981),
              ),
              const SizedBox(width: 3),
              Text(
                _verificationCode,
                style: const TextStyle(
                  color: Color(0xFF6EE7B7),
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.5,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// Subtle translucent diagonal anti-prerecorded-video stamp across the stream
  Widget _buildAntiTamperBackdropWatermark(String utcStamp) {
    final distTag = _distanceMeters != null
        ? ' · ${_formatDistance(_distanceMeters!)}'
        : '';
    final stampLine = 'LocalEyes VERIFIED LIVE · $_verificationCode$distTag · $utcStamp';

    return IgnorePointer(
      child: Center(
        child: Transform.rotate(
          angle: -math.pi / 12,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                stampLine,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.16),
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1.0,
                  fontFeatures: const [FontFeature.tabularFigures()],
                  shadows: [
                    Shadow(
                      color: Colors.black.withValues(alpha: 0.35),
                      blurRadius: 3,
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

  Widget _remoteVideo() {
    if (_remoteUid != null && _channelName != null && _engine != null) {
      return AgoraVideoView(
        controller: VideoViewController.remote(
          rtcEngine: _engine!,
          canvas: VideoCanvas(uid: _remoteUid),
          connection: RtcConnection(channelId: _channelName!),
        ),
      );
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const SizedBox(
          width: 28,
          height: 28,
          child: CircularProgressIndicator(
            color: Colors.white54,
            strokeWidth: 2.2,
          ),
        ),
        const SizedBox(height: 14),
        Text(
          widget.isProvider
              ? 'Waiting for client to join...'
              : 'Waiting for local inspector to join...',
          style: const TextStyle(color: Colors.white70, fontSize: 15),
        ),
      ],
    );
  }
}
