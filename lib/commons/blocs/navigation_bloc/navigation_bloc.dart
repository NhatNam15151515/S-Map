import 'dart:async';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:geolocator/geolocator.dart';
import 'package:s_map/commons/fallbacks/fallbacks.dart';
import 'package:s_map/commons/log/log.dart';
import 'package:s_map/commons/transformers/transformers.dart';
import 'package:s_map/commons/usecases/usecases.dart';
import 'package:s_map/commons/utils/map_geometry_utils.dart';
import 'package:s_map/commons/utils/utils.dart';
import 'package:s_map/constants/constants.dart';
import 'package:s_map/generated/locale_keys.g.dart';
import 'package:s_map/interfaces/interfaces.dart';
import 'package:s_map/models/models.dart';
import 'navigation_event.dart';
import 'navigation_state.dart';

export 'navigation_event.dart';
export 'navigation_state.dart';

/// Bộ điều khiển máy trạng thái dẫn đường (Lean Navigation Finite State Machine)
///
/// Tuân thủ nguyên tắc Clean Architecture chuẩn Google:
/// * Thao tác chuyển đổi trạng thái giao diện được tối ưu hoá qua [NavigationState].
/// * Ủy quyền số liệu và deadband cho [TripMetricsTracker].
/// * Ủy quyền lưu trữ và hoàn tất chuyến đi cho [NavigationPersistenceCoordinator].
/// * Ủy quyền chính sách thiết bị cho [NavigationDevicePolicy].
/// * Ủy quyền tính toán toạ độ và snap cho [NavigationTrackingCoordinator].
class NavigationBloc extends Bloc<NavigationEvent, NavigationState> {
  final IRoutingRepository _routingRepository;
  final IPoiRepository? _poiRepository;
  final ILocationService _locationService;
  final ISpeedLimitContributionService? _speedLimitContributionService;
  final ISpeedSignDetector? _speedSignDetector;
  final ISharedPreferences? _sharedPreferences;

  // Domain Subsystems
  final TripMetricsTracker _metricsTracker;
  final NavigationPersistenceCoordinator _persistenceCoordinator;
  final NavigationDevicePolicy _devicePolicy;
  final NavigationTrackingCoordinator _trackingCoordinator;

  /// Ngưỡng khóa đứng yên (Zero-Velocity Clamp): khi dừng đèn đỏ (< 1.5 m/s)
  /// và GPS dao động nhỏ hơn 4m, giữ nguyên tọa độ & góc quay cũ.
  static const double _stationarySpeedMps = 1.5;
  static const double _stationaryDriftClampMeters = 4.0;

  StreamSubscription<Position>? _locationSubscription;
  int _requestGeneration = 0;
  DateTime? _lastRerouteTime;
  DateTime? _lastGpsTimestamp;
  double? _prevFixLat;
  double? _prevFixLon;
  DateTime? _prevFixTime;
  double? _lastReliableMotionBearing;

  /// Optional global default service resolvers set by the composition root
  static ILocationService? defaultLocationService;
  static IPoiRepository? defaultPoiRepository;
  static ITurnByTurnEngine? defaultTurnByTurnEngine;
  static IDeviceInfoService? defaultDeviceInfoService;
  static IActiveTripService? defaultActiveTripService;
  static IVisitedPoiService? defaultVisitedPoiService;
  static ISpeedLimitContributionService? defaultSpeedLimitContributionService;
  static ISpeedSignDetector? defaultSpeedSignDetector;
  static ISharedPreferences? defaultSharedPreferences;

  /// Cache RAM toàn bộ điểm giới hạn tốc độ cục bộ (Hive) để tra cứu 0ms ở 1Hz.
  List<SpeedLimitContributionModel> _cachedLocalSpeedLimits = const [];

  /// Trạng thái Fallback AI Offline nhận diện biển tốc độ (Issue #140).
  final SpeedSignStabilityFilter _aiStabilityFilter = SpeedSignStabilityFilter();
  StreamSubscription<SpeedSignDetection>? _aiDetectorSubscription;
  bool _aiCameraEnabled = false;

  /// Cần hai fix liên tiếp để bỏ qua một lần GPS nhảy đơn lẻ; với stream 500ms,
  /// xác nhận lệch tuyến thường hoàn tất trong khoảng một giây.
  static const int minConsecutiveOffRouteTicks = 2;

  /// Ngưỡng vận tốc tối thiểu (km/h) để cho phép tự động tính lại đường (tránh trôi dạt khi đứng yên)
  static const double minMovingSpeedForRerouteKmh = 5.0;

  /// Chặn lặp route do GPS rung nhưng vẫn cho phép route đổi nhanh sau khi lệch thật.
  static const Duration _rerouteCooldown = Duration(milliseconds: 1500);

  int _consecutiveOffRouteTicks = 0;

