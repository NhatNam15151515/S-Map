import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:s_map/commons/blocs/blocs.dart';
import 'package:s_map/commons/cubits/cubits.dart';
import 'package:s_map/commons/utils/utils.dart';
import 'package:s_map/interfaces/interfaces.dart';
import 'package:s_map/models/models.dart';

class _FakeSpeedSignDetector implements ISpeedSignDetector {
  final StreamController<SpeedSignDetection> _controller =
      StreamController<SpeedSignDetection>.broadcast();
  bool _isRunning = false;
  int startCount = 0;
  int stopCount = 0;
  int? lastMaxFps;

  @override
  Future<bool> isModelAvailable() async => true;

  @override
  bool get isRunning => _isRunning;

  @override
  Stream<SpeedSignDetection> get detections => _controller.stream;

  @override
  Future<void> start({int maxFps = 2}) async {
    _isRunning = true;
    startCount++;
    lastMaxFps = maxFps;
  }

  @override
  Future<void> stop() async {
    if (_isRunning) {
      _isRunning = false;
      stopCount++;
    }
  }

  void emitDetection(SpeedSignDetection detection) {
    _controller.add(detection);
  }

  @override
  Future<void> dispose() async {
    await stop();
    await _controller.close();
  }
}

class _FakeSpeedLimitContributionService
    implements ISpeedLimitContributionService {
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
  Future<List<SpeedLimitContributionModel>> getAllContributions() async =>
      List<SpeedLimitContributionModel>.from(items);

  @override
  Future<List<SpeedLimitContributionModel>> getUnsyncedContributions() async =>
      items.where((e) => !e.isSynced).toList();

  @override
  Future<void> markAsSynced(List<String> ids) async {}

  @override
  Future<SpeedLimitContributionModel?> findMatchingContribution({
    required double lat,
    required double lon,
    double? headingDeg,
    double maxRadiusMeters = 45.0,
    double maxHeadingDiffDegrees = 45.0,
  }) async => null;

  @override
  Future<void> clearAll() async => items.clear();
}

