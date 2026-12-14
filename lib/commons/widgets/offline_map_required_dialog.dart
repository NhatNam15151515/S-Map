import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:s_map/commons/cubits/cubits.dart';
import 'package:s_map/routers/app_routes.dart';

/// Helper UI dialog shown when the user tries to search or request directions
/// before downloading any offline map region.
class OfflineMapRequiredDialog {
  OfflineMapRequiredDialog._();

  /// Returns `true` if offline map data is ready; otherwise displays a prompt
  /// with a direct shortcut to [AppRoutes.offlineRegions] and returns `false`.
  static bool ensureReady(BuildContext context) {
    final displayCubit = context.read<MapDisplayCubit>();
    if (displayCubit.state.hasOfflineMapData) {
      return true;
    }
    show(context);
    return false;
  }

  static Future<void> show(BuildContext context) async {
    final colorScheme = Theme.of(context).colorScheme;
    final goDownload = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        icon: Icon(
          Icons.download_for_offline_rounded,
          size: 36,
          color: colorScheme.primary,
        ),
        title: const Text('Cần tải dữ liệu bản đồ'),
        content: const Text(
          'Vui lòng tải ít nhất một vùng bản đồ ngoại tuyến trước khi sử dụng tính năng tìm kiếm và chỉ đường.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Để sau'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Tải bản đồ ngay'),
          ),
        ],
      ),
    );

    if (goDownload == true && context.mounted) {
      final displayCubit = context.read<MapDisplayCubit>();
      await context.push(AppRoutes.offlineRegions);
      if (context.mounted) {
        displayCubit.refreshOfflineMapAvailability();
      }
    }
  }
}
