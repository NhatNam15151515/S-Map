import 'dart:async';
import 'package:s_map/interfaces/i_location_service.dart';
import 'package:s_map/models/models.dart';

/// Dev-only location proxy interface that intercepts [ILocationService]
/// to inject simulated start coordinates and movement without modifying
/// any production navigation or routing business logic.
abstract class IDevLocationSimulator implements ILocationService {
  DevSimulatorSnapshot get snapshot;
  Stream<DevSimulatorSnapshot> get snapshotStream;

  /// Enables simulation (if not already active) and sets the simulated coordinate.
  void setStartPosition(
    double latitude,
    double longitude, {
    double? headingDeg,
  });

  /// Updates simulated travel speed in km/h (clamped to 0..80 km/h).
  void setSpeedKmh(double speedKmh);

  /// Updates simulated heading in degrees (normalized to 0..360).
  void setHeadingDeg(double headingDeg);

  /// Steps one movement tick along [bearingDeg] (breaks out of route-following).
  void stepInDirection(double bearingDeg, {double? stepMeters});

  /// Starts 1Hz automatic movement either along [routePoints] ([lat, lon])
  /// or along the current [headingDeg] if [routePoints] is null/empty.
  void startAutoMove({List<List<double>>? routePoints});

  /// Pauses automatic movement while keeping simulation enabled at current position.
  void pauseAutoMove();

  /// Toggles emitting `speed = 0.0 m/s` even while coordinates are moving
  /// (for reproducing Android Fused GPS zero-speed sensor stalls).
  void toggleZeroSpeedBug();

  /// Toggles accuracy between clean (5m) and noisy (50m).
  void togglePoorAccuracy();

  /// Turns off simulation and returns all [ILocationService] calls to real OS GPS.
  void disable();
}
