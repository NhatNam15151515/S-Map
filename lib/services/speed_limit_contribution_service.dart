import 'dart:math' as math;
import 'package:hive_flutter/hive_flutter.dart';
import 'package:s_map/interfaces/interfaces.dart';
import 'package:s_map/models/models.dart';

/// Local-First Hive storage cho giới hạn tốc độ do người dùng tự điền hoặc AI offline.
///
/// Hoạt động 100% offline, ghi nhớ theo tọa độ `(lat, lon)` và chiều đi `headingDeg`
/// để không bao giờ áp nhầm tốc độ chiều đi sang chiều ngược lại.
class SpeedLimitContributionServiceImpl implements ISpeedLimitContributionService {
  static const String boxName = 'speed_limit_contributions_box';
  static const double _earthRadiusMeters = 6371000.0;
  static const double _dedupRadiusMeters = 25.0;
  static const double _defaultMaxHeadingDiffDegrees = 45.0;

  static final SpeedLimitContributionServiceImpl instance =
      SpeedLimitContributionServiceImpl();

  final Box<dynamic>? _injectedBox;
  Box<dynamic>? _box;

  SpeedLimitContributionServiceImpl({Box<dynamic>? box}) : _injectedBox = box;

  Future<Box<dynamic>> _getBox() async {
    final injected = _injectedBox;
    if (injected != null && injected.isOpen) return injected;
    if (_box != null && _box!.isOpen) return _box!;
    if (Hive.isBoxOpen(boxName)) {
      _box = Hive.box<dynamic>(boxName);
      return _box!;
    }
    _box = await Hive.openBox<dynamic>(boxName);
    return _box!;
  }

  @override
  Future<void> init() async {
    await _getBox();
  }

  @override
  Future<void> saveContribution(SpeedLimitContributionModel contribution) async {
    final box = await _getBox();

    // Nếu đã có bản ghi cùng nguồn ở ngay cùng vị trí (<= 25m) và cùng chiều (<= 45°),
    // cập nhật đè vào ID cũ để tránh sinh rác trùng lặp khi người dùng chỉnh lại tốc độ.
    String targetId = contribution.id;
    final existing = await getAllContributions();
    for (final item in existing) {
      if (item.source != contribution.source) continue;
      final dist = _haversineMeters(
        item.lat,
        item.lon,
        contribution.lat,
        contribution.lon,
      );
      if (dist > _dedupRadiusMeters) continue;
      if (item.headingDeg != null && contribution.headingDeg != null) {
        if (_angularDiffDegrees(item.headingDeg!, contribution.headingDeg!) >
            _defaultMaxHeadingDiffDegrees) {
          continue;
        }
      }
      targetId = item.id;
      break;
    }

    final recordToSave = contribution.copyWith(id: targetId, isSynced: false);
    await box.put(targetId, recordToSave.toMap());
  }

  @override
  Future<List<SpeedLimitContributionModel>> getAllContributions() async {
    final box = await _getBox();
    final results = <SpeedLimitContributionModel>[];
    for (final key in box.keys) {
      final raw = box.get(key);
      if (raw is Map) {
        final parsed = SpeedLimitContributionModel.fromMap(
          Map<String, dynamic>.from(raw),
        );
        if (parsed != null) results.add(parsed);
      }
    }
    return results;
  }

  @override
  Future<List<SpeedLimitContributionModel>> getUnsyncedContributions() async {
    final all = await getAllContributions();
    return all.where((e) => !e.isSynced).toList();
  }

  @override
  Future<void> markAsSynced(List<String> ids) async {
    if (ids.isEmpty) return;
    final box = await _getBox();
    for (final id in ids) {
      final raw = box.get(id);
      if (raw is Map) {
        final parsed = SpeedLimitContributionModel.fromMap(
          Map<String, dynamic>.from(raw),
        );
        if (parsed != null && !parsed.isSynced) {
          await box.put(id, parsed.copyWith(isSynced: true).toMap());
        }
      }
    }
  }

  @override
  Future<SpeedLimitContributionModel?> findMatchingContribution({
    required double lat,
    required double lon,
    double? headingDeg,
    double maxRadiusMeters = 45.0,
    double maxHeadingDiffDegrees = 45.0,
  }) async {
    final all = await getAllContributions();
    return selectBestMatch(
      contributions: all,
      lat: lat,
      lon: lon,
      headingDeg: headingDeg,
      maxRadiusMeters: maxRadiusMeters,
      maxHeadingDiffDegrees: maxHeadingDiffDegrees,
    );
  }

  /// Pure helper dùng chung cho cả service lẫn tra cứu 0ms trong RAM của `NavigationBloc`.
  ///
  /// Ưu tiên: `userManual` > `aiOffline`, sau đó mới nhất (`updatedAt`) và gần nhất.
  static SpeedLimitContributionModel? selectBestMatch({
    required List<SpeedLimitContributionModel> contributions,
    required double lat,
    required double lon,
    double? headingDeg,
    double maxRadiusMeters = 45.0,
    double maxHeadingDiffDegrees = 45.0,
  }) {
    if (contributions.isEmpty) return null;

    SpeedLimitContributionModel? best;
    double bestDist = double.infinity;

    for (final item in contributions) {
      final dist = _haversineMeters(lat, lon, item.lat, item.lon);
      if (dist > maxRadiusMeters) continue;

      if (headingDeg != null && item.headingDeg != null) {
        if (_angularDiffDegrees(headingDeg, item.headingDeg!) >
            maxHeadingDiffDegrees) {
          continue;
        }
      }

      if (best == null) {
        best = item;
        bestDist = dist;
        continue;
      }

      final itemPriority =
          item.source == SpeedLimitContributionSource.userManual ? 2 : 1;
      final bestPriority =
          best.source == SpeedLimitContributionSource.userManual ? 2 : 1;

      if (itemPriority > bestPriority) {
        best = item;
        bestDist = dist;
      } else if (itemPriority == bestPriority) {
        if (item.updatedAt.isAfter(best.updatedAt) ||
            (item.updatedAt == best.updatedAt && dist < bestDist)) {
          best = item;
          bestDist = dist;
        }
      }
    }

    return best;
  }

  @override
  Future<void> clearAll() async {
    final box = await _getBox();
    await box.clear();
  }

  static double _haversineMeters(
    double lat1,
    double lon1,
    double lat2,
    double lon2,
  ) {
    const degToRad = math.pi / 180.0;
    final dLat = (lat2 - lat1) * degToRad;
    final dLon = (lon2 - lon1) * degToRad;
    final a = math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(lat1 * degToRad) *
            math.cos(lat2 * degToRad) *
            math.sin(dLon / 2) *
            math.sin(dLon / 2);
    final c = 2 * math.asin(math.sqrt(a.clamp(0.0, 1.0)));
    return _earthRadiusMeters * c;
  }

  static double _angularDiffDegrees(double a, double b) {
    final normA = (a % 360.0 + 360.0) % 360.0;
    final normB = (b % 360.0 + 360.0) % 360.0;
    final diff = (normA - normB).abs();
    return diff > 180.0 ? 360.0 - diff : diff;
  }
}
