import 'dart:math' as math;
import 'package:s_map/commons/utils/map_geometry_utils.dart';
import 'package:s_map/models/models.dart';

/// Điểm neo hội tụ (Rejoin Anchor) phía trước trên tuyến đường hiện tại
/// dùng cho cơ chế Incremental Rerouting (chỉ tính lại đoạn nối bị lệch
/// rồi ghép với phần đuôi tuyến đã có sẵn).
class RejoinAnchor {
  final RoutePoint targetPoint;
  final int pointIndex;
  final int instructionIndex;
  final double remainingTailDistanceMeters;

  const RejoinAnchor({
    required this.targetPoint,
    required this.pointIndex,
    required this.instructionIndex,
    required this.remainingTailDistanceMeters,
  });
}

/// Thuật toán thuần hàm hỗ trợ **Unified Incremental Rerouting**:
/// áp dụng thống nhất cho mọi lộ trình đang dẫn đường (dù do người dùng vẽ sẵn
/// hay do hệ thống tự tìm đường).
class IncrementalRerouteHelper {
  IncrementalRerouteHelper._();

  /// Nếu xe đã lệch quá xa tuyến cũ (> 1.2 km), bỏ qua ghép tuyến và tính thẳng tới đích.
  static const double maxDeviationForStitchMeters = 1200.0;

  /// Phần đuôi còn lại từ điểm neo tới đích phải >= 300m mới đáng ghép tuyến
  /// (nếu gần đích hơn thì tính thẳng tới đích nhanh và tối ưu hơn).
  static const double minTailDistanceMeters = 300.0;

  /// Khoảng cách chim bay tối thiểu/tối đa từ vị trí hiện tại tới điểm neo hội tụ.
  static const double minDirectBridgeMeters = 80.0;
  static const double maxDirectBridgeMeters = 1200.0;

  /// Tìm điểm neo hội tụ tối ưu phía trước trên [currentRoute].
  /// Trả về `null` nếu nên fallback sang tính lại toàn tuyến tới đích.
  static RejoinAnchor? findRejoinAnchor({
    required RouteResult currentRoute,
    required RoutePoint currentPosition,
    required int currentInstructionIndex,
  }) {
    final points = currentRoute.points;
    final instructions = currentRoute.instructions;
    if (points.length < 4 || instructions.length < 2) return null;

    final (closestSegIdx, distToRoute, _, _) =
        MapGeometryUtils.findClosestPointOnPolyline(
      pLat: currentPosition.lat,
      pLon: currentPosition.lon,
      points: points,
    );
    if (distToRoute > maxDeviationForStitchMeters) return null;

    final startInstructionIdx =
        math.max(1, currentInstructionIndex + 1).clamp(1, instructions.length - 1);

    RejoinAnchor? bestAnchor;
    double bestDirectDist = double.infinity;

    for (int k = startInstructionIdx; k < instructions.length; k++) {
      final ins = instructions[k];
      if (ins.type.isArrive || ins.points.isEmpty) continue;
      final anchorCoord = ins.points.first;
      if (anchorCoord.length < 2 ||
          !anchorCoord[0].isFinite ||
          !anchorCoord[1].isFinite) {
        continue;
      }

      // Tính chiều dài phần đuôi còn lại từ instruction k đến đích
      double tailDist = 0.0;
      for (int j = k; j < instructions.length; j++) {
        tailDist += instructions[j].distance;
      }
      if (tailDist < minTailDistanceMeters) continue;

      final directDist = MapGeometryUtils.haversineDistanceMeters(
        currentPosition.lat,
        currentPosition.lon,
        anchorCoord[0],
        anchorCoord[1],
      );
      if (directDist < minDirectBridgeMeters ||
          directDist > maxDirectBridgeMeters) {
        continue;
      }

      final matchedPointIdx = _findPointIndexFrom(
        points,
        anchorCoord[0],
        anchorCoord[1],
        startIndex: closestSegIdx,
      );
      if (matchedPointIdx == null || matchedPointIdx >= points.length - 1) {
        continue;
      }

      if (directDist < bestDirectDist) {
        bestDirectDist = directDist;
        bestAnchor = RejoinAnchor(
          targetPoint: RoutePoint(lat: anchorCoord[0], lon: anchorCoord[1]),
          pointIndex: matchedPointIdx,
          instructionIndex: k,
          remainingTailDistanceMeters: tailDist,
        );
      }
    }

    return bestAnchor;
  }

  /// Ghép đoạn nối cục bộ [bridgeRoute] (từ vị trí hiện tại tới [anchor])
  /// với phần đuôi có sẵn của [originalRoute] từ [anchor] đến đích.
  static RouteResult stitchRoute({
    required RouteResult bridgeRoute,
    required RouteResult originalRoute,
    required RejoinAnchor anchor,
  }) {
    final stitchedPoints = <List<double>>[
      for (final p in bridgeRoute.points) List<double>.from(p),
    ];

    final tailPoints = originalRoute.points.sublist(anchor.pointIndex);
    if (tailPoints.isNotEmpty) {
      final skipFirst = stitchedPoints.isNotEmpty &&
          MapGeometryUtils.haversineDistanceMeters(
                stitchedPoints.last[0],
                stitchedPoints.last[1],
                tailPoints.first[0],
                tailPoints.first[1],
              ) <=
              5.0;
      stitchedPoints.addAll(
        tailPoints.skip(skipFirst ? 1 : 0).map(List<double>.from),
      );
    }

    // Bỏ instruction "Đến đích" ở cuối đoạn nối cầu vì đây chỉ là điểm nhập tuyến
    final bridgeInstructions = bridgeRoute.instructions
        .where((ins) => !ins.type.isArrive)
        .toList();
    final tailInstructions =
        originalRoute.instructions.sublist(anchor.instructionIndex);
    final stitchedInstructions = <RouteInstruction>[
      ...bridgeInstructions,
      ...tailInstructions,
    ];

    double tailDist = 0.0;
    int tailTime = 0;
    for (final ins in tailInstructions) {
      tailDist += ins.distance;
      tailTime += ins.time;
    }

    return RouteResult(
      isSuccess: true,
      distance: bridgeRoute.distance + tailDist,
      time: bridgeRoute.time + tailTime,
      points: stitchedPoints,
      instructions: stitchedInstructions,
    );
  }

  /// Tìm index điểm gần nhất với (lat, lon) trên [points] bắt đầu từ [startIndex].
  static int? _findPointIndexFrom(
    List<List<double>> points,
    double lat,
    double lon, {
    required int startIndex,
  }) {
    final safeStart = startIndex.clamp(0, points.length - 1);
    int? bestIdx;
    double bestDist = 35.0; // Điểm đầu instruction phải nằm trên polyline gốc (<= 35m)
    for (int i = safeStart; i < points.length; i++) {
      final p = points[i];
      if (p.length < 2) continue;
      final d = MapGeometryUtils.haversineDistanceMeters(lat, lon, p[0], p[1]);
      if (d <= bestDist) {
        bestDist = d;
        bestIdx = i;
        if (d < 1.0) break;
      }
    }
    return bestIdx;
  }
}
