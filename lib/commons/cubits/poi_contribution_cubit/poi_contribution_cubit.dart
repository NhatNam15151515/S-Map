import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:s_map/commons/log/log.dart';
import 'package:s_map/interfaces/interfaces.dart';
import 'package:s_map/models/models.dart';
import 'poi_contribution_state.dart';

export 'poi_contribution_state.dart';

/// Cubit quản lý luồng thêm địa điểm mới & chỉnh sửa thông tin địa điểm (Issue #150).
///
/// Phụ thuộc thuần vào [IPoiContributionService] (không gọi concrete service trong UI).
class PoiContributionCubit extends Cubit<PoiContributionState> {
  final IPoiContributionService? _service;

  /// Global default resolver set in `main.dart`.
  static IPoiContributionService? defaultPoiContributionService;

  PoiContributionCubit({IPoiContributionService? service})
    : _service = service ?? defaultPoiContributionService,
      super(const PoiContributionState());

  @override
  void emit(PoiContributionState state) {
    if (isClosed) return;
    super.emit(state);
  }

  /// Nạp bản chỉnh sửa cục bộ trước đó (nếu có) theo [targetPoiKey] để điền sẵn form.
  Future<void> loadExistingForTarget(String? targetPoiKey) async {
    final service = _service;
    final key = targetPoiKey?.trim();
    if (service == null || key == null || key.isEmpty) return;

    emit(state.copyWith(status: PoiContributionStatus.loading, clearError: true));
    try {
      final existing = await service.getContributionByTargetKey(key);
      emit(
        state.copyWith(
          status: PoiContributionStatus.initial,
          existingContribution: existing,
          clearExisting: existing == null,
        ),
      );
    } catch (e) {
      DLog.warning('⚠️ [PoiContributionCubit] loadExistingForTarget error: $e');
      emit(state.copyWith(status: PoiContributionStatus.initial));
    }
  }

  /// Validate và lưu bản ghi thêm mới / cập nhật thông tin địa điểm xuống Hive cục bộ.
  Future<void> submit({
    required PoiContributionAction actionType,
    String? targetPoiKey,
    required String name,
    String? category,
    String? subCategory,
    required double lat,
    required double lon,
    String? address,
    String? street,
    String? houseNumber,
    String? phone,
    String? openingHours,
    String? note,
  }) async {
    final trimmedName = name.trim();
    if (trimmedName.isEmpty) {
      emit(
        state.copyWith(
          status: PoiContributionStatus.error,
          errorMessage: 'Vui lòng nhập tên địa điểm',
        ),
      );
      return;
    }

    if (lat < -90.0 || lat > 90.0 || lon < -180.0 || lon > 180.0) {
      emit(
        state.copyWith(
          status: PoiContributionStatus.error,
          errorMessage: 'Tọa độ địa điểm không hợp lệ',
        ),
      );
      return;
    }

    final service = _service;
    if (service == null) {
      emit(
        state.copyWith(
          status: PoiContributionStatus.error,
          errorMessage: 'Bộ nhớ lưu địa điểm cục bộ chưa sẵn sàng',
        ),
      );
      return;
    }

    emit(
      state.copyWith(
        status: PoiContributionStatus.saving,
        clearError: true,
        clearSaved: true,
      ),
    );

    try {
      final now = DateTime.now();
      final existingId = state.existingContribution?.id;
      final id = (existingId != null && existingId.isNotEmpty)
          ? existingId
          : 'poi_${now.microsecondsSinceEpoch}';

      final record = PoiContributionModel.normalized(
        id: id,
        targetPoiKey: actionType == PoiContributionAction.update
            ? targetPoiKey
            : null,
        actionType: actionType,
        name: trimmedName,
        category: category,
        subCategory: subCategory,
        lat: lat,
        lon: lon,
        address: address,
        street: street,
        houseNumber: houseNumber,
        phone: phone,
        openingHours: openingHours,
        note: note,
        isSynced: false,
        updatedAt: now,
      );

      await service.saveContribution(record);
      DLog.info(
        '📍 [PoiContributionCubit] Saved ${record.actionType.toJsonString()} POI "${record.name}" (${record.lat.toStringAsFixed(5)}, ${record.lon.toStringAsFixed(5)})',
      );
      emit(
        state.copyWith(
          status: PoiContributionStatus.success,
          savedContribution: record,
          existingContribution: record,
        ),
      );
    } catch (e, stack) {
      DLog.error('❌ [PoiContributionCubit] submit error: $e', e, stack);
      emit(
        state.copyWith(
          status: PoiContributionStatus.error,
          errorMessage: 'Không thể lưu thông tin địa điểm. Vui lòng thử lại.',
        ),
      );
    }
  }
}
