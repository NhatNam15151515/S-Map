import 'dart:math' as math;
import 'package:s_map/commons/utils/app_utils.dart';
import 'package:s_map/constants/constants.dart';
import 'package:s_map/models/models.dart';

class _MutableStreetLeg {
  final String streetName;
  double distanceMeters = 0.0;
  int durationMs = 0;
  double topSpeedKmh = 0.0;

  _MutableStreetLeg({required this.streetName});

  TripStreetLeg toImmutable() {
    final hours = durationMs / RoutingConstants.msPerHour;
    final avg = (hours > 0 && distanceMeters > 0)
        ? (distanceMeters / RoutingConstants.metersPerKm) / hours
        : 0.0;
    return TripStreetLeg(
      streetName: streetName,
      distanceMeters: distanceMeters,
      durationMs: math.max(durationMs, 1000),
      avgSpeedKmh: double.parse((avg.isFinite ? avg : 0.0).toStringAsFixed(1)),
      topSpeedKmh: double.parse(topSpeedKmh.toStringAsFixed(1)),
    );
  }
}

/// Bộ tính toán và tích luỹ số liệu hành trình (Trip Metrics & Statistics Tracker)
///
/// Xử lý lọc nhiễu GPS (deadband), cộng dồn quãng đường, ghi vết GPS thực tế,
/// thống kê vận tốc theo từng con đường thật và sinh TripSummary / TripRecordModel.
class TripMetricsTracker {
  static const double _trackMinPointSpacingMeters = 8.0;

  double totalDistanceTraveledMeters = 0.0;
  double maxSpeedKmh = 0.0;
  double speedSampleSum = 0.0;
  int speedSampleCount = 0;
  bool hasMoved = false;

  double? lastValidLat;
  double? lastValidLon;
  DateTime? _lastFixTime;

  final List<List<double>> _recordedTrackPoints = [];
  final List<_MutableStreetLeg> _streetLegs = [];

  List<List<double>> get recordedTrackPoints =>
      List<List<double>>.unmodifiable(_recordedTrackPoints);

  TripMetricsTracker({
    this.totalDistanceTraveledMeters = 0.0,
    this.maxSpeedKmh = 0.0,
    this.speedSampleSum = 0.0,
    this.speedSampleCount = 0,
    this.hasMoved = false,
    this.lastValidLat,
    this.lastValidLon,
  });

  void reset() {
    totalDistanceTraveledMeters = 0.0;
    maxSpeedKmh = 0.0;
    speedSampleSum = 0.0;
    speedSampleCount = 0;
    hasMoved = false;
    lastValidLat = null;
    lastValidLon = null;
    _lastFixTime = null;
    _recordedTrackPoints.clear();
    _streetLegs.clear();
  }

  /// Khôi phục số liệu tích lũy từ snapshot
  void restoreFromSnapshot(ActiveTripSnapshot snapshot) {
    totalDistanceTraveledMeters = snapshot.totalDistanceTraveledMeters;
    maxSpeedKmh = snapshot.maxSpeedKmh;
    speedSampleSum = snapshot.speedSampleSum;
    speedSampleCount = snapshot.speedSampleCount;
    lastValidLat = snapshot.lastKnownLat;
    lastValidLon = snapshot.lastKnownLon;
    _lastFixTime = null;
    hasMoved = false;
    _recordedTrackPoints.clear();
    if (lastValidLat != null && lastValidLon != null) {
      _recordedTrackPoints.add([lastValidLat!, lastValidLon!]);
    }
    _streetLegs.clear();
  }

