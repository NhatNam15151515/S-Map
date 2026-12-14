import 'dart:async';
import 'dart:math' as math;
import 'package:geolocator/geolocator.dart';
import 'package:s_map/interfaces/interfaces.dart';
import 'package:s_map/models/models.dart';
import 'package:s_map/services/location_services.dart';

/// Decorator/Proxy over [ILocationService] for Dev-only GPS simulation.
///
/// When disabled (`snapshot.isEnabled == false`), every call passes straight
/// through to the real OS [ILocationService]. When enabled, it feeds synthetic
/// 1Hz [Position] updates into the exact same [ILocationService] contract used
/// by `MapDisplayCubit`, `RoutePreviewCubit`, `NavigationBloc`, and `SearchScreen`.
class DevLocationSimulatorService implements IDevLocationSimulator {
  static final DevLocationSimulatorService instance =
      DevLocationSimulatorService();

  static const double _earthRadiusMeters = 6371000.0;
  static const double _cleanAccuracyMeters = 5.0;
  static const double _noisyAccuracyMeters = 50.0;
  static const Duration _tickInterval = Duration(seconds: 1);

  final ILocationService _realLocationService;

  DevSimulatorSnapshot _snapshot = const DevSimulatorSnapshot();
  final StreamController<DevSimulatorSnapshot> _snapshotController =
      StreamController<DevSimulatorSnapshot>.broadcast();
  final StreamController<Position> _simPositionController =
      StreamController<Position>.broadcast();

  Timer? _autoMoveTimer;
  List<List<double>> _routePoints = const [];
  int _routeSegmentIndex = 0;

  DevLocationSimulatorService({ILocationService? realLocationService})
      : _realLocationService = realLocationService ?? LocationService.instance;

  @override
  DevSimulatorSnapshot get snapshot => _snapshot;

  @override
  Stream<DevSimulatorSnapshot> get snapshotStream => _snapshotController.stream;

  void _updateSnapshot(DevSimulatorSnapshot next) {
    _snapshot = next;
    if (!_snapshotController.isClosed) {
      _snapshotController.add(next);
    }
  }

  Position _buildSimulatedPosition({double? overrideSpeedMs}) {
    final effectiveSpeedMs = _snapshot.simulateZeroSpeedBug
        ? 0.0
        : (overrideSpeedMs ?? (_snapshot.speedKmh / 3.6));
    return Position(
      latitude: _snapshot.latitude,
      longitude: _snapshot.longitude,
      timestamp: DateTime.now(),
      accuracy: _snapshot.accuracyMeters,
      altitude: 0.0,
      altitudeAccuracy: 0.0,
      heading: _snapshot.headingDeg,
      headingAccuracy: 5.0,
      speed: effectiveSpeedMs,
      speedAccuracy: 1.0,
      isMocked: true,
    );
  }

  void _emitCurrentPosition({double? overrideSpeedMs}) {
    if (!_snapshot.isEnabled || _simPositionController.isClosed) return;
    _simPositionController.add(
      _buildSimulatedPosition(overrideSpeedMs: overrideSpeedMs),
    );
  }

  // ── IDevLocationSimulator controls ──────────────────────────────────────

  @override
  void setStartPosition(
    double latitude,
    double longitude, {
    double? headingDeg,
  }) {
    _routePoints = const [];
    _routeSegmentIndex = 0;
    _updateSnapshot(
      _snapshot.copyWith(
        isEnabled: true,
        latitude: latitude,
        longitude: longitude,
        headingDeg: headingDeg != null
            ? _normalizeBearing(headingDeg)
            : _snapshot.headingDeg,
        isFollowingRoute: false,
        routeProgressIndex: 0,
        routePointsCount: 0,
      ),
    );
    _emitCurrentPosition(overrideSpeedMs: 0.0);
  }

  @override
  void setSpeedKmh(double speedKmh) {
    final clamped = speedKmh.clamp(0.0, 80.0);
    _updateSnapshot(_snapshot.copyWith(speedKmh: clamped));
  }

  @override
  void setHeadingDeg(double headingDeg) {
    _updateSnapshot(
      _snapshot.copyWith(
        headingDeg: _normalizeBearing(headingDeg),
        isFollowingRoute: false,
      ),
    );
  }

