import 'package:s_map/commons/blocs/navigation_bloc/navigation_state.dart';

enum SpeedLimitAlertType {
  upcomingLimit,
  overSpeed,
}

class SpeedLimitAlertDecision {
  final SpeedLimitAlertType type;
  final double limitKmh;
  final double? distanceMeters;

  const SpeedLimitAlertDecision({
    required this.type,
    required this.limitKmh,
    this.distanceMeters,
  });
}

/// Pure stateful evaluator for speed-limit voice reminders and over-speed warnings.
///
/// Rules:
/// 1. **Over-speed warning:** Triggered when GPS speed exceeds `currentSpeedLimit`
///    by at least [overSpeedToleranceKmh] (4.5 km/h — covering the 4–5 km/h margin),
///    with a [overSpeedCooldown] (15s) to avoid spamming every GPS tick.
///    Resets immediately once the rider slows back to within `limit + 2.0 km/h`.
/// 2. **Upcoming speed limit reminder:** Triggered once per upcoming segment when
///    the next instruction carries a different `maxSpeedKmh` and distance is within
///    `[upcomingMinMeters, upcomingMaxMeters]` (5–10–20m window).
class SpeedLimitAlertEvaluator {
  static const double overSpeedToleranceKmh = 4.5;
  static const double overSpeedResetMarginKmh = 2.0;
  static const double upcomingMinMeters = 4.0;
  static const double upcomingMaxMeters = 20.0;
  static const Duration overSpeedCooldown = Duration(seconds: 15);

  DateTime? _lastOverSpeedWarningAt;
  bool _wasOverSpeed = false;
  int? _lastAnnouncedUpcomingInstructionIndex;

  void reset() {
    _lastOverSpeedWarningAt = null;
    _wasOverSpeed = false;
    _lastAnnouncedUpcomingInstructionIndex = null;
  }

  /// Evaluates the current navigation state and returns a [SpeedLimitAlertDecision]
  /// if a voice reminder or over-speed warning should be spoken right now.
  SpeedLimitAlertDecision? evaluate(
    NavigationState current, {
    DateTime? now,
  }) {
    if (!current.isNavigating) {
      reset();
      return null;
    }

    final currentTime = now ?? DateTime.now();

    // 1. Over-speed check (higher priority than upcoming reminder)
    final currentLimit = current.currentSpeedLimit;
    final currentSpeed = current.currentSpeedKmh;
    if (currentLimit != null && currentSpeed != null) {
      if (currentSpeed >= currentLimit + overSpeedToleranceKmh) {
        final cooldownElapsed = _lastOverSpeedWarningAt == null ||
            currentTime.difference(_lastOverSpeedWarningAt!) >=
                overSpeedCooldown;
        if (!_wasOverSpeed || cooldownElapsed) {
          _wasOverSpeed = true;
          _lastOverSpeedWarningAt = currentTime;
          return SpeedLimitAlertDecision(
            type: SpeedLimitAlertType.overSpeed,
            limitKmh: currentLimit,
          );
        }
      } else if (currentSpeed <= currentLimit + overSpeedResetMarginKmh) {
        _wasOverSpeed = false;
      }
    } else {
      _wasOverSpeed = false;
    }

    // 2. Upcoming speed limit reminder (5–10–20m before next segment)
    final nextIns = current.nextInstruction;
    final nextLimit = nextIns?.maxSpeedKmh;
    final nextIdx = current.currentInstructionIndex + 1;
    final dist = current.distanceToNextInstruction;

    if (nextLimit != null &&
        nextLimit != currentLimit &&
        dist >= upcomingMinMeters &&
        dist <= upcomingMaxMeters &&
        _lastAnnouncedUpcomingInstructionIndex != nextIdx) {
      _lastAnnouncedUpcomingInstructionIndex = nextIdx;
      return SpeedLimitAlertDecision(
        type: SpeedLimitAlertType.upcomingLimit,
        limitKmh: nextLimit,
        distanceMeters: dist,
      );
    }

    return null;
  }
}
