#include "acestep_bridge.h"

#include "audio-io.h"
#include "backend.h"
#include "dit.h"
#include "model-store.h"
#include "pipeline-synth.h"
#include "request.h"

#if defined(__APPLE__)
#    include <TargetConditionals.h>
#endif
#if defined(_WIN32)
#    ifndef WIN32_LEAN_AND_MEAN
#        define WIN32_LEAN_AND_MEAN
#    endif
#    ifndef NOMINMAX
#        define NOMINMAX
#    endif
#    include <windows.h>
#    include <sys/stat.h>
#else
#    include <sys/stat.h>
#endif

#include <atomic>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <exception>
#include <mutex>
#include <string>
#include <vector>

static std::mutex              g_bridge_mutex;
static std::mutex              g_probe_mutex;
static bool                    g_probe_cached = false;
static std::string             g_probe_cached_dir;
static AceStepBackendProbeInfo g_probe_cache = {};
static std::atomic<bool>       g_release_cache_pending{ false };

struct WarmEngineCache {
    ModelStore * store = nullptr;
    AceSynth *   ctx   = nullptr;
    std::string  store_key;
    std::string  ctx_key;
};

static WarmEngineCache g_warm_cache;

static void bridge_release_warm_cache_locked(void) {
    if (g_warm_cache.ctx) {
        ace_synth_free(g_warm_cache.ctx);
        g_warm_cache.ctx = nullptr;
    }
    if (g_warm_cache.store) {
        store_free(g_warm_cache.store);
        g_warm_cache.store = nullptr;
    }
    g_warm_cache.store_key.clear();
    g_warm_cache.ctx_key.clear();
}

extern "C" void acestep_local_release_cache(void) {
    g_release_cache_pending.store(true, std::memory_order_release);
    std::unique_lock<std::mutex> lock(g_bridge_mutex, std::try_to_lock);
    if (lock.owns_lock()) {
        g_release_cache_pending.store(false, std::memory_order_relaxed);
        bridge_release_warm_cache_locked();
    }
}

static std::string bridge_file_fingerprint(const std::string & path) {
    if (path.empty()) {
        return "";
    }
#if defined(_WIN32)
    int wlen = MultiByteToWideChar(CP_UTF8, 0, path.c_str(), -1, nullptr, 0);
    if (wlen <= 0) {
        return "";
    }
    std::wstring wpath((size_t) wlen, L'\0');
    MultiByteToWideChar(CP_UTF8, 0, path.c_str(), -1, &wpath[0], wlen);
    struct _stat64 st = {};
    if (_wstat64(wpath.c_str(), &st) != 0) {
        return "";
    }
    return std::to_string((long long) st.st_size) + ":" + std::to_string((long long) st.st_mtime);
#else
    struct stat st = {};
    if (stat(path.c_str(), &st) != 0) {
        return "";
    }
    return std::to_string((long long) st.st_size) + ":" + std::to_string((long long) st.st_mtime);
#endif
}

static bool bridge_atomic_rename(const std::string & tmp_path, const std::string & dst_path) {
#if defined(_WIN32)
    int wlen_src = MultiByteToWideChar(CP_UTF8, 0, tmp_path.c_str(), -1, nullptr, 0);
    int wlen_dst = MultiByteToWideChar(CP_UTF8, 0, dst_path.c_str(), -1, nullptr, 0);
    if (wlen_src <= 0 || wlen_dst <= 0) {
        return false;
    }
    std::wstring wsrc((size_t) wlen_src, L'\0');
    std::wstring wdst((size_t) wlen_dst, L'\0');
    MultiByteToWideChar(CP_UTF8, 0, tmp_path.c_str(), -1, &wsrc[0], wlen_src);
    MultiByteToWideChar(CP_UTF8, 0, dst_path.c_str(), -1, &wdst[0], wlen_dst);
    return MoveFileExW(wsrc.c_str(), wdst.c_str(), MOVEFILE_REPLACE_EXISTING | MOVEFILE_WRITE_THROUGH) != 0;
#else
    return rename(tmp_path.c_str(), dst_path.c_str()) == 0;
#endif
}

