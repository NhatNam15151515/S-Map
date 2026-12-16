import 'package:s_map/commons/log/log.dart';
import 'package:s_map/interfaces/interfaces.dart';
import 'package:s_map/models/models.dart';
import 'package:s_map/services/services.dart';
import 'trip_repository.dart';

class SyncRepositoryImpl implements ISyncRepository {
  final ITripSyncService _syncService;
  final ITripRepository _tripRepository;
  final IFireStoreService _fireStoreService;
  final ISpeedLimitContributionService _speedLimitService;
  final IPoiContributionService _poiContributionService;

  SyncRepositoryImpl({
    ITripSyncService? syncService,
    ITripRepository? tripRepository,
    IFireStoreService? fireStoreService,
    ISpeedLimitContributionService? speedLimitService,
    IPoiContributionService? poiContributionService,
  })  : _syncService = syncService ?? TripSyncServiceImpl.instance,
        _tripRepository =
            tripRepository ??
            TripRepositoryImpl(tripService: TripServiceImpl.instance),
        _fireStoreService = fireStoreService ?? FireStoreService.instance,
        _speedLimitService =
            speedLimitService ?? SpeedLimitContributionServiceImpl.instance,
        _poiContributionService =
            poiContributionService ?? PoiContributionServiceImpl.instance;

  @override
  Future<List<String>> syncPendingTrips(String userId) async {
    final queuedIds = await _syncService.getQueuedTripIds();
    final Map<String, TripRecordModel> tripsById = {};

    for (final id in queuedIds) {
      final trip = await _tripRepository.getTripById(id);
      if (trip != null) {
        tripsById[trip.id] = trip;
      } else {
        // Bản ghi không còn tồn tại trong local storage, loại bỏ khỏi queue
        await _syncService.removeQueuedTrip(id);
      }
    }

    // Quét thêm các chuyến đi được lưu cục bộ lúc chưa đăng nhập (isSynced == false)
    // để đảm bảo toàn bộ dữ liệu offline được đồng bộ vào tài khoản khi đăng nhập.
    try {
      final allLocalTrips = await _tripRepository.getTrips();
      for (final trip in allLocalTrips) {
        if (!trip.isSynced && trip.id.isNotEmpty) {
          tripsById.putIfAbsent(trip.id, () => trip);
        }
      }
    } catch (e) {
      DLog.warning('⚠️ [SyncRepository] Không thể quét chuyến đi local chưa đồng bộ: $e');
    }

    final tripsToSync = tripsById.values.toList();
    if (tripsToSync.isEmpty) return [];

    try {
      // 1. Ghi toàn bộ chuyến đi và cập nhật daily stats lên Cloud Firestore
      await _fireStoreService.syncTripsBatch(userId, tripsToSync);

      // 2. Đánh dấu isSynced = true cục bộ và xóa khỏi hàng đợi offline
      final List<String> syncedIds = [];
      for (final trip in tripsToSync) {
        await _tripRepository.markTripAsSynced(trip.id);
        await _syncService.removeQueuedTrip(trip.id);
        syncedIds.add(trip.id);
      }

      DLog.info('✅ [SyncRepository] Đã đồng bộ thành công ${syncedIds.length} chuyến đi lên Firestore');
      return syncedIds;
    } catch (e) {
      DLog.error('❌ [SyncRepository] Lỗi đồng bộ chuyến đi lên Firestore: $e');
      rethrow;
    }
  }

  @override
  Future<List<String>> syncPendingSpeedLimits(String userId) async {
    final unsynced = await _speedLimitService.getUnsyncedContributions();
    if (unsynced.isEmpty) return const [];

    try {
      await _fireStoreService.syncSpeedLimitContributionsBatch(
        userId,
        unsynced,
      );
      final syncedIds = unsynced.map((e) => e.id).toList();
      await _speedLimitService.markAsSynced(syncedIds);
      DLog.info(
        '✅ [SyncRepository] Đã đồng bộ ${syncedIds.length} điểm giới hạn tốc độ lên Firestore',
      );
      return syncedIds;
    } catch (e) {
      DLog.error(
        '❌ [SyncRepository] Lỗi đồng bộ giới hạn tốc độ lên Firestore: $e',
      );
      rethrow;
    }
  }

  @override
  Future<List<String>> syncPendingPoiContributions(String userId) async {
    final unsynced = await _poiContributionService.getUnsyncedContributions();
    if (unsynced.isEmpty) return const [];

    try {
      await _fireStoreService.syncPoiContributionsBatch(userId, unsynced);
      final syncedIds = unsynced.map((e) => e.id).toList();
      await _poiContributionService.markAsSynced(syncedIds);
      DLog.info(
        '✅ [SyncRepository] Đã đồng bộ ${syncedIds.length} đóng góp địa điểm lên Firestore',
      );
      return syncedIds;
    } catch (e) {
      DLog.error(
        '❌ [SyncRepository] Lỗi đồng bộ đóng góp địa điểm lên Firestore: $e',
      );
      rethrow;
    }
  }

  @override
  Future<void> enqueueTripForSync(String tripId) => _syncService.enqueueTrip(tripId);

  @override
  Future<int> getPendingSyncCount() async {
    final tripCount = await _syncService.getQueueCount();
    int speedLimitCount = 0;
    int poiContributionCount = 0;
    try {
      final unsyncedSpeedLimits =
          await _speedLimitService.getUnsyncedContributions();
      speedLimitCount = unsyncedSpeedLimits.length;
    } catch (_) {
      speedLimitCount = 0;
    }
    try {
      final unsyncedPois =
          await _poiContributionService.getUnsyncedContributions();
      poiContributionCount = unsyncedPois.length;
    } catch (_) {
      poiContributionCount = 0;
    }
    return tripCount + speedLimitCount + poiContributionCount;
  }

  @override
  Stream<int> watchPendingSyncCount() => _syncService.watchQueueCount();
}