  @override
  void stepInDirection(double bearingDeg, {double? stepMeters}) {
    final normalizedBearing = _normalizeBearing(bearingDeg);
    final distance = stepMeters ??
        (_snapshot.speedKmh > 0 ? (_snapshot.speedKmh / 3.6) : 8.0);
    final nextCoord = moveCoordinate(
      _snapshot.latitude,
      _snapshot.longitude,
      distance,
      normalizedBearing,
    );

    _routePoints = const [];
    _routeSegmentIndex = 0;

    _updateSnapshot(
      _snapshot.copyWith(
        isEnabled: true,
        latitude: nextCoord.$1,
        longitude: nextCoord.$2,
        headingDeg: normalizedBearing,
        isFollowingRoute: false,
        routeProgressIndex: 0,
        routePointsCount: 0,
      ),
    );
    _emitCurrentPosition(overrideSpeedMs: distance);
  }

  @override
  void startAutoMove({List<List<double>>? routePoints}) {
    _autoMoveTimer?.cancel();

    var isFollowing = _snapshot.isFollowingRoute;
    var nextLat = _snapshot.latitude;
    var nextLon = _snapshot.longitude;
    var nextHeading = _snapshot.headingDeg;

    if (routePoints != null && routePoints.length >= 2) {
      _routePoints = List<List<double>>.unmodifiable(routePoints);
      _routeSegmentIndex = _findClosestRouteIndex(
        _routePoints,
        _snapshot.latitude,
        _snapshot.longitude,
      );
      isFollowing = true;
      // Snap heading toward the next waypoint along the route.
      if (_routeSegmentIndex + 1 < _routePoints.length) {
        final nextPt = _routePoints[_routeSegmentIndex + 1];
        nextHeading = calculateBearing(
          nextLat,
          nextLon,
          nextPt[0],
          nextPt[1],
        );
      }
    } else if (_routePoints.length < 2) {
      isFollowing = false;
    }

    _updateSnapshot(
      _snapshot.copyWith(
        isEnabled: true,
        latitude: nextLat,
        longitude: nextLon,
        headingDeg: nextHeading,
        isAutoMoving: true,
        isFollowingRoute: isFollowing,
        routeProgressIndex: _routeSegmentIndex,
        routePointsCount: _routePoints.length,
      ),
    );

    _emitCurrentPosition();
    _autoMoveTimer = Timer.periodic(_tickInterval, (_) => _onAutoMoveTick());
  }

  @override
  void pauseAutoMove() {
    _autoMoveTimer?.cancel();
    _autoMoveTimer = null;
    if (_snapshot.isAutoMoving) {
      _updateSnapshot(_snapshot.copyWith(isAutoMoving: false));
    }
  }

  @override
  void toggleZeroSpeedBug() {
    _updateSnapshot(
      _snapshot.copyWith(
        simulateZeroSpeedBug: !_snapshot.simulateZeroSpeedBug,
      ),
    );
    if (_snapshot.isEnabled) {
      _emitCurrentPosition();
    }
  }

  @override
  void togglePoorAccuracy() {
    final nextAccuracy = _snapshot.isPoorAccuracy
        ? _cleanAccuracyMeters
        : _noisyAccuracyMeters;
    _updateSnapshot(_snapshot.copyWith(accuracyMeters: nextAccuracy));
    if (_snapshot.isEnabled) {
      _emitCurrentPosition();
    }
  }

  @override
  void disable() {
    _autoMoveTimer?.cancel();
    _autoMoveTimer = null;
    _routePoints = const [];
    _routeSegmentIndex = 0;
    _updateSnapshot(
      _snapshot.copyWith(
        isEnabled: false,
        isAutoMoving: false,
        isFollowingRoute: false,
        routeProgressIndex: 0,
        routePointsCount: 0,
      ),
    );
  }

  void _onAutoMoveTick() {
    if (!_snapshot.isEnabled || !_snapshot.isAutoMoving) return;

    final stepMeters = _snapshot.speedKmh / 3.6;
    if (stepMeters <= 0.05) {
      _emitCurrentPosition(overrideSpeedMs: 0.0);
      return;
    }

    if (_snapshot.isFollowingRoute && _routePoints.length >= 2) {
      _advanceAlongRoute(stepMeters);
    } else {
      final nextCoord = moveCoordinate(
        _snapshot.latitude,
        _snapshot.longitude,
        stepMeters,
        _snapshot.headingDeg,
      );
      _updateSnapshot(
        _snapshot.copyWith(
          latitude: nextCoord.$1,
          longitude: nextCoord.$2,
        ),
      );
      _emitCurrentPosition(overrideSpeedMs: stepMeters);
    }
  }

