import 'package:s_map/commons/utils/poi_category_helper.dart';
import 'package:s_map/models/models.dart';

/// Pure helper hợp nhất các địa điểm do người dùng thêm mới (`create`) và
/// chỉnh sửa cục bộ (`update`) với danh sách POI từ SQLite (Issue #151).
class PoiContributionOverlayHelper {
  PoiContributionOverlayHelper._();

  /// Áp dụng bản chỉnh sửa cục bộ đè lên [basePois] theo `targetPoiKey`,
  /// đồng thời bổ sung các địa điểm mới tạo hoặc mới đổi tên khớp [query] / [category] / [bounds].
  static List<PoiModel> applyOverlayAndMerge({
    required List<PoiModel> basePois,
    required List<PoiContributionModel> contributions,
    String? query,
    String? category,
    PoiBounds? bounds,
    int limit = 20,
  }) {
    if (contributions.isEmpty || limit <= 0) {
      return basePois.take(limit < 0 ? 0 : limit).toList();
    }

    final updatesByTargetKey = <String, PoiContributionModel>{};
    for (final item in contributions) {
      if (item.actionType == PoiContributionAction.update &&
          item.targetPoiKey != null &&
          item.targetPoiKey!.isNotEmpty) {
        updatesByTargetKey[item.targetPoiKey!] = item;
      }
    }

    // 1. Ghi đè thông tin mới lên các POI gốc từ SQLite nếu trùng targetPoiKey
    final overlaidBase = <PoiModel>[];
    final seenKeys = <String>{};
    for (final poi in basePois) {
      final key = PoiCategoryHelper.getPoiKey(poi);
      final update = updatesByTargetKey[key];
      final effective = update != null ? update.applyTo(poi) : poi;
      overlaidBase.add(effective);
      seenKeys.add(key);
    }

    // 2. Bổ sung các POI mới tạo (hoặc POI vừa sửa tên khớp query) chưa có trong basePois
    final matchedLocal = <PoiModel>[];
    for (final item in contributions) {
      final targetKey = item.targetPoiKey;
      if (targetKey != null && seenKeys.contains(targetKey)) {
        continue;
      }
      if (!_matchesBounds(item, bounds)) continue;
      if (!_matchesCategory(item, category)) continue;
      if (!_matchesQuery(item, query)) continue;

      final model = item.toPoiModel();
      final modelKey = PoiCategoryHelper.getPoiKey(model);
      if (seenKeys.add(modelKey)) {
        matchedLocal.add(model);
      }
    }

    return [...matchedLocal, ...overlaidBase].take(limit).toList();
  }

  /// Áp dụng bản chỉnh sửa cục bộ lên một [poi] đơn lẻ (dùng cho `getPoiById`).
  static PoiModel applySingleOverlay(
    PoiModel poi,
    List<PoiContributionModel> contributions,
  ) {
    if (contributions.isEmpty) return poi;
    final key = PoiCategoryHelper.getPoiKey(poi);
    for (final item in contributions) {
      if (item.actionType == PoiContributionAction.update &&
          item.targetPoiKey == key) {
        return item.applyTo(poi);
      }
    }
    return poi;
  }

  static bool _matchesBounds(PoiContributionModel item, PoiBounds? bounds) {
    if (bounds == null) return true;
    return item.lat >= bounds.minLat &&
        item.lat <= bounds.maxLat &&
        item.lon >= bounds.minLon &&
        item.lon <= bounds.maxLon;
  }

  static bool _matchesCategory(PoiContributionModel item, String? category) {
    final clean = category?.trim().toLowerCase() ?? '';
    if (clean.isEmpty || clean == 'all') return true;
    final itemCat = (item.category ?? '').toLowerCase();
    final itemSub = (item.subCategory ?? '').toLowerCase();
    return itemCat == clean ||
        itemCat.contains(clean) ||
        itemSub == clean ||
        itemSub.contains(clean);
  }

  static bool _matchesQuery(PoiContributionModel item, String? query) {
    final clean = query?.trim() ?? '';
    if (clean.isEmpty) return true;

    final queryAscii = PoiContributionModel.stripVietnameseDiacritics(clean);
    if (queryAscii.isEmpty) return true;

    final haystack = PoiContributionModel.stripVietnameseDiacritics(
      [
        item.name,
        item.nameAscii,
        item.address ?? '',
        item.street ?? '',
        item.houseNumber ?? '',
        item.category ?? '',
      ].join(' '),
    );

    if (haystack.contains(queryAscii)) return true;
    final tokens = queryAscii.split(' ').where((t) => t.isNotEmpty);
    return tokens.every(haystack.contains);
  }
}
