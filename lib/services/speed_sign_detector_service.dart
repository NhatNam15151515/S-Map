import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:s_map/commons/log/log.dart';
import 'package:s_map/interfaces/interfaces.dart';
import 'package:s_map/models/models.dart';

/// Cầu nối Flutter <-> Android Native (ONNX/TFLite Fallback) cho nhận diện
/// biển báo tốc độ offline (Issue #140).
///
/// - Chỉ chạy trên Android; nếu chưa có file model `.onnx` trên máy thì tự động
///   trả `isModelAvailable() == false` và không bật camera.
/// - Không lưu bất kỳ ảnh/video nào; chỉ nhận metadata `(speedLimitKmh, confidence)`.
class SpeedSignDetectorServiceImpl implements ISpeedSignDetector {
  static const String methodChannelName = 'com.smap/speed_sign_detector';
  static const String eventChannelName = 'com.smap/speed_sign_detector/events';

  final MethodChannel _methodChannel;
  final EventChannel _eventChannel;
  final StreamController<SpeedSignDetection> _controller =
      StreamController<SpeedSignDetection>.broadcast();

  StreamSubscription<dynamic>? _nativeSubscription;
  bool _isRunning = false;

  SpeedSignDetectorServiceImpl({
    MethodChannel? methodChannel,
    EventChannel? eventChannel,
  }) : _methodChannel = methodChannel ?? const MethodChannel(methodChannelName),
       _eventChannel = eventChannel ?? const EventChannel(eventChannelName);

  static final SpeedSignDetectorServiceImpl instance =
      SpeedSignDetectorServiceImpl();

  @override
  bool get isRunning => _isRunning;

  @override
  Stream<SpeedSignDetection> get detections => _controller.stream;

  @override
  Future<bool> isModelAvailable() async {
    if (!Platform.isAndroid) return false;
    try {
      final result = await _methodChannel.invokeMethod<bool>(
        'isModelAvailable',
      );
      return result ?? false;
    } on MissingPluginException {
      return false;
    } catch (e) {
      DLog.warning('⚠️ [SpeedSignDetector] isModelAvailable error: $e');
      return false;
    }
  }

  @override
  Future<void> start({int maxFps = 2}) async {
    if (_isRunning || !Platform.isAndroid) return;
    final clampedFps = maxFps.clamp(1, 3);
    try {
      final available = await isModelAvailable();
      if (!available) {
        DLog.info(
          'ℹ️ [SpeedSignDetector] Offline ONNX model chưa có trên máy -> bỏ qua bật camera.',
        );
        return;
      }

      _nativeSubscription ??= _eventChannel.receiveBroadcastStream().listen(
        (dynamic raw) {
          if (raw is Map && !_controller.isClosed) {
            final detection = SpeedSignDetection.fromMap(raw);
            if (detection.speedLimitKmh > 0 && detection.confidence > 0) {
              _controller.add(detection);
            }
          }
        },
        onError: (Object error) {
          DLog.warning('⚠️ [SpeedSignDetector] Stream error: $error');
        },
      );

      final started = await _methodChannel.invokeMethod<bool>('start', {
        'maxFps': clampedFps,
      });
      _isRunning = started ?? false;
    } on MissingPluginException {
      _isRunning = false;
    } catch (e) {
      _isRunning = false;
      DLog.warning('⚠️ [SpeedSignDetector] start error: $e');
    }
  }

  @override
  Future<void> stop() async {
    if (!_isRunning) return;
    _isRunning = false;
    try {
      await _nativeSubscription?.cancel();
      _nativeSubscription = null;
      if (Platform.isAndroid) {
        await _methodChannel.invokeMethod<void>('stop');
      }
    } on MissingPluginException {
      // Ignore in non-Android / unit test environments
    } catch (e) {
      DLog.warning('⚠️ [SpeedSignDetector] stop error: $e');
    }
  }

  @override
  Future<void> dispose() async {
    await stop();
    if (!_controller.isClosed) {
      await _controller.close();
    }
  }
}
