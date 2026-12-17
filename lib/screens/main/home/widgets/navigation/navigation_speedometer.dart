import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:s_map/commons/blocs/blocs.dart';
import 'package:s_map/commons/styles/styles.dart';
import 'package:s_map/commons/utils/utils.dart';

/// Widget hiển thị đồng hồ đo tốc độ (HUD Speedometer Badge) trong quá trình dẫn đường.
///
/// Gồm 2 phần:
/// - **Speed limit badge** (phía trên): Biển báo tốc độ tối đa hình tròn viền đỏ,
///   ưu tiên giới hạn do người dùng tự điền (`user_manual`) > OSM `maxspeed` > AI offline.
/// - **Speedometer circle** (phía dưới): Tốc độ hiện tại (km/h).
///   Chuyển đỏ khi vượt tốc + haptic feedback.
/// - **Chạm vào đồng hồ hoặc biển báo**: Mở quick-picker 1 chạm (`30..80 km/h`)
///   để người dùng tự điền & lưu giới hạn tốc độ cục bộ (Hive).
class NavigationSpeedometer extends StatelessWidget {
  static const double circleSize = 56.0;
  static const double speedLimitBadgeSize = 36.0;
  static const List<int> quickPickSpeedLimits = [30, 40, 50, 60, 70, 80];

  const NavigationSpeedometer({super.key});

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;

