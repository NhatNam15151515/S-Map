import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:s_map/commons/cubits/cubits.dart';
import 'package:s_map/commons/widgets/widgets.dart';
import 'package:s_map/interfaces/interfaces.dart';
import 'package:s_map/models/models.dart';

class _InMemoryPoiContributionService implements IPoiContributionService {
  final List<PoiContributionModel> items = [];

  @override
  Future<void> init() async {}

  @override
  Future<void> saveContribution(PoiContributionModel contribution) async {
    items.removeWhere((e) => e.id == contribution.id);
    items.add(contribution);
  }

  @override
  Future<List<PoiContributionModel>> getAllContributions() async =>
      List<PoiContributionModel>.from(items);

  @override
  Future<PoiContributionModel?> getContributionByTargetKey(
    String targetPoiKey,
  ) async {
    for (final item in items) {
      if (item.targetPoiKey == targetPoiKey) return item;
    }
    return null;
  }

  @override
  Future<List<PoiContributionModel>> getContributionsInBounds(
    PoiBounds bounds,
  ) async => items;

  @override
  Future<void> deleteContribution(String id) async {
    items.removeWhere((e) => e.id == id);
  }

  @override
  Future<List<PoiContributionModel>> getUnsyncedContributions() async =>
      items.where((e) => !e.isSynced).toList();

  @override
  Future<void> markAsSynced(List<String> ids) async {}

  @override
  Future<void> clearAll() async => items.clear();
}

void main() {
  group('PoiContributionCubit', () {
    test('báo lỗi validation nếu bỏ trống tên địa điểm', () async {
      final service = _InMemoryPoiContributionService();
      final cubit = PoiContributionCubit(service: service);

      await cubit.submit(
        actionType: PoiContributionAction.create,
        name: '   ',
        lat: 10.7765,
        lon: 106.7012,
      );

      expect(cubit.state.isError, isTrue);
      expect(cubit.state.errorMessage, isNotNull);
      expect(service.items, isEmpty);

      await cubit.close();
    });

    test('lưu thành công địa điểm mới với đầy đủ thuộc tính vào IPoiContributionService', () async {
      final service = _InMemoryPoiContributionService();
      final cubit = PoiContributionCubit(service: service);

      await cubit.submit(
        actionType: PoiContributionAction.create,
        name: 'Quán Phở Độc Lập',
        category: 'food',
        lat: 10.7765,
        lon: 106.7012,
        houseNumber: '45',
        street: 'Độc Lập',
        address: '45 Độc Lập, Tân Phú',
        phone: '0901234567',
        openingHours: '06:00 - 21:00',
        note: 'Gửi xe miễn phí',
      );

      expect(cubit.state.isSuccess, isTrue);
      expect(service.items.length, 1);
      final saved = service.items.first;
      expect(saved.name, 'Quán Phở Độc Lập');
      expect(saved.nameAscii, 'quan pho doc lap');
      expect(saved.category, 'food');
      expect(saved.phone, '0901234567');
      expect(saved.openingHours, '06:00 - 21:00');
      expect(saved.isSynced, isFalse);

      await cubit.close();
    });
  });

  group('PoiContributionSheet widget', () {
    testWidgets(
      'mở form thêm địa điểm, chọn loại, điền thông tin và lưu thành công',
      (tester) async {
        final service = _InMemoryPoiContributionService();
        PoiContributionModel? returned;

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) => ElevatedButton(
                  onPressed: () async {
                    returned = await PoiContributionSheet.show(
                      context,
                      actionType: PoiContributionAction.create,
                      lat: 10.7765,
                      lon: 106.7012,
                      initialAddress: 'Đường Độc Lập, Tân Phú',
                      service: service,
                    );
                  },
                  child: const Text('Mở form'),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Mở form'));
        await tester.pumpAndSettle();

        expect(find.text('Thêm địa điểm bị thiếu'), findsOneWidget);

        await tester.enterText(
          find.byKey(const ValueKey('poi_form_name')),
          'Cà Phê Góc Phố',
        );
        await tester.tap(find.byKey(const ValueKey('poi_form_cat_cafe')));
        await tester.pump();

        await tester.enterText(
          find.byKey(const ValueKey('poi_form_phone')),
          '0908887777',
        );

        final submitFinder = find.byKey(const ValueKey('poi_form_submit_button'));
        await tester.ensureVisible(submitFinder);
        await tester.tap(submitFinder);
        await tester.pumpAndSettle();

        expect(returned, isNotNull);
        expect(returned!.name, 'Cà Phê Góc Phố');
        expect(returned!.category, 'cafe');
        expect(returned!.phone, '0908887777');
        expect(service.items.length, 1);
      },
    );
  });
}