  NavigationBloc({
    required IRoutingRepository routingRepository,
    required ITripRepository tripRepository,
    IPoiRepository? poiRepository,
    ILocationService? locationService,
    IOffRouteDetector? offRouteDetector,
    ITurnByTurnEngine? turnByTurnEngine,
    IDeviceInfoService? deviceInfoService,
    IActiveTripService? activeTripService,
    IVisitedPoiService? visitedPoiService,
    ISpeedLimitContributionService? speedLimitContributionService,
    ISpeedSignDetector? speedSignDetector,
    ISharedPreferences? sharedPreferences,
    TripMetricsTracker? metricsTracker,
    NavigationPersistenceCoordinator? persistenceCoordinator,
    NavigationDevicePolicy? devicePolicy,
    NavigationTrackingCoordinator? trackingCoordinator,
  }) : _routingRepository = routingRepository,
       _poiRepository = poiRepository ?? defaultPoiRepository,
       _locationService =
           locationService ??
           defaultLocationService ??
           const NoOpLocationService(),
       _speedLimitContributionService =
           speedLimitContributionService ??
           defaultSpeedLimitContributionService,
       _speedSignDetector = speedSignDetector ?? defaultSpeedSignDetector,
       _sharedPreferences = sharedPreferences ?? defaultSharedPreferences,
       _metricsTracker = metricsTracker ?? TripMetricsTracker(),
       _persistenceCoordinator =
           persistenceCoordinator ??
           NavigationPersistenceCoordinator(
             tripRepository: tripRepository,
             activeTripService:
                 activeTripService ??
                 defaultActiveTripService ??
                 const NoOpActiveTripService(),
             visitedPoiService:
                 visitedPoiService ??
                 defaultVisitedPoiService ??
                 const NoOpVisitedPoiService(),
           ),
       _devicePolicy =
           devicePolicy ??
           NavigationDevicePolicy(
             locationService:
                 locationService ??
                 defaultLocationService ??
                 const NoOpLocationService(),
             deviceInfoService:
                 deviceInfoService ??
                 defaultDeviceInfoService ??
                 const NoOpDeviceInfoService(),
           ),
       _trackingCoordinator =
           trackingCoordinator ??
           NavigationTrackingCoordinator(
             turnByTurnEngine:
                 turnByTurnEngine ??
                 defaultTurnByTurnEngine ??
                 const TurnByTurnEngine(),
             offRouteDetector: offRouteDetector ?? const OffRouteDetector(),
           ),
       super(const NavigationState()) {
    on<StartNavigation>(_onStartNavigation);
    on<LocationUpdated>(_onLocationUpdated, transformer: sequential());
    on<RerouteRequested>(_onRerouteRequested, transformer: restartable());
    on<StopNavigation>(_onStopNavigation);
    on<ClearNavigation>(_onClearNavigation);
    on<AllowBatteryOptimization>(_onAllowBatteryOptimization);
    on<SkipBatteryOptimization>(_onSkipBatteryOptimization);
    on<DismissBatteryOptimizationPrompt>(_onDismissBatteryOptimizationPrompt);
    on<CheckActiveSession>(_onCheckActiveSession);
    on<ResumeNavigation>(_onResumeNavigation);
    on<DiscardActiveSession>(_onDiscardActiveSession);
    on<SaveActiveSessionSnapshot>(
      _onSaveActiveSessionSnapshot,
      transformer: sequential(),
    );
    on<RouteTrafficHazardsLoaded>(_onRouteTrafficHazardsLoaded);
    on<LocalSpeedLimitsLoaded>(_onLocalSpeedLimitsLoaded);
    on<SubmitUserSpeedLimit>(_onSubmitUserSpeedLimit);
    on<AiSpeedSignCameraToggled>(_onAiSpeedSignCameraToggled);
    on<AiSpeedSignDetected>(_onAiSpeedSignDetected);
  }

  void _onAiSpeedSignCameraToggled(
    AiSpeedSignCameraToggled event,
    Emitter<NavigationState> emit,
  ) {
    _aiCameraEnabled = event.enabled;
    _syncAiDetectorGate();
  }

  Future<void> _onAiSpeedSignDetected(
    AiSpeedSignDetected event,
    Emitter<NavigationState> emit,
  ) async {
    if (!state.isNavigating || !_aiCameraEnabled) return;

    // Tuyệt đối không ghi đè khi đã có dữ liệu từ User Local hoặc OSM maxspeed
    final hasUserManual =
        state.localSpeedLimitSource ==
            SpeedLimitContributionSource.userManual &&
        state.localSpeedLimitOverrideKmh != null;
    if (hasUserManual || state.currentInstruction?.maxSpeedKmh != null) {
      unawaited(_stopAiDetector());
      return;
    }

    final confirmed = _aiStabilityFilter.push(event.detection);
    if (confirmed == null) return;

    final lat = state.displayLat ?? state.origin?.lat;
    final lon = state.displayLon ?? state.origin?.lon;
    if (lat == null || lon == null) return;

    final record = SpeedLimitContributionModel(
      id: 'ai_${confirmed.detectedAt.microsecondsSinceEpoch}',
      lat: lat,
      lon: lon,
      headingDeg: state.currentHeading,
      speedLimitKmh: confirmed.speedLimitKmh,
      source: SpeedLimitContributionSource.aiOffline,
      confidence: confirmed.confidence,
      isSynced: false,
      updatedAt: confirmed.detectedAt,
    );

    _upsertLocalSpeedLimitInRam(record);
    emit(
      state.copyWith(
        localSpeedLimitOverrideKmh: record.speedLimitKmh,
        localSpeedLimitSource: SpeedLimitContributionSource.aiOffline,
      ),
    );

    final service = _speedLimitContributionService;
    if (service == null) return;
    try {
      await service.saveContribution(record);
      DLog.info(
        '🤖 [NavigationBloc] AI offline confirmed ${record.speedLimitKmh.round()} km/h (conf=${record.confidence.toStringAsFixed(2)})',
      );
    } catch (e, stack) {
      DLog.warning(
        '⚠️ [NavigationBloc] Failed to save AI offline speed limit: $e',
        e,
        stack,
      );
    }
  }

  Future<void> _loadAiCameraPreferenceAndSync(int generation) async {
    final prefs = _sharedPreferences;
    if (prefs != null) {
      try {
        _aiCameraEnabled = await prefs.getAiSpeedSignCameraEnabled();
      } catch (_) {}
    }
    if (isClosed || generation != _requestGeneration) return;
    _syncAiDetectorGate();
  }

  void _syncAiDetectorGate() {
    final detector = _speedSignDetector;
    if (detector == null) return;

    final hasUserManual =
        state.localSpeedLimitSource ==
            SpeedLimitContributionSource.userManual &&
        state.localSpeedLimitOverrideKmh != null;
    final hasOsmMaxSpeed = state.currentInstruction?.maxSpeedKmh != null;
    final shouldRunAi =
        state.isNavigating &&
        _aiCameraEnabled &&
        !hasUserManual &&
        !hasOsmMaxSpeed;

    if (shouldRunAi) {
      _aiDetectorSubscription ??= detector.detections.listen(
        (detection) {
          if (!isClosed) {
            add(AiSpeedSignDetected(detection: detection));
          }
        },
        onError: (Object error) {
          DLog.warning('⚠️ [NavigationBloc] AI detector stream error: $error');
        },
      );
      if (!detector.isRunning) {
        unawaited(detector.start(maxFps: 2));
      }
    } else {
      if (detector.isRunning || _aiDetectorSubscription != null) {
        unawaited(_stopAiDetector());
      }
    }
  }

  Future<void> _stopAiDetector() async {
    _aiStabilityFilter.reset();
    await _aiDetectorSubscription?.cancel();
    _aiDetectorSubscription = null;
    final detector = _speedSignDetector;
    if (detector != null && detector.isRunning) {
      await detector.stop();
    }
  }

  void _onLocalSpeedLimitsLoaded(
    LocalSpeedLimitsLoaded event,
    Emitter<NavigationState> emit,
  ) {
    if (!state.isNavigating || event.requestGeneration != _requestGeneration) {
      return;
    }
    _cachedLocalSpeedLimits = List<SpeedLimitContributionModel>.from(
      event.contributions,
    );
    final lat = state.displayLat;
    final lon = state.displayLon;
    if (lat == null || lon == null) return;

    final match = SpeedLimitContributionMatcher.findBestMatch(
      contributions: _cachedLocalSpeedLimits,
      lat: lat,
      lon: lon,
      headingDeg: state.currentHeading,
    );
    emit(
      state.copyWith(
        localSpeedLimitOverrideKmh: match?.speedLimitKmh,
        localSpeedLimitSource: match?.source,
        clearLocalSpeedLimit: match == null,
      ),
    );
    _syncAiDetectorGate();
  }

