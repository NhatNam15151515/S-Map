import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:s_map/commons/cubits/cubits.dart';
import 'package:s_map/interfaces/interfaces.dart';
import 'package:s_map/screens/main/home/widgets/widgets.dart';
import 'package:s_map/services/services.dart';

class _FakeRealLocationService implements ILocationService {
  final StreamController<Position> controller =
      StreamController<Position>.broadcast();
  Position current = Position(
    latitude: 10.7700,
    longitude: 106.6600,
    timestamp: DateTime(2026, 1, 1),
    accuracy: 8.0,
    altitude: 0,
    altitudeAccuracy: 0,
    heading: 90,
    headingAccuracy: 5,
    speed: 3.0,
    speedAccuracy: 1,
  );

  @override
  Position get position => current;

  @override
  (double, double) get latLng => (current.latitude, current.longitude);

  @override
  Stream<Position> get positionStream => controller.stream;

  @override
  Stream<Position> getPositionStream({
    LocationAccuracy accuracy = LocationAccuracy.bestForNavigation,
    int distanceFilter = 0,
    Duration? intervalDuration,
    bool enableBackground = false,
    String? notificationTitle,
    String? notificationText,
    bool enableWakeLock = true,
  }) =>
      controller.stream;

  @override
  Future<Position> getCurrentPosition() async => current;

  @override
  Future<Position?> getLastKnownPosition() async => current;

  @override
  Future<bool> isLocationServiceEnabled() async => true;

  @override
  Future<LocationPermission> checkPermission() async =>
      LocationPermission.whileInUse;

  @override
  Future<LocationPermission> requestPermission() async =>
      LocationPermission.whileInUse;

  @override
  Future<bool> openLocationSettings() async => true;

  @override
  Future<bool> openAppSettings() async => true;

  @override
  Future<bool> isBatteryOptimizationIgnored() async => true;

  @override
  Future<bool> requestIgnoreBatteryOptimization() async => true;

  @override
  Future<bool> requestNotificationPermission() async => true;

  void dispose() {
    controller.close();
  }
}

