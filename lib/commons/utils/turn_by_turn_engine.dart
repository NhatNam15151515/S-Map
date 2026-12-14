import 'package:s_map/commons/log/log.dart';
import 'package:s_map/commons/utils/map_geometry_utils.dart';
import 'package:s_map/constants/constants.dart';
import 'package:s_map/interfaces/interfaces.dart';
import 'package:s_map/models/models.dart';

/// Bộ máy phân tích và điều phối chỉ dẫn rẽ từng chặng (Turn-by-turn Instruction Engine)
/// Xử lý tự động chuyển chặng (Advance logic), cảnh báo trước (Pre-announce) và tính ETA/khoảng cách còn lại.
class TurnByTurnEngine implements ITurnByTurnEngine {
  @override
  final double advanceThresholdMeters;

  @override
  final double preAnnounceThresholdMeters;

  @override
  final double arrivalThresholdMeters;

  const TurnByTurnEngine({
    this.advanceThresholdMeters =
        RoutingConstants.defaultAdvanceThresholdMeters,
    this.preAnnounceThresholdMeters =
        RoutingConstants.defaultPreAnnounceThresholdMeters,
    this.arrivalThresholdMeters =
        RoutingConstants.defaultArrivalThresholdMeters,
  });

  @override
  InstructionProgress initializeProgress(List<RouteInstruction> instructions) {
    if (instructions.isEmpty) {
      return const InstructionProgress();
    }

    final totalDistance = instructions.fold<double>(
      0.0,
      (sum, item) => sum + item.distance,
    );
    final totalDurationMs = instructions.fold<int>(
      0,
      (sum, item) => sum + item.time,
    );

    final firstInstruction = instructions.first;
    final nextInstruction = instructions.length > 1 ? instructions[1] : null;

    final initialDistanceToNext = firstInstruction.distance;
    final isPreAnnounced = initialDistanceToNext <= preAnnounceThresholdMeters;

    return InstructionProgress(
      currentInstructionIndex: 0,
      currentInstruction: firstInstruction,
      nextInstruction: nextInstruction,
      distanceToNextInstruction: initialDistanceToNext,
      remainingDistance: totalDistance,
      remainingDurationMs: totalDurationMs,
      isPreAnnounced: isPreAnnounced,
      hasArrived: false,
    );
  }

