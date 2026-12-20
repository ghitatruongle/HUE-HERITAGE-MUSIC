#pragma once

#include <stdbool.h>
#include <stdint.h>

#if defined(_WIN32)
#    if defined(ACESTEP_LOCAL_EXPORTS)
#        define ACESTEP_LOCAL_API __declspec(dllexport)
#    else
#        define ACESTEP_LOCAL_API
#    endif
#else
#    if defined(ACESTEP_LOCAL_EXPORTS)
#        define ACESTEP_LOCAL_API __attribute__((visibility("default")))
#    else
#        define ACESTEP_LOCAL_API
#    endif
#endif

#ifdef __cplusplus
extern "C" {
#endif

typedef void (*acestep_progress_cb)(const char * phase, double progress, const char * message, void * user_data);
typedef bool (*acestep_cancel_cb)(void * user_data);

typedef struct AceStepLocalRequest {
    const char * dit_path;
    const char * text_encoder_path;
    const char * vae_path;
    const char * src_audio_path;
    const char * out_wav_path;
    const char * caption;
    const char * lyrics;
    const char * vocal_language;
    const char * task_type;
    const char * solver;
    const char * device_override;
    double       duration_sec;
    int32_t      inference_steps;
    double       guidance_scale;
    double       shift;
    double       audio_cover_strength;
    double       cover_noise_strength;
    int64_t      seed;
    int32_t      vae_chunk;
    int32_t      vae_overlap;
    bool         stream_layers;
    bool         stream_nocache;
    bool         use_flash_attention;
    const char * backend_dir;
    int32_t      stream_group_size;
    double       cfg_end_ratio;
    bool         keep_warm;
    int32_t      bpm;
    const char * keyscale;
    const char * timesignature;
    bool         allow_cpu_fallback;
} AceStepLocalRequest;

typedef struct AceStepBackendProbeInfo {
    bool     has_gpu;
    bool     is_integrated_gpu;
    bool     vulkan_available;
    bool     metal_available;
    uint64_t vram_total_bytes;
    uint64_t vram_free_bytes;
    char     gpu_name[128];
    char     backend_name[32];
} AceStepBackendProbeInfo;

ACESTEP_LOCAL_API int acestep_probe_backend(const char * backend_dir, AceStepBackendProbeInfo * out_info);

ACESTEP_LOCAL_API int acestep_local_run(const AceStepLocalRequest * req,
                                        acestep_progress_cb         progress_cb,
                                        acestep_cancel_cb           cancel_cb,
                                        void *                      user_data,
                                        char *                      err_buf,
                                        int                         err_buf_len);

ACESTEP_LOCAL_API void acestep_local_release_cache(void);

#ifdef __cplusplus
}
#endif
