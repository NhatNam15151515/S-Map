import 'package:s_map/commons/blocs/navigation_bloc/navigation_state.dart';
import 'package:s_map/models/models.dart';

enum SpeedLimitAlertType {
  upcomingLimit,
  overSpeed,
  sharpTurnLeft,
  sharpTurnRight,
  roundabout,
  uTurn,
  tunnel,
  ferry,
}

class SpeedLimitAlertDecision {
  final SpeedLimitAlertType type;
  final double? limitKmh;
  final double? distanceMeters;

  const SpeedLimitAlertDecision({
    required this.type,
    this.limitKmh,
    this.distanceMeters,
  });
}

/// Pure stateful evaluator for speed-limit & traffic road-sign voice alerts.
///
/// Supported offline road signs (100% backed by GraphHopper + OSM data):
/// 1. **Over-speed warning (P.127):** Speed >= `limit + 4.5 km/h` (15s cooldown).
/// 2. **Upcoming speed limit (P.127):** 4–20m before a new `maxSpeedKmh` segment.
/// 3. **Tunnel (W.240) / Ferry:** 20–80m / 25–100m before `roadEnvironment` change.
/// 4. **Sharp curve (W.201a/b):** 20–60m before `turnSharpLeft` / `turnSharpRight`.
/// 5. **Roundabout (W.206):** 25–80m before `useRoundabout`.
/// 6. **U-Turn (I.409):** 20–60m before `uTurnLeft` / `uTurnRight` / `uTurnUnknown`.
class SpeedLimitAlertEvaluator {
  static const double overSpeedToleranceKmh = 4.5;
  static const double overSpeedResetMarginKmh = 2.0;
  static const double upcomingMinMeters = 4.0;
  static const double upcomingMaxMeters = 20.0;
  static const double roadSignMinMeters = 15.0;
  static const double sharpTurnMaxMeters = 60.0;
  static const double roundaboutMaxMeters = 80.0;
  static const double tunnelMaxMeters = 80.0;
  static const double ferryMaxMeters = 100.0;
  static const Duration overSpeedCooldown = Duration(seconds: 15);

  DateTime? _lastOverSpeedWarningAt;
  bool _wasOverSpeed = false;
  int? _lastAnnouncedUpcomingLimitIndex;
  int? _lastAnnouncedRoadSignIndex;

  void reset() {
    _lastOverSpeedWarningAt = null;
    _wasOverSpeed = false;
    _lastAnnouncedUpcomingLimitIndex = null;
    _lastAnnouncedRoadSignIndex = null;
  }

  /// Resolves the active upcoming traffic warning sign (for HUD display)
  /// without mutating evaluator state.
  static SpeedLimitAlertType? resolveUpcomingRoadSign(NavigationState state) {
    if (!state.isNavigating) return null;
    final nextIns = state.nextInstruction;
    if (nextIns == null) return null;

    final dist = state.distanceToNextInstruction;
    if (dist < roadSignMinMeters) return null;

    final nextEnv = nextIns.roadEnvironment?.toUpperCase();
    final currentEnv = state.currentInstruction?.roadEnvironment?.toUpperCase();
    if (nextEnv == 'TUNNEL' &&
        currentEnv != 'TUNNEL' &&
        dist <= tunnelMaxMeters) {
      return SpeedLimitAlertType.tunnel;
    }
    if (nextEnv == 'FERRY' &&
        currentEnv != 'FERRY' &&
        dist <= ferryMaxMeters) {
      return SpeedLimitAlertType.ferry;
    }

    final type = nextIns.type;
    if (type == InstructionType.useRoundabout && dist <= roundaboutMaxMeters) {
      return SpeedLimitAlertType.roundabout;
    }
    if (type == InstructionType.turnSharpLeft && dist <= sharpTurnMaxMeters) {
      return SpeedLimitAlertType.sharpTurnLeft;
    }
    if (type == InstructionType.turnSharpRight && dist <= sharpTurnMaxMeters) {
      return SpeedLimitAlertType.sharpTurnRight;
    }
    if (type.isUTurn && dist <= sharpTurnMaxMeters) {
      return SpeedLimitAlertType.uTurn;
    }

    return null;
  }

  /// Evaluates the current navigation state and returns a [SpeedLimitAlertDecision]
  /// if a voice reminder or warning should be spoken right now.
  SpeedLimitAlertDecision? evaluate(
    NavigationState current, {
    DateTime? now,
  }) {
    if (!current.isNavigating) {
      reset();
      return null;
    }

    final currentTime = now ?? DateTime.now();

    // 1. Over-speed check (highest priority)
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

    final nextIns = current.nextInstruction;
    final nextIdx = current.currentInstructionIndex + 1;
    final dist = current.distanceToNextInstruction;

    // 2. Upcoming speed limit reminder (5–10–20m before next segment)
    final nextLimit = nextIns?.maxSpeedKmh;
    if (nextLimit != null &&
        nextLimit != currentLimit &&
        dist >= upcomingMinMeters &&
        dist <= upcomingMaxMeters &&
        _lastAnnouncedUpcomingLimitIndex != nextIdx) {
      _lastAnnouncedUpcomingLimitIndex = nextIdx;
      return SpeedLimitAlertDecision(
        type: SpeedLimitAlertType.upcomingLimit,
        limitKmh: nextLimit,
        distanceMeters: dist,
      );
    }

    // 3. Upcoming road warning signs (tunnel, ferry, roundabout, sharp turn, u-turn)
    final roadSign = resolveUpcomingRoadSign(current);
    if (roadSign != null && _lastAnnouncedRoadSignIndex != nextIdx) {
      _lastAnnouncedRoadSignIndex = nextIdx;
      return SpeedLimitAlertDecision(
        type: roadSign,
        distanceMeters: dist,
      );
    }

    return null;
  }
}
