import 'dart:math';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:s_map/commons/blocs/blocs.dart';
import 'package:s_map/commons/cubits/cubits.dart';
import 'package:s_map/generated/locale_keys.g.dart';
import 'package:s_map/screens/main/home/widgets/map/widgets.dart';

/// Canvas hiển thị MapView và các trạng thái overlay (Loading, Error) của bản đồ
class HomeMapCanvas extends StatefulWidget {
  final MapDisplayState state;
  final NavigationState navState;
  final MapDisplayCubit displayCubit;
  final void Function(MapLibreMapController) onMapCreated;
  final VoidCallback onStyleLoaded;
  final VoidCallback onCameraIdle;
  final void Function(Point<double>, LatLng) onMapClick;
  final void Function(Point<double>, LatLng) onMapLongClick;

  const HomeMapCanvas({
    super.key,
    required this.state,
    required this.navState,
    required this.displayCubit,
    required this.onMapCreated,
    required this.onStyleLoaded,
    required this.onCameraIdle,
    required this.onMapClick,
    required this.onMapLongClick,
  });

  @override
  State<HomeMapCanvas> createState() => _HomeMapCanvasState();
}

class _HomeMapCanvasState extends State<HomeMapCanvas> {
  static const double _manualPanThresholdPx = 16.0;

  int? _activePointerId;
  Offset? _pointerDownPos;
  bool _didTriggerPanForGesture = false;

  void _resetPointer() {
    _activePointerId = null;
    _pointerDownPos = null;
    _didTriggerPanForGesture = false;
  }

  @override
  Widget build(BuildContext context) {
    final isNavigating = widget.navState.isNavigating;
    final displayCubit = widget.displayCubit;

    return Stack(
      children: [
        Listener(
          behavior: HitTestBehavior.translucent,
          onPointerDown: (event) {
            _activePointerId = event.pointer;
            _pointerDownPos = event.position;
            _didTriggerPanForGesture = false;
            if (isNavigating && !displayCubit.state.isFollowingUser) {
              // Gia hạn timer auto-recenter khi người dùng tiếp tục tương tác xem bản đồ.
              displayCubit.onNavigationUserPan();
            }
          },
          onPointerMove: (event) {
            if (_didTriggerPanForGesture ||
                event.pointer != _activePointerId ||
                _pointerDownPos == null) {
              return;
            }
            if ((event.position - _pointerDownPos!).distance >=
                _manualPanThresholdPx) {
              _didTriggerPanForGesture = true;
              if (isNavigating) {
                displayCubit.onNavigationUserPan();
              } else if (displayCubit.state.isFollowingUser ||
                  displayCubit.state.orientationMode ==
                      MapOrientationMode.headingUp) {
                displayCubit.onCameraTrackingDismissed();
              }
            }
          },
          onPointerUp: (event) {
            if (event.pointer == _activePointerId) _resetPointer();
          },
          onPointerCancel: (event) {
            if (event.pointer == _activePointerId) _resetPointer();
          },
          child: MapView(
            key: const Key('map_view_main'),
            styleString: widget.state.styleString,
            nativeCompassEnabled: false,
            // Chỉ bật native tracking khi không dẫn đường và đang follow user.
            // Khi dẫn đường, camera 3D (center + bearing + tilt) do MapCameraController
            // điều khiển hoàn toàn, nên tắt onCameraTrackingDismissed của MapLibre
            // để tránh native bắn callback giả làm tắt isFollowingUser.
            myLocationTrackingMode:
                (!isNavigating && widget.state.isFollowingUser)
                    ? MyLocationTrackingMode.tracking
                    : MyLocationTrackingMode.none,
            myLocationRenderMode: isNavigating
                ? MyLocationRenderMode.compass
                : MyLocationRenderMode.normal,
            onMapCreated: widget.onMapCreated,
            onStyleLoadedCallback: widget.onStyleLoaded,
            onCameraTrackingDismissed:
                isNavigating ? null : displayCubit.onCameraTrackingDismissed,
            onCameraMove: displayCubit.onCameraMove,
            onCameraIdle: widget.onCameraIdle,
            onMapClick: widget.onMapClick,
            onMapLongClick: widget.onMapLongClick,
          ),
        ),
        if (widget.state.status == MapDisplayStatus.loading)
          const Positioned.fill(
            child: Center(child: CircularProgressIndicator()),
          ),
        if (widget.state.status == MapDisplayStatus.error)
          MapErrorOverlay(
            errorMessage: widget.state.errorMessageKey != null
                ? tr(widget.state.errorMessageKey!)
                : tr(LocaleKeys.map_error_load),
            onRetry: displayCubit.locateMe,
          ),
      ],
    );
  }
}
