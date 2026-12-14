package com.ghita.hueheritagemusic

import android.app.ActivityManager
import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.os.StatFs
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicReference

class MainActivity : FlutterActivity() {
    private val methodChannelName = "com.ghita.hueheritagemusic/local_ai"
    private val eventChannelName = "com.ghita.hueheritagemusic/local_ai_events"
    private val mainHandler = Handler(Looper.getMainLooper())
    private val workerExecutor = Executors.newSingleThreadExecutor()
    private val activeTaskId = AtomicReference<String?>(null)
    private val cancelled = AtomicBoolean(false)
    @Volatile
    private var eventSink: EventChannel.EventSink? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, methodChannelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "probeHardware" -> result.success(probeHardware())
                    "isEngineAvailable" -> result.success(AceStepNativeBridge.isLoaded)
                    "excludeFromBackup" -> result.success(true)
                    "setIdleTimerDisabled" -> {
                        val disabled = (call.arguments as? Map<*, *>)?.get("disabled") as? Boolean ?: false
                        setKeepScreenOn(disabled)
                        result.success(true)
                    }
                    "startGeneration" -> {
                        val args = call.arguments as? Map<*, *>
                        val taskId = args?.get("taskId")?.toString() ?: ""
                        if (args == null || taskId.isEmpty()) {
                            result.error("INVALID_ARGS", "Missing taskId", null)
                        } else {
                            startGeneration(taskId, args, result)
                        }
                    }
                    "cancelGeneration" -> {
                        val taskId = (call.arguments as? Map<*, *>)?.get("taskId")?.toString() ?: ""
                        val cur = activeTaskId.get()
                        if (cur != null && (taskId.isEmpty() || cur == taskId)) {
                            cancelled.set(true)
                        }
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, eventChannelName)
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    eventSink = events
                }

                override fun onCancel(arguments: Any?) {
                    eventSink = null
                }
            })
    }

    override fun onTrimMemory(level: Int) {
        super.onTrimMemory(level)
        if (level >= TRIM_MEMORY_RUNNING_LOW && AceStepNativeBridge.isLoaded) {
            try {
                AceStepNativeBridge.nativeReleaseCache()
            } catch (_: Throwable) {
            }
        }
    }

    override fun onDestroy() {
        cancelled.set(true)
        eventSink = null
        workerExecutor.shutdownNow()
        if (AceStepNativeBridge.isLoaded) {
            try {
                AceStepNativeBridge.nativeReleaseCache()
            } catch (_: Throwable) {
            }
        }
        super.onDestroy()
    }

    private fun setKeepScreenOn(enabled: Boolean) {
        mainHandler.post {
            if (isFinishing || isDestroyed) {
                return@post
            }
            if (enabled) {
                window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
            } else {
                window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
            }
        }
    }

    private fun emitEvent(payload: Map<String, Any>) {
        mainHandler.post {
            eventSink?.success(payload)
        }
    }

    private fun supportsModernMobileFlashAttention(gpuName: String): Boolean {
        val low = gpuName.lowercase()
        return low.contains("adreno (tm) 7") ||
            low.contains("adreno 7") ||
            low.contains("adreno (tm) 8") ||
            low.contains("adreno 8") ||
            low.contains("immortalis") ||
            low.contains("xclipse")
    }

    private fun startGeneration(
        taskId: String,
        rawArgs: Map<*, *>,
        result: MethodChannel.Result
    ) {
        if (!AceStepNativeBridge.isLoaded) {
            result.error("ENGINE_UNAVAILABLE", "Android native engine is not available on this device", null)
            return
        }
        val isArm64 = Build.SUPPORTED_ABIS.any { it == "arm64-v8a" }
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q || !isArm64) {
            result.error("UNSUPPORTED_DEVICE", "Requires Android 10+ on 64-bit arm64-v8a", null)
            return
        }
        if (!activeTaskId.compareAndSet(null, taskId)) {
            result.error("BUSY", "Another on-device synthesis task is already running", null)
            return
        }
        cancelled.set(false)

        val effectiveArgs = HashMap<String, Any>()
        for ((k, v) in rawArgs) {
            if (k != null && v != null) {
                effectiveArgs[k.toString()] = v
            }
        }

        val outWavPath = effectiveArgs["outWavPath"]?.toString() ?: ""
        if (outWavPath.isNotEmpty()) {
            File(outWavPath).parentFile?.mkdirs()
        }

        val nativeLibDir = applicationInfo.nativeLibraryDir ?: ""
        if (!effectiveArgs.containsKey("useFlashAttention")) {
            val probedGpu = try {
                AceStepNativeBridge.nativeProbeBackend(nativeLibDir)["gpuName"]?.toString() ?: ""
            } catch (_: Throwable) {
                ""
            }
            effectiveArgs["useFlashAttention"] = supportsModernMobileFlashAttention(probedGpu)
        }

        result.success(true)

        workerExecutor.execute {
            val pm = getSystemService(Context.POWER_SERVICE) as? PowerManager
            val wakeLock = pm?.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "ghm:LocalAiWakeLock")
            try {
                wakeLock?.acquire(25L * 60L * 1000L)
            } catch (_: Throwable) {
            }

            var lastError = ""
            var rc = 1
            try {
                rc = AceStepNativeBridge.nativeRunGeneration(
                    nativeLibDir,
                    effectiveArgs,
                    object : AceStepNativeBridge.NativeRunCallback {
                        override fun onProgress(phase: String, progress: Double, message: String) {
                            emitEvent(
                                mapOf(
                                    "taskId" to taskId,
                                    "status" to "running",
                                    "phase" to phase,
                                    "progress" to progress,
                                    "message" to message
                                )
                            )
                        }

                        override fun shouldCancel(): Boolean = cancelled.get()

                        override fun onError(errorMessage: String) {
                            if (errorMessage.isNotEmpty()) {
                                lastError = errorMessage
                            }
                        }
                    }
                )
            } catch (t: Throwable) {
                lastError = t.message ?: "native generation exception"
                rc = 1
            } finally {
                try {
                    if (wakeLock?.isHeld == true) {
                        wakeLock.release()
                    }
                } catch (_: Throwable) {
                }
                activeTaskId.compareAndSet(taskId, null)
                cancelled.set(false)
            }

            when (rc) {
                0 -> emitEvent(
                    mapOf(
                        "taskId" to taskId,
                        "status" to "done",
                        "progress" to 1.0,
                        "localFilePath" to outWavPath
                    )
                )
                2 -> emitEvent(
                    mapOf(
                        "taskId" to taskId,
                        "status" to "cancelled",
                        "reason" to if (lastError.isNotEmpty()) lastError else "cancelled"
                    )
                )
                else -> emitEvent(
                    mapOf(
                        "taskId" to taskId,
                        "status" to "failed",
                        "reason" to if (lastError.isNotEmpty()) lastError else "native generation failed"
                    )
                )
            }
        }
    }

    private fun probeHardware(): Map<String, Any> {
        val am = getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager
        val mi = ActivityManager.MemoryInfo()
        am.getMemoryInfo(mi)
        val ramGb = mi.totalMem.toDouble() / (1024.0 * 1024.0 * 1024.0)
        val availMb = mi.availMem.toDouble() / (1024.0 * 1024.0)

        val stat = StatFs(filesDir.absolutePath)
        val freeDiskGb = stat.availableBytes.toDouble() / (1024.0 * 1024.0 * 1024.0)

        val arch = Build.SUPPORTED_ABIS.firstOrNull() ?: "unknown"
        val socPart = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            val soc = Build.SOC_MODEL
            if (soc.isNotEmpty() && soc != Build.UNKNOWN) soc else Build.HARDWARE
        } else {
            Build.HARDWARE
        }
        var vulkan12 = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            packageManager.hasSystemFeature(PackageManager.FEATURE_VULKAN_HARDWARE_VERSION, 0x00402000)
        } else {
            false
        }

        var gpuName = if (vulkan12) "Vulkan GPU" else "No Vulkan 1.2"
        var backendName = "CPU"
        var isIntegrated = true
        val nativeReady = AceStepNativeBridge.isLoaded
        if (nativeReady) {
            try {
                val nativeProbe = AceStepNativeBridge.nativeProbeBackend(applicationInfo.nativeLibraryDir ?: "")
                val probedVulkan = nativeProbe["vulkanAvailable"] as? Boolean ?: false
                val probedGpu = nativeProbe["gpuName"]?.toString() ?: ""
                val probedBackend = nativeProbe["backendName"]?.toString() ?: ""
                val probedIgpu = nativeProbe["isIntegratedGpu"] as? Boolean ?: true
                vulkan12 = probedVulkan
                if (probedGpu.isNotEmpty()) {
                    gpuName = probedGpu
                } else if (!probedVulkan) {
                    gpuName = "CPU Fallback"
                }
                if (probedBackend.isNotEmpty()) {
                    backendName = probedBackend
                }
                isIntegrated = probedIgpu
            } catch (_: Throwable) {
            }
        }

        return mapOf(
            "osName" to "android",
            "arch" to arch,
            "androidSdkInt" to Build.VERSION.SDK_INT,
            "cpuModel" to "${Build.MANUFACTURER} ${Build.MODEL} ($socPart)",
            "gpuName" to gpuName,
            "ramGb" to ramGb,
            "freeDiskGb" to freeDiskGb,
            "vulkanAvailable" to vulkan12,
            "isIntegratedGpu" to isIntegrated,
            "backendName" to backendName,
            "metalSupported" to false,
            "isSimulator" to false,
            "availableMemoryMb" to availMb,
            "nativeEngineAvailable" to nativeReady
        )
    }
}
