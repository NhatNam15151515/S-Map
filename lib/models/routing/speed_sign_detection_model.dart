import 'package:equatable/equatable.dart';

/// Kết quả nhận diện 1 frame biển báo giới hạn tốc độ từ model AI offline trên RAM.
///
/// Tuyệt đối KHÔNG chứa dữ liệu ảnh/video (chỉ metadata tốc độ + độ tin cậy).
class SpeedSignDetection extends Equatable {
  final double speedLimitKmh;
  final double confidence;
  final DateTime detectedAt;

  const SpeedSignDetection({
    required this.speedLimitKmh,
    required this.confidence,
    required this.detectedAt,
  });

  factory SpeedSignDetection.fromMap(Map<dynamic, dynamic> map) {
    final tsMs = (map['timestampMs'] as num?)?.toInt();
    return SpeedSignDetection(
      speedLimitKmh: (map['speedLimitKmh'] as num?)?.toDouble() ?? 0.0,
      confidence: (map['confidence'] as num?)?.toDouble() ?? 0.0,
      detectedAt: tsMs != null
          ? DateTime.fromMillisecondsSinceEpoch(tsMs)
          : DateTime.now(),
    );
  }

  @override
  List<Object?> get props => [speedLimitKmh, confidence, detectedAt];
}
