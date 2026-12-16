import 'package:equatable/equatable.dart';
import 'package:geolocator/geolocator.dart';
import 'package:s_map/constants/constants.dart';
import 'package:s_map/models/models.dart';

abstract class NavigationEvent extends Equatable {
  const NavigationEvent();

  @override
  List<Object?> get props => [];
}

/// Bắt đầu chuyến đi dẫn đường với lộ trình ban đầu
class StartNavigation extends NavigationEvent {
  final RouteResult initialRoute;
  final RoutePoint origin;
  final String? originName;
  final RoutePoint destination;
  final String? destinationName;
  final String profile;

  const StartNavigation({
    required this.initialRoute,
    required this.origin,
    this.originName,
    required this.destination,
    this.destinationName,
    this.profile = RoutingConstants.defaultProfile,
  });

  @override
  List<Object?> get props => [
    initialRoute,
    origin,
    originName,
    destination,
    destinationName,
    profile,
  ];
}

/// Nhận tọa độ GPS cập nhật từ GPS Stream
class LocationUpdated extends NavigationEvent {
  final double latitude;
  final double longitude;
  final double? speed; // m/s
  final double? heading; // degrees
  final double? headingAccuracy; // degrees
  final double? accuracy; // meters
  final DateTime? timestamp;

  const LocationUpdated({
    required this.latitude,
    required this.longitude,
    this.speed,
    this.heading,
    this.headingAccuracy,
    this.accuracy,
    this.timestamp,
  });

  factory LocationUpdated.fromPosition(Position pos) {
    return LocationUpdated(
      latitude: pos.latitude,
      longitude: pos.longitude,
      speed: pos.speed >= 0 ? pos.speed : null,
      heading: pos.heading >= 0 ? pos.heading : null,
      headingAccuracy: pos.headingAccuracy >= 0 ? pos.headingAccuracy : null,
      accuracy: pos.accuracy >= 0 ? pos.accuracy : null,
      timestamp: pos.timestamp,
    );
  }

  @override
  List<Object?> get props => [
    latitude,
    longitude,
    speed,
    heading,
    headingAccuracy,
    accuracy,
    timestamp,
  ];
}

/// Yêu cầu tính lại lộ trình từ vị trí GPS hiện tại
class RerouteRequested extends NavigationEvent {
  final RoutePoint currentPosition;
  final bool isForced;

  const RerouteRequested({
    required this.currentPosition,
    this.isForced = false,
  });

  @override
  List<Object?> get props => [currentPosition, isForced];
}

/// Kết thúc chuyến đi dẫn đường và hủy luồng theo dõi GPS
class StopNavigation extends NavigationEvent {
  const StopNavigation();
}

/// Reset trạng thái Navigation về initial (sau khi đóng Trip Summary)
class ClearNavigation extends NavigationEvent {
  const ClearNavigation();
}

/// Người dùng bấm Cho phép chạy ngầm trong BatteryOptimizationDialog
class AllowBatteryOptimization extends NavigationEvent {
  const AllowBatteryOptimization();
}

/// Người dùng bấm Bỏ qua trong BatteryOptimizationDialog
class SkipBatteryOptimization extends NavigationEvent {
  const SkipBatteryOptimization();
}

/// Đóng prompt tối ưu pin
class DismissBatteryOptimizationPrompt extends NavigationEvent {
  const DismissBatteryOptimizationPrompt();
}

/// Kiểm tra xem có phiên chuyến đi dang dở cần khôi phục trong bộ nhớ không
class CheckActiveSession extends NavigationEvent {
  const CheckActiveSession();
}

/// Khôi phục chuyến đi từ snapshot đã lưu trước đó
class ResumeNavigation extends NavigationEvent {
  final ActiveTripSnapshot snapshot;

  const ResumeNavigation(this.snapshot);

  @override
  List<Object?> get props => [snapshot];
}

/// Bỏ qua phiên chuyến đi dang dở và xóa khỏi bộ nhớ lưu tạm
class DiscardActiveSession extends NavigationEvent {
  const DiscardActiveSession();
}

/// Lưu snapshot phiên điều hướng hiện tại vào bộ nhớ (kích hoạt định kỳ hoặc khi có checkpoint)
class SaveActiveSessionSnapshot extends NavigationEvent {
  const SaveActiveSessionSnapshot();
}

/// Nội bộ: cập nhật danh sách điểm cảnh báo giao thông (camera tốc độ, đường sắt)
/// đã đối chiếu vào hành lang tuyến đường hiện tại.
class RouteTrafficHazardsLoaded extends NavigationEvent {
  final List<MatchedRouteHazard> hazards;
  final int requestGeneration;

  const RouteTrafficHazardsLoaded({
    required this.hazards,
    required this.requestGeneration,
  });

  @override
  List<Object?> get props => [hazards, requestGeneration];
}

/// Người dùng tự điền giới hạn tốc độ thực tế ngay trên HUD (lưu cục bộ Hive).
class SubmitUserSpeedLimit extends NavigationEvent {
  final double speedLimitKmh;

  const SubmitUserSpeedLimit({required this.speedLimitKmh});

  @override
  List<Object?> get props => [speedLimitKmh];
}

/// Nội bộ: nạp cache danh sách giới hạn tốc độ cục bộ đã lưu trong Hive.
class LocalSpeedLimitsLoaded extends NavigationEvent {
  final List<SpeedLimitContributionModel> contributions;
  final int requestGeneration;

  const LocalSpeedLimitsLoaded({
    required this.contributions,
    required this.requestGeneration,
  });

  @override
  List<Object?> get props => [contributions, requestGeneration];
}

/// Bật/tắt chế độ AI nhận diện biển báo tốc độ offline bằng camera (Fallback).
class AiSpeedSignCameraToggled extends NavigationEvent {
  final bool enabled;

  const AiSpeedSignCameraToggled({required this.enabled});

  @override
  List<Object?> get props => [enabled];
}

/// Nội bộ: nhận 1 frame metadata biển báo tốc độ từ [ISpeedSignDetector].
class AiSpeedSignDetected extends NavigationEvent {
  final SpeedSignDetection detection;

  const AiSpeedSignDetected({required this.detection});

  @override
  List<Object?> get props => [detection];
}
