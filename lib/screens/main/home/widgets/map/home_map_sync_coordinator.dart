import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:s_map/commons/blocs/blocs.dart';
import 'package:s_map/commons/cubits/cubits.dart';
import 'package:s_map/commons/utils/map_camera_controller.dart';
import 'package:s_map/commons/utils/map_route_manager.dart';
import 'package:s_map/commons/utils/map_symbol_manager.dart';
import 'package:s_map/constants/constants.dart';
import 'package:s_map/models/models.dart';

/// Điều phối đồng bộ các trạng thái Bloc (RoutePreview, Navigation, ViewportSearch, MapDisplay)
/// với MapController, MapSymbolManager, MapRouteManager và MapCameraController
class HomeMapSyncCoordinator {
  final MapLibreMapController? Function() getMapController;
  final MapSymbolManager symbolManager;
  final MapRouteManager routeManager;
  final MapCameraController cameraController;
  final MapDisplayCubit displayCubit;
  final void Function(String) onApplyMapStyle;
  final void Function(MapCameraAction) onCameraAction;
  final Future<void> Function(PoiModel) onSetSelectedPoiMarker;
  final void Function() onClearSelectedPoiMarker;
  final void Function(String) onError;
  final Future<void> Function() onRefreshMemoryMarkers;
  final bool Function() hasActiveRouteOrNavigation;
  final bool Function() isMounted;
  final RouteResult? Function() getRenderedNavRoute;
  final void Function(RouteResult?) setRenderedNavRoute;

  int _navListenerGeneration = 0;
  int _routeMarkerSyncGeneration = 0;
  bool _didAutoFollowNavigation = false;
  int? _lastHandledCameraActionTimestamp;

  HomeMapSyncCoordinator({
    required this.getMapController,
    required this.symbolManager,
    required this.routeManager,
    required this.cameraController,
    required this.displayCubit,
    required this.onApplyMapStyle,
    required this.onCameraAction,
    required this.onSetSelectedPoiMarker,
    required this.onClearSelectedPoiMarker,
    required this.onError,
    required this.onRefreshMemoryMarkers,
    required this.hasActiveRouteOrNavigation,
    required this.isMounted,
    required this.getRenderedNavRoute,
    required this.setRenderedNavRoute,
  });

  Future<void> onMapDisplayStateChanged(
    BuildContext context,
    MapDisplayState state,
  ) async {
    final navBloc = context.read<NavigationBloc>();
    onApplyMapStyle(state.styleString);
    final action = state.cameraAction;
    if (action != null &&
        action.timestamp != _lastHandledCameraActionTimestamp) {
      _lastHandledCameraActionTimestamp = action.timestamp;
      onCameraAction(action);
    }
    if (state.selectedPoi != null) {
      await onSetSelectedPoiMarker(state.selectedPoi!);
    } else if (symbolManager.selectedPoi != null) {
      onClearSelectedPoiMarker();
    }
    if (state.status == MapDisplayStatus.error &&
        state.errorMessageKey != null) {
      onError(tr(state.errorMessageKey!));
    }
    if (state.isNavigationMode && state.isFollowingUser) {
      final navState = navBloc.state;
      if (navState.isNavigating) {
        syncNavigationCameraNow(navState, snapImmediately: true);
      }
    }
  }

  /// Đồng bộ camera 3D dẫn đường ngay lập tức tới vị trí & hướng hiện tại.
  void syncNavigationCameraNow(
    NavigationState navState, {
    bool snapImmediately = false,
  }) {
    final targetLat = navState.displayLat ?? navState.origin?.lat;
    final targetLon = navState.displayLon ?? navState.origin?.lon;
    if (targetLat == null || targetLon == null) return;
    cameraController.updateNavigationCamera(
      controller: getMapController(),
      lat: targetLat,
      lon: targetLon,
      gpsHeading: navState.currentHeading,
      compassHeading: displayCubit.state.compassHeading,
      speedKmh: navState.currentSpeedKmh,
      orientationMode: displayCubit.state.orientationMode,
      snapImmediately: snapImmediately,
    );
  }

  void onViewportSearchStateChanged(
    BuildContext context,
    ViewportSearchState state,
  ) {
    if (hasActiveRouteOrNavigation()) return;
    final mapController = getMapController();
    if (state.status == ViewportSearchStatus.success) {
      if (state.selectedCategory == CategoryConstants.all) {
        if (state.pois.length == 1) {
          symbolManager.cacheSearchResultPois(state.pois);
        } else {
          symbolManager.renderPoiList(mapController, state.pois);
        }
      }
    } else if (state.status == ViewportSearchStatus.empty) {
      if (state.selectedCategory == CategoryConstants.all) {
        symbolManager.renderPoiList(mapController, const []);
      }
    } else if (state.status == ViewportSearchStatus.error &&
        state.errorMessageKey != null) {
      onError(tr(state.errorMessageKey!));
    }
  }