  Future<void> _onSubmitUserSpeedLimit(
    SubmitUserSpeedLimit event,
    Emitter<NavigationState> emit,
  ) async {
    if (!state.isNavigating || event.speedLimitKmh <= 0) return;

    final lat = state.displayLat ?? state.origin?.lat;
    final lon = state.displayLon ?? state.origin?.lon;
    if (lat == null || lon == null) return;

    final now = DateTime.now();
    final record = SpeedLimitContributionModel(
      id: 'sl_${now.microsecondsSinceEpoch}',
      lat: lat,
      lon: lon,
      headingDeg: state.currentHeading,
      speedLimitKmh: event.speedLimitKmh,
      source: SpeedLimitContributionSource.userManual,
      confidence: 1.0,
      isSynced: false,
      updatedAt: now,
    );

    // Cập nhật ngay state & RAM cache để HUD và giọng nói phản hồi tức thì.
    _upsertLocalSpeedLimitInRam(record);
    emit(
      state.copyWith(
        localSpeedLimitOverrideKmh: record.speedLimitKmh,
        localSpeedLimitSource: record.source,
      ),
    );
    _syncAiDetectorGate();

    final service = _speedLimitContributionService;
    if (service == null) return;
    try {
      await service.saveContribution(record);
      DLog.info(
        '🚦 [NavigationBloc] Saved local speed limit ${record.speedLimitKmh.round()} km/h at (${lat.toStringAsFixed(5)}, ${lon.toStringAsFixed(5)}) heading=${record.headingDeg?.toStringAsFixed(0)}°',
      );
    } catch (e, stack) {
      DLog.warning(
        '⚠️ [NavigationBloc] Failed to save local speed limit: $e',
        e,
        stack,
      );
    }
  }

  void _upsertLocalSpeedLimitInRam(SpeedLimitContributionModel record) {
    final updated = List<SpeedLimitContributionModel>.from(
      _cachedLocalSpeedLimits,
    );
    updated.removeWhere((existing) {
      if (existing.source != record.source) return false;
      final dist = MapGeometryUtils.haversineDistanceMeters(
        existing.lat,
        existing.lon,
        record.lat,
        record.lon,
      );
      if (dist > 25.0) return false;
      if (existing.headingDeg != null && record.headingDeg != null) {
        final diff = MapGeometryUtils.angularDifferenceDegrees(
          existing.headingDeg!,
          record.headingDeg!,
        );
        if (diff > 45.0) return false;
      }
      return true;
    });
    updated.add(record);
    _cachedLocalSpeedLimits = updated;
  }

  Future<void> _prefetchLocalSpeedLimits(int generation) async {
    final service = _speedLimitContributionService;
    if (service == null) return;
    try {
      final contributions = await service.getAllContributions();
      if (isClosed || generation != _requestGeneration) return;
      add(
        LocalSpeedLimitsLoaded(
          contributions: contributions,
          requestGeneration: generation,
        ),
      );
    } catch (e) {
      DLog.warning(
        '⚠️ [NavigationBloc] Failed to load local speed limits from Hive: $e',
      );
    }
  }

  void _onRouteTrafficHazardsLoaded(
    RouteTrafficHazardsLoaded event,
    Emitter<NavigationState> emit,
  ) {
    if (!state.isNavigating || event.requestGeneration != _requestGeneration) {
      return;
    }
    emit(state.copyWith(routeHazards: event.hazards));
  }

  Future<void> _prefetchTrafficHazardsForRoute(
    RouteResult route,
    int generation,
  ) async {
    final repo = _poiRepository;
    if (repo == null || route.points.length < 2) return;
    final bounds = TrafficHazardRouteMatcher.computeExpandedRouteBounds(
      route.points,
    );
    if (bounds == null) return;

    try {
      final candidates = await repo.findTrafficHazardsInBounds(
        minLat: bounds.minLat,
        maxLat: bounds.maxLat,
        minLon: bounds.minLon,
        maxLon: bounds.maxLon,
      );
      if (isClosed || generation != _requestGeneration) return;
      final matched = TrafficHazardRouteMatcher.matchHazardsToRoute(
        routePoints: route.points,
        candidates: candidates,
      );
      if (isClosed || generation != _requestGeneration) return;
      add(
        RouteTrafficHazardsLoaded(
          hazards: matched,
          requestGeneration: generation,
        ),
      );
    } catch (e) {
      DLog.warning('⚠️ [NavigationBloc] Prefetch traffic hazards failed: $e');
    }
  }

  ActiveTripSnapshot? _buildSnapshotFromState() =>
      state.toSnapshot(metrics: _metricsTracker);

  Future<void> _onCheckActiveSession(
    CheckActiveSession event,
    Emitter<NavigationState> emit,
  ) async {
    if (state.isNavigating) return;

    try {
      final session = await _persistenceCoordinator.getActiveSession();
      if (isClosed || emit.isDone) return;
      if (session != null && session.isValid()) {
        DLog.info(
          '🔔 [NavigationBloc] Found pending active trip session to "${session.destinationName}"',
        );
        emit(state.copyWith(pendingResumeSession: session));
      }
    } catch (e, stack) {
      if (isClosed || emit.isDone) return;
      DLog.error(
        '❌ [NavigationBloc] Error checking active session: $e',
        e,
        stack,
      );
    }
  }

