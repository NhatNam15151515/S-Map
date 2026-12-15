import 'dart:math' as math;
import 'package:s_map/commons/utils/map_geometry_utils.dart';
import 'package:s_map/models/models.dart';

/// Pure geometric matcher đối chiếu danh sách điểm cảnh báo giao thông (camera
/// tốc độ, giao cắt đường sắt) vào hành lang tuyến đường đang đi.
///
/// Đảm bảo:
/// 1. **Không báo nhầm đường song song:** chỉ giữ điểm nằm sát thân tuyến
///    (<= 22m với camera tốc độ, <= 28m với giao cắt đường sắt).
/// 2. **Không báo nhầm chiều ngược lại:** với camera tốc độ có `directionDeg`,
///    chỉ giữ khi lệch góc <= 55° so với chiều đoạn đường đang đi.
/// 3. **0ms mỗi nhịp GPS:** pre-match 1 lần cho cả tuyến; mỗi tick GPS chỉ so
///    sánh khoảng cách cộng dồn dọc theo tuyến trong RAM.
class TrafficHazardRouteMatcher {
  TrafficHazardRouteMatcher._();

  static const double maxSpeedCameraLateralMeters = 22.0;
  static const double maxRailwayCrossingLateralMeters = 28.0;
  static const double maxDirectionMismatchDegrees = 55.0;

  /// Tính Bounding Box của toàn tuyến mở rộng thêm [marginMeters] mỗi phía
  /// để truy vấn SQLite R*Tree 1 lần duy nhất.
  static ({double minLat, double maxLat, double minLon, double maxLon})?
      computeExpandedRouteBounds(
    List<List<double>> points, {
    double marginMeters = 120.0,
  }) {
    if (points.length < 2) return null;

    double minLat = points.first[0];
    double maxLat = points.first[0];
    double minLon = points.first[1];
    double maxLon = points.first[1];

    for (final pt in points) {
      if (pt.length < 2) continue;
      if (pt[0] < minLat) minLat = pt[0];
      if (pt[0] > maxLat) maxLat = pt[0];
      if (pt[1] < minLon) minLon = pt[1];
      if (pt[1] > maxLon) maxLon = pt[1];
    }

    final midLat = (minLat + maxLat) / 2.0;
    final (dLat, dLon) = MapGeometryUtils.boundingBoxDelta(
      midLat,
      marginMeters,
    );

    return (
      minLat: minLat - dLat,
      maxLat: maxLat + dLat,
      minLon: minLon - dLon,
      maxLon: maxLon + dLon,
    );
  }

  /// Đối chiếu các điểm cảnh báo ứng viên vào tuyến đường [routePoints] và sắp xếp
  /// tăng dần theo quãng đường cộng dồn tính từ đầu tuyến.
  static List<MatchedRouteHazard> matchHazardsToRoute({
    required List<List<double>> routePoints,
    required List<TrafficHazardModel> candidates,
  }) {
    if (routePoints.length < 2 || candidates.isEmpty) return const [];

    final cumulative = _buildCumulativeDistances(routePoints);
    final matched = <MatchedRouteHazard>[];

    for (final hazard in candidates) {
      final (segIdx, lateralDist, snapLat, snapLon) =
          MapGeometryUtils.findClosestPointOnPolyline(
        pLat: hazard.lat,
        pLon: hazard.lon,
        points: routePoints,
      );

      final maxLateral = hazard.type == TrafficHazardType.speedCamera
          ? maxSpeedCameraLateralMeters
          : maxRailwayCrossingLateralMeters;
      if (lateralDist > maxLateral) continue;

      final safeSeg = segIdx.clamp(0, routePoints.length - 2);
      final a = routePoints[safeSeg];
      final b = routePoints[safeSeg + 1];

      // Lọc camera thuộc chiều ngược lại hoặc đường cắt ngang
      if (hazard.type == TrafficHazardType.speedCamera &&
          hazard.directionDeg != null) {
        final segBearing = MapGeometryUtils.calculateBearing(
          a[0],
          a[1],
          b[0],
          b[1],
        );
        final diff = MapGeometryUtils.angularDifferenceDegrees(
          hazard.directionDeg!,
          segBearing,
        );
        if (diff > maxDirectionMismatchDegrees) continue;
      }

      final offsetInSeg = MapGeometryUtils.haversineDistanceMeters(
        a[0],
        a[1],
        snapLat,
        snapLon,
      );
      final routeMeters = cumulative[safeSeg] + offsetInSeg;

      matched.add(
        MatchedRouteHazard(
          hazard: hazard,
          segmentIndex: safeSeg,
          snappedLat: snapLat,
          snappedLon: snapLon,
          lateralDistanceMeters: lateralDist,
          routeCumulativeMeters: routeMeters,
        ),
      );
    }

    matched.sort(
      (x, y) => x.routeCumulativeMeters.compareTo(y.routeCumulativeMeters),
    );
    return matched;
  }

  /// Tính quãng đường cộng dồn hiện tại (mét) của xe dọc theo [routePoints]
  /// tại đoạn [currentSegmentIndex].
  static double computeProgressMetersAlongRoute({
    required List<List<double>> routePoints,
    required int currentSegmentIndex,
    required double currentLat,
    required double currentLon,
  }) {
    if (routePoints.length < 2) return 0.0;
    final safeSeg = currentSegmentIndex.clamp(0, routePoints.length - 2);

    double prefix = 0.0;
    for (int i = 0; i < safeSeg; i++) {
      prefix += MapGeometryUtils.haversineDistanceMeters(
        routePoints[i][0],
        routePoints[i][1],
        routePoints[i + 1][0],
        routePoints[i + 1][1],
      );
    }

    final a = routePoints[safeSeg];
    final b = routePoints[safeSeg + 1];
    final (_, closestLat, closestLon) = MapGeometryUtils.pointToSegmentDistance(
      pLat: currentLat,
      pLon: currentLon,
      aLat: a[0],
      aLon: a[1],
      bLat: b[0],
      bLon: b[1],
    );

    final segOffset = MapGeometryUtils.haversineDistanceMeters(
      a[0],
      a[1],
      closestLat,
      closestLon,
    );
    return math.max(0.0, prefix + segOffset);
  }

  static List<double> _buildCumulativeDistances(List<List<double>> points) {
    final cumulative = List<double>.filled(points.length, 0.0);
    for (int i = 0; i < points.length - 1; i++) {
      cumulative[i + 1] = cumulative[i] +
          MapGeometryUtils.haversineDistanceMeters(
            points[i][0],
            points[i][1],
            points[i + 1][0],
            points[i + 1][1],
          );
    }
    return cumulative;
  }
}
