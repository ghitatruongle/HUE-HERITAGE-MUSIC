#include <jni.h>

#include "acestep_bridge.h"

#include <atomic>
#include <cstring>
#include <string>

namespace {

static std::atomic<bool> g_jni_cancelled{ false };

struct JniAttachGuard {
    JavaVM * jvm        = nullptr;
    JNIEnv * env        = nullptr;
    bool     did_attach = false;

    explicit JniAttachGuard(JavaVM * vm) : jvm(vm) {
        if (!jvm) {
            return;
        }
        jint rc = jvm->GetEnv(reinterpret_cast<void **>(&env), JNI_VERSION_1_6);
        if (rc == JNI_EDETACHED) {
            if (jvm->AttachCurrentThread(&env, nullptr) == JNI_OK) {
                did_attach = true;
            } else {
                env = nullptr;
            }
        } else if (rc != JNI_OK) {
            env = nullptr;
        }
    }

    ~JniAttachGuard() {
        if (jvm && did_attach) {
            jvm->DetachCurrentThread();
        }
    }
};

struct JniRunCallbackCtx {
    JavaVM *  jvm         = nullptr;
    jobject   cb_global   = nullptr;
    jmethodID on_progress = nullptr;
    jmethodID should_cancel = nullptr;
    jmethodID on_error    = nullptr;
};

static std::string jni_to_std_string(JNIEnv * env, jstring js) {
    if (!js) {
        return "";
    }
    const char * utf = env->GetStringUTFChars(js, nullptr);
    if (!utf) {
        return "";
    }
    std::string out(utf);
    env->ReleaseStringUTFChars(js, utf);
    return out;
}

static std::string jni_map_get_string(JNIEnv *            env,
                                      jobject             map_obj,
                                      jmethodID           map_get,
                                      jclass              str_cls,
                                      const char *        key,
                                      const std::string & def = "") {
    jstring jkey = env->NewStringUTF(key);
    jobject val  = env->CallObjectMethod(map_obj, map_get, jkey);
    env->DeleteLocalRef(jkey);
    if (env->ExceptionCheck()) {
        env->ExceptionClear();
        if (val) env->DeleteLocalRef(val);
        return def;
    }
    std::string out = def;
    if (val && env->IsInstanceOf(val, str_cls)) {
        out = jni_to_std_string(env, static_cast<jstring>(val));
    }
    if (val) {
        env->DeleteLocalRef(val);
    }
    return out;
}

static double jni_map_get_double(JNIEnv *     env,
                                 jobject      map_obj,
                                 jmethodID    map_get,
                                 jclass       num_cls,
                                 jmethodID    double_val,
                                 const char * key,
                                 double       def) {
    jstring jkey = env->NewStringUTF(key);
    jobject val  = env->CallObjectMethod(map_obj, map_get, jkey);
    env->DeleteLocalRef(jkey);
    if (env->ExceptionCheck()) {
        env->ExceptionClear();
        if (val) env->DeleteLocalRef(val);
        return def;
    }
    double out = def;
    if (val && env->IsInstanceOf(val, num_cls)) {
        out = env->CallDoubleMethod(val, double_val);
        if (env->ExceptionCheck()) {
            env->ExceptionClear();
            out = def;
        }
    }
    if (val) {
        env->DeleteLocalRef(val);
    }
    return out;
}

static int64_t jni_map_get_long(JNIEnv *     env,
                                jobject      map_obj,
                                jmethodID    map_get,
                                jclass       num_cls,
                                jmethodID    long_val,
                                const char * key,
                                int64_t      def) {
    jstring jkey = env->NewStringUTF(key);
    jobject val  = env->CallObjectMethod(map_obj, map_get, jkey);
    env->DeleteLocalRef(jkey);
    if (env->ExceptionCheck()) {
        env->ExceptionClear();
        if (val) env->DeleteLocalRef(val);
        return def;
    }
    int64_t out = def;
    if (val && env->IsInstanceOf(val, num_cls)) {
        out = static_cast<int64_t>(env->CallLongMethod(val, long_val));
        if (env->ExceptionCheck()) {
            env->ExceptionClear();
            out = def;
        }
    }
    if (val) {
        env->DeleteLocalRef(val);
    }
    return out;
}

static bool jni_map_get_bool(JNIEnv *     env,
                             jobject      map_obj,
                             jmethodID    map_get,
                             jclass       bool_cls,
                             jmethodID    bool_val,
                             const char * key,
                             bool         def) {
    jstring jkey = env->NewStringUTF(key);
    jobject val  = env->CallObjectMethod(map_obj, map_get, jkey);
    env->DeleteLocalRef(jkey);
    if (env->ExceptionCheck()) {
        env->ExceptionClear();
        if (val) env->DeleteLocalRef(val);
        return def;
    }
    bool out = def;
    if (val && env->IsInstanceOf(val, bool_cls)) {
        out = env->CallBooleanMethod(val, bool_val) == JNI_TRUE;
        if (env->ExceptionCheck()) {
            env->ExceptionClear();
            out = def;
        }
    }
    if (val) {
        env->DeleteLocalRef(val);
    }
    return out;
}

static void jni_progress_trampoline(const char * phase, double progress, const char * message, void * user_data) {
    auto * ctx = static_cast<JniRunCallbackCtx *>(user_data);
    if (!ctx || !ctx->jvm || !ctx->cb_global || !ctx->on_progress) {
        return;
    }
    JniAttachGuard attach(ctx->jvm);
    JNIEnv *       env = attach.env;
    if (!env) {
        return;
    }
    jstring jphase = env->NewStringUTF(phase ? phase : "");
    jstring jmsg   = env->NewStringUTF(message ? message : "");
    env->CallVoidMethod(ctx->cb_global, ctx->on_progress, jphase, static_cast<jdouble>(progress), jmsg);
    if (env->ExceptionCheck()) {
        env->ExceptionClear();
    }
    if (jphase) env->DeleteLocalRef(jphase);
    if (jmsg) env->DeleteLocalRef(jmsg);
}

static bool jni_cancel_trampoline(void * user_data) {
    if (g_jni_cancelled.load(std::memory_order_acquire)) {
        return true;
    }
    auto * ctx = static_cast<JniRunCallbackCtx *>(user_data);
    if (!ctx || !ctx->jvm || !ctx->cb_global || !ctx->should_cancel) {
        return false;
    }
    JniAttachGuard attach(ctx->jvm);
    JNIEnv *       env = attach.env;
    if (!env) {
        return false;
    }
    jboolean res = env->CallBooleanMethod(ctx->cb_global, ctx->should_cancel);
    if (env->ExceptionCheck()) {
        env->ExceptionClear();
        return false;
    }
    return res == JNI_TRUE;
}

static void jni_put_bool(JNIEnv * env, jobject map, jmethodID put_fn, jclass bool_cls, jmethodID bool_of, const char * k, bool v) {
    jstring jk  = env->NewStringUTF(k);
    jobject jv  = env->CallStaticObjectMethod(bool_cls, bool_of, v ? JNI_TRUE : JNI_FALSE);
    jobject old = env->CallObjectMethod(map, put_fn, jk, jv);
    if (old) env->DeleteLocalRef(old);
    if (jv) env->DeleteLocalRef(jv);
    if (jk) env->DeleteLocalRef(jk);
}

static void jni_put_double(JNIEnv * env, jobject map, jmethodID put_fn, jclass dbl_cls, jmethodID dbl_of, const char * k, double v) {
    jstring jk  = env->NewStringUTF(k);
    jobject jv  = env->CallStaticObjectMethod(dbl_cls, dbl_of, static_cast<jdouble>(v));
    jobject old = env->CallObjectMethod(map, put_fn, jk, jv);
    if (old) env->DeleteLocalRef(old);
    if (jv) env->DeleteLocalRef(jv);
    if (jk) env->DeleteLocalRef(jk);
}

static void jni_put_string(JNIEnv * env, jobject map, jmethodID put_fn, const char * k, const char * v) {
    jstring jk  = env->NewStringUTF(k);
    jstring jv  = env->NewStringUTF(v ? v : "");
    jobject old = env->CallObjectMethod(map, put_fn, jk, jv);
    if (old) env->DeleteLocalRef(old);
    if (jv) env->DeleteLocalRef(jv);
    if (jk) env->DeleteLocalRef(jk);
}

}