  Future<void> _onResumeNavigation(
    ResumeNavigation event,
    Emitter<NavigationState> emit,
  ) async {
    final snapshot = event.snapshot;
    if (await _persistenceCoordinator.isSessionExpired(snapshot)) {
      emit(state.copyWith(clearPendingResumeSession: true));
      return;
    }

    DLog.info(
      '🚀 [NavigationBloc] Resuming Navigation from snapshot to "${snapshot.destinationName}" (${snapshot.destination.lat}, ${snapshot.destination.lon})',
    );

    final generation = ++_requestGeneration;
    await _cancelGpsSubscription();
    _persistenceCoordinator.stopAutoSave();

    if (generation != _requestGeneration || isClosed || emit.isDone) return;

    _lastRerouteTime = null;
    _lastGpsTimestamp = null;
    _prevFixLat = snapshot.lastKnownLat ?? snapshot.origin.lat;
    _prevFixLon = snapshot.lastKnownLon ?? snapshot.origin.lon;
    _prevFixTime = null;
    final resumeHeading = MapGeometryUtils.computeRouteLookaheadBearing(
      points: snapshot.initialRoute.points,
      segmentIndex: snapshot.currentSegmentIndex,
      currentLat: _prevFixLat!,
      currentLon: _prevFixLon!,
    );
    _lastReliableMotionBearing = resumeHeading;
    _metricsTracker.restoreFromSnapshot(snapshot);

    final progress = _trackingCoordinator
        .processLocationTick(
          currentLat: snapshot.lastKnownLat ?? snapshot.origin.lat,
          currentLon: snapshot.lastKnownLon ?? snapshot.origin.lon,
          route: snapshot.initialRoute,
          destination: snapshot.destination,
          currentSegmentIndex: snapshot.currentSegmentIndex,
          currentInstructionIndex: snapshot.currentInstructionIndex,
          hasMoved: false,
        )
        .progress;

    emit(
      NavigationState.resume(
        snapshot: snapshot,
        progress: progress,
        promptBatteryOptimizationOem: null,
        initialHeading: resumeHeading,
      ),
    );

    _persistenceCoordinator.startAutoSave(() {
      if (!isClosed) add(const SaveActiveSessionSnapshot());
    });
    add(const SaveActiveSessionSnapshot());

    // Keep Screen On — giữ màn hình sáng suốt phiên chỉ đường (resume)
    unawaited(_devicePolicy.enableKeepScreenOn());

    final destName =
        snapshot.destinationName ??
        LocaleKeys.routing_destination_fallback.tr();
    _listenGpsStream(destName);
    _requestNotificationPermissionInBackground();
    unawaited(_prefetchTrafficHazardsForRoute(snapshot.initialRoute, generation));
    unawaited(_prefetchLocalSpeedLimits(generation));
    unawaited(_loadAiCameraPreferenceAndSync(generation));
  }

  Future<void> _onDiscardActiveSession(
    DiscardActiveSession event,
    Emitter<NavigationState> emit,
  ) async {
    DLog.info('🗑️ [NavigationBloc] Discarding pending active trip session');
    await _persistenceCoordinator.clearActiveSessionSafely();
    if (isClosed || emit.isDone) return;
    emit(state.copyWith(clearPendingResumeSession: true));
  }

  Future<void> _onSaveActiveSessionSnapshot(
    SaveActiveSessionSnapshot event,
    Emitter<NavigationState> emit,
  ) async {
    final snapshot = _buildSnapshotFromState();
    if (snapshot == null) return;

    try {
      await _persistenceCoordinator.saveActiveSession(snapshot);
    } catch (e, stack) {
      if (isClosed || emit.isDone) return;
      DLog.warning(
        '⚠️ [NavigationBloc] Storage error while auto-saving active session: $e',
        e,
        stack,
      );
      emit(state.copyWith(errorMessageKey: LocaleKeys.routing_storage_warning));
    }
  }

  Future<void> _onStartNavigation(
    StartNavigation event,
    Emitter<NavigationState> emit,
  ) async {
    DLog.info(
      '🚀 [NavigationBloc] Starting Navigation to "${event.destinationName}" (${event.destination.lat}, ${event.destination.lon})',
    );

    final generation = ++_requestGeneration;
    await _cancelGpsSubscription();
    _persistenceCoordinator.stopAutoSave();

    if (generation != _requestGeneration || isClosed) return;

    _lastRerouteTime = null;
    _lastGpsTimestamp = null;
    _prevFixLat = event.origin.lat;
    _prevFixLon = event.origin.lon;
    _prevFixTime = null;
    final initialHeading = MapGeometryUtils.computeRouteLookaheadBearing(
      points: event.initialRoute.points,
      segmentIndex: 0,
      currentLat: event.origin.lat,
      currentLon: event.origin.lon,
    );
    _lastReliableMotionBearing = initialHeading;
    _consecutiveOffRouteTicks = 0;
    _metricsTracker.reset();
    final initialProgress = _trackingCoordinator.initializeProgress(
      event.initialRoute.instructions,
    );
    final promptOem = await _devicePolicy.checkBatteryOptimizationPrompt();
    if (generation != _requestGeneration || isClosed || emit.isDone) return;

    emit(
      NavigationState.start(
        initialRoute: event.initialRoute,
        origin: event.origin,
        originName: event.originName,
        destination: event.destination,
        destinationName: event.destinationName,
        profile: event.profile,
        initialProgress: initialProgress,
        promptBatteryOptimizationOem: promptOem,
        initialHeading: initialHeading,
      ),
    );

    _persistenceCoordinator.startAutoSave(() {
      if (!isClosed) add(const SaveActiveSessionSnapshot());
    });
    add(const SaveActiveSessionSnapshot());

    // Keep Screen On — giữ màn hình sáng suốt phiên chỉ đường
    unawaited(_devicePolicy.enableKeepScreenOn());

    final destName =
        event.destinationName ?? LocaleKeys.routing_destination_fallback.tr();
    _listenGpsStream(destName);
    _requestNotificationPermissionInBackground();
    unawaited(_prefetchTrafficHazardsForRoute(event.initialRoute, generation));
    unawaited(_prefetchLocalSpeedLimits(generation));
    unawaited(_loadAiCameraPreferenceAndSync(generation));
  }

  void _requestNotificationPermissionInBackground() {
    unawaited(
      _devicePolicy.requestNotificationPermission().catchError((Object error) {
        DLog.warning(
          '⚠️ [NavigationBloc] Notification permission request failed: $error',
        );
      }),
    );
  }

  Future<void> _onAllowBatteryOptimization(
    AllowBatteryOptimization event,
    Emitter<NavigationState> emit,
  ) async {
    await _devicePolicy.requestIgnoreBatteryOptimization();
    if (isClosed || emit.isDone) return;
    emit(state.copyWith(clearPromptBatteryOptimization: true));
  }

  void _onSkipBatteryOptimization(
    SkipBatteryOptimization event,
    Emitter<NavigationState> emit,
  ) {
    emit(state.copyWith(clearPromptBatteryOptimization: true));
  }

  void _onDismissBatteryOptimizationPrompt(
    DismissBatteryOptimizationPrompt event,
    Emitter<NavigationState> emit,
  ) {
    emit(state.copyWith(clearPromptBatteryOptimization: true));
  }