  void _advanceAlongRoute(double stepMeters) {
    var remaining = stepMeters;
    var curLat = _snapshot.latitude;
    var curLon = _snapshot.longitude;
    var heading = _snapshot.headingDeg;
    var segIdx = _routeSegmentIndex;

    while (remaining > 0.01 && segIdx + 1 < _routePoints.length) {
      final target = _routePoints[segIdx + 1];
      final targetLat = target[0];
      final targetLon = target[1];
      final distToTarget = haversineDistance(
        curLat,
        curLon,
        targetLat,
        targetLon,
      );

      if (distToTarget < 0.05) {
        segIdx++;
        continue;
      }

      heading = calculateBearing(curLat, curLon, targetLat, targetLon);
      if (remaining >= distToTarget) {
        curLat = targetLat;
        curLon = targetLon;
        remaining -= distToTarget;
        segIdx++;
      } else {
        final moved = moveCoordinate(curLat, curLon, remaining, heading);
        curLat = moved.$1;
        curLon = moved.$2;
        remaining = 0.0;
      }
    }

    _routeSegmentIndex = segIdx;
    final reachedEnd = segIdx + 1 >= _routePoints.length;

    _updateSnapshot(
      _snapshot.copyWith(
        latitude: curLat,
        longitude: curLon,
        headingDeg: heading,
        routeProgressIndex: segIdx,
        isAutoMoving: !reachedEnd,
      ),
    );
    _emitCurrentPosition(overrideSpeedMs: reachedEnd ? 0.0 : stepMeters);

    if (reachedEnd) {
      _autoMoveTimer?.cancel();
      _autoMoveTimer = null;
    }
  }

  int _findClosestRouteIndex(
    List<List<double>> points,
    double lat,
    double lon,
  ) {
    var bestIdx = 0;
    var bestDist = double.infinity;
    for (var i = 0; i < points.length; i++) {
      final d = haversineDistance(lat, lon, points[i][0], points[i][1]);
      if (d < bestDist) {
        bestDist = d;
        bestIdx = i;
      }
    }
    return bestIdx;
  }

  // ── ILocationService delegation / interception ──────────────────────────

  @override
  Position get position => _snapshot.isEnabled
      ? _buildSimulatedPosition()
      : _realLocationService.position;

  @override
  (double, double) get latLng => _snapshot.isEnabled
      ? (_snapshot.latitude, _snapshot.longitude)
      : _realLocationService.latLng;

  @override
  Stream<Position> get positionStream => getPositionStream();

  @override
  Stream<Position> getPositionStream({
    LocationAccuracy accuracy = LocationAccuracy.bestForNavigation,
    int distanceFilter = 0,
    Duration? intervalDuration,
    bool enableBackground = false,
    String? notificationTitle,
    String? notificationText,
    bool enableWakeLock = true,
  }) {
    late final StreamController<Position> controller;
    StreamSubscription<Position>? realSub;
    StreamSubscription<Position>? simSub;

    controller = StreamController<Position>(
      onListen: () {
        simSub = _simPositionController.stream.listen(
          (pos) {
            if (_snapshot.isEnabled && !controller.isClosed) {
              controller.add(pos);
            }
          },
          onError: (Object error, StackTrace stack) {
            if (!controller.isClosed) controller.addError(error, stack);
          },
        );

        realSub = _realLocationService
            .getPositionStream(
              accuracy: accuracy,
              distanceFilter: distanceFilter,
              intervalDuration: intervalDuration,
              enableBackground: enableBackground,
              notificationTitle: notificationTitle,
              notificationText: notificationText,
              enableWakeLock: enableWakeLock,
            )
            .listen(
              (pos) {
                if (!_snapshot.isEnabled && !controller.isClosed) {
                  controller.add(pos);
                }
              },
              onError: (Object error, StackTrace stack) {
                if (!_snapshot.isEnabled && !controller.isClosed) {
                  controller.addError(error, stack);
                }
              },
            );

        // If simulation is already enabled when subscriber listens, emit immediately.
        if (_snapshot.isEnabled && !controller.isClosed) {
          controller.add(_buildSimulatedPosition());
        }
      },
      onCancel: () async {
        await realSub?.cancel();
        await simSub?.cancel();
      },
    );

    return controller.stream;
  }

