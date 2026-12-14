import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:s_map/commons/cubits/cubits.dart';
import 'package:s_map/commons/widgets/widgets.dart';
import 'package:s_map/interfaces/interfaces.dart';
import 'package:s_map/models/models.dart';

class _FakeRegionDownloadService implements IRegionDownloadService {
  List<RegionModel> downloaded;

  _FakeRegionDownloadService(this.downloaded);

  @override
  Future<List<RegionModel>> getDownloadedRegions() async => downloaded;

  @override
  Future<List<RegionModel>> getAvailableRegions() async => downloaded;

  @override
  Future<RegionModel?> checkRegionVersion(String regionId) async => null;

  @override
  Stream<double> downloadAndExtractRegion(
    RegionModel region, {
    void Function(double progress)? onProgress,
    String? customDownloadUrl,
  }) =>
      const Stream<double>.empty();

  @override
  Future<void> deleteRegion(String regionId) async {
    downloaded = downloaded.where((r) => r.id != regionId).toList();
  }

  @override
  Future<void> cancelDownload(String regionId) async {}

  @override
  Future<int> getTotalOfflineStorageUsage() async => 0;
}

void main() {
  group('Offline map availability guard', () {
    test('MapDisplayCubit sets hasOfflineMapData based on downloaded regions',
        () async {
      final regionService = _FakeRegionDownloadService([]);
      final cubit = MapDisplayCubit(regionDownloadService: regionService);

      final initialReady = await cubit.refreshOfflineMapAvailability();
      expect(initialReady, isFalse);
      expect(cubit.state.hasOfflineMapData, isFalse);

      regionService.downloaded = [
        const RegionModel(
          id: 'vietnam',
          name: 'Việt Nam',
          description: 'Bản đồ Việt Nam',
          sizeBytes: 100 * 1024 * 1024,
          bbox: [102.0, 8.0, 110.0, 24.0],
          downloadUrl: 'https://example.com/vn.zip',
          version: '1.0',
        ),
      ];

      final afterDownloadReady = await cubit.refreshOfflineMapAvailability();
      expect(afterDownloadReady, isTrue);
      expect(cubit.state.hasOfflineMapData, isTrue);

      await cubit.close();
    });

    testWidgets('OfflineMapRequiredDialog blocks and prompts when no map data',
        (tester) async {
      final regionService = _FakeRegionDownloadService([]);
      final cubit = MapDisplayCubit(regionDownloadService: regionService);
      await cubit.refreshOfflineMapAvailability();

      var allowed = true;
      await tester.pumpWidget(
        BlocProvider<MapDisplayCubit>.value(
          value: cubit,
          child: MaterialApp(
            home: Builder(
              builder: (context) => Scaffold(
                body: ElevatedButton(
                  onPressed: () {
                    allowed = OfflineMapRequiredDialog.ensureReady(context);
                  },
                  child: const Text('Search'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Search'));
      await tester.pumpAndSettle();

      expect(allowed, isFalse);
      expect(find.text('Cần tải dữ liệu bản đồ'), findsOneWidget);
      expect(find.text('Tải bản đồ ngay'), findsOneWidget);

      await tester.tap(find.text('Để sau'));
      await tester.pumpAndSettle();
      await cubit.close();
    });
  });
}
