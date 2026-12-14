import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:s_map/commons/blocs/blocs.dart';
import 'package:s_map/commons/cubits/cubits.dart';
import 'package:s_map/commons/utils/app_colors.dart';
import 'package:s_map/models/models.dart';
import 'package:s_map/screens/main/home/widgets/dev/dev_gps_map_marker_manager.dart';
import 'package:s_map/screens/main/home/widgets/map/home_interactive_map_layer.dart';

/// Dev-only floating GPS Simulator overlay.
///
/// Zero-invasion: does not touch any navigation/routing business logic.
/// Only drives [DevGpsSimulatorCubit] -> [IDevLocationSimulator] so the real
/// app consumes simulated coordinates through its standard [ILocationService].
class DevGpsSimulatorOverlay extends StatelessWidget {
  const DevGpsSimulatorOverlay({
    super.key,
    required this.displayCubit,
    this.mapLayerKey,
  });

  final MapDisplayCubit displayCubit;
  final GlobalKey<HomeInteractiveMapLayerState>? mapLayerKey;

  @override
  Widget build(BuildContext context) {
    return BlocProvider<DevGpsSimulatorCubit>(
      create: (_) => DevGpsSimulatorCubit(),
      child: _DevGpsSimulatorBody(
        displayCubit: displayCubit,
        mapLayerKey: mapLayerKey,
      ),
    );
  }
}

class _DevGpsSimulatorBody extends StatefulWidget {
  const _DevGpsSimulatorBody({
    required this.displayCubit,
    this.mapLayerKey,
  });

  final MapDisplayCubit displayCubit;
  final GlobalKey<HomeInteractiveMapLayerState>? mapLayerKey;

  @override
  State<_DevGpsSimulatorBody> createState() => _DevGpsSimulatorBodyState();
}

class _DevGpsSimulatorBodyState extends State<_DevGpsSimulatorBody> {
  final DevGpsMapMarkerManager _markerManager = DevGpsMapMarkerManager();

  MapDisplayCubit get displayCubit => widget.displayCubit;

  @override
  void dispose() {
    _markerManager.clear(widget.mapLayerKey?.currentState?.mapController);
    super.dispose();
  }

  List<List<double>>? _resolveActiveRoutePoints(BuildContext context) {
    final navRoute = context.read<NavigationBloc>().state.currentRoute;
    if (navRoute != null && navRoute.points.length >= 2) {
      return navRoute.points;
    }
    final previewRoute = context.read<RoutePreviewCubit>().state.currentRoute;
    if (previewRoute != null && previewRoute.points.length >= 2) {
      return previewRoute.points;
    }
    final drawingPoints = context.read<RouteDrawingBloc>().state.fullPolyline;
    if (drawingPoints.length >= 2) {
      return drawingPoints.map((p) => [p.lat, p.lon]).toList();
    }
    return null;
  }

  void _setStartFromMapCenter(BuildContext context) {
    final center = displayCubit.state.center;
    if (center == null) return;
    context
        .read<DevGpsSimulatorCubit>()
        .setStartPosition(center.latitude, center.longitude);
  }

  void _setStartFromRouteOrigin(BuildContext context) {
    final points = _resolveActiveRoutePoints(context);
    if (points == null || points.isEmpty) return;
    final first = points.first;
    context.read<DevGpsSimulatorCubit>().setStartPosition(first[0], first[1]);
  }

  bool _isCurrentlyNavigating(BuildContext context) {
    try {
      return context.read<NavigationBloc>().state.isNavigating;
    } catch (_) {
      return false;
    }
  }