  /// Ghi nhận toạ độ mới từ GPS fix hợp lệ và cập nhật số liệu (kèm tên đường thực tế nếu có)
  void recordFix({
    required double lat,
    required double lon,
    required double? speedKmh,
    String? streetName,
    DateTime? timestamp,
  }) {
    final now = timestamp ?? DateTime.now();
    final dtMs = _lastFixTime != null
        ? now.difference(_lastFixTime!).inMilliseconds.clamp(0, 60000)
        : 0;
    _lastFixTime = now;

    // 1. Cập nhật thống kê vận tốc tổng
    if (speedKmh != null && speedKmh > maxSpeedKmh) {
      maxSpeedKmh = speedKmh;
    }
    if (speedKmh != null && speedKmh > 0) {
      speedSampleSum += speedKmh;
      speedSampleCount++;
    }

    // 2. Tích luỹ quãng đường & vết GPS thực tế có lọc nhiễu deadband
    double acceptedDeltaMeters = 0.0;
    if (lastValidLat != null && lastValidLon != null) {
      final deltaKm = AppUtils.instance.calculateDistance(
        lastValidLat!,
        lastValidLon!,
        lat,
        lon,
      );
      final deltaMeters = deltaKm * RoutingConstants.metersPerKm;

      // Bỏ qua rung lắc GPS khi dừng xe (< 1m) và bước nhảy đột biến (> 200m)
      if (deltaMeters >= RoutingConstants.minGpsMovementDeltaMeters &&
          deltaMeters <= RoutingConstants.maxGpsJumpDeltaMeters) {
        totalDistanceTraveledMeters += deltaMeters;
        acceptedDeltaMeters = deltaMeters;
        hasMoved = true;
        lastValidLat = lat;
        lastValidLon = lon;
        _appendTrackPointIfSpaced(lat, lon);
      } else if (deltaMeters > RoutingConstants.maxGpsJumpDeltaMeters) {
        // GPS jump: không tính quãng đường nhưng phải reset điểm tham chiếu
        lastValidLat = lat;
        lastValidLon = lon;
      }
    } else {
      lastValidLat = lat;
      lastValidLon = lon;
      _recordedTrackPoints.add([lat, lon]);
    }

    // 3. Ghi nhận thống kê riêng theo từng tên đường thực tế
    final cleanStreet = streetName?.trim() ?? '';
    if (cleanStreet.isNotEmpty) {
      if (_streetLegs.isEmpty ||
          _streetLegs.last.streetName.toLowerCase() !=
              cleanStreet.toLowerCase()) {
        _streetLegs.add(_MutableStreetLeg(streetName: cleanStreet));
      }
      final activeLeg = _streetLegs.last;
      activeLeg.distanceMeters += acceptedDeltaMeters;
      activeLeg.durationMs += dtMs > 0 ? dtMs : (acceptedDeltaMeters > 0 ? 1000 : 0);
      if (speedKmh != null && speedKmh > activeLeg.topSpeedKmh) {
        activeLeg.topSpeedKmh = speedKmh;
      }
    }
  }

  void _appendTrackPointIfSpaced(double lat, double lon) {
    if (_recordedTrackPoints.isEmpty) {
      _recordedTrackPoints.add([lat, lon]);
      return;
    }
    final last = _recordedTrackPoints.last;
    final distMeters =
        AppUtils.instance.calculateDistance(last[0], last[1], lat, lon) *
            RoutingConstants.metersPerKm;
    if (distMeters >= _trackMinPointSpacingMeters) {
      _recordedTrackPoints.add([lat, lon]);
    }
  }

  /// Xuất danh sách các chặng đường thực tế (lọc nhiễu đoạn ngắn < 15m).
  List<TripStreetLeg>? buildStreetLegs() {
    if (_streetLegs.isEmpty) return null;
    final filtered = _streetLegs
        .where((leg) => leg.distanceMeters >= 15.0)
        .map((leg) => leg.toImmutable())
        .toList();
    return filtered.isEmpty ? null : filtered;
  }

  /// Tạo báo cáo tổng kết chuyến đi (TripSummary)
  TripSummary buildSummary({
    required DateTime startTime,
    required DateTime endTime,
    required String? destinationName,
    required bool hasArrived,
  }) {
    final tripDuration = endTime.difference(startTime);
    final avgSpeed = tripDuration.inMilliseconds > 0
        ? (totalDistanceTraveledMeters / RoutingConstants.metersPerKm) /
            (tripDuration.inMilliseconds / RoutingConstants.msPerHour)
        : 0.0;

    return TripSummary(
      duration: tripDuration,
      distanceMeters: totalDistanceTraveledMeters,
      avgSpeedKmh: avgSpeed.isFinite ? avgSpeed : 0.0,
      topSpeedKmh: maxSpeedKmh,
      destinationName: destinationName,
      hasArrived: hasArrived,
    );
  }

  /// Tạo bản ghi lưu trữ chuyến đi (TripRecordModel)
  TripRecordModel buildRecord({
    required String id,
    required DateTime startTime,
    required DateTime endTime,
    required String? destinationName,
    String? originName,
    String? stoppedName,
    required String profile,
    required List<List<double>>? polyline,
    required bool hasArrived,
  }) {
    final tripDuration = endTime.difference(startTime);
    final avgSpeed = tripDuration.inMilliseconds > 0
        ? (totalDistanceTraveledMeters / RoutingConstants.metersPerKm) /
            (tripDuration.inMilliseconds / RoutingConstants.msPerHour)
        : 0.0;

    // Ưu tiên vết GPS thực tế đã chạy nếu có đủ điểm, fallback về polyline tuyến
    final effectivePolyline =
        (_recordedTrackPoints.length >= 2 && totalDistanceTraveledMeters >= 30.0)
            ? List<List<double>>.from(_recordedTrackPoints)
            : polyline;

    return TripRecordModel(
      id: id,
      startTime: startTime,
      endTime: endTime,
      durationMs: tripDuration.inMilliseconds,
      distanceMeters: totalDistanceTraveledMeters,
      avgSpeedKmh: avgSpeed.isFinite ? avgSpeed : 0.0,
      topSpeedKmh: maxSpeedKmh,
      destinationName: destinationName,
      originName: originName,
      stoppedName: stoppedName,
      hasArrived: hasArrived,
      vehicleProfile: profile,
      polyline: effectivePolyline,
      streetLegs: buildStreetLegs(),
      createdAt: endTime,
    );
  }
}
