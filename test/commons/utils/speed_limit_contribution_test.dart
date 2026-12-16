import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:s_map/commons/blocs/blocs.dart';
import 'package:s_map/commons/fallbacks/fallbacks.dart';
import 'package:s_map/commons/utils/utils.dart';
import 'package:s_map/interfaces/interfaces.dart';
import 'package:s_map/models/models.dart';
import 'package:s_map/screens/main/home/widgets/navigation/navigation_speedometer.dart';

class _InMemorySpeedLimitService implements ISpeedLimitContributionService {
  final List<SpeedLimitContributionModel> items = [];

  @override
  Future<void> init() async {}

  @override
  Future<void> saveContribution(
    SpeedLimitContributionModel contribution,
  ) async {
    items.removeWhere((e) => e.id == contribution.id);
    items.add(contribution);
  }

  @override
  Future<List<SpeedLimitContributionModel>> getAllContributions() async {
    return List<SpeedLimitContributionModel>.from(items);
  }

  @override
  Future<List<SpeedLimitContributionModel>> getUnsyncedContributions() async {
    return items.where((e) => !e.isSynced).toList();
  }

  @override
  Future<void> markAsSynced(List<String> ids) async {
    final idSet = ids.toSet();
    for (int i = 0; i < items.length; i++) {
      if (idSet.contains(items[i].id)) {
        items[i] = items[i].copyWith(isSynced: true);
      }
    }
  }

  @override
  Future<SpeedLimitContributionModel?> findMatchingContribution({
    required double lat,
    required double lon,
    double? headingDeg,
    double maxRadiusMeters = 45.0,
    double maxHeadingDiffDegrees = 45.0,
  }) async {
    return SpeedLimitContributionMatcher.findBestMatch(
      contributions: items,
      lat: lat,
      lon: lon,
      headingDeg: headingDeg,
      maxRadiusMeters: maxRadiusMeters,
      maxHeadingDiffDegrees: maxHeadingDiffDegrees,
    );
  }

  @override
  Future<void> clearAll() async {
    items.clear();
  }
}

class _StubRoutingRepository implements IRoutingRepository {
  @override
  Future<RouteResult> calculateRoute({
    required double fromLat,
    required double fromLon,
    required double toLat,
    required double toLon,
    String? vehicleProfile,
  }) async =>
      const RouteResult(isSuccess: false);

  @override
  Future<List<RouteResult>> calculateAlternativeRoutes({
    required double fromLat,
    required double fromLon,
    required double toLat,
    required double toLon,
    String? vehicleProfile,
  }) async => const [];

  @override
  Future<SnappedRoadPoint> snapToRoad({
    required double lat,
    required double lon,
  }) async =>
      SnappedRoadPoint(
        isSnapped: true,
        originalLat: lat,
        originalLon: lon,
        snappedLat: lat,
        snappedLon: lon,
      );

  @override
  Future<bool> initializeEngine(String graphPath) async => true;

  @override
  Future<bool> isEngineReady() async => true;

  @override
  Future<bool> dispose() async => true;
}

class _StubTripRepository implements ITripRepository {
  @override
  Future<List<TripRecordModel>> getTrips() async => const [];

  @override
  Future<TripRecordModel?> getTripById(String id) async => null;

  @override
  Future<void> saveTrip(TripRecordModel trip) async {}

  @override
  Future<void> deleteTrip(String id) async {}

  @override
  Future<void> clearAllTrips() async {}

  @override
  Future<void> markTripAsSynced(String id) async {}

  @override
  Stream<List<TripRecordModel>> watchTrips() => const Stream.empty();
}

