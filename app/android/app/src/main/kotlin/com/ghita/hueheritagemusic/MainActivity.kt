package com.ghita.hueheritagemusic

import android.app.ActivityManager
import android.content.Context
import android.content.pm.PackageManager
import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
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
import java.io.RandomAccessFile
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.UUID
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicInteger
import java.util.concurrent.atomic.AtomicReference

class MainActivity : FlutterActivity() {
    private val methodChannelName = "com.ghita.hueheritagemusic/local_ai"
    private val eventChannelName = "com.ghita.hueheritagemusic/local_ai_events"
    private val mainHandler = Handler(Looper.getMainLooper())
    private val workerExecutor = Executors.newSingleThreadExecutor()
    private val probeExecutor = Executors.newSingleThreadExecutor()
    private val activeTaskId = AtomicReference<String?>(null)
    private val cancelled = AtomicBoolean(false)
    private val keepScreenRefCount = AtomicInteger(0)
    private var thermalListener: PowerManager.OnThermalStatusChangedListener? = null
    @Volatile
    private var eventSink: EventChannel.EventSink? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        registerThermalListener()
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, methodChannelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "probeHardware" -> {
                        probeExecutor.execute {
                            val info = probeHardware()
                            mainHandler.post {
                                if (!isDestroyed) {
                                    result.success(info)
                                }
                            }
                        }
                    }
                    "isEngineAvailable" -> result.success(AceStepNativeBridge.isLoaded)
                    "excludeFromBackup" -> result.success(true)
                    "releaseCache" -> {
                        if (AceStepNativeBridge.isLoaded) {
                            try {
                                AceStepNativeBridge.nativeReleaseCache()
                            } catch (_: Throwable) {
                            }
                        }
                        result.success(true)
                    }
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
                            if (AceStepNativeBridge.isLoaded) {
                                try {
                                    AceStepNativeBridge.nativeCancelGeneration()
                                } catch (_: Throwable) {
                                }
                            }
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

