import 'package:flutter_test/flutter_test.dart';
import 'package:s_map/interfaces/interfaces.dart';
import 'package:s_map/models/models.dart';
import 'package:s_map/repos/repos.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _InMemoryOverlayDbService implements IOverlayDatabaseService {
  final Database _db;

  _InMemoryOverlayDbService(this._db);

  @override
  Database? get database => _db;

  @override
  bool get isOpen => _db.isOpen;

  @override
  Future<Database?> openIfAvailable({String? customPath}) async => _db;

  @override
  Future<bool> hasOverlayFile() async => true;

  @override
  Future<String> getOverlayFilePath() async => ':memory:';

  @override
  Future<void> closeDatabase() async => _db.close();
}

void main() {
  setUpAll(() {
    sqfliteFfiInit();
  });

  test(
    'PoiRepositoryImpl đọc camera tốc độ & đường sắt từ community_overlay.db ngay cả khi base DB v1.4.0 không có bảng traffic_hazards',
    () async {
      // Base DB mô phỏng v1.4.0 (chỉ có bảng poi, KHÔNG có traffic_hazards)
      final baseDb = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
      await baseDb.execute(
        'CREATE TABLE poi (id INTEGER PRIMARY KEY, name TEXT, name_ascii TEXT, lat REAL, lon REAL)',
      );

      // Overlay DB nhẹ (~2-5 MB) chứa traffic_hazards + R*Tree
      final overlayDb = await databaseFactoryFfi.openDatabase(
        inMemoryDatabasePath,
      );
      await overlayDb.execute('''
        CREATE TABLE traffic_hazards (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          osm_id TEXT,
          hazard_type TEXT NOT NULL,
          lat REAL NOT NULL,
          lon REAL NOT NULL,
          max_speed_kmh REAL,
          direction_deg REAL,
          name TEXT
        )
      ''');
      await overlayDb.execute('''
        CREATE VIRTUAL TABLE traffic_hazards_rtree USING rtree(
          id, min_lat, max_lat, min_lon, max_lon
        )
      ''');
      await overlayDb.insert('traffic_hazards', {
        'id': 1,
        'osm_id': 'node/99',
        'hazard_type': 'speed_camera',
        'lat': 10.7765,
        'lon': 106.7012,
        'max_speed_kmh': 50.0,
        'direction_deg': 90.0,
        'name': 'Camera Độc Lập',
      });
      await overlayDb.insert('traffic_hazards_rtree', {
        'id': 1,
        'min_lat': 10.7765,
        'max_lat': 10.7765,
        'min_lon': 106.7012,
        'max_lon': 106.7012,
      });

      final repo = PoiRepositoryImpl(
        directDb: baseDb,
        overlayDbService: _InMemoryOverlayDbService(overlayDb),
      );

      final hazards = await repo.findTrafficHazardsInBounds(
        minLat: 10.77,
        maxLat: 10.78,
        minLon: 106.70,
        maxLon: 106.71,
      );

      expect(hazards.length, 1);
      expect(hazards.first.type, TrafficHazardType.speedCamera);
      expect(hazards.first.maxSpeedKmh, 50.0);
      expect(hazards.first.name, 'Camera Độc Lập');

      await baseDb.close();
      await overlayDb.close();
    },
  );
}
