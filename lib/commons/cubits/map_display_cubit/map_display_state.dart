import 'package:equatable/equatable.dart';
import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:s_map/models/models.dart';

enum MapDisplayStatus { initial, loading, ready, error }

enum MapOrientationMode { northUp, headingUp }

enum MapCameraActionType {
  animateToPosition,
  zoomIn,
  zoomOut,
  bearingTo,
}

class MapCameraAction extends Equatable {
  final MapCameraActionType type;
  final LatLng? target;
  final double? zoom;
  final double? bearing;
  final int timestamp;

  const MapCameraAction({
    required this.type,
    this.target,
    this.zoom,
    this.bearing,
    required this.timestamp,
  });

  @override
  List<Object?> get props => [type, target, zoom, bearing, timestamp];
}

class MapDisplayState extends Equatable {
  final MapDisplayStatus status;
  final String styleString;
  final bool isNightMode;
  final String? errorMessageKey;
  final LatLng? currentPosition;
  /// True only when [currentPosition] came from the device (fresh or cached
  /// GPS). The map still keeps a default center after a GPS failure, but that
  /// fallback must never be used as the user's route origin.
  final bool hasRealLocation;
  final LatLng? center;
  final double zoom;
  final double rotation;
  final bool isFollowingUser;
  final MapOrientationMode orientationMode;
  final double? compassHeading;
  final MapCameraAction? cameraAction;
  final PoiModel? selectedPoi;
  final bool hasOfflineMapData;
  final bool isNavigationMode;

  const MapDisplayState({
    required this.status,
    this.styleString = '',
    this.isNightMode = false,
    this.errorMessageKey,
    this.currentPosition,
    this.hasRealLocation = false,
    this.center,
    this.zoom = 14.0,
    this.rotation = 0.0,
    this.isFollowingUser = false,
    this.orientationMode = MapOrientationMode.northUp,
    this.compassHeading,
    this.cameraAction,
    this.selectedPoi,
    this.hasOfflineMapData = true,
    this.isNavigationMode = false,
  });

  MapDisplayState copyWith({
    MapDisplayStatus? status,
    String? styleString,
    bool? isNightMode,
    String? errorMessageKey,
    bool clearError = false,
    LatLng? currentPosition,
    bool? hasRealLocation,
    LatLng? center,
    double? zoom,
    double? rotation,
    bool? isFollowingUser,
    MapOrientationMode? orientationMode,
    double? compassHeading,
    MapCameraAction? cameraAction,
    bool clearCameraAction = false,
    PoiModel? selectedPoi,
    bool clearSelectedPoi = false,
    bool? hasOfflineMapData,
    bool? isNavigationMode,
  }) {
    return MapDisplayState(
      status: status ?? this.status,
      styleString: styleString ?? this.styleString,
      isNightMode: isNightMode ?? this.isNightMode,
      errorMessageKey:
          clearError ? null : (errorMessageKey ?? this.errorMessageKey),
      currentPosition: currentPosition ?? this.currentPosition,
      hasRealLocation: hasRealLocation ?? this.hasRealLocation,
      center: center ?? this.center,
      zoom: zoom ?? this.zoom,
      rotation: rotation ?? this.rotation,
      isFollowingUser: isFollowingUser ?? this.isFollowingUser,
      orientationMode: orientationMode ?? this.orientationMode,
      compassHeading: compassHeading ?? this.compassHeading,
      cameraAction:
          clearCameraAction ? null : (cameraAction ?? this.cameraAction),
      selectedPoi:
          clearSelectedPoi ? null : (selectedPoi ?? this.selectedPoi),
      hasOfflineMapData: hasOfflineMapData ?? this.hasOfflineMapData,
      isNavigationMode: isNavigationMode ?? this.isNavigationMode,
    );
  }

  @override
  List<Object?> get props => [
        status,
        styleString,
        isNightMode,
        errorMessageKey,
        currentPosition,
        hasRealLocation,
        center,
        zoom,
        rotation,
        isFollowingUser,
        orientationMode,
        compassHeading,
        cameraAction,
        selectedPoi,
        hasOfflineMapData,
        isNavigationMode,
      ];
}

