import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:s_map/commons/blocs/blocs.dart';
import 'package:s_map/commons/cubits/cubits.dart';
import 'package:s_map/commons/utils/utils.dart';
import 'package:s_map/interfaces/interfaces.dart';
import 'package:s_map/models/models.dart';
import 'package:s_map/repos/repos.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _StubRoutingRepo implements IRoutingRepository {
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
  }) async =>
      const [];

  @override
  Future<SnappedRoadPoint> snapToRoad({
    required double lat,
    required double lon,
  }) async =>
      SnappedRoadPoint(
        originalLat: lat,
        originalLon: lon,
        snappedLat: lat,
        snappedLon: lon,
        isSnapped: true,
      );

  @override
  Future<bool> isEngineReady() async => true;

  @override
  Future<bool> initializeEngine(String graphPath) async => true;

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

class _StubLocationService extends NoOpLocationService {
  final StreamController<Position> _controller =
      StreamController<Position>.broadcast();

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
      _controller.stream;

  void dispose() => _controller.close();
}

void main() {
  setUpAll(() {
    sqfliteFfiInit();
  });

  group('PoiRepositoryImpl.findTrafficHazardsInBounds (SQLite R*Tree)', () {
    test('returns hazards inside bbox and handles legacy DB without table safely',
        () async {
      // 1. Legacy DB without traffic_hazards table -> returns empty list safely
      final legacyDb = await databaseFactoryFfi.openDatabase(
        inMemoryDatabasePath,
      );
      await legacyDb.execute(
        'CREATE TABLE poi (id INTEGER PRIMARY KEY, name TEXT, name_ascii TEXT, lat REAL, lon REAL);',
      );
      final legacyRepo = PoiRepositoryImpl(directDb: legacyDb);
      final legacyResult = await legacyRepo.findTrafficHazardsInBounds(
        minLat: 10.7,
        maxLat: 10.8,
        minLon: 106.6,
        maxLon: 106.7,
      );
      expect(legacyResult, isEmpty);
      await legacyDb.close();

      // 2. DB with traffic_hazards + R*Tree
      final db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
      await db.execute('''
        CREATE TABLE traffic_hazards (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          osm_id TEXT UNIQUE,
          hazard_type TEXT NOT NULL,
          lat REAL NOT NULL,
          lon REAL NOT NULL,
          max_speed_kmh REAL,
          direction_deg REAL,
          name TEXT
        );
      ''');
      await db.execute('''
        CREATE VIRTUAL TABLE traffic_hazards_rtree USING rtree(
          id, min_lat, max_lat, min_lon, max_lon
        );
      ''');
      await db.execute('''
        CREATE TRIGGER traffic_hazards_rtree_ai AFTER INSERT ON traffic_hazards BEGIN
          INSERT INTO traffic_hazards_rtree(id, min_lat, max_lat, min_lon, max_lon)
          VALUES (new.id, new.lat, new.lat, new.lon, new.lon);
        END;
      ''');

      await db.insert('traffic_hazards', {
        'osm_id': 'n1',
        'hazard_type': 'speed_camera',
        'lat': 10.7800,
        'lon': 106.6410,
        'max_speed_kmh': 50.0,
        'direction_deg': 90.0,
        'name': 'Cam Âu Cơ',
      });
      await db.insert('traffic_hazards', {
        'osm_id': 'n2',
        'hazard_type': 'railway_crossing',
        'lat': 21.0285,
        'lon': 105.8542,
        'max_speed_kmh': null,
        'direction_deg': null,
        'name': 'Đường sắt Hà Nội',
      });

      final repo = PoiRepositoryImpl(directDb: db);
      final found = await repo.findTrafficHazardsInBounds(
        minLat: 10.77,
        maxLat: 10.79,
        minLon: 106.63,
        maxLon: 106.65,
      );
      expect(found, hasLength(1));
      expect(found.first.type, TrafficHazardType.speedCamera);
      expect(found.first.maxSpeedKmh, 50.0);
      expect(found.first.directionDeg, 90.0);

      await db.close();
    });
  });

  group('TrafficHazardRouteMatcher filtering', () {
    // Tuyến đường chạy thẳng từ Tây sang Đông (~90°), dài ~440m
    const eastRoute = [
      [10.7800, 106.6400],
      [10.7800, 106.6420],
      [10.7800, 106.6440],
    ];

    test('keeps same-direction & undirected hazards on route, rejects parallel road & opposite direction',
        () {
      const candidates = [
        // 1. Camera cùng chiều Đông (90°) nằm sát trên đường (~5m lệch ngang) -> GIỮ
        TrafficHazardModel(
          id: 1,
          type: TrafficHazardType.speedCamera,
          lat: 10.78004,
          lon: 106.6410,
          maxSpeedKmh: 50.0,
          directionDeg: 90.0,
        ),
        // 2. Camera ngược chiều Tây (270°) ngay trên cùng tuyến -> LOẠI
        TrafficHazardModel(
          id: 2,
          type: TrafficHazardType.speedCamera,
          lat: 10.7800,
          lon: 106.6415,
          maxSpeedKmh: 50.0,
          directionDeg: 270.0,
        ),
        // 3. Camera trên đường song song cách ~45m về phía Bắc -> LOẠI
        TrafficHazardModel(
          id: 3,
          type: TrafficHazardType.speedCamera,
          lat: 10.78041,
          lon: 106.6415,
          maxSpeedKmh: 50.0,
          directionDeg: 90.0,
        ),
        // 4. Giao cắt đường sắt (vô hướng) cắt ngang tuyến -> GIỮ
        TrafficHazardModel(
          id: 4,
          type: TrafficHazardType.railwayCrossing,
          lat: 10.7800,
          lon: 106.6430,
        ),
      ];

      final matched = TrafficHazardRouteMatcher.matchHazardsToRoute(
        routePoints: eastRoute,
        candidates: candidates,
      );

      expect(matched.map((m) => m.hazard.id).toList(), [1, 4]);
      expect(
        matched[0].routeCumulativeMeters,
        lessThan(matched[1].routeCumulativeMeters),
      );
    });
  });

  group('SpeedLimitAlertEvaluator & NavigationBloc traffic hazard alerts', () {
    test('triggers voice & HUD warning once at 50-100m ahead and stops after passing',
        () {
      final evaluator = SpeedLimitAlertEvaluator();
      const routePoints = [
        [10.7800, 106.6400],
        [10.7800, 106.6420], // ~219m East
      ];
      const cam = TrafficHazardModel(
        id: 10,
        type: TrafficHazardType.speedCamera,
        lat: 10.7800,
        lon: 106.6415, // ~164m from start
        maxSpeedKmh: 50.0,
        directionDeg: 90.0,
      );
      final matched = TrafficHazardRouteMatcher.matchHazardsToRoute(
        routePoints: routePoints,
        candidates: const [cam],
      );
      const route = RouteResult(
        isSuccess: true,
        points: routePoints,
        distance: 219,
        time: 25000,
        instructions: [],
      );

      // Xe ở đầu tuyến (còn ~164m > 100m) -> chưa cảnh báo
      final farState = NavigationState(
        status: NavigationStatus.navigating,
        currentRoute: route,
        currentLat: 10.7800,
        currentLon: 106.6400,
        snappedLat: 10.7800,
        snappedLon: 106.6400,
        isSnappedToRoute: true,
        currentSegmentIndex: 0,
        routeHazards: matched,
      );
      expect(evaluator.evaluate(farState), isNull);
      expect(SpeedLimitAlertEvaluator.resolveUpcomingRoadSign(farState), isNull);

      // Xe tiến tới còn ~82m trước camera -> kích hoạt HUD + TTS đúng 1 lần
      final approachState = farState.copyWith(
        currentLon: 106.64075,
        snappedLon: 106.64075,
      );
      expect(
        SpeedLimitAlertEvaluator.resolveUpcomingRoadSign(approachState),
        SpeedLimitAlertType.speedCamera,
      );
      final decision = evaluator.evaluate(approachState);
      expect(decision, isNotNull);
      expect(decision!.type, SpeedLimitAlertType.speedCamera);
      expect(decision.limitKmh, 50.0);

      // Tick kế tiếp còn ~60m -> không phát lặp lại cho cùng camera ID 10
      final closerState = farState.copyWith(
        currentLon: 106.64095,
        snappedLon: 106.64095,
      );
      expect(evaluator.evaluate(closerState), isNull);

      // Đã đi qua camera (lon = 106.6418) -> HUD tắt biển cảnh báo
      final passedState = farState.copyWith(
        currentLon: 106.6418,
        snappedLon: 106.6418,
      );
      expect(
        SpeedLimitAlertEvaluator.resolveUpcomingRoadSign(passedState),
        isNull,
      );

      // Kiểm tra câu thoại TTS tiếng Việt
      expect(
        VoiceInstructionBuilder.buildTrafficHazardWarning(
          hazardKey: 'speedCamera',
          maxSpeedKmh: 50,
          distanceMeters: 85,
        ),
        'Phía trước 100 mét có camera giám sát tốc độ 50 ki-lô-mét trên giờ',
      );
      expect(
        VoiceInstructionBuilder.buildTrafficHazardWarning(
          hazardKey: 'railwayCrossing',
          distanceMeters: 60,
        ),
        'Phía trước 50 mét có đường sắt cắt ngang, chú ý quan sát',
      );
    });

    test('NavigationBloc prefetches matched traffic hazards on StartNavigation',
        () async {
      final db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
      await db.execute('''
        CREATE TABLE traffic_hazards (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          osm_id TEXT UNIQUE,
          hazard_type TEXT NOT NULL,
          lat REAL NOT NULL,
          lon REAL NOT NULL,
          max_speed_kmh REAL,
          direction_deg REAL,
          name TEXT
        );
      ''');
      await db.execute('''
        CREATE VIRTUAL TABLE traffic_hazards_rtree USING rtree(
          id, min_lat, max_lat, min_lon, max_lon
        );
      ''');
      await db.execute('''
        CREATE TRIGGER traffic_hazards_rtree_ai AFTER INSERT ON traffic_hazards BEGIN
          INSERT INTO traffic_hazards_rtree(id, min_lat, max_lat, min_lon, max_lon)
          VALUES (new.id, new.lat, new.lat, new.lon, new.lon);
        END;
      ''');
      await db.insert('traffic_hazards', {
        'osm_id': 'n99',
        'hazard_type': 'railway_crossing',
        'lat': 10.7800,
        'lon': 106.6412,
        'max_speed_kmh': null,
        'direction_deg': null,
        'name': 'Đường sắt test',
      });

      final poiRepo = PoiRepositoryImpl(directDb: db);
      final loc = _StubLocationService();
      final bloc = NavigationBloc(
        routingRepository: _StubRoutingRepo(),
        tripRepository: _StubTripRepo(),
        poiRepository: poiRepo,
        locationService: loc,
        deviceInfoService: const NoOpDeviceInfoService(),
        activeTripService: const NoOpActiveTripService(),
        visitedPoiService: const NoOpVisitedPoiService(),
      );

      const route = RouteResult(
        isSuccess: true,
        points: [
          [10.7800, 106.6400],
          [10.7800, 106.6420],
        ],
        distance: 219,
        time: 25000,
        instructions: [],
      );
      bloc.add(
        const StartNavigation(
          origin: RoutePoint(lat: 10.7800, lon: 106.6400),
          destination: RoutePoint(lat: 10.7800, lon: 106.6420),
          initialRoute: route,
          destinationName: 'Đích',
        ),
      );

      await Future<void>.delayed(const Duration(milliseconds: 80));

      expect(bloc.state.routeHazards, hasLength(1));
      expect(
        bloc.state.routeHazards.first.hazard.type,
        TrafficHazardType.railwayCrossing,
      );

      await bloc.close();
      loc.dispose();
      await db.close();
    });
  });
}
