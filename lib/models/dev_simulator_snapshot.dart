import 'package:equatable/equatable.dart';

/// Immutable snapshot of the Dev-only GPS Simulator state.
///
/// Used exclusively in debug / dev environments to feed simulated coordinates
/// through [ILocationService] without modifying any core navigation logic.
class DevSimulatorSnapshot extends Equatable {
  final bool isEnabled;
  final double latitude;
  final double longitude;
  final double speedKmh;
  final double headingDeg;
  final double accuracyMeters;
  final bool isAutoMoving;
  final bool simulateZeroSpeedBug;
  final bool isFollowingRoute;
  final int routeProgressIndex;
  final int routePointsCount;

  const DevSimulatorSnapshot({
    this.isEnabled = false,
    this.latitude = 10.7868,
    this.longitude = 106.6456,
    this.speedKmh = 25.0,
    this.headingDeg = 0.0,
    this.accuracyMeters = 5.0,
    this.isAutoMoving = false,
    this.simulateZeroSpeedBug = false,
    this.isFollowingRoute = false,
    this.routeProgressIndex = 0,
    this.routePointsCount = 0,
  });

  bool get isPoorAccuracy => accuracyMeters > 35.0;

  DevSimulatorSnapshot copyWith({
    bool? isEnabled,
    double? latitude,
    double? longitude,
    double? speedKmh,
    double? headingDeg,
    double? accuracyMeters,
    bool? isAutoMoving,
    bool? simulateZeroSpeedBug,
    bool? isFollowingRoute,
    int? routeProgressIndex,
    int? routePointsCount,
  }) {
    return DevSimulatorSnapshot(
      isEnabled: isEnabled ?? this.isEnabled,
      latitude: latitude ?? this.latitude,
      longitude: longitude ?? this.longitude,
      speedKmh: speedKmh ?? this.speedKmh,
      headingDeg: headingDeg ?? this.headingDeg,
      accuracyMeters: accuracyMeters ?? this.accuracyMeters,
      isAutoMoving: isAutoMoving ?? this.isAutoMoving,
      simulateZeroSpeedBug: simulateZeroSpeedBug ?? this.simulateZeroSpeedBug,
      isFollowingRoute: isFollowingRoute ?? this.isFollowingRoute,
      routeProgressIndex: routeProgressIndex ?? this.routeProgressIndex,
      routePointsCount: routePointsCount ?? this.routePointsCount,
    );
  }

  @override
  List<Object?> get props => [
        isEnabled,
        latitude,
        longitude,
        speedKmh,
        headingDeg,
        accuracyMeters,
        isAutoMoving,
        simulateZeroSpeedBug,
        isFollowingRoute,
        routeProgressIndex,
        routePointsCount,
      ];
}
