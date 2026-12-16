import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:s_map/commons/utils/utils.dart';
import 'package:s_map/commons/widgets/widgets.dart';
import 'package:s_map/models/models.dart';

void main() {
  group('PoiContributionOverlayHelper (Issue #151)', () {
    final basePois = [
      const PoiModel(
        id: 101,
        osmId: 'node/101',
        name: 'Quán Cà Phê Cũ',
        nameAscii: 'quan ca phe cu',
        category: 'cafe',
        lat: 10.7765,
        lon: 106.7012,
        address: '10 Độc Lập',
      ),
      const PoiModel(
        id: 102,
        osmId: 'node/102',
        name: 'Cây Xăng Petrolimex',
        nameAscii: 'cay xang petrolimex',
        category: 'gas',
        lat: 10.7790,
        lon: 106.7040,
        address: '99 Âu Cơ',
      ),
    ];

    test('ghi đè thông tin POI có sẵn theo targetPoiKey và không tạo trùng', () {
      final update = PoiContributionModel.normalized(
        id: 'upd_101',
        targetPoiKey: 'id:101',
        actionType: PoiContributionAction.update,
        name: 'Cà Phê Highlands Độc Lập',
        category: 'cafe',
        lat: 10.7766,
        lon: 106.7013,
        address: '10A Độc Lập, Tân Phú',
      );

      final merged = PoiContributionOverlayHelper.applyOverlayAndMerge(
        basePois: basePois,
        contributions: [update],
        query: 'doc lap',
        limit: 10,
      );

      expect(merged.length, 2);
      expect(merged.first.id, 101);
      expect(merged.first.name, 'Cà Phê Highlands Độc Lập');
      expect(merged.first.address, '10A Độc Lập, Tân Phú');
      expect(merged.first.adminSource, 'user_local');
    });

    test('gộp địa điểm mới tạo vào tìm kiếm có dấu & không dấu', () {
      final created = PoiContributionModel.normalized(
        id: 'new_1',
        actionType: PoiContributionAction.create,
        name: 'Tiệm Sửa Xe Anh Tám',
        category: 'other',
        lat: 10.7770,
        lon: 106.7020,
        address: '45 Hồng Lạc',
      );

      final asciiSearch = PoiContributionOverlayHelper.applyOverlayAndMerge(
        basePois: const [],
        contributions: [created],
        query: 'sua xe anh tam',
        limit: 10,
      );
      expect(asciiSearch.length, 1);
      expect(asciiSearch.first.name, 'Tiệm Sửa Xe Anh Tám');

      final diacriticSearch = PoiContributionOverlayHelper.applyOverlayAndMerge(
        basePois: const [],
        contributions: [created],
        query: 'Hồng Lạc',
        limit: 10,
      );
      expect(diacriticSearch.length, 1);
      expect(diacriticSearch.first.address, '45 Hồng Lạc');
    });

    test('lọc đúng theo category và PoiBounds trong viewport', () {
      final inBoundsCafe = PoiContributionModel.normalized(
        id: 'c_in',
        actionType: PoiContributionAction.create,
        name: 'Cà Phê Trong Vùng',
        category: 'cafe',
        lat: 10.7770,
        lon: 106.7020,
      );
      final outOfBoundsCafe = PoiContributionModel.normalized(
        id: 'c_out',
        actionType: PoiContributionAction.create,
        name: 'Cà Phê Ngoài Vùng',
        category: 'cafe',
        lat: 11.2000,
        lon: 107.1000,
      );
      final inBoundsFood = PoiContributionModel.normalized(
        id: 'f_in',
        actionType: PoiContributionAction.create,
        name: 'Phở Trong Vùng',
        category: 'food',
        lat: 10.7772,
        lon: 106.7022,
      );

      final result = PoiContributionOverlayHelper.applyOverlayAndMerge(
        basePois: const [],
        contributions: [inBoundsCafe, outOfBoundsCafe, inBoundsFood],
        category: 'cafe',
        bounds: const PoiBounds(
          minLat: 10.70,
          maxLat: 10.85,
          minLon: 106.60,
          maxLon: 106.80,
        ),
        limit: 10,
      );

      expect(result.length, 1);
      expect(result.first.name, 'Cà Phê Trong Vùng');
    });

    test('applySingleOverlay trả về bản ghi đã cập nhật cho getPoiById', () {
      final update = PoiContributionModel.normalized(
        id: 'upd_102',
        targetPoiKey: 'id:102',
        actionType: PoiContributionAction.update,
        name: 'Cây Xăng Petrolimex 24/7',
        category: 'gas',
        lat: 10.7790,
        lon: 106.7040,
      );

      final updated = PoiContributionOverlayHelper.applySingleOverlay(
        basePois[1],
        [update],
      );
      expect(updated.name, 'Cây Xăng Petrolimex 24/7');
      expect(updated.adminSource, 'user_local');
    });
  });

  group('PoiQuickCard extended local attributes', () {
    testWidgets('hiển thị badge Đã cập nhật cục bộ, SĐT, giờ mở cửa và ghi chú', (
      tester,
    ) async {
      final localContribution = PoiContributionModel.normalized(
        id: 'local_1',
        actionType: PoiContributionAction.create,
        name: 'Quán Phở Độc Lập',
        category: 'food',
        lat: 10.7765,
        lon: 106.7012,
        address: '45 Độc Lập, Tân Phú',
        phone: '0901234567',
        openingHours: '06:00 - 22:00',
        note: 'Gửi xe miễn phí trước quán',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: PoiQuickCard(
                poi: localContribution.toPoiModel(),
                localContribution: localContribution,
                onClose: () {},
              ),
            ),
          ),
        ),
      );

      expect(find.text('Đã cập nhật cục bộ'), findsOneWidget);
      expect(find.text('0901234567'), findsOneWidget);
      expect(find.text('06:00 - 22:00'), findsOneWidget);
      expect(find.text('Gửi xe miễn phí trước quán'), findsOneWidget);
    });
  });
}