  @override
  InstructionProgress updateProgress({
    required double currentLat,
    required double currentLon,
    required List<RouteInstruction> instructions,
    required int currentInstructionIndex,
  }) {
    if (instructions.isEmpty) {
      return const InstructionProgress();
    }

    int activeIndex = currentInstructionIndex
        .clamp(0, instructions.length - 1)
        .toInt();
    double distToNextMeters = 0.0;

    // 0. Route Rejoin / Skip-Ahead: Nếu xe đang lệch khỏi chặng hiện tại (> 25m)
    // nhưng đã tự đi tắt và nhập thẳng vào thân một chặng phía sau (<= 20m),
    // tự động bắt tiếp chặng đó ngay lập tức mà không bị kẹt ở chặng cũ.
    if (activeIndex < instructions.length - 1) {
      final activeDistToPolyline = _distanceToInstructionPolyline(
        currentLat,
        currentLon,
        instructions[activeIndex],
      );
      if (activeDistToPolyline != null && activeDistToPolyline > 25.0) {
        int? rejoinIndex;
        double bestRejoinDist = 20.0;
        for (int k = activeIndex + 1; k < instructions.length; k++) {
          final distK = _distanceToInstructionPolyline(
            currentLat,
            currentLon,
            instructions[k],
          );
          if (distK != null &&
              distK <= bestRejoinDist &&
              distK + 5.0 < activeDistToPolyline) {
            bestRejoinDist = distK;
            rejoinIndex = k;
          }
        }
        if (rejoinIndex != null) {
          DLog.info(
            '🔀 [TurnByTurnEngine] Rejoined ahead at instruction #$rejoinIndex: "${instructions[rejoinIndex].text}" (dist=${bestRejoinDist.toStringAsFixed(1)}m)',
          );
          activeIndex = rejoinIndex;
        }
      }
    }

    // 1. Advance Logic: Chỉ chuyển sang chặng tiếp theo khi xe đã chạm tâm ngã rẽ
    // (< advanceThresholdMeters, mặc định 5m) HOẶC đã thực sự quẹo vào thân đoạn đường mới.
    while (activeIndex < instructions.length - 1) {
      final nextInstruction = instructions[activeIndex + 1];
      final currentInstruction = instructions[activeIndex];

      // Mốc chuyển hướng là điểm bắt đầu của chặng tiếp theo hoặc điểm kết thúc chặng hiện tại
      final maneuverPoint =
          (nextInstruction.points.isNotEmpty &&
              _isValidCoordinate(nextInstruction.points.first))
          ? nextInstruction.points.first
          : (currentInstruction.points.isNotEmpty &&
                    _isValidCoordinate(currentInstruction.points.last)
                ? currentInstruction.points.last
                : null);

      if (maneuverPoint == null) {
        distToNextMeters = currentInstruction.distance;
        break;
      }

      final d = _remainingDistanceAlongInstruction(
            currentLat,
            currentLon,
            currentInstruction,
          ) ??
          MapGeometryUtils.haversineDistanceMeters(
            currentLat,
            currentLon,
            maneuverPoint[0],
            maneuverPoint[1],
          );

      // Kiểm tra hình học xem xe đã thực sự quẹo qua ngã rẽ và đi vào thân đoạn đường tiếp theo chưa
      final bool hasPassedTurn = _hasEnteredNextInstruction(
        currentLat: currentLat,
        currentLon: currentLon,
        maneuverPoint: maneuverPoint,
        remainingOnCurrentMeters: d,
        currentInstruction: currentInstruction,
        nextInstruction: nextInstruction,
      );

      // Riêng chặng đích cuối (arrive) giữ ngưỡng rộng hơn một chút (arrivalThresholdMeters)
      final effectiveAdvanceThreshold = nextInstruction.type.isArrive
          ? arrivalThresholdMeters
          : advanceThresholdMeters;

      if (d < effectiveAdvanceThreshold || hasPassedTurn) {
        activeIndex++;
        distToNextMeters = d;
        DLog.info(
          '⏭️ [TurnByTurnEngine] Advance to instruction #$activeIndex: "${instructions[activeIndex].text}" (dist=${d.toStringAsFixed(1)}m < ${effectiveAdvanceThreshold.toStringAsFixed(0)}m, hasPassed=$hasPassedTurn)',
        );
      } else {
        distToNextMeters = d;
        break;
      }
    }

    // 2. Nếu đang ở chỉ dẫn cuối cùng (đích đến)
    if (activeIndex == instructions.length - 1) {
      final lastInstruction = instructions[activeIndex];
      final destinationPoint =
          (lastInstruction.points.isNotEmpty &&
              _isValidCoordinate(lastInstruction.points.last))
          ? lastInstruction.points.last
          : null;

      if (destinationPoint != null) {
        distToNextMeters = _remainingDistanceAlongInstruction(
              currentLat,
              currentLon,
              lastInstruction,
            ) ??
            MapGeometryUtils.haversineDistanceMeters(
              currentLat,
              currentLon,
              destinationPoint[0],
              destinationPoint[1],
            );
      } else {
        distToNextMeters = lastInstruction.distance;
      }
    }

    final currentInstruction = instructions[activeIndex];
    final nextInstruction = (activeIndex + 1 < instructions.length)
        ? instructions[activeIndex + 1]
        : null;

    // 3. Kiểm tra trạng thái đến đích (Arrival: <= arrivalThresholdMeters = 20.0m)
    final bool hasArrived =
        (activeIndex == instructions.length - 1) &&
        (distToNextMeters <= arrivalThresholdMeters);

    // 4. Kiểm tra cảnh báo trước (Pre-announce: <= 500m)
    final bool isPreAnnounced =
        distToNextMeters <= preAnnounceThresholdMeters && !hasArrived;

    // 5. Tính toán tổng khoảng cách còn lại (Remaining Distance)
    double remainingDist = hasArrived ? 0.0 : distToNextMeters;
    if (!hasArrived) {
      for (int i = activeIndex + 1; i < instructions.length; i++) {
        remainingDist += instructions[i].distance;
      }
    }

    // 6. Tính toán thời gian di chuyển còn lại (Remaining Duration - ms)
    int remainingDuration = 0;
    if (!hasArrived) {
      final currentTotalDist = currentInstruction.distance;
      int currentDurationPart;
      if (currentTotalDist > 0.0 && currentInstruction.time > 0) {
        final currentFraction = (distToNextMeters / currentTotalDist).clamp(
          0.0,
          1.0,
        );
        currentDurationPart = (currentInstruction.time * currentFraction)
            .round();
      } else if (distToNextMeters > 0.0) {
        const speedMps = RoutingConstants.fallbackSpeedKmh / 3.6;
        currentDurationPart = ((distToNextMeters / speedMps) * 1000).round();
      } else {
        currentDurationPart = 0;
      }

      int subsequentDuration = 0;
      for (int i = activeIndex + 1; i < instructions.length; i++) {
        subsequentDuration += instructions[i].time;
      }
      remainingDuration = currentDurationPart + subsequentDuration;
    }

    return InstructionProgress(
      currentInstructionIndex: activeIndex,
      currentInstruction: currentInstruction,
      nextInstruction: nextInstruction,
      distanceToNextInstruction: distToNextMeters,
      remainingDistance: remainingDist,
      remainingDurationMs: remainingDuration,
      isPreAnnounced: isPreAnnounced,
      hasArrived: hasArrived,
    );
  }