  Future<void> _onLocationUpdated(
    LocationUpdated event,
    Emitter<NavigationState> emit,
  ) async {
    if (!state.isNavigating || !state.hasRoute) return;

    // Một số thiết bị có thể phát fix cũ sau fix mới. Bỏ qua để bộ lọc và
    // tiến độ tuyến không bị lùi về vị trí trước đó.
    final timestamp = event.timestamp;
    if (timestamp != null &&
        _lastGpsTimestamp != null &&
        !timestamp.isAfter(_lastGpsTimestamp!)) {
      return;
    }
    if (timestamp != null) _lastGpsTimestamp = timestamp;

    final accuracy = event.accuracy;
    final isAccuracyAcceptable =
        accuracy == null || accuracy <= RoutingConstants.maxGpsAccuracyMeters;

    // Một số thiết bị Android trả speed = 0.0 m/s trong khu phố hẹp dù tọa độ GPS
    // vẫn đang di chuyển. Tính vận tốc fallback Δs/Δt để không bị 0 km/h khóa chết reroute.
    final nowTime = timestamp ?? DateTime.now();
    double? effectiveSpeedMps = event.speed;
    if (isAccuracyAcceptable &&
        (effectiveSpeedMps == null || effectiveSpeedMps < 0.5) &&
        _prevFixLat != null &&
        _prevFixLon != null &&
        _prevFixTime != null) {
      final movedMeters = MapGeometryUtils.haversineDistanceMeters(
        _prevFixLat!,
        _prevFixLon!,
        event.latitude,
        event.longitude,
      );
      final dtSec = nowTime.difference(_prevFixTime!).inMicroseconds / 1e6;
      if (movedMeters >= 2.5 && dtSec >= 0.3 && dtSec <= 15.0) {
        final derivedMps = (movedMeters / dtSec).clamp(0.0, 35.0);
        if (derivedMps >= _stationarySpeedMps) {
          effectiveSpeedMps = derivedMps;
        }
      }
    }

    final speedKmh = effectiveSpeedMps != null
        ? effectiveSpeedMps * RoutingConstants.msToKmhFactor
        : null;

    // Không đưa fix kém chính xác vào tracking / map matching
    if (!isAccuracyAcceptable) {
      emit(
        state.copyWith(
          currentLat: state.currentLat ?? event.latitude,
          currentLon: state.currentLon ?? event.longitude,
          currentSpeedKmh: speedKmh,
          currentHeading: event.heading,
          currentAccuracy: event.accuracy,
        ),
      );
      return;
    }

    final isFirstGpsFix = _prevFixTime == null;
    final prevLat = _prevFixLat;
    final prevLon = _prevFixLon;
    final stepMovedMeters = (prevLat != null && prevLon != null)
        ? MapGeometryUtils.haversineDistanceMeters(
            prevLat,
            prevLon,
            event.latitude,
            event.longitude,
          )
        : 0.0;
    if (stepMovedMeters >= 2.0 && prevLat != null && prevLon != null) {
      _lastReliableMotionBearing = MapGeometryUtils.calculateBearing(
        prevLat,
        prevLon,
        event.latitude,
        event.longitude,
      );
    }

    _prevFixLat = event.latitude;
    _prevFixLon = event.longitude;
    _prevFixTime = nowTime;

    // Lọc bỏ heading = 0.0 mặc định của Android Location.getBearing() khi chip GPS
    // không xuất bearing (tránh khóa cứng bản đồ ở hướng Bắc 0°).
    final double? validSensorHeading = (event.heading != null &&
            event.heading!.isFinite &&
            event.heading! > 0.0 &&
            event.heading! <= 360.0)
        ? event.heading
        : null;

    // Dùng trực tiếp tọa độ OS Fused (không qua Kalman tránh trễ pha ở ngã rẽ),
    // kết hợp Quy tắc 3 (Zero-Velocity Clamp) để khóa trôi GPS khi dừng đèn đỏ.
    double trackingLat = event.latitude;
    double trackingLon = event.longitude;
    bool isStationaryClamped = false;
    if (effectiveSpeedMps != null &&
        effectiveSpeedMps < _stationarySpeedMps &&
        state.currentLat != null &&
        state.currentLon != null) {
      final movedMeters = MapGeometryUtils.haversineDistanceMeters(
        state.currentLat!,
        state.currentLon!,
        event.latitude,
        event.longitude,
      );
      if (movedMeters < _stationaryDriftClampMeters) {
        trackingLat = state.currentLat!;
        trackingLon = state.currentLon!;
        isStationaryClamped = true;
      }
    }

    // 0. Tích luỹ số liệu vận tốc, quãng đường và tên đường hiện tại vào MetricsTracker
    _metricsTracker.recordFix(
      lat: trackingLat,
      lon: trackingLon,
      speedKmh: speedKmh,
      streetName: state.isOffRoute
          ? null
          : state.currentInstruction?.streetName,
      timestamp: nowTime,
    );

    // 1. Phân tích chu kỳ vị trí thông qua TrackingCoordinator
    final tick = _trackingCoordinator.processLocationTick(
      currentLat: trackingLat,
      currentLon: trackingLon,
      route: state.currentRoute!,
      destination: state.destination,
      currentSegmentIndex: state.currentSegmentIndex,
      currentInstructionIndex: state.currentInstructionIndex,
      hasMoved: _metricsTracker.hasMoved,
      accuracyMeters: accuracy,
    );

    // 1b. Chọn hướng di chuyển (effectiveHeading) chuẩn Google Maps:
    // - Khi đang đứng yên bị Zero-Velocity Clamp: khóa hướng hiện tại (không xoay
    //   loạn do nhiễu GPS); nếu là fix đầu tiên có sensor heading hợp lệ thì lấy nó.
    // - Khi đang di chuyển bám tuyến: ưu tiên hướng nhìn trước 22m trên đường (routeBearing)
    //   nếu vector di chuyển thực tế cùng chiều (<= 105°), giúp bản đồ thẳng tắp
    //   theo lòng đường và bo cua mượt. Nếu quay đầu ngược chiều (> 105°) thì xoay
    //   theo hướng chạy thật (motionCandidate).
    // - Khi lệch tuyến: dùng vector di chuyển GPS thực tế (hoặc sensorHeading hợp lệ).
    final routeBearing = MapGeometryUtils.computeRouteLookaheadBearing(
      points: state.currentRoute!.points,
      segmentIndex: tick.segmentIndex,
      currentLat: tick.snappedLat ?? trackingLat,
      currentLon: tick.snappedLon ?? trackingLon,
    );
    final double? motionCandidate = stepMovedMeters >= 2.0
        ? _lastReliableMotionBearing
        : (validSensorHeading ??
            _lastReliableMotionBearing ??
            state.currentHeading);

    final double? effectiveHeading;
    if (isStationaryClamped) {
      effectiveHeading = isFirstGpsFix
          ? (validSensorHeading ?? state.currentHeading ?? routeBearing)
          : (state.currentHeading ?? routeBearing);
    } else if (!tick.isOffRoute &&
        tick.distanceToRoute <= 25.0 &&
        routeBearing != null) {
      if (motionCandidate == null || (speedKmh ?? 0.0) < 5.0) {
        effectiveHeading = routeBearing;
      } else if (MapGeometryUtils.angularDifferenceDegrees(
            motionCandidate,
            routeBearing,
          ) <=
          105.0) {
        effectiveHeading = routeBearing;
      } else {
        effectiveHeading = motionCandidate;
      }
    } else {
      effectiveHeading = motionCandidate ?? state.currentHeading;
    }

    // 2. Xử lý khi đã đến đích
    if (tick.isArrived) {
      DLog.info('🏁 [NavigationBloc] User arrived at destination!');
      _requestGeneration++;
      await _cancelGpsSubscription();
      await _devicePolicy.disableKeepScreenOn();

      final tripRoute = _buildTripRouteForFinalization();
      final result = await _persistenceCoordinator.finalizeTrip(
        metrics: _metricsTracker,
        startTime: state.tripStartTime,
        origin: state.tripOrigin ?? state.origin,
        originName: state.tripOriginName,
        destination: state.destination,
        destinationName: state.destinationName,
        profile: state.profile,
        polyline: tripRoute.points,
        hasArrived: true,
        stopLat: trackingLat,
        stopLon: trackingLon,
      );
      if (isClosed) return;

      emit(
        state.copyWithArrival(
          currentLat: trackingLat,
          currentLon: trackingLon,
          filteredLat: trackingLat,
          filteredLon: trackingLon,
          currentSpeedKmh: speedKmh,
          currentHeading: effectiveHeading,
          currentAccuracy: event.accuracy,
          currentInstructionIndex: tick.progress.currentInstructionIndex,
          currentInstruction: tick.progress.currentInstruction,
          nextInstruction: tick.progress.nextInstruction,
          metrics: _metricsTracker,
          tripSummary: result.summary,
        ),
      );
      return;
    }

    // 3. Tra cứu giới hạn tốc độ cục bộ (Hive RAM cache, 0ms) theo tọa độ & chiều đi
    final localSpeedMatch = SpeedLimitContributionMatcher.findBestMatch(
      contributions: _cachedLocalSpeedLimits,
      lat: tick.snappedLat ?? trackingLat,
      lon: tick.snappedLon ?? trackingLon,
      headingDeg: effectiveHeading,
    );

    // 4. Cập nhật toạ độ và chỉ dẫn đường (có map-matched snapping)
    emit(
      state.copyWithTick(
        tick: tick,
        currentLat: trackingLat,
        currentLon: trackingLon,
        filteredLat: trackingLat,
        filteredLon: trackingLon,
        currentSpeedKmh: speedKmh,
        currentHeading: effectiveHeading,
        currentAccuracy: event.accuracy,
        metrics: _metricsTracker,
        localSpeedLimitOverrideKmh: localSpeedMatch?.speedLimitKmh,
        localSpeedLimitSource: localSpeedMatch?.source,
        clearLocalSpeedLimit: localSpeedMatch == null,
      ),
    );

    // Chỉ tính route mới sau khi nhiều fix liên tiếp xác nhận lệch tuyến.
    _syncAiDetectorGate();
    _checkAutoReroute(
      tick,
      trackingLat,
      trackingLon,
      speedKmh,
      event.heading,
      event.headingAccuracy,
    );
  }