extern "C" JNIEXPORT jobject JNICALL
Java_com_ghita_hueheritagemusic_AceStepNativeBridge_nativeProbeBackend(JNIEnv * env,
                                                                         jobject  thiz,
                                                                         jstring  backendDir) {
    (void) thiz;
    std::string bdir = jni_to_std_string(env, backendDir);

    AceStepBackendProbeInfo info = {};
    int rc = acestep_probe_backend(bdir.empty() ? nullptr : bdir.c_str(), &info);

    jclass    map_cls  = env->FindClass("java/util/HashMap");
    jmethodID map_init = env->GetMethodID(map_cls, "<init>", "()V");
    jmethodID map_put =
        env->GetMethodID(map_cls, "put", "(Ljava/lang/Object;Ljava/lang/Object;)Ljava/lang/Object;");
    jclass    bool_cls = env->FindClass("java/lang/Boolean");
    jmethodID bool_of  = env->GetStaticMethodID(bool_cls, "valueOf", "(Z)Ljava/lang/Boolean;");
    jclass    dbl_cls  = env->FindClass("java/lang/Double");
    jmethodID dbl_of   = env->GetStaticMethodID(dbl_cls, "valueOf", "(D)Ljava/lang/Double;");

    jobject result = env->NewObject(map_cls, map_init);
    double  vram_gb =
        info.vram_total_bytes > 0
            ? static_cast<double>(info.vram_total_bytes) / (1024.0 * 1024.0 * 1024.0)
            : 0.0;

    jni_put_bool(env, result, map_put, bool_cls, bool_of, "ok", rc == 0);
    jni_put_bool(env, result, map_put, bool_cls, bool_of, "hasGpu", info.has_gpu);
    jni_put_bool(env, result, map_put, bool_cls, bool_of, "isIntegratedGpu", info.is_integrated_gpu);
    jni_put_bool(env, result, map_put, bool_cls, bool_of, "vulkanAvailable", info.vulkan_available);
    jni_put_double(env, result, map_put, dbl_cls, dbl_of, "vramGb", vram_gb);
    jni_put_string(env, result, map_put, "gpuName", info.gpu_name);
    jni_put_string(env, result, map_put, "backendName", info.backend_name);

    env->DeleteLocalRef(dbl_cls);
    env->DeleteLocalRef(bool_cls);
    env->DeleteLocalRef(map_cls);
    return result;
}