void main() {
  late _FakeRealLocationService fakeReal;
  late DevLocationSimulatorService simulator;

  setUp(() {
    fakeReal = _FakeRealLocationService();
    simulator = DevLocationSimulatorService(realLocationService: fakeReal);
  });

  tearDown(() {
    simulator.dispose();
    fakeReal.dispose();
  });

  group('DevLocationSimulatorService', () {
    test('passes through to real ILocationService when disabled', () async {
      expect(simulator.snapshot.isEnabled, isFalse);

      final pos = await simulator.getCurrentPosition();
      expect(pos.latitude, closeTo(10.7700, 1e-6));
      expect(pos.longitude, closeTo(106.6600, 1e-6));
      expect(simulator.latLng, (10.7700, 106.6600));

      final received = <Position>[];
      final sub = simulator.getPositionStream().listen(received.add);
      fakeReal.controller.add(fakeReal.current);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await sub.cancel();

      expect(received, hasLength(1));
      expect(received.first.latitude, closeTo(10.7700, 1e-6));
    });

    test('setStartPosition intercepts getCurrentPosition and stream seamlessly',
        () async {
      final received = <Position>[];
      final sub = simulator.getPositionStream().listen(received.add);

      // Start at Hong Lac / Au Co area
      simulator.setStartPosition(10.7868, 106.6456, headingDeg: 270);
      await Future<void>.delayed(const Duration(milliseconds: 20));

      // Real OS GPS ticks while simulating must be ignored
      fakeReal.controller.add(fakeReal.current);
      await Future<void>.delayed(const Duration(milliseconds: 20));

      final current = await simulator.getCurrentPosition();
      expect(current.latitude, closeTo(10.7868, 1e-6));
      expect(current.longitude, closeTo(106.6456, 1e-6));
      expect(current.isMocked, isTrue);

      expect(received, hasLength(1));
      expect(received.first.latitude, closeTo(10.7868, 1e-6));

      await sub.cancel();
    });

    test('stepInDirection moves coordinate accurately along bearing', () {
      simulator.setStartPosition(10.7868, 106.6456);
      simulator.stepInDirection(0, stepMeters: 100.0); // Due North

      final dist = DevLocationSimulatorService.haversineDistance(
        10.7868,
        106.6456,
        simulator.snapshot.latitude,
        simulator.snapshot.longitude,
      );
      expect(dist, closeTo(100.0, 1.0));
      expect(simulator.snapshot.latitude, greaterThan(10.7868));
      expect(simulator.snapshot.headingDeg, closeTo(0.0, 1e-6));
    });

    test('simulateZeroSpeedBug emits speed 0.0 while coordinates still advance',
        () async {
      final received = <Position>[];
      final sub = simulator.getPositionStream().listen(received.add);

      simulator.setStartPosition(10.7868, 106.6456);
      simulator.toggleZeroSpeedBug();
      simulator.stepInDirection(90, stepMeters: 15.0);
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(received.last.speed, equals(0.0));
      expect(received.last.longitude, greaterThan(106.6456));

      await sub.cancel();
    });

    test('togglePoorAccuracy switches between 5m and 50m', () {
      simulator.setStartPosition(10.7868, 106.6456);
      expect(simulator.snapshot.accuracyMeters, equals(5.0));

      simulator.togglePoorAccuracy();
      expect(simulator.snapshot.accuracyMeters, equals(50.0));
      expect(simulator.snapshot.isPoorAccuracy, isTrue);

      simulator.togglePoorAccuracy();
      expect(simulator.snapshot.accuracyMeters, equals(5.0));
      expect(simulator.snapshot.isPoorAccuracy, isFalse);
    });

    test('disable restores real GPS pass-through', () async {
      simulator.setStartPosition(10.7868, 106.6456);
      expect(simulator.snapshot.isEnabled, isTrue);

      simulator.disable();
      expect(simulator.snapshot.isEnabled, isFalse);

      final pos = await simulator.getCurrentPosition();
      expect(pos.latitude, closeTo(10.7700, 1e-6));
    });
  });

  group('DevGpsSimulatorCubit', () {
    test('syncs state from IDevLocationSimulator snapshotStream', () async {
      final cubit = DevGpsSimulatorCubit(simulator: simulator);
      expect(cubit.state.isIdle, isTrue);

      cubit.toggleExpanded();
      expect(cubit.state.isPanelExpanded, isTrue);

      cubit.setStartPosition(10.7900, 106.6400);
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(cubit.state.isSimulating, isTrue);
      expect(cubit.state.snapshot.latitude, closeTo(10.7900, 1e-6));

      cubit.disable();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(cubit.state.isIdle, isTrue);

      await cubit.close();
    });
  });

  group('DevGpsSimulatorOverlay widget', () {
    testWidgets('renders inside Stack Positioned and expands cleanly',
        (tester) async {
      final previousDefault = DevGpsSimulatorCubit.defaultSimulator;
      DevGpsSimulatorCubit.defaultSimulator = simulator;
      final displayCubit = MapDisplayCubit(locationService: simulator);

      try {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Stack(
                children: [
                  Positioned(
                    left: 10,
                    right: 10,
                    bottom: 172,
                    child: Align(
                      alignment: Alignment.bottomLeft,
                      child: DevGpsSimulatorOverlay(displayCubit: displayCubit),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );

        expect(find.text('DEV GPS'), findsOneWidget);

        await tester.tap(find.text('DEV GPS'));
        await tester.pumpAndSettle();

        expect(find.textContaining('DEV GPS SIM'), findsOneWidget);
        expect(find.text('Tâm map'), findsOneWidget);
        expect(find.text('Đầu tuyến'), findsOneWidget);
        expect(find.text('Lỗi 0 km/h'), findsOneWidget);
        expect(find.text('Nhiễu 50m'), findsOneWidget);
      } finally {
        await displayCubit.close();
        DevGpsSimulatorCubit.defaultSimulator = previousDefault;
      }
    });
  });
}
