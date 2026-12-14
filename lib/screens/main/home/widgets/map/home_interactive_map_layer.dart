import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:s_map/commons/blocs/blocs.dart';
import 'package:s_map/commons/cubits/cubits.dart';
import 'package:s_map/commons/log/log.dart';
import 'package:s_map/commons/mixin/mixin.dart';
import 'package:s_map/commons/utils/utils.dart';
import 'package:s_map/commons/widgets/widgets.dart';
import 'package:s_map/interfaces/interfaces.dart';
import 'package:s_map/models/models.dart';
import 'package:s_map/screens/main/home/widgets/widgets.dart';
import 'package:s_map/services/services.dart';

class HomeInteractiveMapLayer extends StatefulWidget {
  final void Function(PoiModel poi, {required bool fromRenderedFeature})
      onPoiTapped;
  final ValueChanged<bool> onSearchAreaVisibilityChanged;
  final bool allowPoiInteractionWhenRouteActive;
  final bool isRouteSearchSheetOpen;
  final bool isRouteDrawingActive;
  final bool isCrosshairActive;
  final RouteDrawingBloc? routeDrawingBloc;
  final ValueChanged<LatLng>? onDrawingMapTap;
  final IVisitedPoiService? visitedPoiService;

  const HomeInteractiveMapLayer({
    super.key,
    required this.onPoiTapped,
    required this.onSearchAreaVisibilityChanged,
    this.allowPoiInteractionWhenRouteActive = false,
    this.isRouteSearchSheetOpen = false,
    this.isRouteDrawingActive = false,
    this.isCrosshairActive = true,
    this.routeDrawingBloc,
    this.onDrawingMapTap,
    this.visitedPoiService,
  });

  @override
  State<HomeInteractiveMapLayer> createState() =>
      HomeInteractiveMapLayerState();
}

