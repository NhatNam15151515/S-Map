import 'dart:async';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:s_map/commons/blocs/blocs.dart';
import 'package:s_map/commons/cubits/cubits.dart';
import 'package:s_map/commons/utils/map_geometry_utils.dart';
import 'package:s_map/interfaces/interfaces.dart';
import 'package:s_map/models/models.dart';

class _FakeRoutingRepository implements IRoutingRepository {
  @override
  Future<RouteResult> calculateRoute({
    required double fromLat,
    required double fromLon,
    required double toLat,
    required double toLon,
    String? vehicleProfile,
  }) async =>
      _buildEastRoute();

  @override
  Future<List<RouteResult>> calculateAlternativeRoutes({
    required double fromLat,
    required double fromLon,
    required double toLat,
    required double toLon,
    String? vehicleProfile,
  }) async =>
      [_buildEastRoute()];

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
  Future<bool> initializeEngine(String graphFolderPath) async => true;

  @override
  Future<bool> dispose() async => true;
}

class _FakeTripRepository implements ITripRepository {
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

class _TestLocationService extends NoOpLocationService {
  final StreamController<Position> controller =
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
      controller.stream;

  void dispose() => controller.close();
}

RouteResult _buildEastRoute() {
  // Đường thẳng chạy từ Tây sang Đông (~90°) dài ~300m
  const pts = [
    [10.7800, 106.6400],
    [10.7800, 106.6415],
    [10.7800, 106.6430],
  ];
  return const RouteResult(
    isSuccess: true,
    points: pts,
    distance: 330,
    time: 40000,
    instructions: [
      RouteInstruction(
        text: 'Đi thẳng hướng Đông',
        streetName: 'Đường Âu Cơ',
        distance: 330,
        time: 40000,
        sign: 0,
        points: pts,
      ),
      RouteInstruction(
        text: 'Đã đến nơi',
        streetName: '',
        distance: 0,
        time: 0,
        sign: 4,
        points: [
          [10.7800, 106.6430],
        ],
      ),
    ],
  );
}

void main() {
  group('MapGeometryUtils bearing & lookahead', () {
    test('calculateBearing returns accurate cardinal bearings', () {
      expect(
        MapGeometryUtils.calculateBearing(10.78, 106.64, 10.79, 106.64),
        closeTo(0.0, 0.5),
      );
      expect(
        MapGeometryUtils.calculateBearing(10.78, 106.64, 10.78, 106.65),
        closeTo(90.0, 0.5),
      );
      expect(
        MapGeometryUtils.calculateBearing(10.79, 106.64, 10.78, 106.64),
        closeTo(180.0, 0.5),
      );
      expect(
        MapGeometryUtils.calculateBearing(10.78, 106.65, 10.78, 106.64),
        closeTo(270.0, 0.5),
      );
    });

    test('angularDifferenceDegrees handles 0/360 wraparound', () {
      expect(MapGeometryUtils.angularDifferenceDegrees(355, 5), closeTo(10, 0.01));
      expect(MapGeometryUtils.angularDifferenceDegrees(10, 190), closeTo(180, 0.01));
      expect(MapGeometryUtils.angularDifferenceDegrees(90, 90), closeTo(0, 0.01));
    });

    test('computeRouteLookaheadBearing follows curve smoothly ahead', () {
      // L-shaped route: East 10m then North 100m
      const pts = [
        [10.7800, 106.6400],
        [10.7800, 106.64009], // ~10m East
        [10.7810, 106.64009], // ~111m North
      ];
      final bearing = MapGeometryUtils.computeRouteLookaheadBearing(
        points: pts,
        segmentIndex: 0,
        currentLat: 10.7800,
        currentLon: 106.6400,
        lookaheadMeters: 22.0,
      );
      expect(bearing, isNotNull);
      // 10m East + 12m North -> Northeast (~40°)
      expect(bearing!, inInclusiveRange(25.0, 55.0));
    });
  });

  group('NavigationBloc initial & travel heading', () {
    test('StartNavigation initializes position and heading along route start',
        () async {
      final loc = _TestLocationService();
      final bloc = NavigationBloc(
        routingRepository: _FakeRoutingRepository(),
        tripRepository: _FakeTripRepository(),
        locationService: loc,
        deviceInfoService: const NoOpDeviceInfoService(),
        activeTripService: const NoOpActiveTripService(),
        visitedPoiService: const NoOpVisitedPoiService(),
      );

      final route = _buildEastRoute();
      bloc.add(
        StartNavigation(
          origin: const RoutePoint(lat: 10.7800, lon: 106.6400),
          destination: const RoutePoint(lat: 10.7800, lon: 106.6430),
          initialRoute: route,
          destinationName: 'Đích',
        ),
      );

      await Future<void>.delayed(const Duration(milliseconds: 50));

      expect(bloc.state.isNavigating, isTrue);
      expect(bloc.state.currentLat, closeTo(10.7800, 1e-6));
      expect(bloc.state.currentLon, closeTo(106.6400, 1e-6));
      expect(bloc.state.currentHeading, closeTo(90.0, 1.0));

      await bloc.close();
      loc.dispose();
    });

    test(
        'LocationUpdated ignores fake Android heading=0.0 and rotates along East travel direction',
        () async {
      final loc = _TestLocationService();
      final bloc = NavigationBloc(
        routingRepository: _FakeRoutingRepository(),
        tripRepository: _FakeTripRepository(),
        locationService: loc,
        deviceInfoService: const NoOpDeviceInfoService(),
        activeTripService: const NoOpActiveTripService(),
        visitedPoiService: const NoOpVisitedPoiService(),
      );

      final route = _buildEastRoute();
      bloc.add(
        StartNavigation(
          origin: const RoutePoint(lat: 10.7800, lon: 106.6400),
          destination: const RoutePoint(lat: 10.7800, lon: 106.6430),
          initialRoute: route,
          destinationName: 'Đích',
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 40));

      // Di chuyển ~22m về hướng Đông nhưng Android báo heading = 0.0 (giả)
      bloc.add(
        LocationUpdated(
          latitude: 10.7800,
          longitude: 106.6402,
          speed: 7.0,
          heading: 0.0,
          accuracy: 5.0,
          timestamp: DateTime(2026, 12, 15, 10, 0, 1),
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 40));

      expect(bloc.state.currentHeading, closeTo(90.0, 1.5));

      // Quay đầu chạy ngược về hướng Tây (~270°) vẫn với heading = 0.0 giả
      bloc.add(
        LocationUpdated(
          latitude: 10.7800,
          longitude: 106.64005,
          speed: 7.0,
          heading: 0.0,
          accuracy: 5.0,
          timestamp: DateTime(2026, 12, 15, 10, 0, 2),
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 40));

      expect(bloc.state.currentHeading, closeTo(270.0, 1.5));

      await bloc.close();
      loc.dispose();
    });
  });

  group('MapDisplayCubit navigation follow & auto-recenter', () {
    test(
        'startNavigationFollowing enables headingUp, ignores native dismissed, and auto-recenters after 8s pan',
        () {
      fakeAsync((async) {
        final cubit = MapDisplayCubit();

        cubit.startNavigationFollowing();
        expect(cubit.state.isNavigationMode, isTrue);
        expect(cubit.state.isFollowingUser, isTrue);
        expect(cubit.state.orientationMode, MapOrientationMode.headingUp);

        // Native MapLibre callback must be ignored during navigation
        cubit.onCameraTrackingDismissed();
        expect(cubit.state.isFollowingUser, isTrue);
        expect(cubit.state.orientationMode, MapOrientationMode.headingUp);

        // User drags map manually -> pauses following
        cubit.onNavigationUserPan();
        expect(cubit.state.isFollowingUser, isFalse);

        // After 5s still paused
        async.elapse(const Duration(seconds: 5));
        expect(cubit.state.isFollowingUser, isFalse);

        // After 8s total -> auto-recenters back to following + headingUp
        async.elapse(const Duration(seconds: 3));
        expect(cubit.state.isFollowingUser, isTrue);
        expect(cubit.state.orientationMode, MapOrientationMode.headingUp);

        cubit.stopNavigationFollowing();
        expect(cubit.state.isNavigationMode, isFalse);

        cubit.close();
      });
    });

    test(
        'toggleOrientationMode during navigation keeps isFollowingUser true without emitting 2D bearingTo',
        () async {
      final cubit = MapDisplayCubit();
      cubit.startNavigationFollowing();

      await cubit.toggleOrientationMode();
      expect(cubit.state.orientationMode, MapOrientationMode.northUp);
      expect(cubit.state.isFollowingUser, isTrue);
      expect(cubit.state.cameraAction, isNull);

      await cubit.toggleOrientationMode();
      expect(cubit.state.orientationMode, MapOrientationMode.headingUp);
      expect(cubit.state.isFollowingUser, isTrue);
      expect(cubit.state.cameraAction, isNull);

      await cubit.close();
    });
  });
}
