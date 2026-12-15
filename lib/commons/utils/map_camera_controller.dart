import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:s_map/commons/cubits/map_display_cubit/map_display_state.dart';
import 'package:s_map/commons/utils/app_utils.dart';
import 'package:s_map/commons/utils/circular_ema_filter.dart';
import 'package:s_map/constants/constants.dart';

/// Quản lý các thao tác điều khiển camera, tính toán tâm khung nhìn và ngưỡng dịch chuyển camera.
class MapCameraController {
  LatLngBounds? lastSearchedBounds;

  /// Thực thi action camera từ MapDisplayCubit
  void applyCameraAction(
    MapLibreMapController? controller,
    MapCameraAction action,
  ) {
    if (controller == null) return;
    switch (action.type) {
      case MapCameraActionType.animateToPosition:
        if (action.target != null) {
          controller.animateCamera(
            CameraUpdate.newLatLngZoom(
              action.target!,
              action.zoom ?? MapConstants.locateMeZoom,
            ),
          );
        }
        break;
      case MapCameraActionType.zoomIn:
        controller.animateCamera(
          action.zoom != null
              ? CameraUpdate.zoomTo(action.zoom!)
              : CameraUpdate.zoomIn(),
        );
        break;
      case MapCameraActionType.zoomOut:
        controller.animateCamera(
          action.zoom != null
              ? CameraUpdate.zoomTo(action.zoom!)
              : CameraUpdate.zoomOut(),
        );
        break;
      case MapCameraActionType.bearingTo:
        if (action.bearing != null) {
          controller.moveCamera(CameraUpdate.bearingTo(action.bearing!));
        }
        break;
    }
  }

  /// Tính tâm của một khung nhìn LatLngBounds (thuần túy)
  static LatLng getCenter(LatLngBounds bounds) {
    return LatLng(
      (bounds.northeast.latitude + bounds.southwest.latitude) / 2,
      (bounds.northeast.longitude + bounds.southwest.longitude) / 2,
    );
  }

  /// Kiểm tra xem camera đã di chuyển vượt quá ngưỡng khoảng cách so với vị trí tìm kiếm trước đó hay chưa
  static bool hasMovedBeyondThreshold({
    required LatLngBounds currentBounds,
    required LatLngBounds? lastBounds,
    double thresholdKm = MapConstants.viewportSearchDistanceThresholdKm,
  }) {
    if (lastBounds == null) return false;
    final currentCenter = getCenter(currentBounds);
    final lastCenter = getCenter(lastBounds);
    final distKm = AppUtils.instance.calculateDistance(
      currentCenter.latitude,
      currentCenter.longitude,
      lastCenter.latitude,
      lastCenter.longitude,
    );
    return distKm > thresholdKm;
  }

  /// Xử lý khi camera dừng lại (Idle)
  void handleCameraIdle({
    required MapLibreMapController? controller,
    required void Function(LatLngBounds bounds) onInitialSearch,
    required void Function(bool visible) onSearchAreaVisibilityChanged,
  }) {
    if (controller == null) return;
    controller.getVisibleRegion().then((bounds) {
      if (lastSearchedBounds == null) {
        lastSearchedBounds = bounds;
        onInitialSearch(bounds);
        onSearchAreaVisibilityChanged(false);
      } else {
        final moved = hasMovedBeyondThreshold(
          currentBounds: bounds,
          lastBounds: lastSearchedBounds,
        );
        if (moved) {
          onSearchAreaVisibilityChanged(true);
        }
      }
    }).catchError((_) {});
  }

  /// Thực thi một hành động với LatLngBounds của khung nhìn hiện tại
  void executeInVisibleRegion(
    MapLibreMapController? controller,
    void Function(LatLngBounds bounds) onBounds,
  ) {
    if (controller == null) return;
    controller.getVisibleRegion().then((bounds) {
      lastSearchedBounds = bounds;
      onBounds(bounds);
    }).catchError((_) {});
  }

  /// Tính toán mức zoom camera linh hoạt theo tốc độ di chuyển
  static double calculateDynamicZoom(double? speedKmh) {
    if (speedKmh == null ||
        speedKmh <= RoutingConstants.navLowSpeedThresholdKmh) {
      return RoutingConstants.navZoomLowSpeed;
    }
    if (speedKmh <= RoutingConstants.navHighSpeedThresholdKmh) {
      return RoutingConstants.navZoomMidSpeed;
    }
    return RoutingConstants.navZoomHighSpeed;
  }

  final CircularEmaFilter _bearingFilter = CircularEmaFilter(defaultAlpha: 0.45);
  double? _lastValidBearing;
  bool _hasSnappedInitialBearing = false;

  /// Cập nhật Camera theo góc nhìn dẫn đường 3D (Heading-up + Tilt + Dynamic Zoom)
  /// hoặc 2D hướng Bắc (North-up) nhưng vẫn luôn bám tâm vị trí người dùng.
  void updateNavigationCamera({
    required MapLibreMapController? controller,
    required double lat,
    required double lon,
    required double? gpsHeading,
    double? compassHeading,
    required double? speedKmh,
    MapOrientationMode orientationMode = MapOrientationMode.headingUp,
    bool snapImmediately = false,
    double tilt = RoutingConstants.navCameraTilt,
  }) {
    if (controller == null) return;
    final zoom = calculateDynamicZoom(speedKmh);

    if (orientationMode == MapOrientationMode.northUp) {
      controller.animateCamera(
        CameraUpdate.newCameraPosition(
          CameraPosition(
            target: LatLng(lat, lon),
            zoom: zoom,
            bearing: 0.0,
            tilt: 0.0,
          ),
        ),
        duration: snapImmediately
            ? const Duration(milliseconds: 350)
            : const Duration(milliseconds: 750),
      );
      return;
    }

    final double targetBearing;
    if (gpsHeading != null && gpsHeading.isFinite) {
      targetBearing = (gpsHeading % 360.0 + 360.0) % 360.0;
      _lastValidBearing = targetBearing;
    } else if (compassHeading != null && compassHeading.isFinite) {
      targetBearing = (compassHeading % 360.0 + 360.0) % 360.0;
    } else {
      targetBearing = _lastValidBearing ?? 0.0;
    }

    final double effectiveBearing;
    if (snapImmediately || !_hasSnappedInitialBearing) {
      _bearingFilter.reset();
      effectiveBearing = _bearingFilter.filter(targetBearing, alpha: 1.0);
      _hasSnappedInitialBearing = true;
    } else {
      effectiveBearing = _bearingFilter.filter(targetBearing, alpha: 0.45);
    }

    controller.animateCamera(
      CameraUpdate.newCameraPosition(
        CameraPosition(
          target: LatLng(lat, lon),
          zoom: zoom,
          bearing: effectiveBearing,
          tilt: tilt,
        ),
      ),
      duration: snapImmediately
          ? const Duration(milliseconds: 400)
          : const Duration(milliseconds: 800),
    );
  }

  /// Reset vị trí tìm kiếm đã lưu và bộ lọc la bàn
  void reset() {
    lastSearchedBounds = null;
    _lastValidBearing = null;
    _hasSnappedInitialBearing = false;
    _bearingFilter.reset();
  }
}