  void _toggleAutoMove(BuildContext context, DevSimulatorSnapshot snap) {
    final cubit = context.read<DevGpsSimulatorCubit>();
    if (snap.isAutoMoving) {
      cubit.pauseAutoMove();
      return;
    }
    final routePoints = _resolveActiveRoutePoints(context);
    cubit.startAutoMove(routePoints: routePoints);
  }

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<DevGpsSimulatorCubit, DevGpsSimulatorState>(
      listenWhen: (prev, curr) =>
          prev.snapshot.isEnabled != curr.snapshot.isEnabled ||
          prev.snapshot.latitude != curr.snapshot.latitude ||
          prev.snapshot.longitude != curr.snapshot.longitude ||
          prev.snapshot.headingDeg != curr.snapshot.headingDeg,
      listener: (context, state) {
        // Vẽ/cập nhật chấm xanh lá + vạch hướng trực tiếp trên MapLibre tại tọa độ giả lập.
        _markerManager.sync(
          widget.mapLayerKey?.currentState?.mapController,
          state.snapshot,
        );
        // Khi chưa bấm "Bắt đầu đi", đồng bộ camera bản đồ theo tọa độ giả lập
        // để nhìn thấy rõ điểm giả lập đang di chuyển.
        // Khi đang dẫn đường, để 100% NavigationBloc thật điều khiển camera & mũi tên.
        if (state.snapshot.isEnabled && !_isCurrentlyNavigating(context)) {
          displayCubit.focusCurrentLocation(
            LatLng(state.snapshot.latitude, state.snapshot.longitude),
          );
        }
      },
      builder: (context, state) {
        final snap = state.snapshot;
        return state.isPanelExpanded
            ? _buildExpandedPanel(context, state, snap)
            : _buildCollapsedPill(context, snap);
      },
    );
  }

  Widget _buildCollapsedPill(
    BuildContext context,
    DevSimulatorSnapshot snap,
  ) {
    final colorScheme = Theme.of(context).colorScheme;
    final statusColor =
        snap.isEnabled ? AppColors.alienated : AppColors.sonicSilver;

    return Material(
      color: colorScheme.surface.withAlpha(240),
      elevation: 4,
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: () => context.read<DevGpsSimulatorCubit>().toggleExpanded(),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: statusColor,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 6),
              Icon(
                Icons.gps_fixed_rounded,
                size: 16,
                color: colorScheme.onSurface,
              ),
              const SizedBox(width: 4),
              Text(
                snap.isEnabled ? 'SIM ON' : 'DEV GPS',
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: colorScheme.onSurface,
                    ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildExpandedPanel(
    BuildContext context,
    DevGpsSimulatorState state,
    DevSimulatorSnapshot snap,
  ) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final cubit = context.read<DevGpsSimulatorCubit>();

    return Material(
      color: colorScheme.surface.withAlpha(155),
      elevation: 4,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: snap.isEnabled
                ? AppColors.alienated.withAlpha(150)
                : colorScheme.outlineVariant.withAlpha(140),
          ),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            // Left: compact translucent 8-direction D-pad for thumb driving
            _ManualDrivePad(
              speedKmh: snap.speedKmh.round(),
              onStep: (bearing) => cubit.stepInDirection(
                bearing,
                stepMeters: snap.speedKmh >= 15 ? (snap.speedKmh / 3.6) : 12.0,
              ),
            ),
            const SizedBox(width: 8),
            // Right: compact horizontal controls
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Row 1: Title + quick close/disable
                  Row(
                    children: [
                      Icon(
                        Icons.bug_report_rounded,
                        size: 14,
                        color: snap.isEnabled
                            ? AppColors.alienated
                            : colorScheme.primary,
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text(
                          'DEV GPS SIM • ${snap.headingDeg.round()}°',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelSmall?.copyWith(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      if (snap.isEnabled)
                        InkWell(
                          onTap: cubit.disable,
                          borderRadius: BorderRadius.circular(6),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            child: Text(
                              'Tắt',
                              style: theme.textTheme.labelSmall?.copyWith(
                                fontSize: 11,
                                color: AppColors.heroicRed,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                      InkWell(
                        onTap: cubit.toggleExpanded,
                        borderRadius: BorderRadius.circular(12),
                        child: const Padding(
                          padding: EdgeInsets.all(2),
                          child: Icon(Icons.close_rounded, size: 16),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  // Row 2: Start position & Auto-drive play/pause
                  Row(
                    children: [
                      Expanded(
                        child: _CompactActionButton(
                          icon: Icons.my_location_rounded,
                          label: 'Tâm map',
                          onTap: () => _setStartFromMapCenter(context),
                        ),
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: _CompactActionButton(
                          icon: Icons.flag_rounded,
                          label: 'Đầu tuyến',
                          onTap: () => _setStartFromRouteOrigin(context),
                        ),
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: _CompactActionButton(
                          icon: snap.isAutoMoving
                              ? Icons.pause_rounded
                              : Icons.play_arrow_rounded,
                          label: snap.isAutoMoving ? 'Dừng' : 'Chạy',
                          highlighted: snap.isAutoMoving,
                          onTap: () => _toggleAutoMove(context, snap),
                        ),
                      ),
                    ],
                  ),
                  // Row 3: Slim speed slider
                  SizedBox(
                    height: 24,
                    child: SliderTheme(
                      data: SliderTheme.of(context).copyWith(
                        trackHeight: 2.5,
                        thumbShape: const RoundSliderThumbShape(
                          enabledThumbRadius: 5,
                        ),
                        overlayShape: const RoundSliderOverlayShape(
                          overlayRadius: 10,
                        ),
                      ),
                      child: Slider(
                        value: snap.speedKmh.clamp(0.0, 60.0),
                        min: 0,
                        max: 60,
                        divisions: 12,
                        onChanged: cubit.setSpeedKmh,
                      ),
                    ),
                  ),
                  // Row 4: Fault injection chips
                  Row(
                    children: [
                      Expanded(
                        child: _FaultToggleChip(
                          label: 'Lỗi 0 km/h',
                          active: snap.simulateZeroSpeedBug,
                          onTap: cubit.toggleZeroSpeedBug,
                        ),
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: _FaultToggleChip(
                          label: 'Nhiễu 50m',
                          active: snap.isPoorAccuracy,
                          onTap: cubit.togglePoorAccuracy,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CompactActionButton extends StatelessWidget {
  const _CompactActionButton({
    required this.icon,
    required this.label,
    required this.onTap,
    this.highlighted = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final bgColor = highlighted
        ? AppColors.alienated.withAlpha(35)
        : colorScheme.primaryContainer.withAlpha(150);
    final fgColor =
        highlighted ? AppColors.tealDarkGreen : colorScheme.onPrimaryContainer;

    return Material(
      color: bgColor,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 15, color: fgColor),
              const SizedBox(width: 4),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                        color: fgColor,
                      ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ManualDrivePad extends StatelessWidget {
  const _ManualDrivePad({
    required this.speedKmh,
    required this.onStep,
  });

  final int speedKmh;
  final ValueChanged<double> onStep;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _DirBtn(icon: Icons.north_west_rounded, onTap: () => onStep(315)),
            const SizedBox(width: 3),
            _DirBtn(icon: Icons.north_rounded, onTap: () => onStep(0)),
            const SizedBox(width: 3),
            _DirBtn(icon: Icons.north_east_rounded, onTap: () => onStep(45)),
          ],
        ),
        const SizedBox(height: 3),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _DirBtn(icon: Icons.west_rounded, onTap: () => onStep(270)),
            const SizedBox(width: 3),
            SizedBox(
              width: 32,
              height: 28,
              child: Center(
                child: Text(
                  '$speedKmh',
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                      ),
                ),
              ),
            ),
            const SizedBox(width: 3),
            _DirBtn(icon: Icons.east_rounded, onTap: () => onStep(90)),
          ],
        ),
        const SizedBox(height: 3),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _DirBtn(icon: Icons.south_west_rounded, onTap: () => onStep(225)),
            const SizedBox(width: 3),
            _DirBtn(icon: Icons.south_rounded, onTap: () => onStep(180)),
            const SizedBox(width: 3),
            _DirBtn(icon: Icons.south_east_rounded, onTap: () => onStep(135)),
          ],
        ),
      ],
    );
  }
}

class _DirBtn extends StatelessWidget {
  const _DirBtn({required this.icon, required this.onTap});

  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Material(
      color: colorScheme.surfaceContainerHighest.withAlpha(170),
      borderRadius: BorderRadius.circular(7),
      child: InkWell(
        borderRadius: BorderRadius.circular(7),
        onTap: onTap,
        child: SizedBox(
          width: 32,
          height: 28,
          child: Icon(icon, size: 15, color: colorScheme.onSurface),
        ),
      ),
    );
  }
}

class _FaultToggleChip extends StatelessWidget {
  const _FaultToggleChip({
    required this.label,
    required this.active,
    required this.onTap,
  });

  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Material(
      color: active
          ? AppColors.heroicRed.withAlpha(30)
          : colorScheme.surfaceContainerHighest.withAlpha(140),
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: active
                  ? AppColors.heroicRed.withAlpha(160)
                  : colorScheme.outlineVariant,
            ),
          ),
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  fontSize: 11,
                  fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                  color: active ? AppColors.heroicRed : colorScheme.onSurface,
                ),
          ),
        ),
      ),
    );
  }
}