extern "C" JNIEXPORT jint JNICALL
Java_com_ghita_hueheritagemusic_AceStepNativeBridge_nativeRunGeneration(JNIEnv * env,
                                                                          jobject  thiz,
                                                                          jstring  backendDir,
                                                                          jobject  configMap,
                                                                          jobject  callback) {
    (void) thiz;
    if (!configMap) {
        return 1;
    }

    jclass    map_cls  = env->FindClass("java/util/Map");
    if (!map_cls) {
        if (env->ExceptionCheck()) env->ExceptionClear();
        return 1;
    }
    jmethodID map_get  = env->GetMethodID(map_cls, "get", "(Ljava/lang/Object;)Ljava/lang/Object;");
    jclass    str_cls  = env->FindClass("java/lang/String");
    jclass    num_cls  = env->FindClass("java/lang/Number");
    jmethodID dbl_val  = num_cls ? env->GetMethodID(num_cls, "doubleValue", "()D") : nullptr;
    jmethodID lng_val  = num_cls ? env->GetMethodID(num_cls, "longValue", "()J") : nullptr;
    jclass    bool_cls = env->FindClass("java/lang/Boolean");
    jmethodID bool_val = bool_cls ? env->GetMethodID(bool_cls, "booleanValue", "()Z") : nullptr;
    if (!map_get || !str_cls || !num_cls || !dbl_val || !lng_val || !bool_cls || !bool_val) {
        if (env->ExceptionCheck()) env->ExceptionClear();
        if (bool_cls) env->DeleteLocalRef(bool_cls);
        if (num_cls) env->DeleteLocalRef(num_cls);
        if (str_cls) env->DeleteLocalRef(str_cls);
        env->DeleteLocalRef(map_cls);
        return 1;
    }
    g_jni_cancelled.store(false, std::memory_order_release);

    std::string bdir            = jni_to_std_string(env, backendDir);
    std::string dit_path        = jni_map_get_string(env, configMap, map_get, str_cls, "ditPath");
    std::string te_path         = jni_map_get_string(env, configMap, map_get, str_cls, "textEncoderPath");
    std::string vae_path        = jni_map_get_string(env, configMap, map_get, str_cls, "vaePath");
    std::string src_audio_path  = jni_map_get_string(env, configMap, map_get, str_cls, "srcAudioPath");
    std::string out_wav_path    = jni_map_get_string(env, configMap, map_get, str_cls, "outWavPath");
    std::string caption         = jni_map_get_string(env, configMap, map_get, str_cls, "caption");
    std::string lyrics          = jni_map_get_string(env, configMap, map_get, str_cls, "lyrics");
    std::string vocal_language  = jni_map_get_string(env, configMap, map_get, str_cls, "vocalLanguage", "vi");
    std::string task_type       = jni_map_get_string(env, configMap, map_get, str_cls, "taskType", "text2music");
    std::string solver          = jni_map_get_string(env, configMap, map_get, str_cls, "solver", "euler");
    std::string device_override = jni_map_get_string(env, configMap, map_get, str_cls, "deviceOverride");
    double      duration_sec    = jni_map_get_double(env, configMap, map_get, num_cls, dbl_val, "durationSec", 30.0);
    int32_t     inference_steps =
        static_cast<int32_t>(jni_map_get_long(env, configMap, map_get, num_cls, lng_val, "inferenceSteps", 32));
    double      guidance_scale  = jni_map_get_double(env, configMap, map_get, num_cls, dbl_val, "guidanceScale", 4.0);
    double      shift           = jni_map_get_double(env, configMap, map_get, num_cls, dbl_val, "shift", 3.0);
    double      cover_strength  = jni_map_get_double(env, configMap, map_get, num_cls, dbl_val, "audioCoverStrength", 0.75);
    double      cover_noise     = jni_map_get_double(env, configMap, map_get, num_cls, dbl_val, "coverNoiseStrength", 0.5);
    int64_t     seed            = jni_map_get_long(env, configMap, map_get, num_cls, lng_val, "seed", -1);
    int32_t     vae_chunk =
        static_cast<int32_t>(jni_map_get_long(env, configMap, map_get, num_cls, lng_val, "vaeChunk", 256));
    int32_t     vae_overlap =
        static_cast<int32_t>(jni_map_get_long(env, configMap, map_get, num_cls, lng_val, "vaeOverlap", 64));
    bool        stream_layers   = jni_map_get_bool(env, configMap, map_get, bool_cls, bool_val, "streamLayers", true);
    bool        stream_nocache  = jni_map_get_bool(env, configMap, map_get, bool_cls, bool_val, "streamNocache", false);
    bool        use_fa          = jni_map_get_bool(env, configMap, map_get, bool_cls, bool_val, "useFlashAttention", false);
    int32_t     stream_group    = static_cast<int32_t>(jni_map_get_long(env, configMap, map_get, num_cls, lng_val, "streamGroupSize", 1));
    double      cfg_end_ratio   = jni_map_get_double(env, configMap, map_get, num_cls, dbl_val, "cfgEndRatio", 1.0);
    bool        keep_warm       = jni_map_get_bool(env, configMap, map_get, bool_cls, bool_val, "keepWarm", false);
    int32_t     bpm             = static_cast<int32_t>(jni_map_get_long(env, configMap, map_get, num_cls, lng_val, "bpm", 0));
    std::string keyscale        = jni_map_get_string(env, configMap, map_get, str_cls, "keyscale");
    std::string timesignature   = jni_map_get_string(env, configMap, map_get, str_cls, "timesignature");
    bool        allow_cpu_fb    = jni_map_get_bool(env, configMap, map_get, bool_cls, bool_val, "allowCpuFallback", true);

    env->DeleteLocalRef(bool_cls);
    env->DeleteLocalRef(num_cls);
    env->DeleteLocalRef(str_cls);
    env->DeleteLocalRef(map_cls);

    JavaVM * jvm = nullptr;
    env->GetJavaVM(&jvm);

    JniRunCallbackCtx cb_ctx;
    cb_ctx.jvm = jvm;
    if (callback && jvm) {
        cb_ctx.cb_global = env->NewGlobalRef(callback);
        jclass cb_cls    = env->GetObjectClass(callback);
        if (cb_cls) {
            cb_ctx.on_progress = env->GetMethodID(cb_cls, "onProgress", "(Ljava/lang/String;DLjava/lang/String;)V");
            if (env->ExceptionCheck()) {
                env->ExceptionClear();
                cb_ctx.on_progress = nullptr;
            }
            cb_ctx.should_cancel = env->GetMethodID(cb_cls, "shouldCancel", "()Z");
            if (env->ExceptionCheck()) {
                env->ExceptionClear();
                cb_ctx.should_cancel = nullptr;
            }
            cb_ctx.on_error = env->GetMethodID(cb_cls, "onError", "(Ljava/lang/String;)V");
            if (env->ExceptionCheck()) {
                env->ExceptionClear();
                cb_ctx.on_error = nullptr;
            }
            env->DeleteLocalRef(cb_cls);
        }
    }

    AceStepLocalRequest req = {};
    req.dit_path             = dit_path.c_str();
    req.text_encoder_path    = te_path.c_str();
    req.vae_path             = vae_path.c_str();
    req.src_audio_path       = src_audio_path.empty() ? nullptr : src_audio_path.c_str();
    req.out_wav_path         = out_wav_path.c_str();
    req.caption              = caption.c_str();
    req.lyrics               = lyrics.c_str();
    req.vocal_language       = vocal_language.c_str();
    req.task_type            = task_type.c_str();
    req.solver               = solver.c_str();
    req.device_override      = device_override.empty() ? nullptr : device_override.c_str();
    req.duration_sec         = duration_sec;
    req.inference_steps      = inference_steps;
    req.guidance_scale       = guidance_scale;
    req.shift                = shift;
    req.audio_cover_strength = cover_strength;
    req.cover_noise_strength = cover_noise;
    req.seed                 = seed;
    req.vae_chunk            = vae_chunk;
    req.vae_overlap          = vae_overlap;
    req.stream_layers        = stream_layers;
    req.stream_nocache       = stream_nocache;
    req.use_flash_attention  = use_fa;
    req.backend_dir          = bdir.empty() ? nullptr : bdir.c_str();
    req.stream_group_size    = stream_group;
    req.cfg_end_ratio        = cfg_end_ratio;
    req.keep_warm            = keep_warm;
    req.bpm                  = bpm;
    req.keyscale             = keyscale.empty() ? nullptr : keyscale.c_str();
    req.timesignature        = timesignature.empty() ? nullptr : timesignature.c_str();
    req.allow_cpu_fallback   = allow_cpu_fb;

    char err_buf[512] = { 0 };
    int  rc           = acestep_local_run(
        &req,
        cb_ctx.on_progress ? jni_progress_trampoline : nullptr,
        jni_cancel_trampoline,
        &cb_ctx,
        err_buf,
        static_cast<int>(sizeof(err_buf)));
    g_jni_cancelled.store(false, std::memory_order_release);

    if (rc != 0 && cb_ctx.cb_global && cb_ctx.on_error && err_buf[0] != '\0') {
        jstring jerr = env->NewStringUTF(err_buf);
        env->CallVoidMethod(cb_ctx.cb_global, cb_ctx.on_error, jerr);
        if (env->ExceptionCheck()) {
            env->ExceptionClear();
        }
        if (jerr) {
            env->DeleteLocalRef(jerr);
        }
    }

    if (cb_ctx.cb_global) {
        env->DeleteGlobalRef(cb_ctx.cb_global);
    }

    return static_cast<jint>(rc);
}

extern "C" JNIEXPORT void JNICALL
Java_com_ghita_hueheritagemusic_AceStepNativeBridge_nativeCancelGeneration(JNIEnv * env, jobject thiz) {
    (void) env;
    (void) thiz;
    g_jni_cancelled.store(true, std::memory_order_release);
}

extern "C" JNIEXPORT void JNICALL
Java_com_ghita_hueheritagemusic_AceStepNativeBridge_nativeReleaseCache(JNIEnv * env, jobject thiz) {
    (void) env;
    (void) thiz;
    acestep_local_release_cache();
}