static void bridge_unlink_file(const std::string & path) {
    if (path.empty()) {
        return;
    }
#if defined(_WIN32)
    int wlen = MultiByteToWideChar(CP_UTF8, 0, path.c_str(), -1, nullptr, 0);
    if (wlen > 0) {
        std::wstring wpath((size_t) wlen, L'\0');
        MultiByteToWideChar(CP_UTF8, 0, path.c_str(), -1, &wpath[0], wlen);
        DeleteFileW(wpath.c_str());
    }
#else
    remove(path.c_str());
#endif
}

static void bridge_set_err(char * buf, int len, const char * msg) {
    if (!buf || len <= 0) {
        return;
    }
    if (!msg) {
        buf[0] = '\0';
        return;
    }
    snprintf(buf, (size_t) len, "%s", msg);
}

struct DitRuntimeOverrideGuard {
    DitRuntimeOverrideGuard(bool stream_layers, bool stream_nocache, int stream_group, int stream_prefetch,
                            double cfg_end_ratio) {
        int clipped_group = stream_group > 8 ? 8 : (stream_group > 0 ? stream_group : 1);
        int milli         = (int) (cfg_end_ratio * 1000.0 + 0.5);
        g_dit_stream_layers_override.store(stream_layers ? 1 : 0, std::memory_order_relaxed);
        g_dit_stream_nocache_override.store(stream_nocache ? 1 : 0, std::memory_order_relaxed);
        g_dit_stream_group_override.store(clipped_group, std::memory_order_relaxed);
        g_dit_stream_prefetch_override.store(stream_prefetch ? 1 : 0, std::memory_order_relaxed);
        g_dit_cfg_end_ratio_milli.store(milli, std::memory_order_relaxed);
    }
    ~DitRuntimeOverrideGuard() {
        g_dit_stream_layers_override.store(-1, std::memory_order_relaxed);
        g_dit_stream_nocache_override.store(-1, std::memory_order_relaxed);
        g_dit_stream_group_override.store(-1, std::memory_order_relaxed);
        g_dit_stream_prefetch_override.store(-1, std::memory_order_relaxed);
        g_dit_cfg_end_ratio_milli.store(-1, std::memory_order_relaxed);
    }
};

static void bridge_emit(acestep_progress_cb cb, void * user_data, const char * phase, double progress, const char * msg) {
    if (cb) {
        cb(phase ? phase : "", progress, msg ? msg : "", user_data);
    }
}

static bool bridge_file_exists(const char * path) {
    if (!path || path[0] == '\0') {
        return false;
    }
#if defined(_WIN32)
    int wlen = MultiByteToWideChar(CP_UTF8, 0, path, -1, nullptr, 0);
    if (wlen <= 0) {
        return false;
    }
    std::wstring wpath((size_t) wlen, L'\0');
    MultiByteToWideChar(CP_UTF8, 0, path, -1, &wpath[0], wlen);
    FILE * f = _wfopen(wpath.c_str(), L"rb");
#else
    FILE * f = fopen(path, "rb");
#endif
    if (!f) {
        return false;
    }
    fclose(f);
    return true;
}

static bool bridge_contains_ci(const char * haystack, const char * needle) {
    if (!haystack || !needle || needle[0] == '\0') {
        return false;
    }
    std::string h(haystack);
    std::string n(needle);
    for (size_t i = 0; i < h.size(); i++) {
        if (h[i] >= 'A' && h[i] <= 'Z') {
            h[i] = (char) (h[i] - 'A' + 'a');
        }
    }
    for (size_t i = 0; i < n.size(); i++) {
        if (n[i] >= 'A' && n[i] <= 'Z') {
            n[i] = (char) (n[i] - 'A' + 'a');
        }
    }
    return h.find(n) != std::string::npos;
}

struct DeviceOverrideGuard {
    std::string storage;
    ~DeviceOverrideGuard() {
        g_backend_device = nullptr;
    }
};

