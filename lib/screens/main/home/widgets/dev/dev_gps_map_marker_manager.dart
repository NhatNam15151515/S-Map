import 'dart:async';
import 'dart:math' as math;
import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:s_map/models/models.dart';

/// Dev-only MapLibre marker manager that renders a live green GPS puck
/// (halo + dot + heading indicator line) at the simulated coordinate so the
/// developer can always see where the simulated vehicle is and where it points.
///
/// Completely isolated from production `MapSymbolManager` and navigation logic.
class DevGpsMapMarkerManager {
  static const String _puckColorHex = '#00CC55';
  static const String _puckStrokeHex = '#FFFFFF';
  static const double _headingRayMeters = 24.0;
  static const double _earthRadiusMeters = 6371000.0;

  Circle? _haloCircle;
  Circle? _dotCircle;
  Line? _headingLine;
  MapLibreMapController? _attachedController;
  bool _isUpdating = false;
  DevSimulatorSnapshot? _pendingSnapshot;

  void sync(
    MapLibreMapController? controller,
    DevSimulatorSnapshot snapshot,
  ) {
    if (controller == null) return;
    if (_attachedController != null && _attachedController != controller) {
      _haloCircle = null;
      _dotCircle = null;
      _headingLine = null;
    }
    _attachedController = controller;
    _pendingSnapshot = snapshot;
    if (!_isUpdating) {
      unawaited(_drainUpdates(controller));
    }
  }

  Future<void> _drainUpdates(MapLibreMapController controller) async {
    _isUpdating = true;
    try {
      while (_pendingSnapshot != null) {
        final snap = _pendingSnapshot!;
        _pendingSnapshot = null;
        if (!snap.isEnabled) {
          await _clearInternal(controller);
        } else {
          await _renderInternal(controller, snap);
        }
      }
    } catch (_) {
      // Map style may be reloading or controller disposed; ignore safely.
      _haloCircle = null;
      _dotCircle = null;
      _headingLine = null;
    } finally {
      _isUpdating = false;
    }
  }

  Future<void> _renderInternal(
    MapLibreMapController controller,
    DevSimulatorSnapshot snap,
  ) async {
    final center = LatLng(snap.latitude, snap.longitude);
    final tip = _destinationPoint(
      snap.latitude,
      snap.longitude,
      _headingRayMeters,
      snap.headingDeg,
    );

    if (_haloCircle == null) {
      _haloCircle = await controller.addCircle(
        CircleOptions(
          geometry: center,
          circleRadius: 18.0,
          circleColor: _puckColorHex,
          circleOpacity: 0.22,
        ),
      );
    } else {
      await controller.updateCircle(
        _haloCircle!,
        CircleOptions(geometry: center),
      );
    }

    if (_headingLine == null) {
      _headingLine = await controller.addLine(
        LineOptions(
          geometry: [center, tip],
          lineColor: _puckColorHex,
          lineWidth: 3.5,
          lineOpacity: 0.9,
        ),
      );
    } else {
      await controller.updateLine(
        _headingLine!,
        LineOptions(geometry: [center, tip]),
      );
    }

    if (_dotCircle == null) {
      _dotCircle = await controller.addCircle(
        CircleOptions(
          geometry: center,
          circleRadius: 8.0,
          circleColor: _puckColorHex,
          circleStrokeColor: _puckStrokeHex,
          circleStrokeWidth: 2.5,
        ),
      );
    } else {
      await controller.updateCircle(
        _dotCircle!,
        CircleOptions(geometry: center),
      );
    }
  }

  Future<void> _clearInternal(MapLibreMapController controller) async {
    if (_dotCircle != null) {
      await controller.removeCircle(_dotCircle!);
      _dotCircle = null;
    }
    if (_haloCircle != null) {
      await controller.removeCircle(_haloCircle!);
      _haloCircle = null;
    }
    if (_headingLine != null) {
      await controller.removeLine(_headingLine!);
      _headingLine = null;
    }
  }

  void clear(MapLibreMapController? controller) {
    if (controller == null) return;
    _pendingSnapshot = null;
    unawaited(
      _clearInternal(controller).catchError((_) {
        _haloCircle = null;
        _dotCircle = null;
        _headingLine = null;
      }),
    );
  }

  static LatLng _destinationPoint(
    double lat,
    double lon,
    double distanceMeters,
    double bearingDeg,
  ) {
    final ang = distanceMeters / _earthRadiusMeters;
    final brng = bearingDeg * math.pi / 180.0;
    final lat1 = lat * math.pi / 180.0;
    final lon1 = lon * math.pi / 180.0;
    final sinLat2 = math.sin(lat1) * math.cos(ang) +
        math.cos(lat1) * math.sin(ang) * math.cos(brng);
    final lat2 = math.asin(sinLat2.clamp(-1.0, 1.0));
    final y = math.sin(brng) * math.sin(ang) * math.cos(lat1);
    final x = math.cos(ang) - math.sin(lat1) * math.sin(lat2);
    final lon2 = lon1 + math.atan2(y, x);
    return LatLng(lat2 * 180.0 / math.pi, lon2 * 180.0 / math.pi);
  }
}
