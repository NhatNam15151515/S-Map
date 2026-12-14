import 'package:flutter_test/flutter_test.dart';
import 'package:s_map/commons/utils/trip_leg_extractor.dart';
import 'package:s_map/commons/utils/trip_metrics_tracker.dart';
import 'package:s_map/models/models.dart';

void main() {
  group('TripMetricsTracker & TripLegExtractor Street Legs Tests', () {
    test('records real GPS track and per-street distance/speed separately', () {
      final tracker = TripMetricsTracker();
      final t0 = DateTime(2026, 12, 14, 18, 0, 0);

      // Chặng 1: Đường Hồng Lạc (tốc độ chậm 15 km/h)
      tracker.recordFix(
        lat: 10.7700,
        lon: 106.6500,
        speedKmh: 15.0,
        streetName: 'Hồng Lạc',
        timestamp: t0,
      );
      tracker.recordFix(
        lat: 10.7710,
        lon: 106.6500,
        speedKmh: 18.0,
        streetName: 'Hồng Lạc',
        timestamp: t0.add(const Duration(seconds: 25)),
      );

      // Chặng 2: Đường Độc Lập (tốc độ nhanh hơn 32 km/h)
      tracker.recordFix(
        lat: 10.7720,
        lon: 106.6500,
        speedKmh: 28.0,
        streetName: 'Độc Lập',
        timestamp: t0.add(const Duration(seconds: 38)),
      );
      tracker.recordFix(
        lat: 10.7735,
        lon: 106.6500,
        speedKmh: 34.0,
        streetName: 'Độc Lập',
        timestamp: t0.add(const Duration(seconds: 56)),
      );

      final record = tracker.buildRecord(
        id: 'trip_real_1',
        startTime: t0,
        endTime: t0.add(const Duration(seconds: 56)),
        destinationName: 'Đón Thí Nhi',
        originName: 'Hẻm 185 Ni Sư Huỳnh Liên',
        profile: 'moped_vn',
        // Polyline kế hoạch cố tình khác hẳn để chứng minh record dùng vết GPS thực tế
        polyline: const [
          [10.9000, 106.9000],
          [10.9100, 106.9100],
        ],
        hasArrived: true,
      );

      // 1. Lưu đúng vết GPS thực tế đã chạy (không phải polyline kế hoạch 10.9000)
      expect(record.polyline, isNotNull);
      expect(record.polyline!.first, equals([10.7700, 106.6500]));
      expect(record.polyline!.last, equals([10.7735, 106.6500]));

      // 2. Lưu đúng tên đường thật & tốc độ riêng từng đường
      expect(record.streetLegs, isNotNull);
      expect(record.streetLegs!.length, equals(2));
      expect(record.streetLegs![0].streetName, equals('Hồng Lạc'));
      expect(record.streetLegs![0].topSpeedKmh, equals(18.0));
      expect(record.streetLegs![1].streetName, equals('Độc Lập'));
      expect(record.streetLegs![1].topSpeedKmh, equals(34.0));
      expect(
        record.streetLegs![1].avgSpeedKmh,
        greaterThan(record.streetLegs![0].avgSpeedKmh),
      );

      // 3. Round-trip toMap/fromMap giữ nguyên streetLegs
      final restored = TripRecordModel.fromMap(record.toMap());
      expect(restored.streetLegs, equals(record.streetLegs));

      // 4. TripLegExtractor ưu tiên sử dụng streetLegs thay vì "Cung đường 2"
      final extracted = TripLegExtractor.extractLegs(restored);
      expect(extracted.map((e) => e.title).toList(), equals(['Hồng Lạc', 'Độc Lập']));
      expect(extracted[0].topSpeedKmh, equals(18.0));
      expect(extracted[1].topSpeedKmh, equals(34.0));
    });
  });
}
