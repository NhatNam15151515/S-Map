package com.vnsmap.app.routing

import android.content.Context
import android.os.Handler
import android.os.Looper
import android.util.Log
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.Closeable
import java.io.File
import java.io.FileOutputStream
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors
import java.util.concurrent.RejectedExecutionException

class RoutingMethodChannelHandler(
    private val context: Context? = null,
    private val routingService: IGraphHopperService = GraphHopperService.instance,
    private val backgroundExecutor: ExecutorService = Executors.newSingleThreadExecutor(),
    private val resultPoster: (Runnable) -> Unit = { runnable ->
        try {
            if (Looper.myLooper() == Looper.getMainLooper()) {
                runnable.run()
            } else {
                Handler(Looper.getMainLooper()).post(runnable)
            }
        } catch (_: Exception) {
            runnable.run()
        }
    }
) : MethodChannel.MethodCallHandler, Closeable {

    companion object {
        private const val TAG = "RoutingMethodChannel"
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            RoutingConstants.METHOD_INIT_GRAPH_HOPPER -> handleInitGraphHopper(call, result)
            RoutingConstants.METHOD_GET_ROUTE -> handleGetRoute(call, result)
            RoutingConstants.METHOD_SNAP_TO_ROAD -> handleSnapToRoad(call, result)
            RoutingConstants.METHOD_IS_INITIALIZED -> handleIsInitialized(result)
            RoutingConstants.METHOD_DISPOSE_GRAPH_HOPPER -> handleDisposeGraphHopper(result)
            else -> result.notImplemented()
        }
    }

    private fun postSuccess(result: MethodChannel.Result, value: Any?) {
        resultPoster(Runnable { result.success(value) })
    }

    private fun postError(result: MethodChannel.Result, errorCode: String, errorMessage: String?, errorDetails: Any?) {
        resultPoster(Runnable { result.error(errorCode, errorMessage, errorDetails) })
    }

    private fun handleInitGraphHopper(call: MethodCall, result: MethodChannel.Result) {
        val graphPath = call.argument<String>(RoutingConstants.ARG_GRAPH_PATH)
        if (graphPath.isNullOrBlank()) {
            postError(
                result,
                RoutingConstants.ERR_CODE_INVALID_ARGUMENTS,
                "Missing or blank '${RoutingConstants.ARG_GRAPH_PATH}' argument",
                null
            )
            return
        }

        if (backgroundExecutor.isShutdown) {
            postError(
                result,
                RoutingConstants.ERR_CODE_ROUTING_FAILED,
                "Routing executor has been shut down",
                null
            )
            return
        }

        backgroundExecutor.execute {
            try {
                var resolvedPath = graphPath
                if (context != null && (graphPath.startsWith("assets/") || graphPath.startsWith("asset:"))) {
                    val cleanAssetPath = graphPath.removePrefix("asset:").removePrefix("/")
                    val flutterAssetPath = "flutter_assets/$cleanAssetPath"
                    val targetFile = File(context.filesDir, File(cleanAssetPath).name)

                    if (!targetFile.exists() || targetFile.length() == 0L) {
                        Log.i("RoutingChannel", "Copying graph asset from APK: $flutterAssetPath to ${targetFile.absolutePath}")
                        context.assets.open(flutterAssetPath).use { input ->
                            FileOutputStream(targetFile).use { output ->
                                input.copyTo(output)
                            }
                        }
                        Log.i("RoutingChannel", "Graph asset copied: ${targetFile.absolutePath} (${targetFile.length()} bytes)")
                    }
                    resolvedPath = targetFile.absolutePath
                }

                val success = routingService.init(resolvedPath)
                // Trả về Map chi tiết thay vì bool để Flutter có thể log lỗi native
                val resultMap = hashMapOf<String, Any?>(
                    "success" to success,
                    "resolvedPath" to resolvedPath
                )
                if (!success) {
                    resultMap["error"] = "GraphHopper init returned false for path: $resolvedPath"
                }
                postSuccess(result, resultMap)
            } catch (e: Exception) {
                Log.e("RoutingChannel", "Failed to initialize GraphHopper: ${e.message}", e)
                val resultMap = hashMapOf<String, Any?>(
                    "success" to false,
                    "resolvedPath" to graphPath,
                    "error" to "${e.javaClass.simpleName}: ${e.message}"
                )
                postSuccess(result, resultMap)
            }
        }
    }

    private fun handleGetRoute(call: MethodCall, result: MethodChannel.Result) {
        val fromLat = call.argument<Number>(RoutingConstants.ARG_FROM_LAT)?.toDouble()
        val fromLon = call.argument<Number>(RoutingConstants.ARG_FROM_LON)?.toDouble()
        val toLat = call.argument<Number>(RoutingConstants.ARG_TO_LAT)?.toDouble()
        val toLon = call.argument<Number>(RoutingConstants.ARG_TO_LON)?.toDouble()
        val vehicleProfile = call.argument<String>(RoutingConstants.ARG_VEHICLE_PROFILE)
            ?: RoutingConstants.DEFAULT_PROFILE

        Log.i(
            TAG,
            "getRoute received profile=$vehicleProfile from=($fromLat,$fromLon) to=($toLat,$toLon) " +
                "initialized=${routingService.isInitialized()}"
        )

        if (!isValidCoordinate(fromLat, fromLon) || !isValidCoordinate(toLat, toLon)) {
            postError(
                result,
                RoutingConstants.ERR_CODE_INVALID_ARGUMENTS,
                "Coordinates (fromLat, fromLon, toLat, toLon) must be finite numbers within valid GPS ranges (lat: [-90, 90], lon: [-180, 180])",
                null
            )
            return
        }

        if (backgroundExecutor.isShutdown) {
            postError(
                result,
                RoutingConstants.ERR_CODE_ROUTING_FAILED,
                "Routing executor has been shut down",
                null
            )
            return
        }

        try {
            backgroundExecutor.execute {
                try {
                    ensureDefaultGraphInitialized()
                    val routeResult = routingService.route(fromLat!!, fromLon!!, toLat!!, toLon!!, vehicleProfile)
                    if (routeResult.isSuccess) {
                        Log.i(
                            TAG,
                            "getRoute result=SUCCESS profile=$vehicleProfile distance=${routeResult.distance}m " +
                                "points=${routeResult.points.size} calculation=${routeResult.calculationTimeMs}ms"
                        )
                    } else {
                        Log.w(
                            TAG,
                            "getRoute result=FAILURE profile=$vehicleProfile error=\"${routeResult.errorMessage}\" " +
                                "calculation=${routeResult.calculationTimeMs}ms"
                        )
                    }
                    postSuccess(result, routeResult.toMap())
                } catch (e: Exception) {
                    Log.e(TAG, "getRoute threw for profile=$vehicleProfile: ${e.javaClass.simpleName}: ${e.message}", e)
                    postError(
                        result,
                        RoutingConstants.ERR_CODE_ROUTING_FAILED,
                        "Error calculating route: ${e.message}",
                        null
                    )
                }
            }
        } catch (e: RejectedExecutionException) {
            postError(
                result,
                RoutingConstants.ERR_CODE_ROUTING_FAILED,
                "Routing executor has been shut down",
                null
            )
        }
    }

    private fun handleSnapToRoad(call: MethodCall, result: MethodChannel.Result) {
        val lat = call.argument<Number>(RoutingConstants.ARG_LAT)?.toDouble()
        val lon = call.argument<Number>(RoutingConstants.ARG_LON)?.toDouble()

        if (!isValidCoordinate(lat, lon)) {
            postError(
                result,
                RoutingConstants.ERR_CODE_INVALID_ARGUMENTS,
                "Coordinates (lat, lon) must be finite numbers within valid GPS ranges (lat: [-90, 90], lon: [-180, 180])",
                null
            )
            return
        }

        if (backgroundExecutor.isShutdown) {
            postError(
                result,
                RoutingConstants.ERR_CODE_ROUTING_FAILED,
                "Routing executor has been shut down",
                null
            )
            return
        }

        try {
            backgroundExecutor.execute {
                try {
                    ensureDefaultGraphInitialized()
                    val snappedPoint = routingService.snapToRoad(lat!!, lon!!)
                    postSuccess(result, snappedPoint.toMap())
                } catch (e: Exception) {
                    postError(
                        result,
                        RoutingConstants.ERR_CODE_ROUTING_FAILED,
                        "Error snapping to road: ${e.message}",
                        null
                    )
                }
            }
        } catch (e: RejectedExecutionException) {
            postError(
                result,
                RoutingConstants.ERR_CODE_ROUTING_FAILED,
                "Routing executor has been shut down",
                null
            )
        }
    }

    private fun isValidCoordinate(lat: Double?, lon: Double?): Boolean {
        if (lat == null || lon == null) return false
        if (lat.isNaN() || lat.isInfinite() || lon.isNaN() || lon.isInfinite()) return false
        return lat in -90.0..90.0 && lon in -180.0..180.0
    }

    /**
     * Last-mile recovery for data copied by the Gradle/download pipeline.
     * Flutter normally initializes this through RoutingRepository, but a
     * running app can survive a data push or have a different path_provider
     * path. In that case native can still resolve its own external files dir.
     * Also checks context.filesDir for the bundled asset copy (vietnam.ghz).
     */
    private fun ensureDefaultGraphInitialized(): Boolean {
        if (routingService.isInitialized()) return true

        // 1. Kiểm tra externalFilesDir/regions/vietnam (dữ liệu tải về)
        val externalDir = context?.getExternalFilesDir(null)
        if (externalDir != null) {
            val vietnamDir = File(externalDir, "regions/vietnam")
            val nodesFile = File(vietnamDir, "nodes")
            if (nodesFile.isFile && nodesFile.length() > 0L) {
                Log.i("RoutingChannel", "Auto-initializing GraphHopper from ${vietnamDir.absolutePath}")
                return routingService.init(vietnamDir.absolutePath)
            }

            val vietnamArchive = File(vietnamDir, "vietnam.ghz")
            if (vietnamArchive.isFile && vietnamArchive.length() > 0L) {
                Log.i("RoutingChannel", "Auto-initializing GraphHopper from ${vietnamArchive.absolutePath}")
                return routingService.init(vietnamArchive.absolutePath)
            }
        }

        // 2. Kiểm tra context.filesDir (nơi bundled asset được copy ra từ APK)
        val filesDir = context?.filesDir
        if (filesDir != null) {
            // Thư mục đã giải nén
            val extractedDir = File(filesDir, "vietnam_extracted")
            val extractedNodes = File(extractedDir, "nodes")
            if (extractedNodes.isFile && extractedNodes.length() > 0L) {
                Log.i("RoutingChannel", "Auto-initializing GraphHopper from extracted dir: ${extractedDir.absolutePath}")
                return routingService.init(extractedDir.absolutePath)
            }

            // File .ghz copy từ bundled asset
            val bundledCopy = File(filesDir, "vietnam.ghz")
            if (bundledCopy.isFile && bundledCopy.length() > 0L) {
                Log.i("RoutingChannel", "Auto-initializing GraphHopper from bundled copy: ${bundledCopy.absolutePath}")
                return routingService.init(bundledCopy.absolutePath)
            }
        }

        Log.w("RoutingChannel", "No default Vietnam graph found in any location")
        return false
    }

    private fun handleIsInitialized(result: MethodChannel.Result) {
        try {
            val initialized = routingService.isInitialized()
            postSuccess(result, initialized)
        } catch (e: Exception) {
            postError(
                result,
                RoutingConstants.ERR_CODE_ROUTING_FAILED,
                "Failed to check initialization status: ${e.message}",
                null
            )
        }
    }

    private fun handleDisposeGraphHopper(result: MethodChannel.Result) {
        if (backgroundExecutor.isShutdown) {
            try {
                routingService.dispose()
                postSuccess(result, true)
            } catch (e: Exception) {
                postError(
                    result,
                    RoutingConstants.ERR_CODE_ROUTING_FAILED,
                    "Failed to dispose GraphHopper: ${e.message}",
                    null
                )
            }
            return
        }

        try {
            backgroundExecutor.execute {
                try {
                    routingService.dispose()
                    postSuccess(result, true)
                } catch (e: Throwable) {
                    postError(
                        result,
                        RoutingConstants.ERR_CODE_ROUTING_FAILED,
                        "Failed to dispose GraphHopper: ${e.message}",
                        null
                    )
                }
            }
        } catch (_: java.util.concurrent.RejectedExecutionException) {
            postSuccess(result, true)
        }
    }

    override fun close() {
        if (!backgroundExecutor.isShutdown) {
            try {
                backgroundExecutor.execute {
                    try {
                        routingService.dispose()
                    } catch (_: Throwable) {
                    }
                }
            } catch (_: Exception) {
            }
            backgroundExecutor.shutdown()
        }
    }
}

