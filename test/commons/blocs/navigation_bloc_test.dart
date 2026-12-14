import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:s_map/commons/blocs/blocs.dart';
import 'package:s_map/constants/constants.dart';
import 'package:s_map/generated/locale_keys.g.dart';
import 'package:s_map/interfaces/interfaces.dart';
import 'package:s_map/models/models.dart';

class MockRoutingRepository implements IRoutingRepository {
  RouteResult nextCalculateResult = const RouteResult(
    isSuccess: true,
    distance: 1500.0,
    time: 180000,
    points: [
      [10.7730, 106.6990],
      [10.7750, 106.7010],
      [10.7766, 106.7032],
    ],
  );

  int calculateRouteCallCount = 0;
  double? lastFromLat;
  double? lastFromLon;
  double? lastToLat;
  double? lastToLon;
  String? lastVehicleProfile;
  Duration delay = Duration.zero;

  @override
  Future<RouteResult> calculateRoute({
    required double fromLat,
    required double fromLon,
    required double toLat,
    required double toLon,
    String? vehicleProfile,
  }) async {
    calculateRouteCallCount++;
    lastFromLat = fromLat;
    lastFromLon = fromLon;
    lastToLat = toLat;
    lastToLon = toLon;
    lastVehicleProfile = vehicleProfile;

    if (delay > Duration.zero) {
      await Future.delayed(delay);
    }
    return nextCalculateResult;
  }

  @override
  Future<List<RouteResult>> calculateAlternativeRoutes({
    required double fromLat,
    required double fromLon,
    required double toLat,
    required double toLon,
    String? vehicleProfile,
  }) async {
    final route = await calculateRoute(
      fromLat: fromLat,
      fromLon: fromLon,
      toLat: toLat,
      toLon: toLon,
      vehicleProfile: vehicleProfile,
    );
    return [route];
  }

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

class MockLocationService implements ILocationService {
  final StreamController<Position> _controller =
      StreamController<Position>.broadcast();

  void emitPosition(Position pos) {
    _controller.add(pos);
  }

  @override
  Position get position => Position(
        longitude: 106.6980,
        latitude: 10.7725,
        timestamp: DateTime.now(),
        accuracy: 5.0,
        altitude: 10.0,
        altitudeAccuracy: 1.0,
        heading: 90.0,
        headingAccuracy: 1.0,
        speed: 8.33,
        speedAccuracy: 1.0,
      );

  @override
  (double, double) get latLng => (10.7725, 106.6980);

  bool lastEnableBackground = false;
  String? lastNotificationTitle;
  String? lastNotificationText;
  Duration? lastIntervalDuration;
  bool? lastEnableWakeLock;
  int requestNotificationPermissionCount = 0;
  bool isBatteryIgnored = true;
  int requestIgnoreBatteryCount = 0;

  @override
  Stream<Position> get positionStream => _controller.stream;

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
    lastEnableBackground = enableBackground;
    lastNotificationTitle = notificationTitle;
    lastNotificationText = notificationText;
    lastIntervalDuration = intervalDuration;
    lastEnableWakeLock = enableWakeLock;
    return _controller.stream;
  }

  @override
  Future<Position> getCurrentPosition() async => position;

  @override
  Future<Position?> getLastKnownPosition() async => position;

  @override
  Future<bool> isLocationServiceEnabled() async => true;

  @override
  Future<LocationPermission> checkPermission() async =>
      LocationPermission.always;

  @override
  Future<LocationPermission> requestPermission() async =>
      LocationPermission.always;

  @override
  Future<bool> openLocationSettings() async => true;

  @override
  Future<bool> openAppSettings() async => true;

  @override
  Future<bool> isBatteryOptimizationIgnored() async => isBatteryIgnored;

  @override
  Future<bool> requestIgnoreBatteryOptimization() async {
    requestIgnoreBatteryCount++;
    return true;
  }

  @override
  Future<bool> requestNotificationPermission() async {
    requestNotificationPermissionCount++;
    return true;
  }

  void dispose() {
    _controller.close();
  }
}

class MockDeviceInfoService implements IDeviceInfoService {
  DeviceOemType nextOemType = DeviceOemType.genericAndroid;
  @override
  Future<String> getModel() async => 'Test Device';
  @override
  Future<String> getManufacturer() async => 'Test';
  @override
  Future<int> getAndroidSdkInt() async => 34;
  @override
  Future<DeviceOemType> getDeviceOemType() async => nextOemType;
  @override
  Future<bool> isAndroid() async => true;
  @override
  Future<bool> isIOS() async => false;
}

class MockTripRepository implements ITripRepository {
  final List<TripRecordModel> savedTrips = [];
  Completer<void>? saveTripCompleter;

  @override
  Future<List<TripRecordModel>> getTrips() async => List.unmodifiable(savedTrips);

  @override
  Future<TripRecordModel?> getTripById(String id) async =>
      savedTrips.where((t) => t.id == id).firstOrNull;

  @override
  Future<void> saveTrip(TripRecordModel trip) async {
    if (saveTripCompleter != null) {
      await saveTripCompleter!.future;
    }
    savedTrips.add(trip);
  }

  @override
  Future<void> deleteTrip(String id) async {
    savedTrips.removeWhere((t) => t.id == id);
  }

  @override
  Future<void> clearAllTrips() async {
    savedTrips.clear();
  }

  @override
  Future<void> markTripAsSynced(String id) async {
    final index = savedTrips.indexWhere((t) => t.id == id);
    if (index != -1) {
      savedTrips[index] = savedTrips[index].copyWith(isSynced: true);
    }
  }

