import 'package:flutter_test/flutter_test.dart';
import 'package:s_map/commons/utils/incremental_reroute_helper.dart';
import 'package:s_map/models/models.dart';

void main() {
  group('IncrementalRerouteHelper Tests', () {
    const originalRoute = RouteResult(
      isSuccess: true,
      distance: 2500.0,
      time: 300000,
      points: [
        [10.7700, 106.6500], // P0: Hồng Lạc
        [10.7730, 106.6500], // P1: Đầu Âu Cơ (~333m)
        [10.7770, 106.6500], // P2: Đầu Lũy Bán Bích (~444m)
        [10.7850, 106.6500], // P3: Đầu Độc Lập (~888m)
        [10.7920, 106.6500], // P4: Đích (~777m)
      ],
      instructions: [
        RouteInstruction(
          text: 'Đi thẳng Hồng Lạc',
          streetName: 'Hồng Lạc',
          distance: 333.0,
          time: 40000,
          sign: 0,
          points: [
            [10.7700, 106.6500],
            [10.7730, 106.6500],
          ],
        ),
        RouteInstruction(
          text: 'Rẽ vào Âu Cơ',
          streetName: 'Âu Cơ',
          distance: 444.0,
          time: 50000,
          sign: 2,
          points: [
            [10.7730, 106.6500],
            [10.7770, 106.6500],
          ],
        ),
        RouteInstruction(
          text: 'Đi thẳng Lũy Bán Bích',
          streetName: 'Lũy Bán Bích',
          distance: 888.0,
          time: 100000,
          sign: 0,
          points: [
            [10.7770, 106.6500],
            [10.7850, 106.6500],
          ],
        ),
        RouteInstruction(
          text: 'Rẽ trái Độc Lập',
          streetName: 'Độc Lập',
          distance: 777.0,
          time: 110000,
          sign: -2,
          points: [
            [10.7850, 106.6500],
            [10.7920, 106.6500],
          ],
        ),
        RouteInstruction(
          text: 'Đến đích',
          streetName: '',
          distance: 0.0,
          time: 0,
          sign: 4,
          points: [
            [10.7920, 106.6500],
          ],
        ),
      ],
    );

    test('findRejoinAnchor picks nearest ahead instruction and preserves tail', () {
      // Xe đi lệch sang hẻm bên cạnh (~150m về phía Đông) gần đầu Âu Cơ
      final anchor = IncrementalRerouteHelper.findRejoinAnchor(
        currentRoute: originalRoute,
        currentPosition: const RoutePoint(lat: 10.7725, lon: 106.6515),
        currentInstructionIndex: 0,
      );

      expect(anchor, isNotNull);
      expect(anchor!.instructionIndex, equals(1)); // Đầu Âu Cơ
      expect(anchor.pointIndex, equals(1));
      expect(anchor.remainingTailDistanceMeters, greaterThan(2000.0));
    });

    test('stitchRoute merges bridge route with preserved original tail without intermediate arrive', () {
      final anchor = IncrementalRerouteHelper.findRejoinAnchor(
        currentRoute: originalRoute,
        currentPosition: const RoutePoint(lat: 10.7725, lon: 106.6515),
        currentInstructionIndex: 0,
      )!;

      const bridgeRoute = RouteResult(
        isSuccess: true,
        distance: 200.0,
        time: 25000,
        points: [
          [10.7725, 106.6515],
          [10.7730, 106.6500],
        ],
        instructions: [
          RouteInstruction(
            text: 'Đi hẻm nối ra Âu Cơ',
            streetName: 'Hẻm nối',
            distance: 200.0,
            time: 25000,
            sign: 0,
            points: [
              [10.7725, 106.6515],
              [10.7730, 106.6500],
            ],
          ),
          RouteInstruction(
            text: 'Đến điểm nối',
            streetName: '',
            distance: 0.0,
            time: 0,
            sign: 4,
            points: [
              [10.7730, 106.6500],
            ],
          ),
        ],
      );

      final stitched = IncrementalRerouteHelper.stitchRoute(
        bridgeRoute: bridgeRoute,
        originalRoute: originalRoute,
        anchor: anchor,
      );

      expect(stitched.isSuccess, isTrue);
      // Không còn duplicate điểm nối (10.7730, 106.6500)
      expect(stitched.points.length, equals(5));
      expect(stitched.points.first, equals([10.7725, 106.6515]));
      expect(stitched.points.last, equals([10.7920, 106.6500]));
      // Chỉ có đúng 1 instruction arrive ở cuối tuyến, giữ nguyên Âu Cơ -> Lũy Bán Bích -> Độc Lập
      expect(stitched.instructions.where((i) => i.type.isArrive).length, equals(1));
      expect(
        stitched.instructions.map((i) => i.streetName).toList(),
        equals(['Hẻm nối', 'Âu Cơ', 'Lũy Bán Bích', 'Độc Lập', '']),
      );
      expect(stitched.distance, closeTo(200.0 + 444.0 + 888.0 + 777.0, 0.1));
    });

    test('findRejoinAnchor returns null when vehicle deviates > 1.2km from original route', () {
      final anchor = IncrementalRerouteHelper.findRejoinAnchor(
        currentRoute: originalRoute,
        currentPosition: const RoutePoint(lat: 10.7725, lon: 106.6700), // > 2km
        currentInstructionIndex: 0,
      );

      expect(anchor, isNull);
    });
  });
}
