import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:s_map/commons/log/log.dart';
import 'package:s_map/interfaces/interfaces.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Dịch vụ đọc file `community_overlay.db` song song với `vietnam_poi.db`.
///
/// Đặt cùng thư mục `<appDocs>/regions/vietnam/community_overlay.db` để dễ cập nhật
/// nhẹ (~2–5 MB) qua OTA hoặc `adb push` mà không đụng vào gói nền 964 MB.
class OverlayDatabaseServiceImpl implements IOverlayDatabaseService {
  static const String fileName = 'community_overlay.db';

  final DatabaseFactory _databaseFactory;
  final bool _usesBundledSqlite;
  Database? _db;
  Future<Database?>? _openFuture;

  OverlayDatabaseServiceImpl({
    DatabaseFactory? customFactory,
    Database? initialDb,
  }) : _databaseFactory = customFactory ?? databaseFactoryFfi,
       _usesBundledSqlite = customFactory == null,
       _db = initialDb;

  static final OverlayDatabaseServiceImpl instance =
      OverlayDatabaseServiceImpl();

  @override
  Database? get database => _db;

  @override
  bool get isOpen => _db != null && _db!.isOpen;

  @override
  Future<String> getOverlayFilePath() async {
    final appDir = await getApplicationDocumentsDirectory();
    return p.join(appDir.path, 'regions', 'vietnam', fileName);
  }

  @override
  Future<bool> hasOverlayFile() async {
    try {
      final path = await getOverlayFilePath();
      final file = File(path);
      return await file.exists() && await file.length() > 0;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<Database?> openIfAvailable({String? customPath}) async {
    if (_db != null && _db!.isOpen) return _db;
    if (_openFuture != null) return await _openFuture;

    final future = _performOpen(customPath: customPath);
    _openFuture = future;
    try {
      return await future;
    } finally {
      if (identical(_openFuture, future)) {
        _openFuture = null;
      }
    }
  }

  Future<Database?> _performOpen({String? customPath}) async {
    try {
      final dbPath = (customPath != null && customPath.isNotEmpty)
          ? customPath
          : await getOverlayFilePath();
      final file = File(dbPath);
      if (!await file.exists() || await file.length() == 0) {
        return null;
      }

      if (_usesBundledSqlite) {
        sqfliteFfiInit();
      }
      _db = await _databaseFactory.openDatabase(
        dbPath,
        options: OpenDatabaseOptions(readOnly: true, singleInstance: true),
      );
      DLog.info('🗺️ [OverlayDB] Opened community overlay database: $dbPath');
      return _db;
    } catch (e) {
      DLog.warning('⚠️ [OverlayDB] Could not open community_overlay.db: $e');
      return null;
    }
  }

  @override
  Future<void> closeDatabase() async {
    final current = _db;
    _db = null;
    if (current != null && current.isOpen) {
      await current.close();
    }
  }
}
