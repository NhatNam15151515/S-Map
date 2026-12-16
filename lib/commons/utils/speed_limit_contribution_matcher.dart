import 'package:s_map/commons/utils/map_geometry_utils.dart';
import 'package:s_map/models/models.dart';

/// Pure matcher tra cứu giới hạn tốc độ lưu cục bộ (User Manual / AI Offline)
/// theo tọa độ `(lat, lon)` và chiều di chuyển `headingDeg` trong RAM (0ms).
class SpeedLimitContributionMatcher {
  SpeedLimitContributionMatcher._();

  static const double defaultMaxRadiusMeters = 45.0;
  static const double defaultMaxHeadingDiffDegrees = 45.0;

  /// Chọn bản ghi khớp tốt nhất theo thứ tự ưu tiên:
  /// `userManual` > `aiOffline`, sau đó mới nhất (`updatedAt`) và gần nhất.
  static SpeedLimitContributionModel? findBestMatch({
    required List<SpeedLimitContributionModel> contributions,
    required double lat,
    required double lon,
    double? headingDeg,
    double maxRadiusMeters = defaultMaxRadiusMeters,
    double maxHeadingDiffDegrees = defaultMaxHeadingDiffDegrees,
  }) {
    if (contributions.isEmpty) return null;

    SpeedLimitContributionModel? best;
    double bestDist = double.infinity;

    for (final item in contributions) {
      final dist = MapGeometryUtils.haversineDistanceMeters(
        lat,
        lon,
        item.lat,
        item.lon,
      );
      if (dist > maxRadiusMeters) continue;

      if (headingDeg != null && item.headingDeg != null) {
        final diff = MapGeometryUtils.angularDifferenceDegrees(
          headingDeg,
          item.headingDeg!,
        );
        if (diff > maxHeadingDiffDegrees) continue;
      }

      if (best == null) {
        best = item;
        bestDist = dist;
        continue;
      }

      final itemPriority =
          item.source == SpeedLimitContributionSource.userManual ? 2 : 1;
      final bestPriority =
          best.source == SpeedLimitContributionSource.userManual ? 2 : 1;

      if (itemPriority > bestPriority) {
        best = item;
        bestDist = dist;
      } else if (itemPriority == bestPriority) {
        if (item.updatedAt.isAfter(best.updatedAt) ||
            (item.updatedAt == best.updatedAt && dist < bestDist)) {
          best = item;
          bestDist = dist;
        }
      }
    }

    return best;
  }
}
