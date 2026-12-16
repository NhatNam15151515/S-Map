import 'package:s_map/models/models.dart';

/// Bộ lọc ổn định nhiều khung hình cho kết quả nhận diện biển báo AI offline.
///
/// Quy tắc chống nhận nhầm (Issue #140):
/// 1. Bỏ qua mọi frame có `confidence < minConfidence` (mặc định `0.80`) hoặc
///    tốc độ ngoài miền hợp lệ (`20..120 km/h`).
/// 2. Chuẩn hóa tốc độ về bội số 5 gần nhất (vd: 30, 40, 50, 60, 70, 80 km/h).
/// 3. Chỉ xác nhận khi nhận được ít nhất [minConsecutiveFrames] (mặc định 2)
///    frame liên tiếp cùng mức tốc độ trong cửa sổ [maxFrameGap] (mặc định 4s).
class SpeedSignStabilityFilter {
  final double minConfidence;
  final int minConsecutiveFrames;
  final Duration maxFrameGap;

  int? _candidateSpeedKmh;
  int _consecutiveCount = 0;
  DateTime? _lastFrameTime;

  SpeedSignStabilityFilter({
    this.minConfidence = 0.80,
    this.minConsecutiveFrames = 2,
    this.maxFrameGap = const Duration(seconds: 4),
  });

  /// Đưa 1 frame kết quả AI vào bộ lọc.
  /// Trả về [SpeedSignDetection] đã xác nhận nếu đạt đủ ngưỡng ổn định, ngược lại trả `null`.
  SpeedSignDetection? push(SpeedSignDetection detection) {
    if (detection.confidence < minConfidence) {
      return null;
    }
    if (detection.speedLimitKmh < 20.0 || detection.speedLimitKmh > 120.0) {
      return null;
    }

    final normalizedSpeed = ((detection.speedLimitKmh / 5.0).round() * 5)
        .clamp(20, 120);

    final isWithinGap =
        _lastFrameTime != null &&
        detection.detectedAt.difference(_lastFrameTime!).abs() <= maxFrameGap;

    if (_candidateSpeedKmh == normalizedSpeed && isWithinGap) {
      _consecutiveCount++;
    } else {
      _candidateSpeedKmh = normalizedSpeed;
      _consecutiveCount = 1;
    }
    _lastFrameTime = detection.detectedAt;

    if (_consecutiveCount >= minConsecutiveFrames) {
      return SpeedSignDetection(
        speedLimitKmh: normalizedSpeed.toDouble(),
        confidence: detection.confidence.clamp(0.0, 1.0),
        detectedAt: detection.detectedAt,
      );
    }

    return null;
  }

  void reset() {
    _candidateSpeedKmh = null;
    _consecutiveCount = 0;
    _lastFrameTime = null;
  }
}
