import 'package:flutter_test/flutter_test.dart';
import 'package:s_map/commons/blocs/blocs.dart';
import 'package:s_map/commons/cubits/cubits.dart';
import 'package:s_map/commons/utils/utils.dart';
import 'package:s_map/models/models.dart';

NavigationState _buildNavState({
  double? currentLimit,
  double? nextLimit,
  double? currentSpeedKmh,
  double distanceToNext = 100.0,
  int currentIndex = 0,
  int nextSign = 2,
  String? nextRoadEnvironment,
}) {
  final instructions = <RouteInstruction>[
    RouteInstruction(
      text: 'Đi thẳng',
      streetName: 'Đường A',
      distance: 200,
      time: 20000,
      sign: 0,
      points: const [[10.78, 106.64], [10.79, 106.64]],
      maxSpeedKmh: currentLimit,
    ),
    RouteInstruction(
      text: 'Rẽ phải',
      streetName: 'Đường B',
      distance: 200,
      time: 20000,
      sign: nextSign,
      points: const [[10.79, 106.64], [10.79, 106.65]],
      maxSpeedKmh: nextLimit,
      roadEnvironment: nextRoadEnvironment,
    ),
  ];

  final route = RouteResult(
    isSuccess: true,
    points: const [[10.78, 106.64], [10.79, 106.64], [10.79, 106.65]],
    distance: 400,
    time: 40000,
    instructions: instructions,
  );

  return NavigationState(
    status: NavigationStatus.navigating,
    currentRoute: route,
    currentInstructionIndex: currentIndex,
    currentInstruction: instructions[currentIndex],
    nextInstruction:
        currentIndex + 1 < instructions.length ? instructions[currentIndex + 1] : null,
    currentSpeedKmh: currentSpeedKmh,
    distanceToNextInstruction: distanceToNext,
  );
}

