import 'package:equatable/equatable.dart';

/// Nguồn gốc của bản ghi giới hạn tốc độ lưu cục bộ.
enum SpeedLimitContributionSource {
  userManual,
  aiOffline;

  static SpeedLimitContributionSource fromString(String? raw) {
    switch (raw?.trim().toLowerCase()) {
      case 'ai_offline':
        return SpeedLimitContributionSource.aiOffline;
      case 'user_manual':
      default:
        return SpeedLimitContributionSource.userManual;
    }
  }

  String toJsonString() {
    switch (this) {
      case SpeedLimitContributionSource.userManual:
        return 'user_manual';
      case SpeedLimitContributionSource.aiOffline:
        return 'ai_offline';
    }
  }
}

/// Dữ liệu thuần một bản ghi giới hạn tốc độ được người dùng tự điền hoặc
/// model AI offline nhận diện và lưu cục bộ trong Hive (Issue #138).
class SpeedLimitContributionModel extends Equatable {
  final String id;
  final double lat;
  final double lon;

  /// Chiều di chuyển của phương tiện tại thời điểm ghi nhận `[0.0, 360.0)`.
  /// Dùng để tránh áp nhầm tốc độ chiều đi sang chiều ngược lại.
  final double? headingDeg;

  final double speedLimitKmh;
  final SpeedLimitContributionSource source;
  final double confidence;
  final bool isSynced;
  final DateTime updatedAt;

  const SpeedLimitContributionModel({
    required this.id,
    required this.lat,
    required this.lon,
    this.headingDeg,
    required this.speedLimitKmh,
    this.source = SpeedLimitContributionSource.userManual,
    this.confidence = 1.0,
    this.isSynced = false,
    required this.updatedAt,
  });

  SpeedLimitContributionModel copyWith({
    String? id,
    double? lat,
    double? lon,
    double? headingDeg,
    double? speedLimitKmh,
    SpeedLimitContributionSource? source,
    double? confidence,
    bool? isSynced,
    DateTime? updatedAt,
  }) {
    return SpeedLimitContributionModel(
      id: id ?? this.id,
      lat: lat ?? this.lat,
      lon: lon ?? this.lon,
      headingDeg: headingDeg ?? this.headingDeg,
      speedLimitKmh: speedLimitKmh ?? this.speedLimitKmh,
      source: source ?? this.source,
      confidence: confidence ?? this.confidence,
      isSynced: isSynced ?? this.isSynced,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'lat': lat,
        'lon': lon,
        'headingDeg': headingDeg,
        'speedLimitKmh': speedLimitKmh,
        'source': source.toJsonString(),
        'confidence': confidence,
        'isSynced': isSynced,
        'updatedAt': updatedAt.toIso8601String(),
      };

  static SpeedLimitContributionModel? fromMap(Map<String, dynamic> map) {
    final id = map['id']?.toString();
    final lat = (map['lat'] as num?)?.toDouble();
    final lon = (map['lon'] as num?)?.toDouble();
    final speed = (map['speedLimitKmh'] as num?)?.toDouble();
    if (id == null || id.isEmpty || lat == null || lon == null || speed == null) {
      return null;
    }

    final updatedRaw = map['updatedAt']?.toString();
    final updatedAt =
        (updatedRaw != null ? DateTime.tryParse(updatedRaw) : null) ??
            DateTime.fromMillisecondsSinceEpoch(0);

    return SpeedLimitContributionModel(
      id: id,
      lat: lat,
      lon: lon,
      headingDeg: (map['headingDeg'] as num?)?.toDouble(),
      speedLimitKmh: speed,
      source: SpeedLimitContributionSource.fromString(map['source']?.toString()),
      confidence: (map['confidence'] as num?)?.toDouble() ?? 1.0,
      isSynced: map['isSynced'] == true,
      updatedAt: updatedAt,
    );
  }

  @override
  List<Object?> get props => [
        id,
        lat,
        lon,
        headingDeg,
        speedLimitKmh,
        source,
        confidence,
        isSynced,
        updatedAt,
      ];
}
