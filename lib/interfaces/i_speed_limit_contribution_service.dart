import 'package:s_map/models/models.dart';

/// Interface cho dịch vụ lưu trữ & tra cứu giới hạn tốc độ cục bộ (Hive Local-First)
/// do người dùng tự điền (`user_manual`) hoặc model AI offline nhận diện (`ai_offline`).
abstract class ISpeedLimitContributionService {
  Future<void> init();

  /// Lưu hoặc cập nhật bản ghi giới hạn tốc độ cục bộ.
  Future<void> saveContribution(SpeedLimitContributionModel contribution);

  /// Lấy toàn bộ bản ghi giới hạn tốc độ đã lưu trên thiết bị.
  Future<List<SpeedLimitContributionModel>> getAllContributions();

  /// Lấy danh sách bản ghi chưa đồng bộ lên Cloud (dùng cho Issue #139).
  Future<List<SpeedLimitContributionModel>> getUnsyncedContributions();

  /// Đánh dấu danh sách ID đã đồng bộ lên Cloud thành công.
  Future<void> markAsSynced(List<String> ids);

  /// Tìm bản ghi phù hợp nhất tại tọa độ `(lat, lon)` và chiều đi [headingDeg]
  /// (ưu tiên `userManual` > `aiOffline`, khớp chiều `<= maxHeadingDiffDegrees`).
  Future<SpeedLimitContributionModel?> findMatchingContribution({
    required double lat,
    required double lon,
    double? headingDeg,
    double maxRadiusMeters = 45.0,
    double maxHeadingDiffDegrees = 45.0,
  });

  /// Xóa toàn bộ dữ liệu local (dùng khi logout hoặc reset).
  Future<void> clearAll();
}