  Future<void> _onRerouteRequested(
    RerouteRequested event,
    Emitter<NavigationState> emit,
  ) async {
    if (state.destination == null) {
      DLog.warning('⚠️ [NavigationBloc] Cannot reroute: destination is null');
      return;
    }

    final generation = ++_requestGeneration;
    DLog.info(
      '🔄 [NavigationBloc] Rerouting [Gen #$generation] from (${event.currentPosition.lat.toStringAsFixed(5)}, ${event.currentPosition.lon.toStringAsFixed(5)}) to (${state.destination!.lat.toStringAsFixed(5)}, ${state.destination!.lon.toStringAsFixed(5)})',
    );

    emit(
      state.copyWith(
        status: NavigationStatus.rerouting,
        isRerouting: true,
        requestGeneration: generation,
        messageKey: LocaleKeys.routing_rerouting,
        clearError: true,
      ),
    );

    try {
      // Unified Incremental Rerouting: ưu tiên tính đoạn nối cục bộ vào điểm neo
      // phía trước trên tuyến hiện tại rồi ghép phần đuôi có sẵn (áp dụng cho cả
      // tuyến người dùng vẽ sẵn lẫn tuyến hệ thống tìm đường).
      RouteResult? newRoute;
      final existingRoute = state.currentRoute;
      if (existingRoute != null) {
        final anchor = IncrementalRerouteHelper.findRejoinAnchor(
          currentRoute: existingRoute,
          currentPosition: event.currentPosition,
          currentInstructionIndex: state.currentInstructionIndex,
        );
        if (anchor != null) {
          DLog.info(
            '🧩 [NavigationBloc] Incremental reroute to anchor #${anchor.instructionIndex} (${anchor.targetPoint.lat.toStringAsFixed(5)}, ${anchor.targetPoint.lon.toStringAsFixed(5)}) — keeping ${(anchor.remainingTailDistanceMeters / 1000).toStringAsFixed(2)}km tail',
          );
          final bridgeRoute = await _routingRepository.calculateRoute(
            fromLat: event.currentPosition.lat,
            fromLon: event.currentPosition.lon,
            toLat: anchor.targetPoint.lat,
            toLon: anchor.targetPoint.lon,
            vehicleProfile: state.profile,
          );
          if (isClosed || emit.isDone || generation != _requestGeneration) {
            return;
          }
          if (bridgeRoute.isSuccess && bridgeRoute.hasPoints) {
            newRoute = IncrementalRerouteHelper.stitchRoute(
              bridgeRoute: bridgeRoute,
              originalRoute: existingRoute,
              anchor: anchor,
            );
          }
        }
      }

      // Fallback an toàn về tính toàn tuyến tới đích nếu không có điểm neo hợp lý
      newRoute ??= await _routingRepository.calculateRoute(
        fromLat: event.currentPosition.lat,
        fromLon: event.currentPosition.lon,
        toLat: state.destination!.lat,
        toLon: state.destination!.lon,
        vehicleProfile: state.profile,
      );

      if (isClosed || emit.isDone || generation != _requestGeneration) {
        DLog.info(
          '⏭️ [NavigationBloc] Stale reroute response discarded (#$generation vs #$_requestGeneration)',
        );
        return;
      }

      if (newRoute.isSuccess && newRoute.hasPoints) {
        DLog.info(
          '✅ [NavigationBloc] Reroute calculated successfully: ${(newRoute.distance / 1000).toStringAsFixed(2)}km, ${(newRoute.time / 60000).round()} mins',
        );
        final newProgress = _trackingCoordinator.initializeProgress(
          newRoute.instructions,
        );

        emit(
          state.copyWithRerouteSuccess(
            newRoute: newRoute,
            newOrigin: event.currentPosition,
            newProgress: newProgress,
            requestGeneration: generation,
            messageKey: LocaleKeys.routing_reroute_success,
            completedRoutePoints: _appendCompletedRoutePrefix(
              state.completedRoutePoints,
              state.currentRoute?.points ?? const [],
              event.currentPosition,
            ),
          ),
        );
        add(const SaveActiveSessionSnapshot());
        unawaited(_prefetchTrafficHazardsForRoute(newRoute, generation));
      } else {
        DLog.error(
          '❌ [NavigationBloc] Reroute calculation failed: ${newRoute.errorMessage}',
        );
        emit(
          state.copyWith(
            status: NavigationStatus.navigating,
            isRerouting: false,
            requestGeneration: generation,
            errorMessageKey:
                newRoute.errorMessage ?? LocaleKeys.routing_error_generic,
          ),
        );
      }
    } catch (e, stack) {
      if (isClosed || emit.isDone || generation != _requestGeneration) return;
      DLog.error(
        '❌ [NavigationBloc] Exception in reroute calculation: $e',
        e,
        stack,
      );
      emit(
        state.copyWith(
          status: NavigationStatus.navigating,
          isRerouting: false,
          requestGeneration: generation,
          errorMessageKey: LocaleKeys.routing_error_generic,
        ),
      );
    }
  }