  Future<void> onRoutePreviewStateChanged(RoutePreviewState state) async {
    final mapController = getMapController();
    final syncGeneration = ++_routeMarkerSyncGeneration;
    if (state.isLoading || state.isSuccess) {
      await symbolManager.hideSearchResultMarkers(mapController);
      if (!isMounted() || syncGeneration != _routeMarkerSyncGeneration) return;
    }
    if (state.isSuccess && state.currentRoute != null) {
      await routeManager.drawRoute(
        controller: mapController,
        routeResult: state.currentRoute!,
        origin: state.origin!,
        destination: state.destination!,
        destinationName: state.destinationName,
        alternativeRoutes: state.alternativeRoutes,
        selectedRouteIndex: state.selectedRouteIndex,
      );
      if (!isMounted() || syncGeneration != _routeMarkerSyncGeneration) return;
      routeManager.fitRouteBounds(
        controller: mapController,
        routeResult: state.currentRoute!,
        origin: state.origin,
        destination: state.destination,
      );
    } else if (state.isInitial || state.isError) {
      await routeManager.clearRoute(mapController);
      if (!isMounted() || syncGeneration != _routeMarkerSyncGeneration) return;
      if (!hasActiveRouteOrNavigation()) {
        await symbolManager.restoreSearchResultMarkers(mapController);
      }
      if (state.isError && state.errorMessageKey != null) {
        onError(tr(state.errorMessageKey!));
      }
    }
  }

  Future<void> onNavigationStateChanged(NavigationState navState) async {
    final mapController = getMapController();
    final gen = ++_navListenerGeneration;
    if (navState.isNavigating) {
      final isFirstNavTick = !_didAutoFollowNavigation;
      if (isFirstNavTick) {
        _didAutoFollowNavigation = true;
        cameraController.reset();
        displayCubit.startNavigationFollowing();
        syncNavigationCameraNow(navState, snapImmediately: true);
      }
      if (navState.currentRoute != null &&
          navState.currentRoute != getRenderedNavRoute() &&
          navState.origin != null &&
          navState.destination != null) {
        await symbolManager.hideSearchResultMarkers(mapController);
        if (!isMounted() || gen != _navListenerGeneration) return;
        final isSuccess = await routeManager.drawRoute(
          controller: mapController,
          routeResult: navState.currentRoute!,
          origin: navState.origin!,
          destination: navState.destination!,
          destinationName: navState.destinationName,
        );
        if (!isMounted() || gen != _navListenerGeneration) return;
        if (isSuccess) setRenderedNavRoute(navState.currentRoute);
      }
      if (!isMounted() || gen != _navListenerGeneration) return;
      final effectiveLat = navState.displayLat ?? navState.currentLat;
      final effectiveLon = navState.displayLon ?? navState.currentLon;
      if (effectiveLat != null && effectiveLon != null) {
        if (displayCubit.state.isFollowingUser && !isFirstNavTick) {
          syncNavigationCameraNow(navState);
        }
        if (navState.currentRoute != null &&
            navState.currentRoute == getRenderedNavRoute() &&
            gen == _navListenerGeneration) {
          routeManager.updateNavigationProgress(
            controller: mapController,
            rawPoints: navState.currentRoute!.points,
            currentSegmentIndex: navState.currentSegmentIndex,
            currentLat: effectiveLat,
            currentLon: effectiveLon,
            isOffRoute: navState.isOffRoute,
          );
        }
      }
    } else if (navState.status == NavigationStatus.stopped ||
        navState.status == NavigationStatus.initial) {
      if (_didAutoFollowNavigation) {
        _didAutoFollowNavigation = false;
        cameraController.reset();
        displayCubit.stopNavigationFollowing();
      }
      setRenderedNavRoute(null);
      await routeManager.clearRoute(mapController);
      if (!isMounted() || gen != _navListenerGeneration) return;
      if (!hasActiveRouteOrNavigation()) {
        await symbolManager.restoreSearchResultMarkers(mapController);
      }
    } else if (navState.status == NavigationStatus.arrived) {
      if (_didAutoFollowNavigation) {
        _didAutoFollowNavigation = false;
        cameraController.reset();
        displayCubit.stopNavigationFollowing();
      }
      await onRefreshMemoryMarkers();
    }
  }
}