void main() {
  group('SpeedLimitAlertEvaluator', () {
    test('triggers upcoming speed limit alert once within 5-20m window', () {
      final evaluator = SpeedLimitAlertEvaluator();
      final t0 = DateTime(2026, 12, 14, 10, 0, 0);

      // Too far (50m) -> no alert
      expect(
        evaluator.evaluate(
          _buildNavState(currentLimit: 50, nextLimit: 40, currentSpeedKmh: 35, distanceToNext: 50),
          now: t0,
        ),
        isNull,
      );

      // Enters 20m window -> alerts once
      final alert = evaluator.evaluate(
        _buildNavState(currentLimit: 50, nextLimit: 40, currentSpeedKmh: 35, distanceToNext: 18),
        now: t0.add(const Duration(seconds: 1)),
      );
      expect(alert, isNotNull);
      expect(alert!.type, SpeedLimitAlertType.upcomingLimit);
      expect(alert.limitKmh, 40.0);

      // Same segment at 10m -> does not spam
      expect(
        evaluator.evaluate(
          _buildNavState(currentLimit: 50, nextLimit: 40, currentSpeedKmh: 35, distanceToNext: 10),
          now: t0.add(const Duration(seconds: 2)),
        ),
        isNull,
      );
    });

    test('triggers over-speed warning when speed >= limit + 4.5 km/h with cooldown', () {
      final evaluator = SpeedLimitAlertEvaluator();
      final t0 = DateTime(2026, 12, 14, 10, 0, 0);

      // +3 km/h over limit -> under 4.5 km/h margin -> no voice alert
      expect(
        evaluator.evaluate(
          _buildNavState(currentLimit: 40, currentSpeedKmh: 43),
          now: t0,
        ),
        isNull,
      );

      // +5 km/h over limit -> immediate over-speed warning
      final warn1 = evaluator.evaluate(
        _buildNavState(currentLimit: 40, currentSpeedKmh: 45),
        now: t0.add(const Duration(seconds: 1)),
      );
      expect(warn1, isNotNull);
      expect(warn1!.type, SpeedLimitAlertType.overSpeed);
      expect(warn1.limitKmh, 40.0);

      // 5s later still speeding -> suppressed by 15s cooldown
      expect(
        evaluator.evaluate(
          _buildNavState(currentLimit: 40, currentSpeedKmh: 47),
          now: t0.add(const Duration(seconds: 6)),
        ),
        isNull,
      );

      // 16s later still speeding -> reminds again
      final warn2 = evaluator.evaluate(
        _buildNavState(currentLimit: 40, currentSpeedKmh: 46),
        now: t0.add(const Duration(seconds: 17)),
      );
      expect(warn2, isNotNull);
      expect(warn2!.type, SpeedLimitAlertType.overSpeed);

      // Slows down to 41 km/h -> resets state -> speeding again warns immediately
      expect(
        evaluator.evaluate(
          _buildNavState(currentLimit: 40, currentSpeedKmh: 41),
          now: t0.add(const Duration(seconds: 18)),
        ),
        isNull,
      );
      final warn3 = evaluator.evaluate(
        _buildNavState(currentLimit: 40, currentSpeedKmh: 45),
        now: t0.add(const Duration(seconds: 19)),
      );
      expect(warn3, isNotNull);
      expect(warn3!.type, SpeedLimitAlertType.overSpeed);
    });

    test('triggers upcoming road warning signs (tunnel, roundabout, sharp turn, u-turn)',
        () {
      final evaluator = SpeedLimitAlertEvaluator();
      final t0 = DateTime(2026, 12, 14, 10, 0, 0);

      final tunnelState = _buildNavState(
        distanceToNext: 50,
        nextRoadEnvironment: 'TUNNEL',
      );
      expect(
        SpeedLimitAlertEvaluator.resolveUpcomingRoadSign(tunnelState),
        SpeedLimitAlertType.tunnel,
      );
      final tunnelAlert = evaluator.evaluate(tunnelState, now: t0);
      expect(tunnelAlert?.type, SpeedLimitAlertType.tunnel);
      // Same segment does not repeat
      expect(evaluator.evaluate(tunnelState, now: t0), isNull);

      expect(
        SpeedLimitAlertEvaluator.resolveUpcomingRoadSign(
          _buildNavState(distanceToNext: 60, nextSign: 6),
        ),
        SpeedLimitAlertType.roundabout,
      );
      expect(
        SpeedLimitAlertEvaluator.resolveUpcomingRoadSign(
          _buildNavState(distanceToNext: 40, nextSign: -3),
        ),
        SpeedLimitAlertType.sharpTurnLeft,
      );
      expect(
        SpeedLimitAlertEvaluator.resolveUpcomingRoadSign(
          _buildNavState(distanceToNext: 40, nextSign: -8),
        ),
        SpeedLimitAlertType.uTurn,
      );
    });
  });

  group('VoiceInstructionBuilder speed limit messages', () {
    test('formats upcoming 5/10/20m and over-speed Vietnamese sentences', () {
      expect(
        VoiceInstructionBuilder.buildUpcomingSpeedLimit(
          limitKmh: 40,
          distanceMeters: 18,
        ),
        'Phía trước 20 mét, giới hạn tốc độ 40 ki-lô-mét trên giờ',
      );
      expect(
        VoiceInstructionBuilder.buildUpcomingSpeedLimit(
          limitKmh: 30,
          distanceMeters: 10,
        ),
        'Phía trước 10 mét, giới hạn tốc độ 30 ki-lô-mét trên giờ',
      );
      expect(
        VoiceInstructionBuilder.buildUpcomingSpeedLimit(
          limitKmh: 30,
          distanceMeters: 6,
        ),
        'Phía trước 5 mét, giới hạn tốc độ 30 ki-lô-mét trên giờ',
      );
      expect(
        VoiceInstructionBuilder.buildOverSpeedWarning(limitKmh: 50),
        'Chú ý, bạn đang đi quá tốc độ giới hạn 50 ki-lô-mét trên giờ',
      );
    });
  });

  group('AppCubit speedAlertVoiceEnabled persistence', () {
    test('toggles and persists speedAlertVoiceEnabled', () async {
      final prefs = NoOpSharedPreferences();
      final cubit = AppCubit(sharedPreferences: prefs);

      expect(cubit.state.speedAlertVoiceEnabled, isTrue);

      cubit.toggleSpeedAlertVoice(false);
      expect(cubit.state.speedAlertVoiceEnabled, isFalse);
      expect(await prefs.getSpeedAlertVoiceEnabled(), isFalse);

      cubit.toggleSpeedAlertVoice(true);
      expect(cubit.state.speedAlertVoiceEnabled, isTrue);
      expect(await prefs.getSpeedAlertVoiceEnabled(), isTrue);

      await cubit.close();
    });
  });
}