  Future<void> _onStopNavigation(
    StopNavigation event,
    Emitter<NavigationState> emit,
  ) async {
    final generation = ++_requestGeneration;
    DLog.info('🛑 [NavigationBloc] Stopping navigation [Gen #$generation]');

    await _cancelGpsSubscription();
    await _stopAiDetector();
    // Tắt Keep Screen On — trả lại quyền kiểm soát màn hình cho OS
    unawaited(_devicePolicy.disableKeepScreenOn());

    if (isClosed || emit.isDone || generation != _requestGeneration) return;

    if (state.status == NavigationStatus.arrived ||
        state.status == NavigationStatus.stopped) {
      if (state.status != NavigationStatus.stopped) {
        emit(state.copyWith(status: NavigationStatus.stopped));
      }
      return;
    }

    if (state.tripStartTime != null) {
      final stopLat =
          state.snappedLat ?? state.currentLat ?? _metricsTracker.lastValidLat;
      final stopLon =
          state.snappedLon ?? state.currentLon ?? _metricsTracker.lastValidLon;

      final tripRoute = _buildTripRouteForFinalization();
      final result = await _persistenceCoordinator.finalizeTrip(
        metrics: _metricsTracker,
        startTime: state.tripStartTime,
        origin: state.tripOrigin ?? state.origin,
        originName: state.tripOriginName,
        destination: state.destination,
        destinationName: state.destinationName,
        profile: state.profile,
        polyline: tripRoute.points,
        hasArrived: false,
        stopLat: stopLat,
        stopLon: stopLon,
        currentSegmentIndex: tripRoute.currentSegmentIndex,
      );

      emit(
        state.copyWith(
          status: NavigationStatus.stopped,
          tripSummary: result.summary,
        ),
      );
    } else {
      emit(
        state.copyWith(
          status: NavigationStatus.stopped,
          clearTripSummary: true,
        ),
      );
    }
  }

  Future<void> _onClearNavigation(
    ClearNavigation event,
    Emitter<NavigationState> emit,
  ) async {
    DLog.info('🧹 [NavigationBloc] Clearing navigation state back to initial');
    final generation = ++_requestGeneration;
    _persistenceCoordinator.stopAutoSave();
    unawaited(_persistenceCoordinator.clearActiveSessionSafely());

    await _cancelGpsSubscription();
    await _stopAiDetector();
    // Tắt Keep Screen On khi clear navigation
    unawaited(_devicePolicy.disableKeepScreenOn());

    if (generation != _requestGeneration || isClosed) return;

    _lastRerouteTime = null;
    _lastGpsTimestamp = null;
    _prevFixLat = null;
    _prevFixLon = null;
    _prevFixTime = null;
    _lastReliableMotionBearing = null;
    _cachedLocalSpeedLimits = const [];
    _metricsTracker.reset();
    _consecutiveOffRouteTicks = 0;
    emit(const NavigationState());
  }

  void _checkAutoReroute(
    TrackingTickResult tick,
    double currentLat,
    double currentLon,
    double? speedKmh,
    double? headingDeg,
    double? headingAccuracyDeg,
  ) {
    final isOppositeDirection = _isMovingOppositeRoute(
      segmentIndex: tick.segmentIndex,
      headingDeg: headingDeg,
      headingAccuracyDeg: headingAccuracyDeg,
      speedKmh: speedKmh,
    );
    final isDeviationCandidate = tick.isOffRoute || isOppositeDirection;

    if (!isDeviationCandidate) {
      // Cần các fix lệch liên tiếp; fix trở lại đúng tuyến xoá xác nhận cũ.
      _consecutiveOffRouteTicks = 0;
      return;
    }

    _consecutiveOffRouteTicks++;

    if (_consecutiveOffRouteTicks < minConsecutiveOffRouteTicks) {
      DLog.info(
        '⏳ [NavigationBloc] Off-route detected ($_consecutiveOffRouteTicks/$minConsecutiveOffRouteTicks ticks, dist: ${tick.distanceToRoute.toStringAsFixed(1)}m). Awaiting confirmation window.',
      );
      return;
    }

    // Xe được coi là đứng yên nếu cảm biến vận tốc ghi nhận < 5.0 km/h (khi dừng đèn đỏ).
    // Nếu thiết bị không cung cấp vận tốc, fallback kiểm tra xem đã có dịch chuyển thực tế chưa.
    final isStationary = speedKmh != null
        ? speedKmh < minMovingSpeedForRerouteKmh
        : !_metricsTracker.hasMoved;

    if (isStationary) {
      DLog.info(
        '🛑 [NavigationBloc] Off-route suppressed: vehicle is stationary (${speedKmh?.toStringAsFixed(1)} km/h).',
      );
      return;
    }

    if (!state.isRerouting) {
      final now = DateTime.now();
      final canReroute =
          _lastRerouteTime == null ||
          now.difference(_lastRerouteTime!) >= _rerouteCooldown;

      if (canReroute) {
        _lastRerouteTime = now;
        _consecutiveOffRouteTicks = 0;
        DLog.info(
          '🔄 [NavigationBloc] Auto-triggering reroute after $minConsecutiveOffRouteTicks confirmed fixes (distance=${tick.distanceToRoute.toStringAsFixed(1)}m, oppositeDirection=$isOppositeDirection)',
        );
        add(
          RerouteRequested(
            currentPosition: RoutePoint(lat: currentLat, lon: currentLon),
          ),
        );
      }
    }
  }

