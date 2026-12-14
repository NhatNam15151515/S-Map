import 'dart:async';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:s_map/interfaces/interfaces.dart';
import 'package:s_map/models/models.dart';
import 'dev_gps_simulator_state.dart';

/// Pure Cubit bridging [IDevLocationSimulator] with the Dev-only floating UI.
class DevGpsSimulatorCubit extends Cubit<DevGpsSimulatorState> {
  static IDevLocationSimulator? defaultSimulator;

  final IDevLocationSimulator _simulator;
  StreamSubscription<DevSimulatorSnapshot>? _snapshotSub;

  DevGpsSimulatorCubit({IDevLocationSimulator? simulator})
      : _simulator = simulator ??
            defaultSimulator ??
            (throw StateError(
              'DevGpsSimulatorCubit.defaultSimulator is not initialized.',
            )),
        super(
          DevGpsSimulatorState(
            status: (simulator ?? defaultSimulator)?.snapshot.isEnabled == true
                ? DevGpsSimulatorStatus.simulating
                : DevGpsSimulatorStatus.idle,
            snapshot: (simulator ?? defaultSimulator)?.snapshot ??
                const DevSimulatorSnapshot(),
          ),
        ) {
    _snapshotSub = _simulator.snapshotStream.listen(_onSnapshotChanged);
  }

  void _onSnapshotChanged(DevSimulatorSnapshot snap) {
    emit(
      state.copyWith(
        status: snap.isEnabled
            ? DevGpsSimulatorStatus.simulating
            : DevGpsSimulatorStatus.idle,
        snapshot: snap,
      ),
    );
  }

  void toggleExpanded() {
    emit(state.copyWith(isPanelExpanded: !state.isPanelExpanded));
  }

  void setStartPosition(double latitude, double longitude) {
    _simulator.setStartPosition(latitude, longitude);
  }

  void setSpeedKmh(double speedKmh) {
    _simulator.setSpeedKmh(speedKmh);
  }

  void stepInDirection(double bearingDeg, {double? stepMeters}) {
    _simulator.stepInDirection(bearingDeg, stepMeters: stepMeters);
  }

  void startAutoMove({List<List<double>>? routePoints}) {
    _simulator.startAutoMove(routePoints: routePoints);
  }

  void pauseAutoMove() {
    _simulator.pauseAutoMove();
  }

  void toggleZeroSpeedBug() {
    _simulator.toggleZeroSpeedBug();
  }

  void togglePoorAccuracy() {
    _simulator.togglePoorAccuracy();
  }

  void disable() {
    _simulator.disable();
  }

  @override
  void emit(DevGpsSimulatorState state) {
    if (!isClosed) {
      super.emit(state);
    }
  }

  @override
  Future<void> close() async {
    await _snapshotSub?.cancel();
    return super.close();
  }
}
