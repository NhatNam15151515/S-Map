import 'package:s_map/models/models.dart';

/// Interface dịch vụ lưu trữ & tra cứu địa điểm do người dùng thêm mới hoặc
/// chỉnh sửa cục bộ (Offline-First Hive, Issue #147).
abstract class IPoiContributionService {
  Future<void> init();

  /// Lưu hoặc cập nhật bản ghi đóng góp POI cục bộ.
  /// Nếu là bản cập nhật (`actionType == update`) trùng `targetPoiKey`,
  /// tự động ghi đè bản ghi cũ của cùng POI đó.
  Future<void> saveContribution(PoiContributionModel contribution);

  /// Lấy toàn bộ bản ghi đóng góp POI đã lưu trên thiết bị.
  Future<List<PoiContributionModel>> getAllContributions();

  /// Tra cứu bản cập nhật cục bộ theo `targetPoiKey` của POI gốc (nếu có).
  Future<PoiContributionModel?> getContributionByTargetKey(String targetPoiKey);

  /// Lấy các bản ghi đóng góp nằm trong khung nhìn bản đồ [bounds].
  Future<List<PoiContributionModel>> getContributionsInBounds(PoiBounds bounds);

  /// Xóa một bản ghi đóng góp cục bộ theo [id].
  Future<void> deleteContribution(String id);

  /// Lấy danh sách bản ghi chưa đồng bộ lên Cloud (dùng cho Issue #148).
  Future<List<PoiContributionModel>> getUnsyncedContributions();

  /// Đánh dấu danh sách ID đã đồng bộ lên Cloud thành công.
  Future<void> markAsSynced(List<String> ids);

  /// Xóa toàn bộ dữ liệu local.
  Future<void> clearAll();
}