class HomeInteractiveMapLayerState extends State<HomeInteractiveMapLayer>
    with AppMixin, MapLayerStyleLifecycle {
  MapLibreMapController? _mapController;
  final MapSymbolManager _symbolManager = MapSymbolManager();
  final MapCameraController _cameraController = MapCameraController();
  final MapRouteManager _routeManager = MapRouteManager();
  final MapDrawingRouteManager _drawingRouteManager = MapDrawingRouteManager();
  final MapRenderedFeatureResolver _featureResolver =
      MapRenderedFeatureResolver();
  int _memoryMarkerSyncGeneration = 0;

  @override
  MapLibreMapController? get mapController => _mapController;
  @override
  MapSymbolManager get symbolManager => _symbolManager;
  @override
  MapRouteManager get routeManager => _routeManager;
  @override
  MapDisplayCubit get displayCubit => context.read<MapDisplayCubit>();
  @override
  ViewportSearchBloc get viewportBloc => context.read<ViewportSearchBloc>();
  @override
  RoutePreviewCubit get routePreviewCubit => context.read<RoutePreviewCubit>();

  LatLng? get currentCenter =>
      _mapController?.cameraPosition?.target ?? displayCubit.state.center;

  bool get _hasActiveRouteOrNavigation {
    final previewState = routePreviewCubit.state;
    final navigationState = context.read<NavigationBloc>().state;
    return previewState.isLoading ||
        previewState.isSuccess ||
        navigationState.isNavigating;
  }

  bool get _blocksPoiInteraction =>
      !widget.isRouteDrawingActive &&
      _hasActiveRouteOrNavigation &&
      !widget.allowPoiInteractionWhenRouteActive;

  Future<void> _renderDrawingRoute() async {
    final drawingBloc = widget.routeDrawingBloc;
    if (!widget.isRouteDrawingActive || drawingBloc == null) {
      await _drawingRouteManager.clear(_mapController);
      return;
    }

    final state = drawingBloc.state;
    await _drawingRouteManager.drawCustomRoute(
      controller: _mapController,
      points: state.points,
      fullPolyline: state.fullPolyline,
    );
  }

  Future<void> clearDrawingRoute() =>
      _drawingRouteManager.clear(_mapController);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    if (displayCubit.state.isNightMode != isDark) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && displayCubit.state.isNightMode != isDark) {
          displayCubit.updateThemeMode(isDark);
        }
      });
    }
  }

  // ─── Public API ──────────────────────────────────────────────

  void searchByCategory(String category) {
    _cameraController.executeInVisibleRegion(_mapController, (bounds) {
      if (mounted) {
        viewportBloc.add(
          ViewportCategoryFilterChanged(category, bounds: bounds),
        );
      }
    });
  }

  void searchThisArea({String? query}) {
    _cameraController.executeInVisibleRegion(_mapController, (bounds) {
      if (mounted) {
        viewportBloc.add(SearchThisAreaPressed(bounds, query: query));
      }
    });
  }

  void handleCameraAction(MapCameraAction action) =>
      _cameraController.applyCameraAction(_mapController, action);

  @override
  Future<void> setSelectedPoiMarker(PoiModel poi) async {
    await _featureResolver.keepSelectedPoiFeatureHidden(_mapController, poi);
    await _symbolManager.setSelectedPoiMarker(_mapController, poi);
  }

  void clearSelectedPoiMarker({bool restoreSearchResults = true}) {
    unawaited(_featureResolver.clearSelectedPoiFeature(_mapController));
    _symbolManager.clearSelectedPoiMarker(
      _mapController,
      restoreSearchResults: restoreSearchResults,
    );
  }

  Future<void> hideSearchResultMarkers() =>
      _symbolManager.hideSearchResultMarkers(_mapController);

  Future<void> clearSearchResults() =>
      _symbolManager.clearSearchResults(_mapController);

  void cacheSearchResultPois(List<PoiModel> pois) =>
      _symbolManager.cacheSearchResultPois(pois);

  void clearAll() => _symbolManager.clearAll(_mapController);

  @override
  Future<void> refreshMemoryMarkers() async {
    final generation = ++_memoryMarkerSyncGeneration;
    final favorites = context.read<FavoritesCubit>().state.favorites;
    final visitedService =
        widget.visitedPoiService ?? VisitedPoiServiceImpl.instance;
    List<PoiModel> visited = const [];
    try {
      visited = await visitedService.getVisitedPois();
    } catch (e, stack) {
      DLog.warning('⚠️ Không thể tải POI đã đến để render marker: $e', stack);
    }
    if (!mounted || generation != _memoryMarkerSyncGeneration) return;

    await _symbolManager.renderMemoryPoisFromSources(
      _mapController,
      favorites: favorites,
      visited: visited,
    );
  }

  void showSearchResults(List<PoiModel> pois, {bool fitBounds = true}) =>
      _symbolManager.showSearchResults(
        _mapController,
        pois,
        fitBounds: fitBounds,
      );

  // ─── Map Callbacks ───────────────────────────────────────────

  void _onSymbolTapped(Symbol symbol) {
    if (!mounted || context.read<NavigationBloc>().state.isNavigating) {
      return;
    }
    final poi = _symbolManager.getPoiBySymbolId(symbol.id);
    if (poi == null) return;
    widget.onPoiTapped(poi, fromRenderedFeature: false);
  }

  void _onFeatureTapped(
    Point<double> point,
    LatLng latLng,
    String id,
    String layerId,
    Annotation? annotation,
  ) {
    if (annotation is Symbol || !mounted) return;
    if (context.read<NavigationBloc>().state.isNavigating) return;
    unawaited(_handleRenderedFeatureTap(point, latLng));
  }

  void _onCameraIdle() {
    _cameraController.handleCameraIdle(
      controller: _mapController,
      onInitialSearch: (bounds) {},
      onSearchAreaVisibilityChanged: (visible) {
        if (mounted) widget.onSearchAreaVisibilityChanged(visible);
      },
    );
  }

  Future<void> _onMapClick(Point<double> point, LatLng latLng) async {
    if (widget.isRouteDrawingActive) {
      // The inline add-destination results sheet is a modal interaction state.
      // MapLibre still reports taps from underneath its Flutter overlay, so do
      // not treat those callbacks as waypoint taps while that sheet is open.
      if (widget.isRouteSearchSheetOpen) return;

      // Khi đang bật tâm ngắm (crosshair), điểm chỉ được thêm qua nút "Thêm điểm tại tâm"
      // Tránh click nhầm hoặc gesture xuyên qua Top Bar / Bottom Card tự động sinh điểm.
      if (widget.isCrosshairActive) return;

      // Lớp dự phòng: kiểm tra vùng pixel của Top Bar / Bottom Card / Controls.
      final mediaQuery = MediaQuery.maybeOf(context);
      if (mediaQuery != null) {
        // Android trả point theo physical pixel, iOS theo logical point.
        final isAndroid = Theme.of(context).platform == TargetPlatform.android;
        final scale = isAndroid ? mediaQuery.devicePixelRatio : 1.0;
        final x = point.x / scale;
        final y = point.y / scale;

        final screenHeight = mediaQuery.size.height;
        final screenWidth = mediaQuery.size.width;
        final topThreshold = mediaQuery.padding.top + 280;
        final bottomThreshold = screenHeight - mediaQuery.padding.bottom - 180;
        final rightControlsThreshold = screenWidth - 110;

        if (y < topThreshold ||
            y > bottomThreshold ||
            x > rightControlsThreshold) {
          return;
        }
      }

      widget.onDrawingMapTap?.call(latLng);
      return;
    }
    if (_blocksPoiInteraction) return;
    final poi =
        _symbolManager.getPoiAtLocation(latLng.latitude, latLng.longitude);
    if (poi != null && mounted) {
      widget.onPoiTapped(poi, fromRenderedFeature: false);
      return;
    }
    await _handleRenderedFeatureTap(point, latLng);
  }

  Future<void> _handleRenderedFeatureTap(
    Point<double> point,
    LatLng latLng,
  ) async {
    if (_blocksPoiInteraction || !mounted) return;
    final renderedPoi = await _featureResolver.resolvePoiAtTap(
      controller: _mapController,
      point: point,
      latLng: latLng,
    );
    if (renderedPoi != null && mounted) {
      widget.onPoiTapped(renderedPoi, fromRenderedFeature: true);
    }
  }

  void _onMapLongClick(Point<double> point, LatLng latLng) {
    if (widget.isRouteDrawingActive || _hasActiveRouteOrNavigation) return;
    if (!OfflineMapRequiredDialog.ensureReady(context)) return;
    DLog.info(
        '👆 [Map] Long press detected at: (${latLng.latitude.toStringAsFixed(5)}, ${latLng.longitude.toStringAsFixed(5)})');
    hideSearchResultMarkers();
    routePreviewCubit.previewRouteToCoordinate(latLng);
  }

  void _onMapCreated(MapLibreMapController controller) {
    _mapController = controller;
    controller.onSymbolTapped.add(_onSymbolTapped);
    controller.onFeatureTapped.add(_onFeatureTapped);
    lastAppliedMapStyle = displayCubit.state.styleString;
    displayCubit.onMapCreated();
  }

  Future<void> _handleStyleLoaded() async {
    _drawingRouteManager.resetAssetLoaded();
    await onStyleLoaded();
    if (!mounted) return;
    await _renderDrawingRoute();
  }

  @override
  void dispose() {
    _mapController?.onSymbolTapped.remove(_onSymbolTapped);
    _mapController?.onFeatureTapped.remove(_onFeatureTapped);
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant HomeInteractiveMapLayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isRouteDrawingActive != widget.isRouteDrawingActive ||
        oldWidget.routeDrawingBloc?.state != widget.routeDrawingBloc?.state) {
      unawaited(_renderDrawingRoute());
    }
  }

  late final HomeMapSyncCoordinator _syncCoordinator;

  @override
  void initState() {
    super.initState();
    _syncCoordinator = HomeMapSyncCoordinator(
      getMapController: () => _mapController,
      symbolManager: _symbolManager,
      routeManager: _routeManager,
      cameraController: _cameraController,
      displayCubit: displayCubit,
      onApplyMapStyle: applyMapStyle,
      onCameraAction: handleCameraAction,
      onSetSelectedPoiMarker: setSelectedPoiMarker,
      onClearSelectedPoiMarker: clearSelectedPoiMarker,
      onError: showError,
      onRefreshMemoryMarkers: refreshMemoryMarkers,
      hasActiveRouteOrNavigation: () => _hasActiveRouteOrNavigation,
      isMounted: () => mounted,
      getRenderedNavRoute: () => renderedNavRoute,
      setRenderedNavRoute: (route) => renderedNavRoute = route,
    );
  }

  // ─── Build ───────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    Widget content = MapLayerBlocListeners(
      onMapDisplayChanged: _syncCoordinator.onMapDisplayStateChanged,
      onViewportSearchChanged: _syncCoordinator.onViewportSearchStateChanged,
      onRoutePreviewChanged: _syncCoordinator.onRoutePreviewStateChanged,
      onNavigationChanged: _syncCoordinator.onNavigationStateChanged,
      onFavoritesChanged: () => unawaited(refreshMemoryMarkers()),
      child: BlocBuilder<MapDisplayCubit, MapDisplayState>(
        buildWhen: (prev, curr) =>
            prev.status != curr.status ||
            (prev.styleString != curr.styleString && _mapController == null),
        builder: (context, state) {
          return BlocBuilder<NavigationBloc, NavigationState>(
            buildWhen: (prev, curr) => prev.isNavigating != curr.isNavigating,
            builder: (context, navState) => HomeMapCanvas(
              state: state,
              navState: navState,
              displayCubit: displayCubit,
              onMapCreated: _onMapCreated,
              onStyleLoaded: _handleStyleLoaded,
              onCameraIdle: _onCameraIdle,
              onMapClick: _onMapClick,
              onMapLongClick: _onMapLongClick,
            ),
          );
        },
      ),
    );

    final drawingBloc = widget.routeDrawingBloc;
    if (drawingBloc != null) {
      content = BlocListener<RouteDrawingBloc, RouteDrawingState>(
        bloc: drawingBloc,
        listenWhen: (previous, current) =>
            previous.points != current.points ||
            previous.fullPolyline != current.fullPolyline ||
            previous.status != current.status,
        listener: (context, state) => unawaited(_renderDrawingRoute()),
        child: content,
      );
    }

    return content;
  }
}
