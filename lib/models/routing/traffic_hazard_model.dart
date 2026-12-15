import 'package:equatable/equatable.dart';

/// Loại điểm cảnh báo giao thông trích xuất từ OSM offline DB (`traffic_hazards`).
enum TrafficHazardType {
  speedCamera,
  railwayCrossing;

  static TrafficHazardType? fromDbString(String? raw) {
    switch (raw?.trim().toLowerCase()) {
      case 'speed_camera':
        return TrafficHazardType.speedCamera;
      case 'railway_crossing':
        return TrafficHazardType.railwayCrossing;
      default:
        return null;
    }
  }

  String toDbString() {
    switch (this) {
      case TrafficHazardType.speedCamera:
        return 'speed_camera';
      case TrafficHazardType.railwayCrossing:
        return 'railway_crossing';
    }
  }
}

/// Dữ liệu thuần một điểm cảnh báo giao thông offline (camera bắn tốc độ / giao cắt đường sắt).
class TrafficHazardModel extends Equatable {
  final int id;
  final String? osmId;
  final TrafficHazardType type;
  final double lat;
  final double lon;

  /// Giới hạn tốc độ gắn kèm camera (nếu có tag `maxspeed` trên OSM).
  final double? maxSpeedKmh;

  /// Hướng di chuyển của dòng xe bị giám sát trong `[0.0, 360.0)`.
  /// `null` nghĩa là giám sát cả 2 chiều / vô hướng.
  final double? directionDeg;

  final String? name;

  const TrafficHazardModel({
    required this.id,
    this.osmId,
    required this.type,
    required this.lat,
    required this.lon,
    this.maxSpeedKmh,
    this.directionDeg,
    this.name,
  });

  static TrafficHazardModel? fromMap(Map<String, dynamic> map) {
    final type = TrafficHazardType.fromDbString(map['hazard_type'] as String?);
    final lat = (map['lat'] as num?)?.toDouble();
    final lon = (map['lon'] as num?)?.toDouble();
    if (type == null || lat == null || lon == null) return null;

    return TrafficHazardModel(
      id: (map['id'] as num?)?.toInt() ?? 0,
      osmId: map['osm_id'] as String?,
      type: type,
      lat: lat,
      lon: lon,
      maxSpeedKmh: (map['max_speed_kmh'] as num?)?.toDouble(),
      directionDeg: (map['direction_deg'] as num?)?.toDouble(),
      name: map['name'] as String?,
    );
  }

  @override
  List<Object?> get props => [
        id,
        osmId,
        type,
        lat,
        lon,
        maxSpeedKmh,
        directionDeg,
        name,
      ];
}

/// Một điểm cảnh báo đã được đối chiếu hình học vào đúng hành lang tuyến đường đang đi.
class MatchedRouteHazard extends Equatable {
  final TrafficHazardModel hazard;
  final int segmentIndex;
  final double snappedLat;
  final double snappedLon;
  final double lateralDistanceMeters;

  /// Quãng đường cộng dồn (mét) tính từ đầu tuyến đến điểm chiếu của hazard.
  final double routeCumulativeMeters;

  const MatchedRouteHazard({
    required this.hazard,
    required this.segmentIndex,
    required this.snappedLat,
    required this.snappedLon,
    required this.lateralDistanceMeters,
    required this.routeCumulativeMeters,
  });

  @override
  List<Object?> get props => [
        hazard,
        segmentIndex,
        snappedLat,
        snappedLon,
        lateralDistanceMeters,
        routeCumulativeMeters,
      ];
}