    private fun registerThermalListener() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q || thermalListener != null) {
            return
        }
        val pm = getSystemService(Context.POWER_SERVICE) as? PowerManager ?: return
        val listener = PowerManager.OnThermalStatusChangedListener { status ->
            if (status >= PowerManager.THERMAL_STATUS_SEVERE && AceStepNativeBridge.isLoaded) {
                try {
                    AceStepNativeBridge.nativeReleaseCache()
                } catch (_: Throwable) {
                }
            }
        }
        try {
            pm.addThermalStatusListener(listener)
            thermalListener = listener
        } catch (_: Throwable) {
        }
    }

    private fun unregisterThermalListener() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
            return
        }
        val listener = thermalListener ?: return
        thermalListener = null
        val pm = getSystemService(Context.POWER_SERVICE) as? PowerManager ?: return
        try {
            pm.removeThermalStatusListener(listener)
        } catch (_: Throwable) {
        }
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
        unregisterThermalListener()
        cancelled.set(true)
        if (AceStepNativeBridge.isLoaded) {
            try {
                AceStepNativeBridge.nativeCancelGeneration()
            } catch (_: Throwable) {
            }
        }
        eventSink = null
        probeExecutor.shutdownNow()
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
        val count = if (enabled) {
            keepScreenRefCount.incrementAndGet()
        } else {
            val prev = keepScreenRefCount.decrementAndGet()
            if (prev < 0) {
                keepScreenRefCount.set(0)
                0
            } else {
                prev
            }
        }
        val shouldKeep = count > 0
        mainHandler.post {
            if (isFinishing || isDestroyed) {
                return@post
            }
            if (shouldKeep) {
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

    private fun writeWavHeader(raf: RandomAccessFile, dataLen: Long, sampleRate: Int, channels: Int) {
        val byteRate = sampleRate * channels * 2
        val blockAlign = channels * 2
        val hdr = ByteBuffer.allocate(44).order(ByteOrder.LITTLE_ENDIAN)
        hdr.put("RIFF".toByteArray(Charsets.US_ASCII))
        hdr.putInt((36L + dataLen).toInt())
        hdr.put("WAVE".toByteArray(Charsets.US_ASCII))
        hdr.put("fmt ".toByteArray(Charsets.US_ASCII))
        hdr.putInt(16)
        hdr.putShort(1.toShort())
        hdr.putShort(channels.toShort())
        hdr.putInt(sampleRate)
        hdr.putInt(byteRate)
        hdr.putShort(blockAlign.toShort())
        hdr.putShort(16.toShort())
        hdr.put("data".toByteArray(Charsets.US_ASCII))
        hdr.putInt(dataLen.toInt())
        raf.seek(0L)
        raf.write(hdr.array())
    }

    private fun transcodeCoverToWav48kIfNeeded(srcPath: String): String? {
        if (srcPath.isEmpty()) return null
        val ext = File(srcPath).extension.lowercase()
        if (ext == "wav" || ext == "mp3") return null
        val srcFile = File(srcPath)
        if (!srcFile.exists() || !srcFile.isFile) return null
        val outFile = File(cacheDir, "hhm_cov_${UUID.randomUUID()}.wav")
        val extractor = MediaExtractor()
        var codec: MediaCodec? = null
        var raf: RandomAccessFile? = null
        try {
            extractor.setDataSource(srcPath)
            var trackIndex = -1
            var format: MediaFormat? = null
            for (i in 0 until extractor.trackCount) {
                val f = extractor.getTrackFormat(i)
                val mime = f.getString(MediaFormat.KEY_MIME) ?: continue
                if (mime.startsWith("audio/")) {
                    trackIndex = i
                    format = f
                    break
                }
            }
            if (trackIndex < 0 || format == null) return null
            val mime = format.getString(MediaFormat.KEY_MIME) ?: return null
            extractor.selectTrack(trackIndex)
            codec = MediaCodec.createDecoderByType(mime)
            codec.configure(format, null, null, 0)
            codec.start()

            var sampleRate = if (format.containsKey(MediaFormat.KEY_SAMPLE_RATE)) {
                format.getInteger(MediaFormat.KEY_SAMPLE_RATE)
            } else {
                48000
            }
            var channels = if (format.containsKey(MediaFormat.KEY_CHANNEL_COUNT)) {
                format.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
            } else {
                2
            }
            if (sampleRate <= 0) sampleRate = 48000
            if (channels <= 0) channels = 2

            raf = RandomAccessFile(outFile, "rw")
            raf.write(ByteArray(44))

            val targetSr = 48000
            val maxOutFrames = 78L * targetSr.toLong()
            var writtenOutFrames = 0L
            var dataBytes = 0L
            val info = MediaCodec.BufferInfo()
            var sawInputEos = false
            var sawOutputEos = false

            var srcPos = 0.0
            var prevL = 0f
            var prevR = 0f
            var hasPrev = false

            while (!sawOutputEos && writtenOutFrames < maxOutFrames) {
                if (!sawInputEos) {
                    val inIdx = codec.dequeueInputBuffer(10000)
                    if (inIdx >= 0) {
                        val inBuf = codec.getInputBuffer(inIdx)
                        if (inBuf != null) {
                            val size = extractor.readSampleData(inBuf, 0)
                            if (size < 0) {
                                codec.queueInputBuffer(inIdx, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                                sawInputEos = true
                            } else {
                                codec.queueInputBuffer(inIdx, 0, size, extractor.sampleTime, 0)
                                extractor.advance()
                            }
                        }
                    }
                }
                val outIdx = codec.dequeueOutputBuffer(info, 10000)
                if (outIdx == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                    val nf = codec.outputFormat
                    if (nf.containsKey(MediaFormat.KEY_SAMPLE_RATE)) {
                        sampleRate = nf.getInteger(MediaFormat.KEY_SAMPLE_RATE)
                    }
                    if (nf.containsKey(MediaFormat.KEY_CHANNEL_COUNT)) {
                        channels = nf.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
                    }
                } else if (outIdx >= 0) {
                    val outBuf = codec.getOutputBuffer(outIdx)
                    if (outBuf != null && info.size > 0) {
                        outBuf.position(info.offset)
                        outBuf.limit(info.offset + info.size)
                        val shortBuf = outBuf.order(ByteOrder.LITTLE_ENDIAN).asShortBuffer()
                        val totalShorts = shortBuf.remaining()
                        val frameCount = if (channels > 0) totalShorts / channels else 0
                        if (frameCount > 0) {
                            val outChunk = ByteBuffer.allocate(frameCount * 8 + 16).order(ByteOrder.LITTLE_ENDIAN)
                            val chunkStep = sampleRate.toDouble() / targetSr.toDouble()
                            var idx = 0
                            while (idx < frameCount && writtenOutFrames < maxOutFrames) {
                                val l = shortBuf.get(idx * channels) / 32768f
                                val r = if (channels >= 2) shortBuf.get(idx * channels + 1) / 32768f else l
                                if (sampleRate == targetSr) {
                                    outChunk.putShort((l * 32767f).toInt().coerceIn(-32768, 32767).toShort())
                                    outChunk.putShort((r * 32767f).toInt().coerceIn(-32768, 32767).toShort())
                                    writtenOutFrames++
                                } else {
                                    if (!hasPrev) {
                                        prevL = l
                                        prevR = r
                                        hasPrev = true
                                    }
                                    while (srcPos <= 1.0 && writtenOutFrames < maxOutFrames) {
                                        val frac = srcPos.toFloat()
                                        val ol = prevL + (l - prevL) * frac
                                        val or = prevR + (r - prevR) * frac
                                        outChunk.putShort((ol * 32767f).toInt().coerceIn(-32768, 32767).toShort())
                                        outChunk.putShort((or * 32767f).toInt().coerceIn(-32768, 32767).toShort())
                                        writtenOutFrames++
                                        srcPos += chunkStep
                                    }
                                    srcPos -= 1.0
                                    prevL = l
                                    prevR = r
                                }
                                if (outChunk.remaining() < 8) {
                                    val len = outChunk.position()
                                    raf.write(outChunk.array(), 0, len)
                                    dataBytes += len.toLong()
                                    outChunk.clear()
                                }
                                idx++
                            }
                            if (outChunk.position() > 0) {
                                val len = outChunk.position()
                                raf.write(outChunk.array(), 0, len)
                                dataBytes += len.toLong()
                            }
                        }
                    }
                    codec.releaseOutputBuffer(outIdx, false)
                    if ((info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM) != 0) {
                        sawOutputEos = true
                    }
                }
            }
            if (dataBytes <= 0L) {
                outFile.delete()
                return null
            }
            writeWavHeader(raf, dataBytes, targetSr, 2)
            return outFile.absolutePath
        } catch (_: Throwable) {
            outFile.delete()
            return null
        } finally {
            try {
                raf?.close()
            } catch (_: Throwable) {
            }
            try {
                codec?.stop()
            } catch (_: Throwable) {
            }
            try {
                codec?.release()
            } catch (_: Throwable) {
            }
            try {
                extractor.release()
            } catch (_: Throwable) {
            }
        }
    }

    private fun startGeneration(
        taskId: String,
        rawArgs: Map<*, *>,
        result: MethodChannel.Result
    ) {
        if (!AceStepNativeBridge.isLoaded) {
            val detail = if (AceStepNativeBridge.loadError.isNotEmpty()) {
                " (${AceStepNativeBridge.loadError})"
            } else {
                ""
            }
            result.error("ENGINE_UNAVAILABLE", "Android native engine is not available on this device$detail", null)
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
        if (!effectiveArgs.containsKey("allowCpuFallback")) {
            effectiveArgs["allowCpuFallback"] = true
        }

        val outWavPath = effectiveArgs["outWavPath"]?.toString() ?: ""
        if (outWavPath.isNotEmpty()) {
            File(outWavPath).parentFile?.mkdirs()
        }

        val nativeLibDir = applicationInfo.nativeLibraryDir ?: ""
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
            var transcodedSrc: String? = null
            try {
                if (!effectiveArgs.containsKey("useFlashAttention")) {
                    val probedGpu = try {
                        AceStepNativeBridge.nativeProbeBackend(nativeLibDir)["gpuName"]?.toString() ?: ""
                    } catch (_: Throwable) {
                        ""
                    }
                    effectiveArgs["useFlashAttention"] = supportsModernMobileFlashAttention(probedGpu)
                }
                val rawSrc = effectiveArgs["srcAudioPath"]?.toString() ?: ""
                if (rawSrc.isNotEmpty()) {
                    transcodedSrc = transcodeCoverToWav48kIfNeeded(rawSrc)
                    if (!transcodedSrc.isNullOrEmpty()) {
                        effectiveArgs["srcAudioPath"] = transcodedSrc
                    }
                }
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
                if (!transcodedSrc.isNullOrEmpty()) {
                    try {
                        File(transcodedSrc).delete()
                    } catch (_: Throwable) {
                    }
                }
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

        val out = HashMap<String, Any>()
        out["osName"] = "android"
        out["arch"] = arch
        out["androidSdkInt"] = Build.VERSION.SDK_INT
        out["cpuModel"] = "${Build.MANUFACTURER} ${Build.MODEL} ($socPart)"
        out["gpuName"] = gpuName
        out["ramGb"] = ramGb
        out["freeDiskGb"] = freeDiskGb
        out["vulkanAvailable"] = vulkan12
        out["isIntegratedGpu"] = isIntegrated
        out["backendName"] = backendName
        out["metalSupported"] = false
        out["isSimulator"] = false
        out["availableMemoryMb"] = availMb
        out["nativeEngineAvailable"] = nativeReady
        if (!nativeReady && AceStepNativeBridge.loadError.isNotEmpty()) {
            out["engineLoadError"] = AceStepNativeBridge.loadError
        }
        return out
    }
}
