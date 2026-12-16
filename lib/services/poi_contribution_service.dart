import 'package:hive_flutter/hive_flutter.dart';
import 'package:s_map/commons/log/log.dart';
import 'package:s_map/interfaces/interfaces.dart';
import 'package:s_map/models/models.dart';

/// Dịch vụ lưu trữ đóng góp / chỉnh sửa thông tin địa điểm (POI) bằng Hive
/// (Offline-First, Issue #147).
class PoiContributionServiceImpl implements IPoiContributionService {
  static const String boxName = 'poi_contributions_box';

  final Box<dynamic>? _customBox;
  Box<dynamic>? _box;

  PoiContributionServiceImpl({Box<dynamic>? customBox})
    : _customBox = customBox;

  static final PoiContributionServiceImpl instance =
      PoiContributionServiceImpl();

  Future<Box<dynamic>> _getBox() async {
    if (_customBox != null) return _customBox;
    if (_box != null && _box!.isOpen) return _box!;

    try {
      if (!Hive.isBoxOpen(boxName)) {
        _box = await Hive.openBox<dynamic>(boxName);
      } else {
        _box = Hive.box<dynamic>(boxName);
      }
    } catch (e) {
      DLog.error('Lỗi mở Hive box $boxName: $e');
      _box = await Hive.openBox<dynamic>(boxName);
    }
    return _box!;
  }

  @override
  Future<void> init() async {
    await _getBox();
  }

  @override
  Future<void> saveContribution(PoiContributionModel contribution) async {
    try {
      final box = await _getBox();
      final normalizedAscii = contribution.nameAscii.trim().isNotEmpty
          ? contribution.nameAscii.trim()
          : PoiContributionModel.stripVietnameseDiacritics(contribution.name);

      String storageId = contribution.id.trim();
      if (storageId.isEmpty) {
        storageId = 'poi_${DateTime.now().microsecondsSinceEpoch}';
      }

      // Nếu là chỉnh sửa POI có sẵn, ghi đè bản ghi cũ có cùng targetPoiKey để tránh trùng lặp.
      if (contribution.actionType == PoiContributionAction.update &&
          contribution.targetPoiKey != null &&
          contribution.targetPoiKey!.isNotEmpty) {
        final existing = await getContributionByTargetKey(
          contribution.targetPoiKey!,
        );
        if (existing != null && existing.id.isNotEmpty) {
          storageId = existing.id;
        }
      }

      final record = contribution.copyWith(
        id: storageId,
        nameAscii: normalizedAscii,
      );
      await box.put(storageId, record.toMap());
    } catch (e) {
      DLog.error('❌ [PoiContributionService] saveContribution error: $e');
      rethrow;
    }
  }

  @override
  Future<List<PoiContributionModel>> getAllContributions() async {
    try {
      final box = await _getBox();
      final result = <PoiContributionModel>[];
      for (final raw in box.values) {
        if (raw is Map) {
          result.add(PoiContributionModel.fromMap(raw));
        }
      }
      result.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
      return result;
    } catch (e) {
      DLog.error('❌ [PoiContributionService] getAllContributions error: $e');
      return const [];
    }
  }

  @override
  Future<PoiContributionModel?> getContributionByTargetKey(
    String targetPoiKey,
  ) async {
    final trimmed = targetPoiKey.trim();
    if (trimmed.isEmpty) return null;
    final all = await getAllContributions();
    for (final item in all) {
      if (item.targetPoiKey == trimmed) {
        return item;
      }
    }
    return null;
  }

  @override
  Future<List<PoiContributionModel>> getContributionsInBounds(
    PoiBounds bounds,
  ) async {
    final all = await getAllContributions();
    return all.where((item) {
      return item.lat >= bounds.minLat &&
          item.lat <= bounds.maxLat &&
          item.lon >= bounds.minLon &&
          item.lon <= bounds.maxLon;
    }).toList();
  }

  @override
  Future<void> deleteContribution(String id) async {
    try {
      final box = await _getBox();
      await box.delete(id);
    } catch (e) {
      DLog.error('❌ [PoiContributionService] deleteContribution error: $e');
      rethrow;
    }
  }

  @override
  Future<List<PoiContributionModel>> getUnsyncedContributions() async {
    final all = await getAllContributions();
    return all.where((item) => !item.isSynced).toList();
  }

  @override
  Future<void> markAsSynced(List<String> ids) async {
    if (ids.isEmpty) return;
    try {
      final box = await _getBox();
      for (final id in ids) {
        final raw = box.get(id);
        if (raw is Map) {
          final updated = PoiContributionModel.fromMap(raw).copyWith(
            isSynced: true,
          );
          await box.put(id, updated.toMap());
        }
      }
    } catch (e) {
      DLog.error('❌ [PoiContributionService] markAsSynced error: $e');
      rethrow;
    }
  }

  @override
  Future<void> clearAll() async {
    try {
      final box = await _getBox();
      await box.clear();
    } catch (e) {
      DLog.error('❌ [PoiContributionService] clearAll error: $e');
      rethrow;
    }
  }
}