struct DitProgressBridgeCtx {
    acestep_progress_cb cb;
    void *              ud;
};

struct DitProgressCallbackGuard {
    ~DitProgressCallbackGuard() {
        ace_synth_set_dit_progress_callback(nullptr, nullptr);
    }
};

struct VaeProgressCallbackGuard {
    ~VaeProgressCallbackGuard() {
        ace_synth_set_vae_progress_callback(nullptr, nullptr);
    }
};

struct PhaseProgressCallbackGuard {
    ~PhaseProgressCallbackGuard() {
        ace_synth_set_phase_progress_callback(nullptr, nullptr);
    }
};

struct VaeCancelCallbackGuard {
    ~VaeCancelCallbackGuard() {
        ace_synth_set_vae_cancel_callback(nullptr, nullptr);
    }
};

static void bridge_on_phase_progress(const char * phase, double progress, void * raw_ud) {
    DitProgressBridgeCtx * pctx = static_cast<DitProgressBridgeCtx *>(raw_ud);
    if (!pctx || !pctx->cb) {
        return;
    }
    bridge_emit(pctx->cb, pctx->ud, phase ? phase : "", progress, phase ? phase : "");
}

static bool bridge_is_software_gpu(const char * dev_name, const char * dev_desc) {
    return bridge_contains_ci(dev_name, "llvmpipe") ||
           bridge_contains_ci(dev_desc, "llvmpipe") ||
           bridge_contains_ci(dev_name, "swiftshader") ||
           bridge_contains_ci(dev_desc, "swiftshader") ||
           bridge_contains_ci(dev_desc, "microsoft basic render driver") ||
           bridge_contains_ci(dev_name, "lavapipe") ||
           bridge_contains_ci(dev_desc, "lavapipe") ||
           bridge_contains_ci(dev_desc, "software rasterizer");
}

static void bridge_on_dit_progress(int step, int total_steps, int layer, int total_layers, void * raw_ud) {
    DitProgressBridgeCtx * pctx = static_cast<DitProgressBridgeCtx *>(raw_ud);
    if (!pctx || !pctx->cb || total_steps <= 0 || total_layers <= 0) {
        return;
    }
    double frac = ((double) (step - 1) + (double) layer / (double) total_layers) / (double) total_steps;
    if (frac < 0.0) frac = 0.0;
    if (frac > 1.0) frac = 1.0;
    double overall = 0.15 + 0.70 * frac;
    char   msg[64];
    snprintf(msg, sizeof(msg), "dit_step:%d/%d:%d/%d", step, total_steps, layer, total_layers);
    bridge_emit(pctx->cb, pctx->ud, "dit_step", overall, msg);
}

static void bridge_on_vae_progress(int tile, int total_tiles, void * raw_ud) {
    DitProgressBridgeCtx * pctx = static_cast<DitProgressBridgeCtx *>(raw_ud);
    if (!pctx || !pctx->cb || total_tiles <= 0) {
        return;
    }
    double frac = (double) tile / (double) total_tiles;
    if (frac < 0.0) frac = 0.0;
    if (frac > 1.0) frac = 1.0;
    double overall = 0.86 + 0.08 * frac;
    char   msg[64];
    snprintf(msg, sizeof(msg), "vae_tile:%d/%d", tile, total_tiles);
    bridge_emit(pctx->cb, pctx->ud, "vae_decoding", overall, msg);
}