    return BlocConsumer<NavigationBloc, NavigationState>(
      listenWhen: (prev, curr) =>
          !prev.isOverSpeedLimit && curr.isOverSpeedLimit,
      listener: (context, state) {
        HapticFeedback.lightImpact();
      },
      buildWhen: (prev, curr) =>
          prev.currentSpeedKmh != curr.currentSpeedKmh ||
          prev.currentSpeedLimit != curr.currentSpeedLimit ||
          prev.isUserCustomSpeedLimit != curr.isUserCustomSpeedLimit ||
          prev.distanceToNextInstruction != curr.distanceToNextInstruction ||
          prev.nextInstruction != curr.nextInstruction ||
          prev.routeHazards != curr.routeHazards ||
          prev.currentSegmentIndex != curr.currentSegmentIndex ||
          prev.displayLat != curr.displayLat ||
          prev.displayLon != curr.displayLon,
      builder: (context, state) {
        final speedStr = RouteFormatHelper.formatSpeed(state.currentSpeedKmh);
        final speedLimit = state.currentSpeedLimit;
        final isOverSpeed = state.isOverSpeedLimit;
        final isUserCustom = state.isUserCustomSpeedLimit;
        final upcomingSign =
            SpeedLimitAlertEvaluator.resolveUpcomingRoadSign(state);

        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Biển báo cảnh báo nguy hiểm phía trước (cua gấp, vòng xuyến, hầm, phà, quay đầu)
            if (upcomingSign != null) ...[
              _RoadWarningSignBadge(type: upcomingSign),
              const SizedBox(height: 6),
            ],

            // Chạm vào biển tốc độ hoặc đồng hồ để mở quick-picker 1 chạm (30..80 km/h)
            GestureDetector(
              key: const ValueKey('navigation_speedometer_tap_target'),
              behavior: HitTestBehavior.opaque,
              onTap: () => _showSpeedLimitQuickPicker(
                context,
                currentSpeedLimit: speedLimit,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Speed Limit Badge — hiện biển tốc độ hoặc biển "+" để bấm đặt tốc độ nhanh
                  if (speedLimit != null)
                    _SpeedLimitBadge(
                      speedLimit: speedLimit,
                      isUserCustom: isUserCustom,
                    )
                  else
                    const _AddSpeedLimitBadge(),
                  const SizedBox(height: 6),

                  // Speedometer Circle — tốc độ hiện tại
                  Container(
                    width: circleSize,
                    height: circleSize,
                    decoration: BoxDecoration(
                      color: isOverSpeed
                          ? AppColors.heroicRed.withAlpha(31)
                          : colorScheme.surface,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: isOverSpeed
                            ? AppColors.heroicRed
                            : colorScheme.outline.withAlpha(38),
                        width: isOverSpeed ? 2.0 : 0.8,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: isOverSpeed
                              ? AppColors.heroicRed.withAlpha(64)
                              : colorScheme.shadow.withAlpha(38),
                          blurRadius: 8,
                          offset: const Offset(0, 2),
                        ),
                      ],
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          speedStr,
                          style: (isOverSpeed
                                  ? AppColors.heroicRed
                                  : colorScheme.onSurface)
                              .textTheme
                              .boldStyle
                              .copyWith(
                                fontSize: 18,
                                letterSpacing: -0.5,
                                height: 1.0,
                              ),
                        ),
                        Text(
                          'km/h',
                          style: colorScheme.onSurfaceVariant.textTheme
                              .mediumStyle
                              .copyWith(
                            fontSize: 9,
                            height: 1.2,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  void _showSpeedLimitQuickPicker(
    BuildContext context, {
    required double? currentSpeedLimit,
  }) {
    final navigationBloc = context.read<NavigationBloc>();
    HapticFeedback.selectionClick();

    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) {
        final scheme = sheetContext.colorScheme;
        return SafeArea(
          child: Container(
            margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 18),
            decoration: BoxDecoration(
              color: scheme.surface,
              borderRadius: BorderRadius.circular(20),
              boxShadow: [
                BoxShadow(
                  color: AppColors.black.withAlpha(50),
                  blurRadius: 16,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(
                      Icons.speed_rounded,
                      size: 18,
                      color: AppColors.heroicRed,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Đặt giới hạn tốc độ đoạn này',
                        style: scheme.onSurface.textTheme.boldStyle.copyWith(
                          fontSize: 14,
                        ),
                      ),
                    ),
                    Text(
                      'Lưu cục bộ',
                      style: scheme.onSurfaceVariant.textTheme.mediumStyle
                          .copyWith(fontSize: 11),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: quickPickSpeedLimits.map((limit) {
                    final isSelected =
                        currentSpeedLimit != null &&
                        currentSpeedLimit.round() == limit;
                    return _QuickPickSpeedButton(
                      speedKmh: limit,
                      isSelected: isSelected,
                      onTap: () {
                        HapticFeedback.mediumImpact();
                        navigationBloc.add(
                          SubmitUserSpeedLimit(speedLimitKmh: limit.toDouble()),
                        );
                        Navigator.of(sheetContext).pop();
                      },
                    );
                  }).toList(),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _QuickPickSpeedButton extends StatelessWidget {
  final int speedKmh;
  final bool isSelected;
  final VoidCallback onTap;

  const _QuickPickSpeedButton({
    required this.speedKmh,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      key: ValueKey('speed_limit_pick_$speedKmh'),
      onTap: onTap,
      child: Container(
        width: 46,
        height: 46,
        decoration: BoxDecoration(
          color: isSelected ? AppColors.heroicRed : AppColors.white,
          shape: BoxShape.circle,
          border: Border.all(
            color: AppColors.heroicRed,
            width: isSelected ? 3.5 : 3.0,
          ),
          boxShadow: [
            BoxShadow(
              color: AppColors.black.withAlpha(30),
              blurRadius: 4,
              offset: const Offset(0, 1),
            ),
          ],
        ),
        child: Center(
          child: Text(
            '$speedKmh',
            style: TextStyle(
              color: isSelected ? AppColors.white : AppColors.black,
              fontSize: 14,
              fontWeight: FontWeight.w800,
              height: 1.0,
            ),
          ),
        ),
      ),
    );
  }
}

/// Biển tròn viền đỏ nhạt có dấu `+` khi đoạn đường chưa có dữ liệu tốc độ,
/// giúp người dùng nhìn thấy ngay để chạm 1 phát đặt giới hạn tốc độ cục bộ.
class _AddSpeedLimitBadge extends StatelessWidget {
  const _AddSpeedLimitBadge();

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const ValueKey('navigation_speed_limit_add_badge'),
      width: NavigationSpeedometer.speedLimitBadgeSize,
      height: NavigationSpeedometer.speedLimitBadgeSize,
      decoration: BoxDecoration(
        color: AppColors.white.withAlpha(235),
        shape: BoxShape.circle,
        border: Border.all(
          color: AppColors.heroicRed.withAlpha(170),
          width: 2.5,
        ),
        boxShadow: [
          BoxShadow(
            color: AppColors.black.withAlpha(31),
            blurRadius: 4,
            offset: const Offset(0, 1),
          ),
        ],
      ),
      child: const Center(
        child: Icon(
          Icons.add_rounded,
          size: 20,
          color: AppColors.heroicRed,
        ),
      ),
    );
  }
}

/// Biển báo tốc độ tối đa — hình tròn viền đỏ dày, nền trắng, số đen ở giữa.
/// Thiết kế giống biển báo giao thông Việt Nam (P.127).
class _SpeedLimitBadge extends StatelessWidget {
  final double speedLimit;
  final bool isUserCustom;

  const _SpeedLimitBadge({
    required this.speedLimit,
    this.isUserCustom = false,
  });

  @override
  Widget build(BuildContext context) {
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Container(
          width: NavigationSpeedometer.speedLimitBadgeSize,
          height: NavigationSpeedometer.speedLimitBadgeSize,
          decoration: BoxDecoration(
            color: AppColors.white,
            shape: BoxShape.circle,
            border: Border.all(
              color: AppColors.heroicRed,
              width: 3.0,
            ),
            boxShadow: [
              BoxShadow(
                color: AppColors.black.withAlpha(31),
                blurRadius: 4,
                offset: const Offset(0, 1),
              ),
            ],
          ),
          child: Center(
            child: Text(
              speedLimit.round().toString(),
              style: const TextStyle(
                color: AppColors.black,
                fontSize: 13,
                fontWeight: FontWeight.w800,
                height: 1.0,
              ),
            ),
          ),
        ),
        if (isUserCustom)
          Positioned(
            right: -1,
            top: -1,
            child: Container(
              width: 10,
              height: 10,
              decoration: BoxDecoration(
                color: context.colorScheme.primary,
                shape: BoxShape.circle,
                border: Border.all(color: AppColors.white, width: 1.5),
              ),
            ),
          ),
      ],
    );
  }
}

/// Biển báo cảnh báo giao thông hình tròn nền vàng viền đỏ chuẩn Việt Nam
/// (hiện khi sắp tới cua gấp, vòng xuyến, điểm quay đầu, đường hầm, bến phà).
class _RoadWarningSignBadge extends StatelessWidget {
  final SpeedLimitAlertType type;

  const _RoadWarningSignBadge({required this.type});

  IconData get _icon {
    switch (type) {
      case SpeedLimitAlertType.speedCamera:
        return Icons.videocam_rounded;
      case SpeedLimitAlertType.railwayCrossing:
        return Icons.train_rounded;
      case SpeedLimitAlertType.sharpTurnLeft:
        return Icons.turn_sharp_left_rounded;
      case SpeedLimitAlertType.sharpTurnRight:
        return Icons.turn_sharp_right_rounded;
      case SpeedLimitAlertType.roundabout:
        return Icons.roundabout_right_rounded;
      case SpeedLimitAlertType.uTurn:
        return Icons.u_turn_left_rounded;
      case SpeedLimitAlertType.tunnel:
        return Icons.highlight_rounded;
      case SpeedLimitAlertType.ferry:
        return Icons.directions_boat_rounded;
      default:
        return Icons.warning_amber_rounded;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      width: NavigationSpeedometer.speedLimitBadgeSize,
      height: NavigationSpeedometer.speedLimitBadgeSize,
      decoration: BoxDecoration(
        color: AppColors.butteredPopcorn,
        shape: BoxShape.circle,
        border: Border.all(
          color: AppColors.heroicRed,
          width: 3.0,
        ),
        boxShadow: [
          BoxShadow(
            color: AppColors.black.withAlpha(45),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Center(
        child: Icon(
          _icon,
          size: 20,
          color: AppColors.black,
        ),
      ),
    );
  }
}
