import 'package:equatable/equatable.dart';
import 'package:s_map/models/models.dart';

enum DevGpsSimulatorStatus { idle, simulating }

class DevGpsSimulatorState extends Equatable {
  final DevGpsSimulatorStatus status;
  final DevSimulatorSnapshot snapshot;
  final bool isPanelExpanded;

  const DevGpsSimulatorState({
    this.status = DevGpsSimulatorStatus.idle,
    this.snapshot = const DevSimulatorSnapshot(),
    this.isPanelExpanded = false,
  });

  bool get isIdle => status == DevGpsSimulatorStatus.idle;
  bool get isSimulating => status == DevGpsSimulatorStatus.simulating;

  DevGpsSimulatorState copyWith({
    DevGpsSimulatorStatus? status,
    DevSimulatorSnapshot? snapshot,
    bool? isPanelExpanded,
  }) {
    return DevGpsSimulatorState(
      status: status ?? this.status,
      snapshot: snapshot ?? this.snapshot,
      isPanelExpanded: isPanelExpanded ?? this.isPanelExpanded,
    );
  }

  @override
  List<Object?> get props => [status, snapshot, isPanelExpanded];
}
