import 'package:s_map/models/models.dart';

/// Interface cho bộ nhận diện biển báo giới hạn tốc độ AI offline (ONNX/TFLite).
///
/// Thiết kế Privacy & Battery First (Issue #140):
/// - Chạy 100% on-device trên background thread Android (throttle 2–3 FPS).
/// - Chỉ phát ra metadata [SpeedSignDetection] (tốc độ + độ tin cậy), KHÔNG lưu ảnh/video.
/// - Chỉ được kích hoạt ở chế độ fallback khi người dùng bật trong Cài đặt
///   VÀ đoạn đường hiện tại chưa có dữ liệu từ User Local hay OSM `maxspeed`.
abstract class ISpeedSignDetector {
  /// Kiểm tra model ONNX/TFLite đã sẵn sàng trên thiết bị hay chưa.
  Future<bool> isModelAvailable();

  /// Trạng thái detector đang chạy camera/inference hay không.
  bool get isRunning;

  /// Stream kết quả nhận diện (chỉ metadata trên RAM).
  Stream<SpeedSignDetection> get detections;

  /// Bắt đầu nhận diện với giới hạn tốc độ khung hình [maxFps] (mặc định 2 FPS).
  Future<void> start({int maxFps = 2});

  /// Dừng camera và giải phóng tài nguyên inference ngay lập tức.
  Future<void> stop();

  /// Giải phóng toàn bộ stream & tài nguyên khi đóng ứng dụng.
  Future<void> dispose();
}