  /// Estimates remaining road distance by projecting the GPS fix onto the
  /// active instruction polyline, then summing the route geometry to its end.
  /// Returns null when the instruction has no usable geometry.
  double? _remainingDistanceAlongInstruction(
    double currentLat,
    double currentLon,
    RouteInstruction instruction,
  ) {
    final points = instruction.points;
    if (points.length < 2 || points.any((point) => !_isValidCoordinate(point))) {
      return null;
    }

    final (segmentIndex, _, closestLat, closestLon) =
        MapGeometryUtils.findClosestPointOnPolyline(
      pLat: currentLat,
      pLon: currentLon,
      points: points,
    );

    var remaining = MapGeometryUtils.haversineDistanceMeters(
      closestLat,
      closestLon,
      points[segmentIndex + 1][0],
      points[segmentIndex + 1][1],
    );
    for (var i = segmentIndex + 1; i < points.length - 1; i++) {
      remaining += MapGeometryUtils.haversineDistanceMeters(
        points[i][0],
        points[i][1],
        points[i + 1][0],
        points[i + 1][1],
      );
    }
    return remaining;
  }

  /// Khoảng cách vuông góc (mét) từ tọa độ hiện tại đến thân polyline của [instruction].
  double? _distanceToInstructionPolyline(
    double currentLat,
    double currentLon,
    RouteInstruction instruction,
  ) {
    final points = instruction.points;
    if (points.length < 2 || points.any((point) => !_isValidCoordinate(point))) {
      return null;
    }
    final (_, distanceMeters, _, _) =
        MapGeometryUtils.findClosestPointOnPolyline(
      pLat: currentLat,
      pLon: currentLon,
      points: points,
    );
    return distanceMeters;
  }

  /// Xác định bằng hình học polyline xem xe đã thực sự quẹo qua [maneuverPoint]
  /// và đi vào thân [nextInstruction] hay chưa.
  ///
  /// Tránh lỗi advance sớm ở ngã rẽ góc nhọn / chữ U hoặc khi xe vẫn đang tiến
  /// tới giao lộ trên [currentInstruction].
  bool _hasEnteredNextInstruction({
    required double currentLat,
    required double currentLon,
    required List<double> maneuverPoint,
    required double remainingOnCurrentMeters,
    required RouteInstruction currentInstruction,
    required RouteInstruction nextInstruction,
  }) {
    final nextPoints = nextInstruction.points;
    if (nextPoints.length < 2 ||
        nextPoints.any((point) => !_isValidCoordinate(point))) {
      return false;
    }

    final (_, distToNextPolyline, nextProjLat, nextProjLon) =
        MapGeometryUtils.findClosestPointOnPolyline(
      pLat: currentLat,
      pLon: currentLon,
      points: nextPoints,
    );

    // Xe phải nằm gần thân đoạn đường mới (<= 25m)
    if (distToNextPolyline > 25.0) return false;

    // Điểm chiếu trên đoạn mới phải đã đi qua mốc rẽ ít nhất 8m
    final progressIntoNext = MapGeometryUtils.haversineDistanceMeters(
      maneuverPoint[0],
      maneuverPoint[1],
      nextProjLat,
      nextProjLon,
    );
    if (progressIntoNext < 8.0) return false;

    // Nếu có geometry của chặng hiện tại, xe phải bám sát đoạn mới hơn đoạn cũ
    final curPoints = currentInstruction.points;
    if (curPoints.length >= 2 &&
        curPoints.every((point) => _isValidCoordinate(point))) {
      final (_, distToCurrentPolyline, _, _) =
          MapGeometryUtils.findClosestPointOnPolyline(
        pLat: currentLat,
        pLon: currentLon,
        points: curPoints,
      );
      // Nếu xe vẫn đang bám sát đoạn cũ hơn (hoặc ngang bằng khi còn > 12m), chưa advance
      if (distToNextPolyline >= distToCurrentPolyline) {
        return false;
      }
      if (remainingOnCurrentMeters > 15.0 &&
          distToNextPolyline + 3.0 >= distToCurrentPolyline) {
        return false;
      }
    }

    return true;
  }

  /// Kiểm tra xem điểm tọa độ có hợp lệ và đầy đủ 2 thành phần kinh vĩ độ hay không
  static bool _isValidCoordinate(List<double>? point) {
    return point != null &&
        point.length >= 2 &&
        point[0].isFinite &&
        point[1].isFinite;
  }
}