extern "C" int acestep_probe_backend(const char * backend_dir, AceStepBackendProbeInfo * out_info) {
    if (!out_info) {
        return 1;
    }
    memset(out_info, 0, sizeof(*out_info));
    try {
        std::lock_guard<std::mutex> lock(g_probe_mutex);
        std::string                 req_dir = backend_dir ? backend_dir : "";
        if (g_probe_cached && (req_dir == g_probe_cached_dir || req_dir.empty())) {
            *out_info = g_probe_cache;
            return 0;
        }
        if (!req_dir.empty()) {
            backend_set_search_dir(req_dir.c_str());
        }
        backend_load();

        ggml_backend_dev_t best_gpu       = nullptr;
        size_t             best_gpu_vram  = 0;
        ggml_backend_dev_t best_igpu      = nullptr;
        size_t             best_igpu_vram = 0;
        size_t             n_devs         = ggml_backend_dev_count();
        for (size_t i = 0; i < n_devs; i++) {
            ggml_backend_dev_t       dev      = ggml_backend_dev_get(i);
            enum ggml_backend_dev_type dtype    = ggml_backend_dev_type(dev);
            const char *               dev_name = ggml_backend_dev_name(dev);
            const char *               dev_desc = ggml_backend_dev_description(dev);
            if (bridge_is_software_gpu(dev_name, dev_desc)) {
                continue;
            }
            size_t free_b  = 0;
            size_t total_b = 0;
            ggml_backend_dev_memory(dev, &free_b, &total_b);
            if (dtype == GGML_BACKEND_DEVICE_TYPE_GPU) {
                if (!best_gpu || total_b > best_gpu_vram) {
                    best_gpu      = dev;
                    best_gpu_vram = total_b;
                }
            } else if (dtype == GGML_BACKEND_DEVICE_TYPE_IGPU) {
                if (!best_igpu || total_b > best_igpu_vram) {
                    best_igpu      = dev;
                    best_igpu_vram = total_b;
                }
            }
        }

        ggml_backend_dev_t picked = best_gpu ? best_gpu : best_igpu;
        if (picked) {
            const char *       dev_name = ggml_backend_dev_name(picked);
            const char *       dev_desc = ggml_backend_dev_description(picked);
            ggml_backend_reg_t reg      = ggml_backend_dev_backend_reg(picked);
            const char *       reg_name = reg ? ggml_backend_reg_name(reg) : "";
            size_t             free_b   = 0;
            size_t             total_b  = 0;
            ggml_backend_dev_memory(picked, &free_b, &total_b);

            out_info->has_gpu           = true;
            out_info->is_integrated_gpu = (ggml_backend_dev_type(picked) == GGML_BACKEND_DEVICE_TYPE_IGPU);
            out_info->vulkan_available  = bridge_contains_ci(dev_name, "vulkan") || bridge_contains_ci(reg_name, "vulkan");
            out_info->metal_available   = bridge_contains_ci(dev_name, "mtl") || bridge_contains_ci(reg_name, "metal");
            out_info->vram_total_bytes  = (uint64_t) total_b;
            out_info->vram_free_bytes   = (uint64_t) free_b;
            if (dev_desc && dev_desc[0] != '\0') {
                snprintf(out_info->gpu_name, sizeof(out_info->gpu_name), "%s", dev_desc);
            } else if (dev_name) {
                snprintf(out_info->gpu_name, sizeof(out_info->gpu_name), "%s", dev_name);
            }
            if (dev_name && dev_name[0] != '\0') {
                snprintf(out_info->backend_name, sizeof(out_info->backend_name), "%s", dev_name);
            }
        } else {
            snprintf(out_info->backend_name, sizeof(out_info->backend_name), "CPU");
        }
        g_probe_cache      = *out_info;
        g_probe_cached_dir = req_dir;
        g_probe_cached     = true;
        return 0;
    } catch (...) {
        snprintf(out_info->backend_name, sizeof(out_info->backend_name), "CPU");
        return 1;
    }
}