  @override
  Stream<List<TripRecordModel>> watchTrips() =>
      Stream.value(List.unmodifiable(savedTrips));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('NavigationBloc Unit & Concurrency Tests', () {
    late MockRoutingRepository mockRoutingRepo;
    late MockLocationService mockLocationService;
    late MockDeviceInfoService mockDeviceInfoService;
    late MockTripRepository mockTripRepo;
    late NavigationBloc bloc;

    const sampleInitialRoute = RouteResult(
      isSuccess: true,
      distance: 3000.0,
      time: 360000,
      points: [
        [10.7725, 106.6980], // Bến Thành
        [10.7738, 106.6998], // Lê Lợi - Pasteur
        [10.7766, 106.7032], // Nhà hát TP
      ],
      instructions: [
        RouteInstruction(
          text: 'Đi thẳng trên đường Lê Lợi',
          streetName: 'Lê Lợi',
          distance: 500.0,
          time: 60000,
          sign: 0,
          points: [
            [10.7725, 106.6980],
            [10.7738, 106.6998],
            [10.7766, 106.7032],
          ],
        ),
      ],
    );

    const origin = RoutePoint(lat: 10.7725, lon: 106.6980);
    const destination = RoutePoint(lat: 10.7766, lon: 106.7032);

    setUp(() {
      mockRoutingRepo = MockRoutingRepository();
      mockLocationService = MockLocationService();
      mockDeviceInfoService = MockDeviceInfoService();
      mockTripRepo = MockTripRepository();
      bloc = NavigationBloc(
        routingRepository: mockRoutingRepo,
        locationService: mockLocationService,
        deviceInfoService: mockDeviceInfoService,
        tripRepository: mockTripRepo,
      );
    });

    tearDown(() async {
      await bloc.close();
      mockLocationService.dispose();
    });

    test('Initial state is NavigationStatus.initial', () {
      expect(bloc.state.status, equals(NavigationStatus.initial));
      expect(bloc.state.isNavigating, isFalse);
      expect(bloc.state.hasRoute, isFalse);
      expect(bloc.state.rerouteCount, equals(0));
    });

    test('StartNavigation transitions state to navigating and listens to GPS updates', () async {
      bloc.add(const StartNavigation(
        initialRoute: sampleInitialRoute,
        origin: origin,
        destination: destination,
        destinationName: 'Nhà hát Thành Phố',
      ));

      await expectLater(
        bloc.stream,
        emits(predicate<NavigationState>((state) {
          return state.status == NavigationStatus.navigating &&
              state.destinationName == 'Nhà hát Thành Phố' &&
              state.currentRoute == sampleInitialRoute &&
              state.isNavigating == true &&
              state.currentSegmentIndex == 0 &&
              state.isOffRoute == false;
        })),
      );
    });

    test('LocationUpdated on-route updates vehicle coordinates and advances segment index without rerouting', () async {
      bloc.add(const StartNavigation(
        initialRoute: sampleInitialRoute,
        origin: origin,
        destination: destination,
        destinationName: 'Nhà hát Thành Phố',
      ));
      await Future.delayed(const Duration(milliseconds: 10));

      // Gửi tọa độ GPS di chuyển hợp lệ trên đường Lê Lợi (gần segment 0)
      bloc.add(const LocationUpdated(
        latitude: 10.7729,
        longitude: 106.6985,
        speed: 8.33, // ~30 km/h
        heading: 45.0,
      ));

      await expectLater(
        bloc.stream,
        emits(predicate<NavigationState>((state) {
          return state.status == NavigationStatus.navigating &&
              state.currentLat == 10.7729 &&
              state.currentLon == 106.6985 &&
              state.currentSpeedKmh != null &&
              state.currentSpeedKmh! > 29.0 &&
              state.isOffRoute == false &&
              state.isSnappedToRoute == true &&
              state.snappedLat != null &&
              state.snappedLon != null &&
              state.displayLat != null &&
              mockRoutingRepo.calculateRouteCallCount == 0;
        })),
      );
    });

    test('LocationUpdated off-route (>50m) triggers auto-reroute and updates route', () async {
      const reroutedRoute = RouteResult(
        isSuccess: true,
        distance: 2200.0,
        time: 250000,
        points: [
          [10.7760, 106.6970], // Vị trí mới lệch hẳn về Pasteur
          [10.7770, 106.7000],
          [10.7766, 106.7032], // Đích
        ],
      );
      mockRoutingRepo.nextCalculateResult = reroutedRoute;

      bloc.add(const StartNavigation(
        initialRoute: sampleInitialRoute,
        origin: origin,
        destination: destination,
        destinationName: 'Nhà hát Thành Phố',
      ));
      await Future.delayed(const Duration(milliseconds: 10));

      // Gửi 3 nhịp vị trí lệch liên tiếp (>150m) kèm vận tốc 7 km/h để thỏa mãn cửa sổ Hysteresis
      for (int i = 0; i < 3; i++) {
        bloc.add(const LocationUpdated(
          latitude: 10.7760,
          longitude: 106.6970,
          speed: 7.0,
          heading: 90.0,
        ));
      }

      // Kỳ vọng phát hiện off-route -> chuyển sang rerouting -> hoàn tất reroute thành công
      await expectLater(
        bloc.stream,
        emitsInOrder([
          // Phát hiện off-route (Equatable có thể gộp các nhịp trùng tọa độ/trạng thái)
          emitsThrough(predicate<NavigationState>((state) =>
              state.isOffRoute == true && state.distanceToRoute > 50.0)),
          // Chuyển trạng thái rerouting
          emitsThrough(predicate<NavigationState>((state) =>
              state.status == NavigationStatus.rerouting &&
              state.isRerouting == true &&
              state.messageKey == LocaleKeys.routing_rerouting)),
          // Nhận route mới thành công
          emitsThrough(predicate<NavigationState>((state) =>
              state.status == NavigationStatus.navigating &&
              state.currentRoute == reroutedRoute &&
              state.isOffRoute == false &&
              state.isRerouting == false &&
              state.rerouteCount == 1 &&
              state.messageKey == LocaleKeys.routing_reroute_success)),
        ]),
      );

      expect(mockRoutingRepo.calculateRouteCallCount, equals(1));
      expect(mockRoutingRepo.lastFromLat, closeTo(10.7760, 0.0005));
      expect(mockRoutingRepo.lastFromLon, closeTo(106.6970, 0.0005));
      expect(mockRoutingRepo.lastToLat, equals(destination.lat));
      expect(mockRoutingRepo.lastToLon, equals(destination.lon));
    });

    test('Single off-route tick or zero speed stationary drift suppresses reroute', () async {
      bloc.add(const StartNavigation(
        initialRoute: sampleInitialRoute,
        origin: origin,
        destination: destination,
        destinationName: 'Nhà hát Thành Phố',
      ));
      await Future.delayed(const Duration(milliseconds: 10));

      // 1. Chỉ gửi 1 nhịp lệch duy nhất khi đang chạy
      bloc.add(const LocationUpdated(
        latitude: 10.7760,
        longitude: 106.6970,
        speed: 7.0,
        heading: 90.0,
      ));
      await Future.delayed(const Duration(milliseconds: 20));

      // Reroute KHÔNG được phép kích hoạt vì chưa đủ 3 nhịp
      expect(mockRoutingRepo.calculateRouteCallCount, equals(0));
      expect(bloc.state.status, equals(NavigationStatus.navigating));

      // 2. Gửi 5 nhịp liên tiếp nhưng vận tốc = 0 km/h (đang dừng đèn đỏ, GPS bị trôi dạt)
      for (int i = 0; i < 5; i++) {
        bloc.add(const LocationUpdated(
          latitude: 10.7760,
          longitude: 106.6970,
          speed: 0.0,
          heading: 90.0,
        ));
      }
      await Future.delayed(const Duration(milliseconds: 20));

      // Vẫn KHÔNG được phép reroute vì xe đang đứng yên!
      expect(mockRoutingRepo.calculateRouteCallCount, equals(0));
      expect(bloc.state.isRerouting, isFalse);
    });

    test('LocationUpdated within 20m of destination marks status as arrived', () async {
      bloc.add(const StartNavigation(
        initialRoute: sampleInitialRoute,
        origin: origin,
        destination: destination,
        destinationName: 'Nhà hát Thành Phố',
      ));
      await Future.delayed(const Duration(milliseconds: 10));

      // Khởi hành tại origin
      bloc.add(LocationUpdated(
        latitude: origin.lat,
        longitude: origin.lon,
        speed: 0.0,
      ));
      await Future.delayed(const Duration(milliseconds: 10));

      // Di chuyển từng bước trên lộ trình (mỗi bước < 150m)
      bloc.add(const LocationUpdated(
        latitude: 10.7730,
        longitude: 106.6985,
        speed: 5.0,
      ));
      await Future.delayed(const Duration(milliseconds: 10));

      bloc.add(const LocationUpdated(
        latitude: 10.7738,
        longitude: 106.6995,
        speed: 8.0,
      ));
      await Future.delayed(const Duration(milliseconds: 10));

      bloc.add(const LocationUpdated(
        latitude: 10.7748,
        longitude: 106.7008,
        speed: 8.0,
      ));
      await Future.delayed(const Duration(milliseconds: 10));

      bloc.add(const LocationUpdated(
        latitude: 10.7758,
        longitude: 106.7020,
        speed: 8.0,
      ));
      await Future.delayed(const Duration(milliseconds: 10));

      // Vị trí rất sát điểm đích (< 10m)
      bloc.add(LocationUpdated(
        latitude: destination.lat + 0.00005,
        longitude: destination.lon + 0.00005,
        speed: 1.0,
      ));

      await expectLater(
        bloc.stream,
        emits(predicate<NavigationState>((state) {
          return state.status == NavigationStatus.arrived &&
              state.isOffRoute == false;
        })),
      );
    });

    test('RerouteRequested restartable transformer cancels in-flight stale requests when rapid updates occur', () async {
      mockRoutingRepo.delay = const Duration(milliseconds: 100);

      bloc.add(const StartNavigation(
        initialRoute: sampleInitialRoute,
        origin: origin,
        destination: destination,
      ));
      await Future.delayed(const Duration(milliseconds: 10));

      // Gửi request reroute 1
      bloc.add(const RerouteRequested(
        currentPosition: RoutePoint(lat: 10.7750, lon: 106.6970),
      ));

      // Ngay sau đó gửi request reroute 2 trước khi request 1 xong
      await Future.delayed(const Duration(milliseconds: 20));
      bloc.add(const RerouteRequested(
        currentPosition: RoutePoint(lat: 10.7755, lon: 106.6975),
      ));

      // Đợi hoàn tất
      await Future.delayed(const Duration(milliseconds: 250));

      // Điểm xuất phát cuối cùng được tính phải là của request 2
      expect(bloc.state.status, equals(NavigationStatus.navigating));
      expect(bloc.state.origin?.lat, equals(10.7755));
      expect(bloc.state.origin?.lon, equals(106.6975));
      expect(bloc.state.isRerouting, isFalse);
    });

    test('StopNavigation cancels subscription and resets state to stopped', () async {
      bloc.add(const StartNavigation(
        initialRoute: sampleInitialRoute,
        origin: origin,
        destination: destination,
      ));
      await Future.delayed(const Duration(milliseconds: 10));

      bloc.add(const StopNavigation());

      await expectLater(
        bloc.stream,
        emits(predicate<NavigationState>((state) {
          return state.status == NavigationStatus.stopped &&
              state.isNavigating == false;
        })),
      );
    });

    test('Reroute failure gracefully retains navigation and sets error message', () async {
      mockRoutingRepo.nextCalculateResult = RouteResult.failure('Engine timeout');

      bloc.add(const StartNavigation(
        initialRoute: sampleInitialRoute,
        origin: origin,
        destination: destination,
      ));
      await Future.delayed(const Duration(milliseconds: 10));

      bloc.add(const RerouteRequested(
        currentPosition: RoutePoint(lat: 10.7750, lon: 106.6970),
      ));

      await expectLater(
        bloc.stream,
        emitsInOrder([
          predicate<NavigationState>((state) =>
              state.status == NavigationStatus.rerouting &&
              state.isRerouting == true),
          predicate<NavigationState>((state) =>
              state.status == NavigationStatus.navigating &&
              state.isRerouting == false &&
              state.errorMessageKey == 'Engine timeout'),
        ]),
      );
    });

    test('Turn-by-turn instruction progress is initialized and advances with GPS stream', () async {
      const multiStepRoute = RouteResult(
        isSuccess: true,
        distance: 1000.0,
        time: 120000,
        points: [
          [10.7725, 106.6980],
          [10.7750, 106.6980],
          [10.7750, 106.7020],
        ],
        instructions: [
          RouteInstruction(
            text: 'Đi thẳng trên Lê Lợi',
            streetName: 'Lê Lợi',
            distance: 400.0,
            time: 50000,
            sign: 0,
            points: [
              [10.7725, 106.6980],
              [10.7750, 106.6980],
            ],
          ),
          RouteInstruction(
            text: 'Rẽ phải vào Đồng Khởi',
            streetName: 'Đồng Khởi',
            distance: 600.0,
            time: 70000,
            sign: 2,
            points: [
              [10.7750, 106.6980],
              [10.7750, 106.7020],
            ],
          ),
        ],
      );

      bloc.add(const StartNavigation(
        initialRoute: multiStepRoute,
        origin: origin,
        destination: destination,
      ));

      await expectLater(
        bloc.stream,
        emits(predicate<NavigationState>((state) {
          return state.status == NavigationStatus.navigating &&
              state.currentInstructionIndex == 0 &&
              state.currentInstruction?.text == 'Đi thẳng trên Lê Lợi' &&
              state.nextInstruction?.text == 'Rẽ phải vào Đồng Khởi' &&
              state.remainingDistance == 1000.0 &&
              state.isPreAnnounced == true;
        })),
      );

      final t0 = DateTime(2026, 1, 1, 8, 0, 0);
      // GPS di chuyển đến cách ngã rẽ ~150m (Pre-announce <= 200m)
      bloc.add(LocationUpdated(
        latitude: 10.7738,
        longitude: 106.6980,
        speed: 10.0,
        timestamp: t0,
      ));

      await expectLater(
        bloc.stream,
        emits(predicate<NavigationState>((state) {
          return state.currentInstructionIndex == 0 &&
              state.isPreAnnounced == true &&
              state.distanceToNextInstruction <= 200.0;
        })),
      );

      // GPS cách ngã rẽ ~11m (chưa tới điểm quẹo) -> KHÔNG được advance sớm
      bloc.add(LocationUpdated(
        latitude: 10.7749,
        longitude: 106.6980,
        speed: 5.0,
        timestamp: t0.add(const Duration(seconds: 12)),
      ));

      await expectLater(
        bloc.stream,
        emits(predicate<NavigationState>((state) {
          return state.currentInstructionIndex == 0 &&
              state.currentInstruction?.text == 'Đi thẳng trên Lê Lợi';
        })),
      );

      // GPS đã quẹo vào đường Đồng Khởi (~22m sau mốc rẽ) -> tự động advance sang instruction 1
      bloc.add(LocationUpdated(
        latitude: 10.7750,
        longitude: 106.6982,
        speed: 5.0,
        timestamp: t0.add(const Duration(seconds: 16)),
      ));

      await expectLater(
        bloc.stream,
        emits(predicate<NavigationState>((state) {
          return state.currentInstructionIndex == 1 &&
              state.currentInstruction?.text == 'Rẽ phải vào Đồng Khởi' &&
              state.nextInstruction == null;
        })),
      );
    });

    test('Arriving at destination generates TripSummary with hasArrived true', () async {
      bloc.add(const StartNavigation(
        initialRoute: sampleInitialRoute,
        origin: origin,
        destination: destination,
        destinationName: 'Nhà hát Thành phố',
      ));

      await expectLater(
        bloc.stream,
        emits(predicate<NavigationState>((s) => s.status == NavigationStatus.navigating)),
      );

      // Điểm 1: Khởi hành tại origin
      bloc.add(LocationUpdated(
        latitude: origin.lat,
        longitude: origin.lon,
        speed: 0.0,
      ));
      await Future<void>.delayed(const Duration(milliseconds: 10));

      // Di chuyển từng bước trên lộ trình (mỗi bước < 150m)
      bloc.add(const LocationUpdated(
        latitude: 10.7730,
        longitude: 106.6985,
        speed: 5.0,
      ));
      await Future<void>.delayed(const Duration(milliseconds: 10));

      bloc.add(const LocationUpdated(
        latitude: 10.7738,
        longitude: 106.6995,
        speed: 8.0,
      ));
      await Future<void>.delayed(const Duration(milliseconds: 10));

      bloc.add(const LocationUpdated(
        latitude: 10.7748,
        longitude: 106.7008,
        speed: 8.0,
      ));
      await Future<void>.delayed(const Duration(milliseconds: 10));

      bloc.add(const LocationUpdated(
        latitude: 10.7758,
        longitude: 106.7020,
        speed: 8.0,
      ));
      await Future<void>.delayed(const Duration(milliseconds: 10));

      // Điểm 6: Tới sát đích (< 20m)
      bloc.add(const LocationUpdated(
        latitude: 10.77659,
        longitude: 106.70319,
        speed: 8.5, // ~30.6 km/h
      ));

      await expectLater(
        bloc.stream,
        emits(predicate<NavigationState>((s) {
          return s.status == NavigationStatus.arrived &&
              s.tripSummary != null &&
              s.tripSummary!.hasArrived == true &&
              s.tripSummary!.destinationName == 'Nhà hát Thành phố' &&
              s.tripSummary!.topSpeedKmh > 0;
        })),
      );
    });

    test('StopNavigation generates TripSummary with hasArrived false and Stop status', () async {
      bloc.add(const StartNavigation(
        initialRoute: sampleInitialRoute,
        origin: origin,
        destination: destination,
        destinationName: 'Nhà hát Thành phố',
      ));

      await expectLater(
        bloc.stream,
        emits(predicate<NavigationState>((s) => s.status == NavigationStatus.navigating)),
      );

      // Điểm 1: Khởi đầu
      bloc.add(const LocationUpdated(
        latitude: 10.7725,
        longitude: 106.6980,
        speed: 10.0, // 36 km/h
        accuracy: 5.0,
      ));

      await expectLater(
        bloc.stream,
        emits(predicate<NavigationState>((s) => s.currentLat == 10.7725)),
      );

      // Điểm 2: Di chuyển trên tuyến (~90m)
      bloc.add(const LocationUpdated(
        latitude: 10.7730,
        longitude: 106.6987,
        speed: 10.0,
        accuracy: 5.0,
      ));

      await expectLater(
        bloc.stream,
        emits(predicate<NavigationState>((s) => s.totalDistanceTraveledMeters > 0)),
      );

      bloc.add(const StopNavigation());

      await expectLater(
        bloc.stream,
        emits(predicate<NavigationState>((s) {
          return s.status == NavigationStatus.stopped &&
              s.tripSummary != null &&
              s.tripSummary!.hasArrived == false &&
              s.tripSummary!.distanceMeters > 0 &&
              s.tripSummary!.destinationName == 'Nhà hát Thành phố' &&
              s.tripSummary!.topSpeedKmh >= 35.0;
        })),
      );
    });

    test('Stopping immediately after start produces TripSummary with 0 distance and 0 avg speed', () async {
      bloc.add(const StartNavigation(
        initialRoute: sampleInitialRoute,
        origin: origin,
        destination: destination,
        destinationName: 'Nhà hát Thành phố',
      ));

      await expectLater(
        bloc.stream,
        emits(predicate<NavigationState>((s) => s.status == NavigationStatus.navigating)),
      );

      bloc.add(const StopNavigation());

      await expectLater(
        bloc.stream,
        emits(predicate<NavigationState>((s) {
          return s.status == NavigationStatus.stopped &&
              s.tripSummary != null &&
              s.tripSummary!.hasArrived == false &&
              s.tripSummary!.distanceMeters == 0.0 &&
              s.tripSummary!.avgSpeedKmh == 0.0;
        })),
      );
    });

    test('GPS fixes with poor accuracy (> 35m) are ignored for distance accumulation', () async {
      bloc.add(const StartNavigation(
        initialRoute: sampleInitialRoute,
        origin: origin,
        destination: destination,
        destinationName: 'Nhà hát Thành phố',
      ));

      await expectLater(
        bloc.stream,
        emits(predicate<NavigationState>((s) => s.status == NavigationStatus.navigating)),
      );

      // Điểm 1: GPS chuẩn trên lộ trình (accuracy 5m)
      bloc.add(const LocationUpdated(
        latitude: 10.7725,
        longitude: 106.6980,
        accuracy: 5.0,
      ));

      await expectLater(
        bloc.stream,
        emits(predicate<NavigationState>((s) => s.currentLat == 10.7725)),
      );

      // Điểm 2: Di chuyển hợp lệ trên lộ trình (~90m)
      bloc.add(const LocationUpdated(
        latitude: 10.7730,
        longitude: 106.6987,
        accuracy: 5.0,
      ));

      double recordedDistance = 0.0;
      await expectLater(
        bloc.stream,
        emits(predicate<NavigationState>((s) {
          recordedDistance = s.totalDistanceTraveledMeters;
          return s.currentLat == 10.7730 && s.totalDistanceTraveledMeters > 0;
        })),
      );

      // Điểm 3: GPS nhiễu/kém (accuracy 60m > 35m) -> Vẫn cập nhật UI tọa độ nhưng không cộng dồn distance
      bloc.add(const LocationUpdated(
        latitude: 10.7734,
        longitude: 106.6992,
        accuracy: 60.0,
      ));

      await expectLater(
        bloc.stream,
        emits(predicate<NavigationState>((s) {
          return s.status == NavigationStatus.navigating &&
              s.tripSummary == null &&
              // Giữ nguyên tọa độ tốt gần nhất, không nhảy theo GPS nhiễu > 35m
              s.currentLat == 10.7730 &&
              s.currentAccuracy == 60.0 &&
              s.totalDistanceTraveledMeters == recordedDistance &&
              s.isRerouting == false;
        })),
      );
      expect(mockRoutingRepo.calculateRouteCallCount, equals(0));
    });

    test('GPS jumps excessively large (> 200m) are ignored for distance accumulation', () async {
      bloc.add(const StartNavigation(
        initialRoute: sampleInitialRoute,
        origin: origin,
        destination: destination,
        destinationName: 'Nhà hát Thành phố',
      ));

      await expectLater(
        bloc.stream,
        emits(predicate<NavigationState>((s) => s.status == NavigationStatus.navigating)),
      );

      // Điểm 1: GPS chuẩn trên lộ trình (accuracy 5m)
      bloc.add(const LocationUpdated(
        latitude: 10.7725,
        longitude: 106.6980,
        accuracy: 5.0,
      ));

      await expectLater(
        bloc.stream,
        emits(predicate<NavigationState>((s) => s.currentLat == 10.7725)),
      );

      // Điểm 2: Di chuyển hợp lệ trên lộ trình (~90m)
      bloc.add(const LocationUpdated(
        latitude: 10.7730,
        longitude: 106.6987,
        accuracy: 5.0,
      ));

      double recordedDistance = 0.0;
      await expectLater(
        bloc.stream,
        emits(predicate<NavigationState>((s) {
          recordedDistance = s.totalDistanceTraveledMeters;
          return s.currentLat == 10.7730 && s.totalDistanceTraveledMeters > 0;
        })),
      );

      // Điểm 3: Nhảy đột biến > 200m (~350m, nhưng chưa tới đích) trong 1 tick
      bloc.add(const LocationUpdated(
        latitude: 10.7755,
        longitude: 106.7015,
        accuracy: 5.0,
      ));

      await expectLater(
        bloc.stream,
        emits(predicate<NavigationState>((s) {
          return s.status == NavigationStatus.navigating &&
              s.tripSummary == null &&
              s.currentLat == 10.7755 &&
              s.totalDistanceTraveledMeters == recordedDistance;
        })),
      );
    });

    test('ClearNavigation resets navigation state back to initial', () async {
      bloc.add(const StartNavigation(
        initialRoute: sampleInitialRoute,
        origin: origin,
        destination: destination,
        destinationName: 'Nhà hát Thành phố',
      ));
      await expectLater(
        bloc.stream,
        emits(predicate<NavigationState>(
          (s) => s.status == NavigationStatus.navigating,
        )),
      );

      bloc.add(const StopNavigation());
      await expectLater(
        bloc.stream,
        emits(predicate<NavigationState>(
          (s) => s.status == NavigationStatus.stopped && s.tripSummary != null,
        )),
      );

      bloc.add(const ClearNavigation());
      await expectLater(
        bloc.stream,
        emits(predicate<NavigationState>(
          (s) =>
              s.status == NavigationStatus.initial && s.tripSummary == null,
        )),
      );
    });

    test('StartNavigation requests notification permission and configures background location stream', () async {
      bloc.add(const StartNavigation(
        initialRoute: sampleInitialRoute,
        origin: origin,
        destination: destination,
        destinationName: 'Nhà hát Thành Phố',
      ));

      await expectLater(
        bloc.stream,
        emits(predicate<NavigationState>((s) => s.status == NavigationStatus.navigating)),
      );

      expect(mockLocationService.requestNotificationPermissionCount, equals(1));
      expect(mockLocationService.lastEnableBackground, isTrue);
      expect(mockLocationService.lastIntervalDuration,
          equals(const Duration(seconds: 1)));
      expect(mockLocationService.lastEnableWakeLock, isTrue);
      expect(mockLocationService.lastNotificationTitle, isNotNull);
      expect(mockLocationService.lastNotificationText, isNotNull);
    });

    test('StartNavigation detects aggressive OEM and prompts battery optimization, handling Allow', () async {
      mockLocationService.isBatteryIgnored = false;
      mockDeviceInfoService.nextOemType = DeviceOemType.samsung;

      bloc.add(const StartNavigation(
        initialRoute: sampleInitialRoute,
        origin: origin,
        destination: destination,
        destinationName: 'Nhà hát Thành Phố',
      ));

      await expectLater(
        bloc.stream,
        emitsThrough(predicate<NavigationState>((s) =>
            s.status == NavigationStatus.navigating &&
            s.promptBatteryOptimizationOem == DeviceOemType.samsung)),
      );

      expect(bloc.state.promptBatteryOptimizationOem, equals(DeviceOemType.samsung));

      // Dispatch Allow
      bloc.add(const AllowBatteryOptimization());
      await expectLater(
        bloc.stream,
        emits(predicate<NavigationState>((s) => s.promptBatteryOptimizationOem == null)),
      );
      expect(mockLocationService.requestIgnoreBatteryCount, equals(1));
    });

    test('SkipBatteryOptimization clears promptBatteryOptimizationOem without requesting exemption', () async {
      mockLocationService.isBatteryIgnored = false;
      mockDeviceInfoService.nextOemType = DeviceOemType.xiaomi;

      bloc.add(const StartNavigation(
        initialRoute: sampleInitialRoute,
        origin: origin,
        destination: destination,
        destinationName: 'Nhà hát Thành Phố',
      ));

      await expectLater(
        bloc.stream,
        emitsThrough(predicate<NavigationState>((s) =>
            s.status == NavigationStatus.navigating &&
            s.promptBatteryOptimizationOem == DeviceOemType.xiaomi)),
      );

      bloc.add(const SkipBatteryOptimization());
      await expectLater(
        bloc.stream,
        emits(predicate<NavigationState>((s) => s.promptBatteryOptimizationOem == null)),
      );
      expect(mockLocationService.requestIgnoreBatteryCount, equals(0));
    });

    test('Zero-Velocity Clamp holds position and heading when stationary drift < 4m', () async {
      bloc.add(const StartNavigation(
        initialRoute: sampleInitialRoute,
        origin: origin,
        destination: destination,
        destinationName: 'Nhà hát Thành phố',
      ));
      await expectLater(
        bloc.stream,
        emits(predicate<NavigationState>((s) => s.status == NavigationStatus.navigating)),
      );

      final t0 = DateTime(2026, 1, 1, 9, 0, 0);
      // Fix 1: đứng tại Bến Thành, heading 90°
      bloc.add(LocationUpdated(
        latitude: 10.7725,
        longitude: 106.6980,
        speed: 0.0,
        heading: 90.0,
        accuracy: 5.0,
        timestamp: t0,
      ));
      await expectLater(
        bloc.stream,
        emits(predicate<NavigationState>(
            (s) => s.currentLat == 10.7725 && s.currentHeading == 90.0)),
      );

      // Fix 2: dừng đèn đỏ (speed = 0.4 m/s < 1.5 m/s) và GPS rung nhẹ ~2m, heading nhảy 210°
      bloc.add(LocationUpdated(
        latitude: 10.772515,
        longitude: 106.69801,
        speed: 0.4,
        heading: 210.0,
        accuracy: 5.0,
        timestamp: t0.add(const Duration(seconds: 1)),
      ));
      await expectLater(
        bloc.stream,
        emits(predicate<NavigationState>((s) =>
            s.currentLat == 10.7725 &&
            s.currentLon == 106.6980 &&
            s.currentHeading == 90.0)),
      );
    });

    test('Derived GPS speed unlocks auto-reroute even when OS sensor reports 0 km/h', () async {
      const reroutedRoute = RouteResult(
        isSuccess: true,
        distance: 2000.0,
        time: 240000,
        points: [
          [10.7760, 106.6970],
          [10.7766, 106.7032],
        ],
      );
      mockRoutingRepo.nextCalculateResult = reroutedRoute;

      bloc.add(const StartNavigation(
        initialRoute: sampleInitialRoute,
        origin: origin,
        destination: destination,
        destinationName: 'Nhà hát Thành phố',
      ));
      await expectLater(
        bloc.stream,
        emits(predicate<NavigationState>((s) => s.status == NavigationStatus.navigating)),
      );

      final t0 = DateTime(2026, 1, 1, 18, 0, 0);
      // 3 fix liên tiếp cách nhau ~20m/2s (~36 km/h) nhưng OS trả speed = 0.0 m/s
      bloc.add(LocationUpdated(
        latitude: 10.7755,
        longitude: 106.6970,
        speed: 0.0,
        accuracy: 5.0,
        timestamp: t0,
      ));
      bloc.add(LocationUpdated(
        latitude: 10.7757,
        longitude: 106.6970,
        speed: 0.0,
        accuracy: 5.0,
        timestamp: t0.add(const Duration(seconds: 2)),
      ));
      bloc.add(LocationUpdated(
        latitude: 10.7760,
        longitude: 106.6970,
        speed: 0.0,
        accuracy: 5.0,
        timestamp: t0.add(const Duration(seconds: 4)),
      ));

      await expectLater(
        bloc.stream,
        emitsThrough(predicate<NavigationState>((s) =>
            s.status == NavigationStatus.navigating &&
            s.currentRoute == reroutedRoute &&
            s.rerouteCount == 1)),
      );
    });

    test('User arrival triggers auto-save of TripRecordModel with hasArrived=true', () async {
      bloc.add(const StartNavigation(
        initialRoute: sampleInitialRoute,
        origin: origin,
        destination: destination,
        destinationName: 'Nhà hát Thành Phố',
      ));
      await Future.delayed(const Duration(milliseconds: 10));

      // Khởi hành tại origin
      bloc.add(LocationUpdated(
        latitude: origin.lat,
        longitude: origin.lon,
        speed: 0.0,
      ));
      await Future.delayed(const Duration(milliseconds: 10));

      // Di chuyển từng bước trên lộ trình (mỗi bước < 150m)
      bloc.add(const LocationUpdated(
        latitude: 10.7730,
        longitude: 106.6985,
        speed: 5.0,
      ));
      await Future.delayed(const Duration(milliseconds: 10));

      bloc.add(const LocationUpdated(
        latitude: 10.7738,
        longitude: 106.6995,
        speed: 5.0,
      ));
      await Future.delayed(const Duration(milliseconds: 10));

      bloc.add(const LocationUpdated(
        latitude: 10.7748,
        longitude: 106.7008,
        speed: 5.0,
      ));
      await Future.delayed(const Duration(milliseconds: 10));

      bloc.add(const LocationUpdated(
        latitude: 10.7758,
        longitude: 106.7020,
        speed: 5.0,
      ));
      await Future.delayed(const Duration(milliseconds: 10));

      // Gửi tọa độ GPS tại đích (Nhà hát TP: 10.7766, 106.7032)
      bloc.add(const LocationUpdated(
        latitude: 10.7766,
        longitude: 106.7032,
        speed: 5.0,
        heading: 90.0,
      ));

      await expectLater(
        bloc.stream,
        emits(predicate<NavigationState>((s) => s.status == NavigationStatus.arrived)),
      );

      await pumpEventQueue();

      expect(mockTripRepo.savedTrips.length, equals(1));
      final savedTrip = mockTripRepo.savedTrips.first;
      expect(savedTrip.destinationName, equals('Nhà hát Thành Phố'));
      expect(savedTrip.hasArrived, isTrue);
      expect(savedTrip.vehicleProfile, equals(RoutingConstants.defaultProfile));
    });

    test('StopNavigation triggers auto-save of TripRecordModel with hasArrived=false', () async {
      bloc.add(const StartNavigation(
        initialRoute: sampleInitialRoute,
        origin: origin,
        destination: destination,
        destinationName: 'Nhà hát Thành Phố',
      ));
      await Future.delayed(const Duration(milliseconds: 10));

      bloc.add(const StopNavigation());

      await expectLater(
        bloc.stream,
        emits(predicate<NavigationState>((s) => s.status == NavigationStatus.stopped)),
      );

      await pumpEventQueue();

      expect(mockTripRepo.savedTrips.length, equals(1));
      final savedTrip = mockTripRepo.savedTrips.first;
      expect(savedTrip.destinationName, equals('Nhà hát Thành Phố'));
      expect(savedTrip.hasArrived, isFalse);
    });

    test('StopNavigation after arrival does not save a duplicate TripRecordModel', () async {
      bloc.add(const StartNavigation(
        initialRoute: sampleInitialRoute,
        origin: origin,
        destination: destination,
        destinationName: 'Nhà hát Thành Phố',
      ));
      await Future.delayed(const Duration(milliseconds: 10));

      // Khởi hành tại origin
      bloc.add(LocationUpdated(
        latitude: origin.lat,
        longitude: origin.lon,
        speed: 0.0,
      ));
      await Future.delayed(const Duration(milliseconds: 10));

      // Di chuyển từng bước trên lộ trình (mỗi bước < 150m)
      bloc.add(const LocationUpdated(
        latitude: 10.7730,
        longitude: 106.6985,
        speed: 5.0,
      ));
      await Future.delayed(const Duration(milliseconds: 10));

      bloc.add(const LocationUpdated(
        latitude: 10.7738,
        longitude: 106.6995,
        speed: 5.0,
      ));
      await Future.delayed(const Duration(milliseconds: 10));

      bloc.add(const LocationUpdated(
        latitude: 10.7748,
        longitude: 106.7008,
        speed: 5.0,
      ));
      await Future.delayed(const Duration(milliseconds: 10));

      bloc.add(const LocationUpdated(
        latitude: 10.7758,
        longitude: 106.7020,
        speed: 5.0,
      ));
      await Future.delayed(const Duration(milliseconds: 10));

      // Đến đích
      bloc.add(const LocationUpdated(
        latitude: 10.7766,
        longitude: 106.7032,
        speed: 5.0,
        heading: 90.0,
      ));

      await expectLater(
        bloc.stream,
        emits(predicate<NavigationState>((s) => s.status == NavigationStatus.arrived)),
      );
      await pumpEventQueue();

      expect(mockTripRepo.savedTrips.length, equals(1));

      // Dừng phiên dẫn đường sau khi đã arrived
      bloc.add(const StopNavigation());

      await expectLater(
        bloc.stream,
        emits(predicate<NavigationState>((s) => s.status == NavigationStatus.stopped)),
      );
      await pumpEventQueue();

      // Không lưu thêm bản ghi chuyến đi thứ hai
      expect(mockTripRepo.savedTrips.length, equals(1));
      expect(mockTripRepo.savedTrips.first.hasArrived, isTrue);
    });

    test('StopNavigation does not emit stopped if generation was superseded by ClearNavigation', () async {
      bloc.add(const StartNavigation(
        initialRoute: sampleInitialRoute,
        origin: origin,
        destination: destination,
        destinationName: 'Nhà hát Thành Phố',
      ));
      await Future.delayed(const Duration(milliseconds: 10));

      bloc.add(const StopNavigation());
      // Lập tức gọi ClearNavigation làm tăng generation
      bloc.add(const ClearNavigation());

      await expectLater(
        bloc.stream,
        emitsThrough(predicate<NavigationState>((s) => s.status == NavigationStatus.initial)),
      );
    });

    test('StopNavigation does not block UI if saveTrip is slow and prevents duplicate save', () async {
      mockTripRepo.saveTripCompleter = Completer<void>();

      bloc.add(const StartNavigation(
        initialRoute: sampleInitialRoute,
        origin: origin,
        destination: destination,
        destinationName: 'Nhà hát Thành Phố',
      ));
      await Future.delayed(const Duration(milliseconds: 10));

      bloc.add(const StopNavigation());

      // Phải phát state stopped ngay lập tức mà không bị nghẽn bởi saveTripCompleter
      await expectLater(
        bloc.stream,
        emits(predicate<NavigationState>((s) => s.status == NavigationStatus.stopped)),
      );

      // Tại thời điểm này saveTrip vẫn đang bị giữ bởi completer
      expect(mockTripRepo.savedTrips, isEmpty);

      // Gọi StopNavigation lần 2 trong cùng phiên
      bloc.add(const StopNavigation());
      await pumpEventQueue();

      // Giải phóng saveTrip
      mockTripRepo.saveTripCompleter!.complete();
      await pumpEventQueue();

      // Chỉ lưu duy nhất 1 bản ghi
      expect(mockTripRepo.savedTrips.length, equals(1));
      expect(mockTripRepo.savedTrips.first.destinationName, equals('Nhà hát Thành Phố'));
      expect(mockTripRepo.savedTrips.first.hasArrived, isFalse);
    });
  });
}
