import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:s_map/models/models.dart';
import 'package:s_map/services/services.dart';

void main() {
  group('PoiContributionModel', () {
    test('stripVietnameseDiacritics chuẩn hóa đúng tiếng Việt có dấu & chữ đ', () {
      expect(
        PoiContributionModel.stripVietnameseDiacritics('Quán Phở Độc Lập 123'),
        'quan pho doc lap 123',
      );
      expect(
        PoiContributionModel.stripVietnameseDiacritics('Cà Phê  Sữa Đá'),
        'ca phe sua da',
      );
    });

    test('toMap / fromMap round-trip giữ nguyên toàn bộ thuộc tính', () {
      final now = DateTime(2026, 4, 15, 11, 30, 0);
      final model = PoiContributionModel.normalized(
        id: 'poi_1',
        targetPoiKey: 'osm:node/12345',
        actionType: PoiContributionAction.update,
        name: 'Quán Cà Phê Sài Gòn',
        category: 'cafe',
        subCategory: 'coffee_shop',
        lat: 10.7765,
        lon: 106.7012,
        address: '123 Lê Lợi, Quận 1',
        street: 'Lê Lợi',
        houseNumber: '123',
        phone: '0901234567',
        openingHours: '07:00 - 22:00',
        note: 'Có chỗ gửi xe máy miễn phí',
        isSynced: false,
        updatedAt: now,
      );

      final parsed = PoiContributionModel.fromMap(model.toMap());
      expect(parsed, equals(model));
      expect(parsed.nameAscii, 'quan ca phe sai gon');
    });

    test('toPoiModel và applyTo chuyển đổi sạch sang PoiModel', () {
      final created = PoiContributionModel.normalized(
        id: 'poi_new_1',
        actionType: PoiContributionAction.create,
        name: 'Tiệm Bánh Mì Cô Ba',
        category: 'food',
        lat: 10.7801,
        lon: 106.6955,
        street: 'Nguyễn Trãi',
        houseNumber: '45',
      );
      final poi = created.toPoiModel();
      expect(poi.osmId, 'local:poi_new_1');
      expect(poi.name, 'Tiệm Bánh Mì Cô Ba');
      expect(poi.nameAscii, 'tiem banh mi co ba');
      expect(poi.address, '45 Nguyễn Trãi');
      expect(poi.adminSource, 'user_local');

      const original = PoiModel(
        id: 99,
        osmId: 'osm:99',
        name: 'Tên Cũ',
        nameAscii: 'ten cu',
        category: 'shop',
        lat: 10.7800,
        lon: 106.6950,
        city: 'TP.HCM',
      );
      final updated = PoiContributionModel.normalized(
        id: 'upd_99',
        targetPoiKey: 'id:99',
        actionType: PoiContributionAction.update,
        name: 'Siêu Thị Mini Mới',
        category: 'supermarket',
        lat: 10.7802,
        lon: 106.6952,
        address: '88 Độc Lập, Tân Phú',
      );
      final merged = updated.applyTo(original);
      expect(merged.id, 99);
      expect(merged.name, 'Siêu Thị Mini Mới');
      expect(merged.nameAscii, 'sieu thi mini moi');
      expect(merged.category, 'supermarket');
      expect(merged.address, '88 Độc Lập, Tân Phú');
      expect(merged.city, 'TP.HCM');
    });
  });

  group('PoiContributionServiceImpl (Hive Local Storage)', () {
    late Directory tempDir;
    late Box<dynamic> box;
    late PoiContributionServiceImpl service;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('smap_poi_contrib_test_');
      Hive.init(tempDir.path);
      box = await Hive.openBox<dynamic>('test_poi_contributions_box');
      service = PoiContributionServiceImpl(customBox: box);
    });

    tearDown(() async {
      await box.close();
      await Hive.deleteBoxFromDisk('test_poi_contributions_box');
      if (tempDir.existsSync()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('lưu, truy vấn theo bounds, đánh dấu isSynced và xóa hoạt động offline', () async {
      final t1 = DateTime(2026, 4, 15, 9, 0);
      final t2 = DateTime(2026, 4, 15, 10, 0);

      await service.saveContribution(
        PoiContributionModel.normalized(
          id: 'c1',
          actionType: PoiContributionAction.create,
          name: 'Cà Phê Sáng',
          category: 'cafe',
          lat: 10.7765,
          lon: 106.7012,
          updatedAt: t1,
        ),
      );
      await service.saveContribution(
        PoiContributionModel.normalized(
          id: 'c2',
          actionType: PoiContributionAction.create,
          name: 'Cây Xăng Xa',
          category: 'gas',
          lat: 11.1000,
          lon: 107.2000,
          updatedAt: t2,
        ),
      );

      final all = await service.getAllContributions();
      expect(all.length, 2);
      // Sắp xếp mới nhất lên trước
      expect(all.first.id, 'c2');

      final inBounds = await service.getContributionsInBounds(
        const PoiBounds(
          minLat: 10.70,
          maxLat: 10.85,
          minLon: 106.60,
          maxLon: 106.80,
        ),
      );
      expect(inBounds.map((e) => e.id).toList(), ['c1']);

      expect((await service.getUnsyncedContributions()).length, 2);
      await service.markAsSynced(['c1']);
      final remainingUnsynced = await service.getUnsyncedContributions();
      expect(remainingUnsynced.map((e) => e.id).toList(), ['c2']);

      await service.deleteContribution('c2');
      expect((await service.getAllContributions()).length, 1);
    });

    test('upsert cùng targetPoiKey khi cập nhật POI có sẵn không tạo bản ghi trùng', () async {
      await service.saveContribution(
        PoiContributionModel.normalized(
          id: 'u1',
          targetPoiKey: 'id:501',
          actionType: PoiContributionAction.update,
          name: 'Tên Sửa Lần 1',
          lat: 10.7765,
          lon: 106.7012,
          updatedAt: DateTime(2026, 4, 15, 9, 0),
        ),
      );
      await service.saveContribution(
        PoiContributionModel.normalized(
          id: 'u2',
          targetPoiKey: 'id:501',
          actionType: PoiContributionAction.update,
          name: 'Tên Sửa Lần 2',
          phone: '0909999999',
          lat: 10.7765,
          lon: 106.7012,
          updatedAt: DateTime(2026, 4, 15, 10, 0),
        ),
      );

      final all = await service.getAllContributions();
      expect(all.length, 1);
      final found = await service.getContributionByTargetKey('id:501');
      expect(found, isNotNull);
      expect(found!.name, 'Tên Sửa Lần 2');
      expect(found.phone, '0909999999');
    });
  });
}