extern "C" int acestep_local_run(const AceStepLocalRequest * req,
                                 acestep_progress_cb         progress_cb,
                                 acestep_cancel_cb           cancel_cb,
                                 void *                      user_data,
                                 char *                      err_buf,
                                 int                         err_buf_len) {
    bridge_set_err(err_buf, err_buf_len, "");
    if (!req) {
        bridge_set_err(err_buf, err_buf_len, "missing request");
        return 1;
    }

    try {
        std::lock_guard<std::mutex> lock(g_bridge_mutex);
        if (g_release_cache_pending.exchange(false, std::memory_order_acquire)) {
            bridge_release_warm_cache_locked();
        }
        struct PendingReleaseGuard {
            ~PendingReleaseGuard() {
                if (g_release_cache_pending.exchange(false, std::memory_order_acquire)) {
                    bridge_release_warm_cache_locked();
                }
            }
        } pending_release_guard;
        DeviceOverrideGuard device_guard;

        const std::string dit_path          = req->dit_path ? req->dit_path : "";
        const std::string text_encoder_path = req->text_encoder_path ? req->text_encoder_path : "";
        const std::string vae_path          = req->vae_path ? req->vae_path : "";
        const std::string src_audio_path    = req->src_audio_path ? req->src_audio_path : "";
        const std::string out_wav_path      = req->out_wav_path ? req->out_wav_path : "";
        const std::string caption           = req->caption ? req->caption : "";
        const std::string lyrics            = req->lyrics ? req->lyrics : "";
        const std::string vocal_language =
            (req->vocal_language && req->vocal_language[0] != '\0') ? req->vocal_language : "vi";
        const std::string task_type_arg   = req->task_type ? req->task_type : "";
        const std::string solver          = (req->solver && req->solver[0] != '\0') ? req->solver : "euler";
        const std::string device_override = req->device_override ? req->device_override : "";
        const std::string backend_dir     = req->backend_dir ? req->backend_dir : "";
        const std::string keyscale        = req->keyscale ? req->keyscale : "";
        const std::string timesignature   = req->timesignature ? req->timesignature : "";
        const int32_t     bpm             = req->bpm > 0 ? req->bpm : 0;
        const bool        allow_cpu_fb    = req->allow_cpu_fallback;
        const double      duration_sec    = req->duration_sec;
        const int32_t     inference_steps = req->inference_steps;
        const double      guidance_scale  = req->guidance_scale;
        const double      shift           = req->shift;
        const double      audio_cover_str = req->audio_cover_strength;
        const double      cover_noise_str = req->cover_noise_strength;
        const int64_t     seed            = req->seed;
        const int32_t     vae_chunk       = req->vae_chunk;
        const int32_t     vae_overlap     = req->vae_overlap;
        const bool        stream_layers     = req->stream_layers;
        const bool        stream_nocache    = req->stream_nocache;
        const bool        use_fa            = req->use_flash_attention;
        const int32_t     stream_group_size = req->stream_group_size > 0 ? req->stream_group_size : 1;
        const double      cfg_end_ratio     = (req->cfg_end_ratio > 0.0 && req->cfg_end_ratio <= 1.0)
                                                  ? req->cfg_end_ratio
                                                  : 1.0;
        const bool        keep_warm         = req->keep_warm && !stream_layers;

        if (!bridge_file_exists(dit_path.c_str()) || !bridge_file_exists(text_encoder_path.c_str()) ||
            !bridge_file_exists(vae_path.c_str())) {
            bridge_set_err(err_buf, err_buf_len, "missing required model file");
            return 1;
        }
        if (out_wav_path.empty()) {
            bridge_set_err(err_buf, err_buf_len, "missing output wav path");
            return 1;
        }
        if (cancel_cb && cancel_cb(user_data)) {
            bridge_set_err(err_buf, err_buf_len, "cancelled");
            return 2;
        }

        DitRuntimeOverrideGuard dit_override_guard(stream_layers, stream_nocache, stream_group_size, 1, cfg_end_ratio);

        if (!backend_dir.empty()) {
            backend_set_search_dir(backend_dir.c_str());
        }
        backend_load();

        std::vector<float> src_interleaved;
        int                src_len = 0;
        if (!src_audio_path.empty()) {
            bridge_emit(progress_cb, user_data, "loading_audio", 0.04, "loading_audio");
            int     t_audio = 0;
            float * planar  = audio_read_48k_bounded(src_audio_path.c_str(), &t_audio, 78);
            if (!planar || t_audio <= 0) {
                if (planar) free(planar);
                bridge_set_err(err_buf, err_buf_len, "failed to decode source audio");
                return 1;
            }
            const int orig_t            = t_audio;
            const int max_cover_samples = 78 * 48000;
            const int cap_t             = orig_t > max_cover_samples ? max_cover_samples : orig_t;
            src_interleaved.resize((size_t) cap_t * 2);
            for (int i = 0; i < cap_t; i++) {
                src_interleaved[(size_t) 2 * (size_t) i]     = planar[i];
                src_interleaved[(size_t) 2 * (size_t) i + 1] = planar[orig_t + i];
            }
            free(planar);
            src_len = cap_t;
        }

        if (cancel_cb && cancel_cb(user_data)) {
            bridge_set_err(err_buf, err_buf_len, "cancelled");
            return 2;
        }

        AceRequest ar;
        request_init(&ar);
        ar.caption              = caption;
        ar.lyrics               = lyrics;
        ar.vocal_language       = vocal_language;
        ar.task_type            = !task_type_arg.empty() ? task_type_arg : (src_len > 0 ? "cover" : "text2music");
        ar.solver               = solver;
        ar.duration             = (duration_sec > 0.0) ? (float) duration_sec : 30.0f;
        ar.inference_steps      = (inference_steps > 0) ? inference_steps : 32;
        ar.guidance_scale       = (guidance_scale > 0.0) ? (float) guidance_scale : 4.0f;
        ar.shift                = (shift > 0.0) ? (float) shift : 3.0f;
        ar.audio_cover_strength = (float) audio_cover_str;
        ar.cover_noise_strength = (float) cover_noise_str;
        ar.seed                 = seed;
        ar.bpm                  = bpm;
        ar.keyscale             = keyscale;
        ar.timesignature        = timesignature;
        ar.peak_clip            = 0;
        ar.output_format        = "wav16";
        ar.synth_batch_size     = 1;
        request_resolve_seed(&ar);

        struct RunAttempt {
            std::string dev;
            bool        use_fa;
            bool        force_cpu;
        };
        std::vector<RunAttempt> attempts;
#if defined(__APPLE__) && TARGET_OS_SIMULATOR
        attempts.push_back({ "CPU", false, true });
#else
        bool req_cpu = (device_override == "CPU");
        attempts.push_back({ device_override, !req_cpu && use_fa, req_cpu });
        if (!req_cpu && use_fa) {
            attempts.push_back({ device_override, false, false });
        }
        if (allow_cpu_fb && !req_cpu) {
            attempts.push_back({ "CPU", false, true });
        }
#endif

        const std::string fp_dit = bridge_file_fingerprint(dit_path);
        const std::string fp_te  = bridge_file_fingerprint(text_encoder_path);
        const std::string fp_vae = bridge_file_fingerprint(vae_path);

        int         final_rc = 1;
        std::string last_err = "dit generation failed";

        for (size_t ai = 0; ai < attempts.size(); ai++) {
            const RunAttempt & att = attempts[ai];
            if (!att.dev.empty()) {
                device_guard.storage = att.dev;
                if (!backend_set_device(device_guard.storage.c_str())) {
                    last_err = "requested compute device not available";
                    continue;
                }
            } else {
                device_guard.storage.clear();
                g_backend_device = nullptr;
            }

            if (ai > 0) {
                bridge_release_warm_cache_locked();
                bridge_emit(progress_cb, user_data, "retrying_fallback", 0.06,
                            att.force_cpu ? "cpu_fallback" : "no_fa_fallback");
            }

            AceSynthParams params;
            ace_synth_default_params(&params);
            params.text_encoder_path = text_encoder_path.c_str();
            params.dit_path          = dit_path.c_str();
            params.vae_path          = vae_path.c_str();
            params.use_fa            = !att.force_cpu && att.use_fa;
            params.use_batch_cfg     = true;
            params.vae_chunk         = (vae_chunk > 0) ? vae_chunk : 256;
            params.vae_overlap       = (vae_overlap >= 0) ? vae_overlap : 64;

            bridge_emit(progress_cb, user_data, "loading_models", 0.08, "loading_models");

            struct EngineGuard {
                ModelStore * store           = nullptr;
                AceSynth *   ctx             = nullptr;
                bool         owns_pair       = true;
                bool         invalidate_warm = false;
                ~EngineGuard() {
                    if (owns_pair) {
                        if (ctx) ace_synth_free(ctx);
                        if (store) store_free(store);
                    } else if (invalidate_warm) {
                        bridge_release_warm_cache_locked();
                    }
                }
            } eg;

            std::string store_key = dit_path + "#" + fp_dit + "|" + text_encoder_path + "#" + fp_te + "|" +
                                    vae_path + "#" + fp_vae + "|" + att.dev + "|" + backend_dir + "|" +
                                    (params.use_fa ? "1" : "0");
            std::string ctx_key = store_key + "|" + std::to_string(params.vae_chunk) + "|" +
                                  std::to_string(params.vae_overlap);

            if (keep_warm && ai == 0) {
                if (g_warm_cache.store && g_warm_cache.store_key == store_key) {
                    eg.store     = g_warm_cache.store;
                    eg.owns_pair = false;
                    if (g_warm_cache.ctx && g_warm_cache.ctx_key == ctx_key) {
                        eg.ctx = g_warm_cache.ctx;
                    } else {
                        if (g_warm_cache.ctx) {
                            ace_synth_free(g_warm_cache.ctx);
                            g_warm_cache.ctx = nullptr;
                            g_warm_cache.ctx_key.clear();
                        }
                        eg.ctx = ace_synth_load(eg.store, &params);
                        if (!eg.ctx) {
                            bridge_release_warm_cache_locked();
                            last_err = "failed to load synthesis models";
                            final_rc = 1;
                            continue;
                        }
                        g_warm_cache.ctx     = eg.ctx;
                        g_warm_cache.ctx_key = ctx_key;
                    }
                } else {
                    bridge_release_warm_cache_locked();
                    eg.store = store_create(EVICT_NEVER);
                    if (!eg.store) {
                        last_err = "failed to create model store";
                        final_rc = 1;
                        continue;
                    }
                    eg.ctx = ace_synth_load(eg.store, &params);
                    if (!eg.ctx) {
                        store_free(eg.store);
                        eg.store = nullptr;
                        last_err = "failed to load synthesis models";
                        final_rc = 1;
                        continue;
                    }
                    g_warm_cache.store     = eg.store;
                    g_warm_cache.ctx       = eg.ctx;
                    g_warm_cache.store_key = store_key;
                    g_warm_cache.ctx_key   = ctx_key;
                    eg.owns_pair           = false;
                }
                eg.invalidate_warm = true;
            } else {
                bridge_release_warm_cache_locked();
                eg.store = store_create(EVICT_STRICT);
                if (!eg.store) {
                    last_err = "failed to create model store";
                    final_rc = 1;
                    continue;
                }
                eg.ctx = ace_synth_load(eg.store, &params);
                if (!eg.ctx) {
                    store_free(eg.store);
                    eg.store = nullptr;
                    last_err = "failed to load synthesis models";
                    final_rc = 1;
                    continue;
                }
            }

            bridge_emit(progress_cb, user_data, "encoding_and_dit", 0.15, "encoding_and_dit");

            DitProgressBridgeCtx       dit_prog_ctx{ progress_cb, user_data };
            DitProgressCallbackGuard   dit_prog_guard;
            PhaseProgressCallbackGuard phase_prog_guard;
            VaeCancelCallbackGuard     vae_cancel_guard;
            ace_synth_set_dit_progress_callback(bridge_on_dit_progress, &dit_prog_ctx);
            ace_synth_set_phase_progress_callback(bridge_on_phase_progress, &dit_prog_ctx);
            ace_synth_set_vae_cancel_callback(cancel_cb, user_data);

            struct JobGuard {
                AceSynthJob * job = nullptr;
                ~JobGuard() {
                    if (job) {
                        ace_synth_job_free(job);
                        job = nullptr;
                    }
                }
            } job_guard;

            job_guard.job = ace_synth_job_run_dit(
                eg.ctx, &ar, src_interleaved.empty() ? nullptr : src_interleaved.data(), src_len,
                nullptr, 0, nullptr, 0, nullptr, 0, 1, cancel_cb, user_data);

            ace_synth_set_dit_progress_callback(nullptr, nullptr);
            ace_synth_set_phase_progress_callback(nullptr, nullptr);

            if (!job_guard.job) {
                bool was_cancelled = cancel_cb && cancel_cb(user_data);
                eg.invalidate_warm = !was_cancelled;
                if (was_cancelled) {
                    bridge_set_err(err_buf, err_buf_len, "cancelled");
                    return 2;
                }
                last_err = "dit generation failed";
                final_rc = 1;
                continue;
            }

            if (cancel_cb && cancel_cb(user_data)) {
                eg.invalidate_warm = false;
                bridge_set_err(err_buf, err_buf_len, "cancelled");
                return 2;
            }

            bridge_emit(progress_cb, user_data, "vae_decoding", 0.86, "vae_decoding");

            VaeProgressCallbackGuard vae_prog_guard;
            ace_synth_set_vae_progress_callback(bridge_on_vae_progress, &dit_prog_ctx);

            struct AudioGuard {
                AceAudio out = {};
                ~AudioGuard() {
                    ace_audio_free(&out);
                }
            } audio_guard;

            int vae_rc = ace_synth_job_run_vae(eg.ctx, job_guard.job, &audio_guard.out, cancel_cb, user_data);
            ace_synth_set_vae_progress_callback(nullptr, nullptr);
            ace_synth_set_vae_cancel_callback(nullptr, nullptr);
            ace_synth_job_free(job_guard.job);
            job_guard.job = nullptr;

            if (vae_rc != 0 || !audio_guard.out.samples || audio_guard.out.n_samples <= 0) {
                bool was_cancelled = cancel_cb && cancel_cb(user_data);
                eg.invalidate_warm = !was_cancelled;
                if (was_cancelled) {
                    bridge_set_err(err_buf, err_buf_len, "cancelled");
                    return 2;
                }
                last_err = "vae decode failed";
                final_rc = 1;
                continue;
            }

            bridge_emit(progress_cb, user_data, "saving_wav", 0.94, "saving_wav");

            audio_normalize(audio_guard.out.samples, audio_guard.out.n_samples * 2, 0);
            for (int i = 0; i < audio_guard.out.n_samples * 2; i++) {
                audio_guard.out.samples[i] *= 0.8912509f;
            }
            const std::string tmp_wav_path = out_wav_path + ".tmp";
            bool wrote = audio_write_wav(tmp_wav_path.c_str(), audio_guard.out.samples,
                                         audio_guard.out.n_samples, 48000, WAV_S16);

            ace_audio_free(&audio_guard.out);
            eg.invalidate_warm = false;

            if (!wrote) {
                bridge_unlink_file(tmp_wav_path);
                bridge_set_err(err_buf, err_buf_len, "failed to write output wav");
                return 1;
            }
            if (!bridge_atomic_rename(tmp_wav_path, out_wav_path)) {
                bridge_unlink_file(tmp_wav_path);
                bridge_set_err(err_buf, err_buf_len, "failed to finalize output wav");
                return 1;
            }

            std::vector<float>().swap(src_interleaved);
            bridge_emit(progress_cb, user_data, "done", 1.0, "done");
            return 0;
        }

        std::vector<float>().swap(src_interleaved);
        bridge_set_err(err_buf, err_buf_len, last_err.c_str());
        return final_rc;
    } catch (const std::exception & e) {
        bridge_set_err(err_buf, err_buf_len, e.what());
        return 1;
    } catch (...) {
        bridge_set_err(err_buf, err_buf_len, "unexpected native error");
        return 1;
    }
}