class _StubRoutingRepo implements IRoutingRepository {
  @override
  Future<RouteResult> calculateRoute({
    required double fromLat,
    required double fromLon,
    required double toLat,
    required double toLon,
    String? vehicleProfile,
  }) async => const RouteResult(isSuccess: false);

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
  }) async => SnappedRoadPoint(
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

class _StubTripRepo implements ITripRepository {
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
  group('SpeedSignStabilityFilter', () {
    test('loại bỏ frame có confidence < 0.80 và yêu cầu >= 2 frame liên tiếp', () {
      final filter = SpeedSignStabilityFilter();
      final t0 = DateTime(2026, 4, 15, 10, 0, 0);

      // Confidence thấp -> bỏ qua
      expect(
        filter.push(
          SpeedSignDetection(speedLimitKmh: 50, confidence: 0.72, detectedAt: t0),
        ),
        isNull,
      );

      // Frame 1 đạt confidence >= 0.80 -> chưa đủ 2 frame liên tiếp
      expect(
        filter.push(
          SpeedSignDetection(
            speedLimitKmh: 50,
            confidence: 0.88,
            detectedAt: t0.add(const Duration(milliseconds: 500)),
          ),
        ),
        isNull,
      );

      // Frame 2 khớp 50 km/h trong cửa sổ <= 4s -> xác nhận!
      final confirmed = filter.push(
        SpeedSignDetection(
          speedLimitKmh: 50,
          confidence: 0.91,
          detectedAt: t0.add(const Duration(seconds: 1)),
        ),
      );
      expect(confirmed, isNotNull);
      expect(confirmed!.speedLimitKmh, 50.0);
      expect(confirmed.confidence, 0.91);
    });

    test('reset chuỗi nếu 2 frame cách nhau quá 4s hoặc đổi tốc độ', () {
      final filter = SpeedSignStabilityFilter();
      final t0 = DateTime(2026, 4, 15, 10, 0, 0);

      expect(
        filter.push(
          SpeedSignDetection(speedLimitKmh: 60, confidence: 0.90, detectedAt: t0),
        ),
        isNull,
      );
      // Quá 4s -> không xác nhận
      expect(
        filter.push(
          SpeedSignDetection(
            speedLimitKmh: 60,
            confidence: 0.90,
            detectedAt: t0.add(const Duration(seconds: 6)),
          ),
        ),
        isNull,
      );
    });
  });

  group('NavigationBloc AI Offline Fallback Gate (Issue #140)', () {
    const routeWithoutOsmSpeed = RouteResult(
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
          streetName: 'Đường Chưa Có Maxspeed',
          distance: 1000,
          time: 120000,
          sign: 0,
          points: [
            [10.7765, 106.7012],
            [10.7765, 106.7060],
          ],
        ),
      ],
    );

    const routeWithOsmSpeed = RouteResult(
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
          streetName: 'Đường Đã Có OSM',
          distance: 1000,
          time: 120000,
          sign: 0,
          maxSpeedKmh: 60.0,
          points: [
            [10.7765, 106.7012],
            [10.7765, 106.7060],
          ],
        ),
      ],
    );

    test('KHÔNG bật camera AI khi đoạn đường đã có OSM maxspeed', () async {
      final detector = _FakeSpeedSignDetector();
      final prefs = NoOpSharedPreferences();
      await prefs.saveAiSpeedSignCameraEnabled(true);

      final bloc = NavigationBloc(
        routingRepository: _StubRoutingRepo(),
        tripRepository: _StubTripRepo(),
        locationService: const NoOpLocationService(),
        speedSignDetector: detector,
        sharedPreferences: prefs,
      );

      bloc.add(
        const StartNavigation(
          initialRoute: routeWithOsmSpeed,
          origin: RoutePoint(lat: 10.7765, lon: 106.7012),
          destination: RoutePoint(lat: 10.7765, lon: 106.7060),
          profile: 'motorcycle',
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 80));

      expect(detector.isRunning, isFalse);
      expect(detector.startCount, 0);

      await bloc.close();
      await detector.dispose();
    });

    test(
      'chỉ bật AI khi thiếu dữ liệu tốc độ, lưu ai_offline sau 2 frame >= 0.80 và tự tắt khi user nhập tay',
      () async {
        final detector = _FakeSpeedSignDetector();
        final speedService = _FakeSpeedLimitContributionService();
        final prefs = NoOpSharedPreferences();
        await prefs.saveAiSpeedSignCameraEnabled(true);

        final bloc = NavigationBloc(
          routingRepository: _StubRoutingRepo(),
          tripRepository: _StubTripRepo(),
          locationService: const NoOpLocationService(),
          speedLimitContributionService: speedService,
          speedSignDetector: detector,
          sharedPreferences: prefs,
        );

        bloc.add(
          const StartNavigation(
            initialRoute: routeWithoutOsmSpeed,
            origin: RoutePoint(lat: 10.7765, lon: 106.7012),
            destination: RoutePoint(lat: 10.7765, lon: 106.7060),
            profile: 'motorcycle',
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 80));

        expect(detector.isRunning, isTrue);
        expect(detector.lastMaxFps, 2);

        final t0 = DateTime.now();
        detector.emitDetection(
          SpeedSignDetection(speedLimitKmh: 50, confidence: 0.88, detectedAt: t0),
        );
        await Future<void>.delayed(const Duration(milliseconds: 30));
        // Mới 1 frame -> chưa ghi
        expect(speedService.items, isEmpty);

        detector.emitDetection(
          SpeedSignDetection(
            speedLimitKmh: 50,
            confidence: 0.92,
            detectedAt: t0.add(const Duration(milliseconds: 500)),
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 60));

        expect(speedService.items.length, 1);
        expect(speedService.items.first.source, SpeedLimitContributionSource.aiOffline);
        expect(speedService.items.first.isSynced, isFalse);
        expect(bloc.state.currentSpeedLimit, 50.0);

        // Khi người dùng tự nhập tốc độ (user_manual) -> tự động tắt camera AI ngay
        bloc.add(const SubmitUserSpeedLimit(speedLimitKmh: 40.0));
        await Future<void>.delayed(const Duration(milliseconds: 60));

        expect(bloc.state.currentSpeedLimit, 40.0);
        expect(detector.isRunning, isFalse);
        expect(detector.stopCount, greaterThanOrEqualTo(1));

        await bloc.close();
        await detector.dispose();
      },
    );
  });

  group('AppCubit aiSpeedSignCameraEnabled preference', () {
    test('mặc định tắt để tiết kiệm pin và lưu bền vững qua ISharedPreferences', () async {
      final prefs = NoOpSharedPreferences();
      final cubit = AppCubit(sharedPreferences: prefs);

      expect(cubit.state.aiSpeedSignCameraEnabled, isFalse);

      cubit.toggleAiSpeedSignCamera(true);
      expect(cubit.state.aiSpeedSignCameraEnabled, isTrue);
      expect(await prefs.getAiSpeedSignCameraEnabled(), isTrue);

      await cubit.close();
    });
  });
}
