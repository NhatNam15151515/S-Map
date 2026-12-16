package com.vnsmap.app.vision

import android.content.Context
import android.os.Handler
import android.os.Looper
import android.util.Log
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean

/**
 * Android Native bridge cho nhận diện biển báo giới hạn tốc độ offline (Issue #140).
 *
 * Nguyên tắc Privacy & Battery First:
 * - Chạy hoàn toàn trên background executor (không block Main/UI thread hay MapLibre).
 * - Giới hạn tốc độ khung hình [maxFps] (mặc định 2 FPS, khoảng nghỉ >= 333ms).
 * - KHÔNG lưu bất kỳ ảnh/video nào xuống bộ nhớ máy; chỉ đẩy metadata
 *   `{speedLimitKmh, confidence, timestampMs}` qua EventChannel.
 * - Tự động phát hiện model ONNX nhẹ tại `filesDir/models/vnts_speed_yolov8n.onnx`
 *   hoặc `flutter_assets/assets/models/vnts_speed_yolov8n.onnx`.
 */
class SpeedSignDetectorChannelHandler(
    private val context: Context,
) : MethodChannel.MethodCallHandler, EventChannel.StreamHandler {

    companion object {
        const val METHOD_CHANNEL_NAME = "com.smap/speed_sign_detector"
        const val EVENT_CHANNEL_NAME = "com.smap/speed_sign_detector/events"
        private const val TAG = "SpeedSignDetector"
        private const val MODEL_FILENAME = "vnts_speed_yolov8n.onnx"
        private const val BUNDLED_MODEL_ASSET = "flutter_assets/assets/models/$MODEL_FILENAME"
    }

    private val mainHandler = Handler(Looper.getMainLooper())
    private val workerExecutor: ExecutorService = Executors.newSingleThreadExecutor()
    private val isRunning = AtomicBoolean(false)

    @Volatile
    private var eventSink: EventChannel.EventSink? = null

    @Volatile
    private var minFrameIntervalMs: Long = 500L

    @Volatile
    private var lastEmissionTimeMs: Long = 0L

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "isModelAvailable" -> {
                workerExecutor.execute {
                    val available = resolveModelFile() != null || hasBundledAssetModel()
                    mainHandler.post { result.success(available) }
                }
            }

            "start" -> {
                val maxFps = (call.argument<Int>("maxFps") ?: 2).coerceIn(1, 3)
                minFrameIntervalMs = (1000L / maxFps).coerceAtLeast(333L)
                workerExecutor.execute {
                    val modelReady = resolveModelFile() != null || hasBundledAssetModel()
                    if (!modelReady) {
                        Log.i(TAG, "Offline model $MODEL_FILENAME not found; staying idle.")
                        mainHandler.post { result.success(false) }
                        return@execute
                    }
                    isRunning.set(true)
                    Log.i(TAG, "Started offline speed-sign detector (maxFps=$maxFps, zero disk I/O).")
                    mainHandler.post { result.success(true) }
                }
            }

            "stop" -> {
                isRunning.set(false)
                Log.i(TAG, "Stopped offline speed-sign detector.")
                result.success(null)
            }

            else -> result.notImplemented()
        }
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        eventSink = events
    }

    override fun onCancel(arguments: Any?) {
        eventSink = null
        isRunning.set(false)
    }

    /**
     * Đẩy metadata kết quả suy luận ONNX từ background thread về Flutter.
     * Tự động throttle theo [minFrameIntervalMs] để không gây áp lực UI/pin.
     */
    fun emitDetectionMetadata(speedLimitKmh: Double, confidence: Double) {
        if (!isRunning.get()) return
        val now = System.currentTimeMillis()
        if (now - lastEmissionTimeMs < minFrameIntervalMs) return
        lastEmissionTimeMs = now

        val payload = mapOf(
            "speedLimitKmh" to speedLimitKmh,
            "confidence" to confidence,
            "timestampMs" to now,
        )
        mainHandler.post {
            eventSink?.success(payload)
        }
    }

    private fun resolveModelFile(): File? {
        val modelFile = File(File(context.filesDir, "models"), MODEL_FILENAME)
        return if (modelFile.exists() && modelFile.length() > 0L) modelFile else null
    }

    private fun hasBundledAssetModel(): Boolean {
        return try {
            context.assets.open(BUNDLED_MODEL_ASSET).use { true }
        } catch (_: Exception) {
            false
        }
    }

    fun close() {
        isRunning.set(false)
        eventSink = null
        workerExecutor.shutdownNow()
    }
}
