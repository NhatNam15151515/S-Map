import 'package:sqflite/sqflite.dart';

/// Interface cho dịch vụ đọc file `community_overlay.db` (~2–5 MB) chứa
/// camera tốc độ, đường sắt, biển tốc độ Mapillary & POI cộng đồng,
/// chạy song song với gói nền `vietnam_poi.db` (~964 MB) mà không cần tải lại gói nền.
abstract class IOverlayDatabaseService {
  Database? get database;
  bool get isOpen;

  /// Mở file `community_overlay.db` ở chế độ read-only nếu tồn tại;
  /// trả về `null` nếu máy chưa có file overlay.
  Future<Database?> openIfAvailable({String? customPath});

  /// Kiểm tra file `community_overlay.db` đã có trên thiết bị hay chưa.
  Future<bool> hasOverlayFile();

  /// Trả về đường dẫn chuẩn lưu `community_overlay.db` trên thiết bị.
  Future<String> getOverlayFilePath();

  /// Đóng kết nối (ví dụ trước khi thay file `community_overlay.db` bản mới).
  Future<void> closeDatabase();
}