  @override
  Future<Position> getCurrentPosition() async {
    if (_snapshot.isEnabled) {
      return _buildSimulatedPosition();
    }
    return _realLocationService.getCurrentPosition();
  }

  @override
  Future<Position?> getLastKnownPosition() async {
    if (_snapshot.isEnabled) {
      return _buildSimulatedPosition();
    }
    return _realLocationService.getLastKnownPosition();
  }

  @override
  Future<bool> isLocationServiceEnabled() async {
    if (_snapshot.isEnabled) return true;
    return _realLocationService.isLocationServiceEnabled();
  }

  @override
  Future<LocationPermission> checkPermission() async {
    if (_snapshot.isEnabled) return LocationPermission.whileInUse;
    return _realLocationService.checkPermission();
  }

  @override
  Future<LocationPermission> requestPermission() async {
    if (_snapshot.isEnabled) return LocationPermission.whileInUse;
    return _realLocationService.requestPermission();
  }

  @override
  Future<bool> openLocationSettings() =>
      _realLocationService.openLocationSettings();

  @override
  Future<bool> openAppSettings() => _realLocationService.openAppSettings();

  @override
  Future<bool> isBatteryOptimizationIgnored() =>
      _realLocationService.isBatteryOptimizationIgnored();

  @override
  Future<bool> requestIgnoreBatteryOptimization() =>
      _realLocationService.requestIgnoreBatteryOptimization();

  @override
  Future<bool> requestNotificationPermission() =>
      _realLocationService.requestNotificationPermission();

  // ── Pure Geodesic Helpers ───────────────────────────────────────────────

  /// Computes destination `(lat, lon)` after travelling [distanceMeters]
  /// from ([lat], [lon]) along [bearingDeg] (0 = North, 90 = East).
  static (double, double) moveCoordinate(
    double lat,
    double lon,
    double distanceMeters,
    double bearingDeg,
  ) {
    final angularDistance = distanceMeters / _earthRadiusMeters;
    final bearingRad = _degToRad(bearingDeg);
    final latRad = _degToRad(lat);
    final lonRad = _degToRad(lon);

    final sinLat2 = math.sin(latRad) * math.cos(angularDistance) +
        math.cos(latRad) * math.sin(angularDistance) * math.cos(bearingRad);
    final lat2 = math.asin(sinLat2.clamp(-1.0, 1.0));

    final y =
        math.sin(bearingRad) * math.sin(angularDistance) * math.cos(latRad);
    final x = math.cos(angularDistance) - math.sin(latRad) * math.sin(lat2);
    final lon2 = lonRad + math.atan2(y, x);

    return (_radToDeg(lat2), _radToDeg(lon2));
  }

  /// Great-circle Haversine distance in meters between two WGS84 coordinates.
  static double haversineDistance(
    double lat1,
    double lon1,
    double lat2,
    double lon2,
  ) {
    final dLat = _degToRad(lat2 - lat1);
    final dLon = _degToRad(lon2 - lon1);
    final a = math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(_degToRad(lat1)) *
            math.cos(_degToRad(lat2)) *
            math.sin(dLon / 2) *
            math.sin(dLon / 2);
    final c = 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
    return _earthRadiusMeters * c;
  }

  /// Initial bearing in degrees (0..360) from point 1 to point 2.
  static double calculateBearing(
    double lat1,
    double lon1,
    double lat2,
    double lon2,
  ) {
    final lat1Rad = _degToRad(lat1);
    final lat2Rad = _degToRad(lat2);
    final dLonRad = _degToRad(lon2 - lon1);
    final y = math.sin(dLonRad) * math.cos(lat2Rad);
    final x = math.cos(lat1Rad) * math.sin(lat2Rad) -
        math.sin(lat1Rad) * math.cos(lat2Rad) * math.cos(dLonRad);
    return _normalizeBearing(_radToDeg(math.atan2(y, x)));
  }

  static double _normalizeBearing(double deg) {
    final m = deg % 360.0;
    return m < 0 ? m + 360.0 : m;
  }

  static double _degToRad(double deg) => deg * math.pi / 180.0;
  static double _radToDeg(double rad) => rad * 180.0 / math.pi;

  /// Releases timers/controllers (mainly for unit tests).
  void dispose() {
    _autoMoveTimer?.cancel();
    _snapshotController.close();
    _simPositionController.close();
  }
}