  bool _isMovingOppositeRoute({
    required int segmentIndex,
    required double? headingDeg,
    required double? headingAccuracyDeg,
    required double? speedKmh,
  }) {
    if (headingDeg == null ||
        speedKmh == null ||
        speedKmh < minMovingSpeedForRerouteKmh ||
        (headingAccuracyDeg != null && headingAccuracyDeg > 45.0)) {
      return false;
    }

    final points = state.currentRoute?.points;
    if (points == null || points.length < 2) return false;
    final index = segmentIndex.clamp(0, points.length - 2).toInt();
    final start = points[index];
    final end = points[index + 1];
    if (start.length < 2 || end.length < 2) return false;
    final routeHeading = MapGeometryUtils.bearing(
      start[0],
      start[1],
      end[0],
      end[1],
    );
    final difference = ((headingDeg - routeHeading + 540.0) % 360.0) - 180.0;

    // Chỉ xem là đi ngược khi lệch gần 180°, tránh nhầm những khúc cong hoặc
    // thao tác rẽ trái/phải bình thường với việc đi sai hướng trên cùng tuyến.
    return difference.abs() >= 120.0;
  }

  List<List<double>> _appendCompletedRoutePrefix(
    List<List<double>> completed,
    List<List<double>> routePoints,
    RoutePoint currentPosition,
  ) {
    if (routePoints.isEmpty) return completed;

    final (
      segmentIndex,
      _,
      closestLat,
      closestLon,
    ) = MapGeometryUtils.findClosestPointOnPolyline(
      pLat: currentPosition.lat,
      pLon: currentPosition.lon,
      points: routePoints,
    );
    final prefix = routePoints
        .take(segmentIndex + 1)
        .map((point) => List<double>.from(point))
        .toList();
    final projectedPoint = [closestLat, closestLon];
    if (prefix.isEmpty ||
        MapGeometryUtils.haversineDistanceMeters(
              prefix.last[0],
              prefix.last[1],
              closestLat,
              closestLon,
            ) >
            1.0) {
      prefix.add(projectedPoint);
    }

    if (MapGeometryUtils.haversineDistanceMeters(
          prefix.last[0],
          prefix.last[1],
          currentPosition.lat,
          currentPosition.lon,
        ) >
        3.0) {
      prefix.add([currentPosition.lat, currentPosition.lon]);
    }

    return _joinRoutePoints(completed, prefix);
  }

  ({List<List<double>>? points, int? currentSegmentIndex})
  _buildTripRouteForFinalization() {
    final completed = state.completedRoutePoints;
    final current = state.currentRoute?.points;
    if (current == null || current.isEmpty) {
      return (
        points: completed.isEmpty ? null : completed,
        currentSegmentIndex: null,
      );
    }
    if (completed.isEmpty) {
      return (points: current, currentSegmentIndex: state.currentSegmentIndex);
    }

    final startsAtCompletedEnd =
        MapGeometryUtils.haversineDistanceMeters(
          completed.last[0],
          completed.last[1],
          current.first[0],
          current.first[1],
        ) <=
        5.0;
    final points = _joinRoutePoints(
      completed,
      startsAtCompletedEnd ? current.skip(1).toList() : current,
    );
    final segmentOffset = startsAtCompletedEnd
        ? completed.length - 1
        : completed.length;

    return (
      points: points,
      currentSegmentIndex: segmentOffset + state.currentSegmentIndex,
    );
  }

  List<List<double>> _joinRoutePoints(
    List<List<double>> first,
    List<List<double>> second,
  ) {
    if (first.isEmpty) return second.map(List<double>.from).toList();
    if (second.isEmpty) return first.map(List<double>.from).toList();

    final joined = first.map((point) => List<double>.from(point)).toList();
    final skipFirst =
        MapGeometryUtils.haversineDistanceMeters(
          joined.last[0],
          joined.last[1],
          second.first[0],
          second.first[1],
        ) <=
        5.0;
    joined.addAll(
      second.skip(skipFirst ? 1 : 0).map((point) => List<double>.from(point)),
    );
    return joined;
  }

  Future<void> _cancelGpsSubscription() async {
    await _locationSubscription?.cancel();
    _locationSubscription = null;
  }

  void _listenGpsStream(String destName) {
    final stream = _locationService.getPositionStream(
      // Dẫn đường cần nhận fix thường xuyên để camera và chỉ dẫn không tụt
      // phía sau người dùng. Mức này chỉ hoạt động trong phiên navigation.
      accuracy: LocationAccuracy.bestForNavigation,
      distanceFilter: 1,
      enableBackground: true,
      notificationTitle: LocaleKeys.routing_foreground_notification_title.tr(),
      notificationText: LocaleKeys.routing_foreground_notification_text.tr(
        args: [destName],
      ),
      // Dùng tần số 1Hz (1000ms) khớp đúng chu kỳ GNSS phần cứng của OS Fused
      intervalDuration: const Duration(seconds: 1),
      enableWakeLock: true,
    );

    _locationSubscription = stream.listen(
      (position) {
        if (!isClosed) {
          add(LocationUpdated.fromPosition(position));
        }
      },
      onError: (error) {
        DLog.error('❌ [NavigationBloc] GPS Position Stream error: $error');
      },
    );
  }

  @override
  Future<void> close() async {
    DLog.info(
      '🧹 [NavigationBloc] Disposing NavigationBloc and cancelling GPS listeners',
    );
    _requestGeneration++;
    _persistenceCoordinator.dispose();
    _lastRerouteTime = null;
    _lastGpsTimestamp = null;
    _prevFixLat = null;
    _prevFixLon = null;
    _prevFixTime = null;
    _lastReliableMotionBearing = null;
    _cachedLocalSpeedLimits = const [];
    _metricsTracker.reset();
    await _cancelGpsSubscription();
    await _stopAiDetector();
    // Safety: tắt wakelock khi bloc bị dispose
    unawaited(_devicePolicy.disableKeepScreenOn());
    return super.close();
  }
}