void main() {
  group('SpeedLimitContributionModel', () {
    test('toMap / fromMap round-trip preserves all fields', () {
      final now = DateTime(2026, 4, 15, 10, 30, 0);
      final model = SpeedLimitContributionModel(
        id: 'sl_1',
        lat: 10.7765,
        lon: 106.7012,
        headingDeg: 85.0,
        speedLimitKmh: 50.0,
        source: SpeedLimitContributionSource.userManual,
        confidence: 1.0,
        isSynced: false,
        updatedAt: now,
      );

      final parsed = SpeedLimitContributionModel.fromMap(model.toMap());
      expect(parsed, equals(model));
    });
  });

  group('SpeedLimitContributionMatcher', () {
    final now = DateTime(2026, 4, 15, 10, 30, 0);

    test('ưu tiên userManual hơn aiOffline tại cùng tọa độ', () {
      final aiItem = SpeedLimitContributionModel(
        id: 'ai_1',
        lat: 10.7765,
        lon: 106.7012,
        headingDeg: 90.0,
        speedLimitKmh: 60.0,
        source: SpeedLimitContributionSource.aiOffline,
        confidence: 0.9,
        isSynced: false,
        updatedAt: now.add(const Duration(minutes: 5)),
      );
      final userItem = SpeedLimitContributionModel(
        id: 'u_1',
        lat: 10.7765,
        lon: 106.7012,
        headingDeg: 90.0,
        speedLimitKmh: 40.0,
        source: SpeedLimitContributionSource.userManual,
        confidence: 1.0,
        isSynced: false,
        updatedAt: now,
      );

      final match = SpeedLimitContributionMatcher.findBestMatch(
        contributions: [aiItem, userItem],
        lat: 10.77652,
        lon: 106.70122,
        headingDeg: 95.0,
      );

      expect(match?.id, 'u_1');
      expect(match?.speedLimitKmh, 40.0);
    });

    test('loại bỏ bản ghi ngược chiều di chuyển (heading diff > 45°)', () {
      final userItem = SpeedLimitContributionModel(
        id: 'u_east',
        lat: 10.7765,
        lon: 106.7012,
        headingDeg: 90.0,
        speedLimitKmh: 50.0,
        source: SpeedLimitContributionSource.userManual,
        confidence: 1.0,
        isSynced: false,
        updatedAt: now,
      );

      // Đi ngược chiều về hướng Tây (270°)
      final oppositeMatch = SpeedLimitContributionMatcher.findBestMatch(
        contributions: [userItem],
        lat: 10.7765,
        lon: 106.7012,
        headingDeg: 270.0,
      );

      expect(oppositeMatch, isNull);
    });

    test('loại bỏ bản ghi vượt quá bán kính 45m', () {
      final userItem = SpeedLimitContributionModel(
        id: 'u_far',
        lat: 10.7765,
        lon: 106.7012,
        headingDeg: 90.0,
        speedLimitKmh: 50.0,
        source: SpeedLimitContributionSource.userManual,
        confidence: 1.0,
        isSynced: false,
        updatedAt: now,
      );

      // Lệch ~111m về phía Bắc
      final farMatch = SpeedLimitContributionMatcher.findBestMatch(
        contributions: [userItem],
        lat: 10.7775,
        lon: 106.7012,
        headingDeg: 90.0,
      );

      expect(farMatch, isNull);
    });
  });

  group('NavigationState.currentSpeedLimit priority', () {
    const osmInstruction = RouteInstruction(
      text: 'Đi thẳng Lê Lợi',
      streetName: 'Lê Lợi',
      distance: 500,
      time: 30000,
      sign: 0,
      points: [
        [10.7765, 106.7012],
        [10.7765, 106.7060],
      ],
      maxSpeedKmh: 60.0,
    );

    test('userManual > OSM maxspeed > aiOffline', () {
      const withUserOverride = NavigationState(
        currentInstruction: osmInstruction,
        localSpeedLimitOverrideKmh: 40.0,
        localSpeedLimitSource: SpeedLimitContributionSource.userManual,
      );
      expect(withUserOverride.currentSpeedLimit, 40.0);
      expect(withUserOverride.isUserCustomSpeedLimit, isTrue);

      const withAiAndOsm = NavigationState(
        currentInstruction: osmInstruction,
        localSpeedLimitOverrideKmh: 50.0,
        localSpeedLimitSource: SpeedLimitContributionSource.aiOffline,
      );
      expect(withAiAndOsm.currentSpeedLimit, 60.0);
      expect(withAiAndOsm.isUserCustomSpeedLimit, isFalse);

      const withAiOnly = NavigationState(
        localSpeedLimitOverrideKmh: 50.0,
        localSpeedLimitSource: SpeedLimitContributionSource.aiOffline,
      );
      expect(withAiOnly.currentSpeedLimit, 50.0);
    });
  });

  group('NavigationBloc SubmitUserSpeedLimit integration', () {
    test(
      'lưu vào ISpeedLimitContributionService, cập nhật HUD ngay và chỉ áp dụng đúng chiều',
      () async {
        final speedService = _InMemorySpeedLimitService();
        final bloc = NavigationBloc(
          routingRepository: _StubRoutingRepository(),
          tripRepository: _StubTripRepository(),
          locationService: const NoOpLocationService(),
          speedLimitContributionService: speedService,
        );

        const route = RouteResult(
          isSuccess: true,
          distance: 1000,
          time: 120000,
          points: [
            [10.7765, 106.7012],
            [10.7765, 106.7060],
          ],
          instructions: [
            RouteInstruction(
              text: 'Đi thẳng',
              streetName: 'Đường Test',
              distance: 1000,
              time: 120000,
              sign: 0,
              points: [
        [10.7765, 106.7012],
        [10.7765, 106.7060],
      ],
              maxSpeedKmh: 60.0,
            ),
          ],
        );

        bloc.add(
          const StartNavigation(
            initialRoute: route,
            origin: RoutePoint(lat: 10.7765, lon: 106.7012),
            destination: RoutePoint(lat: 10.7765, lon: 106.7060),
            profile: 'motorcycle',
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 50));

        expect(bloc.state.currentSpeedLimit, 60.0);

        // Người dùng bấm chọn 50 km/h
        bloc.add(const SubmitUserSpeedLimit(speedLimitKmh: 50.0));
        await Future<void>.delayed(const Duration(milliseconds: 50));

        expect(speedService.items.length, 1);
        expect(speedService.items.first.speedLimitKmh, 50.0);
        expect(speedService.items.first.isSynced, isFalse);
        expect(bloc.state.currentSpeedLimit, 50.0);
        expect(bloc.state.isUserCustomSpeedLimit, isTrue);

        // Đi xa > 100m về phía Đông -> tự động gỡ override cục bộ, quay về OSM 60 km/h
        bloc.add(
          LocationUpdated(
            latitude: 10.7765,
            longitude: 106.7030,
            speed: 12.5,
            heading: 90.0,
            accuracy: 5.0,
            timestamp: DateTime.now(),
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 50));

        expect(bloc.state.currentSpeedLimit, 60.0);
        expect(bloc.state.isUserCustomSpeedLimit, isFalse);

        await bloc.close();
      },
    );
  });

  group('NavigationSpeedometer quick-picker widget', () {
    testWidgets(
      'chạm vào đồng hồ tốc độ mở quick-picker 30..80 và chọn 50 cập nhật HUD',
      (tester) async {
        final speedService = _InMemorySpeedLimitService();
        final bloc = NavigationBloc(
          routingRepository: _StubRoutingRepository(),
          tripRepository: _StubTripRepository(),
          locationService: const NoOpLocationService(),
          speedLimitContributionService: speedService,
        );

        const route = RouteResult(
          isSuccess: true,
          distance: 500,
          time: 60000,
          points: [
            [10.7765, 106.7012],
            [10.7765, 106.7060],
          ],
          instructions: [
            RouteInstruction(
              text: 'Đi thẳng',
              streetName: 'Đường Test',
              distance: 500,
              time: 60000,
              sign: 0,
              points: [
        [10.7765, 106.7012],
        [10.7765, 106.7060],
      ],
            ),
          ],
        );

        await tester.runAsync(() async {
          bloc.add(
            const StartNavigation(
              initialRoute: route,
              origin: RoutePoint(lat: 10.7765, lon: 106.7012),
              destination: RoutePoint(lat: 10.7765, lon: 106.7060),
              profile: 'motorcycle',
            ),
          );
          await Future<void>.delayed(const Duration(milliseconds: 80));
        });

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: BlocProvider<NavigationBloc>.value(
                value: bloc,
                child: const Center(child: NavigationSpeedometer()),
              ),
            ),
          ),
        );
        await tester.pump();

        // Chạm vào đồng hồ tốc độ để mở quick-picker
        await tester.tap(
          find.byKey(const ValueKey('navigation_speedometer_tap_target')),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));

        expect(find.text('Đặt giới hạn tốc độ đoạn này'), findsOneWidget);
        expect(find.byKey(const ValueKey('speed_limit_pick_30')), findsOneWidget);
        expect(find.byKey(const ValueKey('speed_limit_pick_50')), findsOneWidget);
        expect(find.byKey(const ValueKey('speed_limit_pick_80')), findsOneWidget);

        // Chạm chọn 50 km/h
        await tester.tap(find.byKey(const ValueKey('speed_limit_pick_50')));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 80)),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));

        expect(bloc.state.currentSpeedLimit, 50.0);
        expect(bloc.state.isUserCustomSpeedLimit, isTrue);
        expect(speedService.items.length, 1);
        expect(find.text('50'), findsOneWidget);

        await tester.runAsync(() => bloc.close());
      },
    );
  });
}
