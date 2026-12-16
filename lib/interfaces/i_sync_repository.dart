abstract class ISyncRepository {
  /// Thực hiện đồng bộ tất cả chuyến đi đang chờ trong offline queue lên Firestore
  Future<List<String>> syncPendingTrips(String userId);

  /// Đồng bộ các bản ghi giới hạn tốc độ cục bộ chưa đồng bộ (`isSynced == false`)
  /// lên Firestore `community_speed_limits` (chỉ metadata JSON, không ảnh/video).
  Future<List<String>> syncPendingSpeedLimits(String userId);

  /// Đồng bộ các đóng góp/chỉnh sửa địa điểm cục bộ (`isSynced == false`)
  /// lên Firestore `community_pois` (chỉ metadata JSON, không ảnh/video).
  Future<List<String>> syncPendingPoiContributions(String userId);

  /// Đưa chuyến đi vào hàng đợi đồng bộ
  Future<void> enqueueTripForSync(String tripId);

  /// Lấy số lượng bản ghi (chuyến đi + giới hạn tốc độ) đang chờ đồng bộ
  Future<int> getPendingSyncCount();

  /// Theo dõi số lượng chuyến đi đang chờ đồng bộ realtime
  Stream<int> watchPendingSyncCount();
}
