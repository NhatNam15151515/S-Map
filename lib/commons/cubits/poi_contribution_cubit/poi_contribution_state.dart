import 'package:equatable/equatable.dart';
import 'package:s_map/models/models.dart';

enum PoiContributionStatus { initial, loading, saving, success, error }

class PoiContributionState extends Equatable {
  final PoiContributionStatus status;
  final PoiContributionModel? existingContribution;
  final PoiContributionModel? savedContribution;
  final String? errorMessage;

  const PoiContributionState({
    this.status = PoiContributionStatus.initial,
    this.existingContribution,
    this.savedContribution,
    this.errorMessage,
  });

  bool get isInitial => status == PoiContributionStatus.initial;
  bool get isLoading => status == PoiContributionStatus.loading;
  bool get isSaving => status == PoiContributionStatus.saving;
  bool get isSuccess => status == PoiContributionStatus.success;
  bool get isError => status == PoiContributionStatus.error;

  PoiContributionState copyWith({
    PoiContributionStatus? status,
    PoiContributionModel? existingContribution,
    bool clearExisting = false,
    PoiContributionModel? savedContribution,
    bool clearSaved = false,
    String? errorMessage,
    bool clearError = false,
  }) {
    return PoiContributionState(
      status: status ?? this.status,
      existingContribution: clearExisting
          ? null
          : (existingContribution ?? this.existingContribution),
      savedContribution: clearSaved
          ? null
          : (savedContribution ?? this.savedContribution),
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }

  @override
  List<Object?> get props => [
        status,
        existingContribution,
        savedContribution,
        errorMessage,
      ];
}
