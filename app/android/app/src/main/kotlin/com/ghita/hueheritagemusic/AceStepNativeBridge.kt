package com.ghita.hueheritagemusic

import android.os.Build

object AceStepNativeBridge {
    interface NativeRunCallback {
        fun onProgress(phase: String, progress: Double, message: String)
        fun shouldCancel(): Boolean
        fun onError(errorMessage: String)
    }

    val isLoaded: Boolean

    init {
        var loaded = false
        val isArm64 = Build.SUPPORTED_ABIS.any { it == "arm64-v8a" }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q && isArm64) {
            try {
                System.loadLibrary("c++_shared")
            } catch (_: Throwable) {
            }
            try {
                System.loadLibrary("acestep_jni")
                loaded = true
            } catch (_: Throwable) {
                loaded = false
            }
        }
        isLoaded = loaded
    }

    external fun nativeProbeBackend(backendDir: String): HashMap<String, Any>

    external fun nativeRunGeneration(
        backendDir: String,
        config: Map<String, Any>,
        callback: NativeRunCallback
    ): Int

    external fun nativeReleaseCache()
}
