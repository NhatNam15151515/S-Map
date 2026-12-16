import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:s_map/commons/cubits/cubits.dart';
import 'package:s_map/commons/utils/utils.dart';
import 'package:s_map/commons/widgets/widgets.dart';
import 'package:s_map/models/models.dart';

/// Home coordinator: supplies live map/favorite state and owns card actions.
class HomePoiQuickCard extends StatelessWidget {
  final PoiModel poi;
  final LatLng? userLocation;
  final VoidCallback onClose;
  final VoidCallback? onDirections;
  final VoidCallback? onCustomRoute;
  final VoidCallback? onAddDestination;

  const HomePoiQuickCard({
    super.key,
    required this.poi,
    this.userLocation,
    required this.onClose,
    this.onDirections,
    this.onCustomRoute,
    this.onAddDestination,
  });

  @override
  Widget build(BuildContext context) {
    final mapPosition = userLocation == null
        ? BlocBuilder<MapDisplayCubit, MapDisplayState>(
            buildWhen: (previous, current) =>
                previous.currentPosition != current.currentPosition,
            builder: (context, state) => _buildWithLocation(
              context,
              state.currentPosition,
            ),
          )
        : _buildWithLocation(context, userLocation);
    return mapPosition;
  }

  Widget _buildWithLocation(BuildContext context, LatLng? location) {
    final poiKey = PoiCategoryHelper.getPoiKey(poi);
    return BlocProvider<PoiContributionCubit>(
      key: ValueKey('poi_contrib_provider_$poiKey'),
      create: (_) => PoiContributionCubit()..loadExistingForTarget(poiKey),
      child: BlocBuilder<PoiContributionCubit, PoiContributionState>(
        builder: (context, contribState) {
          return BlocBuilder<FavoritesCubit, FavoritesState>(
            builder: (context, favorites) {
              final cubit = context.read<FavoritesCubit>();
              final isFavorite = favorites.isFavorite(cubit.getPoiKey(poi));
              return PoiQuickCard(
                poi: poi,
                userLocation: location,
                isFavorite: isFavorite,
                localContribution: contribState.existingContribution,
                onFavoriteTap: () => cubit.toggleFavorite(poi),
                onCopyCoordinates: () => _copyCoordinates(context),
                onEditPoi: () => _openPoiContributionSheet(context),
                onClose: onClose,
                onDirections: onDirections,
                onCustomRoute: onCustomRoute,
                onAddDestination: onAddDestination,
              );
            },
          );
        },
      ),
    );
  }

  void _openPoiContributionSheet(BuildContext context) {
    final isNewDroppedPoint =
        poi.id == null && (poi.osmId == null || poi.osmId!.isEmpty);
    final actionType = isNewDroppedPoint
        ? PoiContributionAction.create
        : PoiContributionAction.update;
    final targetKey = isNewDroppedPoint ? null : PoiCategoryHelper.getPoiKey(poi);

    PoiContributionSheet.show(
      context,
      actionType: actionType,
      initialPoi: poi,
      lat: poi.lat,
      lon: poi.lon,
      targetPoiKey: targetKey,
    ).then((saved) {
      if (saved == null || !context.mounted) return;
      final updatedPoi = actionType == PoiContributionAction.update
          ? saved.applyTo(poi)
          : saved.toPoiModel();
      context.read<MapDisplayCubit>().selectPoi(updatedPoi);
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            duration: const Duration(seconds: 2),
            behavior: SnackBarBehavior.floating,
            content: Text(
              actionType == PoiContributionAction.create
                  ? 'Đã thêm địa điểm "${saved.name}" (lưu cục bộ)'
                  : 'Đã cập nhật "${saved.name}" (lưu cục bộ)',
            ),
          ),
        );
    });
  }

  void _copyCoordinates(BuildContext context) {
    final coordinates = '${poi.lat.toStringAsFixed(5)}, '
        '${poi.lon.toStringAsFixed(5)}';
    Clipboard.setData(ClipboardData(text: coordinates));
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 2),
          behavior: SnackBarBehavior.floating,
          content: Text('Đã sao chép tọa độ: $coordinates'),
        ),
      );
  }
}
