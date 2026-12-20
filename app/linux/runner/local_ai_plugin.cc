#include "local_ai_plugin.h"

#include "acestep_bridge.h"

#include <dlfcn.h>
#include <errno.h>
#include <limits.h>
#include <sys/stat.h>
#include <sys/statvfs.h>
#include <sys/utsname.h>
#include <sys/wait.h>
#include <unistd.h>

#include <atomic>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <memory>
#include <mutex>
#include <string>
#include <thread>

namespace {

using ProbeBackendFn = int (*)(const char*, AceStepBackendProbeInfo*);
using LocalRunFn = int (*)(const AceStepLocalRequest*,
                           acestep_progress_cb,
                           acestep_cancel_cb,
                           void*,
                           char*,
                           int);
using ReleaseCacheFn = void (*)();

struct PluginState {
  FlMethodChannel* method_channel = nullptr;
  FlEventChannel* event_channel = nullptr;
  void* so_handle = nullptr;
  ProbeBackendFn probe_fn = nullptr;
  LocalRunFn run_fn = nullptr;
  ReleaseCacheFn release_cache_fn = nullptr;
  std::string lib_dir;
  std::string so_load_error;
  GtkApplication* gtk_app = nullptr;
  GtkWindow* gtk_window = nullptr;
  guint inhibit_cookie = 0;
  int idle_refcount = 0;
  std::thread probe_thread;

  std::mutex sink_mutex;
  bool listening = false;

  std::mutex state_mutex;
  std::string active_task_id;
  std::atomic<bool> cancelled{false};
  std::atomic<bool> alive{true};
  std::thread worker;
};

struct IdleEventPayload {
  std::shared_ptr<PluginState> state;
  std::string task_id;
  std::string status;
  std::string phase;
  std::string message;
  std::string reason;
  std::string local_file_path;
  double progress = 0.0;
  bool has_progress = false;
};

struct WorkerRunContext {
  std::shared_ptr<PluginState> state;
  std::string task_id;
};

std::shared_ptr<PluginState> g_plugin_state;

std::string ReadExeDir() {
  char buf[PATH_MAX];
  ssize_t n = readlink("/proc/self/exe", buf, sizeof(buf) - 1);
  if (n <= 0) {
    return "";
  }
  buf[n] = '\0';
  std::string full(buf);
  size_t pos = full.find_last_of('/');
  if (pos == std::string::npos) {
    return "";
  }
  return full.substr(0, pos);
}

void EnsureDirectoriesForFile(const std::string& file_path) {
  size_t slash = file_path.find_last_of('/');
  if (slash == std::string::npos) {
    return;
  }
  std::string dir = file_path.substr(0, slash);
  for (size_t i = 1; i <= dir.size(); i++) {
    if (i == dir.size() || dir[i] == '/') {
      std::string sub = dir.substr(0, i);
      if (!sub.empty()) {
        mkdir(sub.c_str(), 0755);
      }
    }
  }
}

struct ProbeReplyPayload {
  std::shared_ptr<PluginState> state;
  FlMethodCall* method_call = nullptr;
  FlValue* value = nullptr;
};

bool IsDirectAudioExt(const std::string& path) {
  size_t dot = path.find_last_of('.');
  if (dot == std::string::npos) {
    return false;
  }
  std::string ext = path.substr(dot);
  for (char& c : ext) {
    if (c >= 'A' && c <= 'Z') {
      c = static_cast<char>(c - 'A' + 'a');
    }
  }
  return ext == ".wav" || ext == ".mp3";
}

std::string TryTranscodeToWav48kLinux(const std::string& src_path,
                                      const std::string& task_id) {
  if (src_path.empty() || IsDirectAudioExt(src_path)) {
    return "";
  }
  const char* tmp_env = getenv("TMPDIR");
  std::string tmp_dir = (tmp_env && tmp_env[0] != '\0') ? tmp_env : "/tmp";
  std::string out_path = tmp_dir + "/hhm_cov_" + task_id + ".wav";
  pid_t pid = fork();
  if (pid < 0) {
    return "";
  }
  if (pid == 0) {
    execlp("ffmpeg", "ffmpeg", "-y", "-hide_banner", "-loglevel", "error", "-i",
           src_path.c_str(), "-t", "78", "-ar", "48000", "-ac", "2", "-c:a",
           "pcm_s16le", out_path.c_str(), static_cast<char*>(nullptr));
    _exit(127);
  }
  int status = 0;
  while (waitpid(pid, &status, 0) < 0) {
    if (errno != EINTR) {
      unlink(out_path.c_str());
      return "";
    }
  }
  if (WIFEXITED(status) && WEXITSTATUS(status) == 0 &&
      access(out_path.c_str(), R_OK) == 0) {
    return out_path;
  }
  unlink(out_path.c_str());
  return "";
}

void EnsureSoLoaded(PluginState* state) {
  if (!state || state->so_handle != nullptr || state->lib_dir.empty()) {
    return;
  }
  std::string so_path = state->lib_dir + "/libacestep_local.so";
  if (access(so_path.c_str(), R_OK) != 0) {
    state->so_load_error = "libacestep_local.so not found";
    return;
  }
  dlerror();
  void* handle = dlopen(so_path.c_str(), RTLD_NOW | RTLD_LOCAL);
  if (!handle) {
    const char* err = dlerror();
    state->so_load_error = err ? std::string(err) : "dlopen failed";
    return;
  }
  void* run_sym = dlsym(handle, "acestep_local_run");
  void* probe_sym = dlsym(handle, "acestep_probe_backend");
  void* release_sym = dlsym(handle, "acestep_local_release_cache");
  if (!run_sym || !probe_sym) {
    state->so_load_error = "Missing required exports in libacestep_local.so";
    dlclose(handle);
    return;
  }
  ProbeBackendFn pfn = nullptr;
  LocalRunFn rfn = nullptr;
  ReleaseCacheFn relfn = nullptr;
  memcpy(&pfn, &probe_sym, sizeof(pfn));
  memcpy(&rfn, &run_sym, sizeof(rfn));
  if (release_sym) {
    memcpy(&relfn, &release_sym, sizeof(relfn));
  }
  state->so_load_error.clear();
  state->so_handle = handle;
  state->probe_fn = pfn;
  state->run_fn = rfn;
  state->release_cache_fn = relfn;
}

std::string GetStringArg(FlValue* map,
                         const char* key,
                         const std::string& def = "") {
  if (!map || fl_value_get_type(map) != FL_VALUE_TYPE_MAP) {
    return def;
  }
  FlValue* v = fl_value_lookup_string(map, key);
  if (v && fl_value_get_type(v) == FL_VALUE_TYPE_STRING) {
    const gchar* s = fl_value_get_string(v);
    return s ? std::string(s) : def;
  }
  return def;
}

double GetDoubleArg(FlValue* map, const char* key, double def) {
  if (!map || fl_value_get_type(map) != FL_VALUE_TYPE_MAP) {
    return def;
  }
  FlValue* v = fl_value_lookup_string(map, key);
  if (!v) {
    return def;
  }
  FlValueType t = fl_value_get_type(v);
  if (t == FL_VALUE_TYPE_FLOAT) {
    return fl_value_get_float(v);
  }
  if (t == FL_VALUE_TYPE_INT) {
    return static_cast<double>(fl_value_get_int(v));
  }
  return def;
}

int64_t GetInt64Arg(FlValue* map, const char* key, int64_t def) {
  if (!map || fl_value_get_type(map) != FL_VALUE_TYPE_MAP) {
    return def;
  }
  FlValue* v = fl_value_lookup_string(map, key);
  if (!v) {
    return def;
  }
  FlValueType t = fl_value_get_type(v);
  if (t == FL_VALUE_TYPE_INT) {
    return fl_value_get_int(v);
  }
  if (t == FL_VALUE_TYPE_FLOAT) {
    return static_cast<int64_t>(fl_value_get_float(v));
  }
  return def;
}

bool GetBoolArg(FlValue* map,
                const char* key,
                bool def,
                bool* found = nullptr) {
  if (found) {
    *found = false;
  }
  if (!map || fl_value_get_type(map) != FL_VALUE_TYPE_MAP) {
    return def;
  }
  FlValue* v = fl_value_lookup_string(map, key);
  if (v && fl_value_get_type(v) == FL_VALUE_TYPE_BOOL) {
    if (found) {
      *found = true;
    }
    return fl_value_get_bool(v);
  }
  return def;
}

void ReadMemInfo(double* out_ram_gb, double* out_avail_mb) {
  *out_ram_gb = 0.0;
  *out_avail_mb = 0.0;
  FILE* f = fopen("/proc/meminfo", "r");
  if (!f) {
    return;
  }
  char line[256];
  unsigned long long mem_total_kb = 0;
  unsigned long long mem_avail_kb = 0;
  while (fgets(line, sizeof(line), f)) {
    unsigned long long val = 0;
    if (sscanf(line, "MemTotal: %llu kB", &val) == 1) {
      mem_total_kb = val;
    } else if (sscanf(line, "MemAvailable: %llu kB", &val) == 1) {
      mem_avail_kb = val;
    }
  }
  fclose(f);
  *out_ram_gb = static_cast<double>(mem_total_kb) / (1024.0 * 1024.0);
  *out_avail_mb = static_cast<double>(mem_avail_kb) / 1024.0;
}

std::string ReadCpuModel() {
  FILE* f = fopen("/proc/cpuinfo", "r");
  if (!f) {
    return "x86_64 CPU";
  }
  char line[512];
  std::string out;
  while (fgets(line, sizeof(line), f)) {
    if (strncmp(line, "model name", 10) == 0 ||
        strncmp(line, "Model", 5) == 0 ||
        strncmp(line, "Hardware", 8) == 0) {
      const char* colon = strchr(line, ':');
      if (colon) {
        std::string raw(colon + 1);
        size_t s = raw.find_first_not_of(" \t\r\n");
        size_t e = raw.find_last_not_of(" \t\r\n");
        if (s != std::string::npos && e != std::string::npos) {
          out = raw.substr(s, e - s + 1);
          break;
        }
      }
    }
  }
  fclose(f);
  return out.empty() ? "x86_64 CPU" : out;
}

double ReadFreeDiskGb() {
  std::string probe_path;
  const char* xdg = getenv("XDG_DATA_HOME");
  if (xdg && xdg[0] != '\0') {
    probe_path = xdg;
  } else {
    const char* home = getenv("HOME");
    if (home && home[0] != '\0') {
      probe_path = std::string(home) + "/.local/share";
    }
  }
  if (probe_path.empty() || access(probe_path.c_str(), F_OK) != 0) {
    const char* home = getenv("HOME");
    probe_path = (home && home[0] != '\0') ? home : "/";
  }
  struct statvfs st = {};
  if (statvfs(probe_path.c_str(), &st) != 0) {
    return 0.0;
  }
  unsigned long long avail =
      static_cast<unsigned long long>(st.f_bavail) *
      static_cast<unsigned long long>(st.f_frsize);
  return static_cast<double>(avail) / (1024.0 * 1024.0 * 1024.0);
}

bool HasSystemVulkanLoader() {
  const char* paths[] = {
      "/usr/lib/x86_64-linux-gnu/libvulkan.so.1",
      "/usr/lib64/libvulkan.so.1",
      "/usr/lib/libvulkan.so.1",
      "/usr/lib/aarch64-linux-gnu/libvulkan.so.1",
  };
  for (size_t i = 0; i < sizeof(paths) / sizeof(paths[0]); i++) {
    if (access(paths[i], F_OK) == 0) {
      return true;
    }
  }
  return false;
}

gboolean DeliverIdleEvent(gpointer user_data) {
  std::unique_ptr<IdleEventPayload> p(
      static_cast<IdleEventPayload*>(user_data));
  if (!p || !p->state || !p->state->alive.load()) {
    return G_SOURCE_REMOVE;
  }
  std::lock_guard<std::mutex> lock(p->state->sink_mutex);
  if (!p->state->listening || !p->state->event_channel) {
    return G_SOURCE_REMOVE;
  }
  g_autoptr(FlValue) map = fl_value_new_map();
  fl_value_set_string_take(map, "taskId",
                           fl_value_new_string(p->task_id.c_str()));
  fl_value_set_string_take(map, "status",
                           fl_value_new_string(p->status.c_str()));
  if (!p->phase.empty()) {
    fl_value_set_string_take(map, "phase",
                             fl_value_new_string(p->phase.c_str()));
  }
  if (!p->message.empty()) {
    fl_value_set_string_take(map, "message",
                             fl_value_new_string(p->message.c_str()));
  }
  if (!p->reason.empty()) {
    fl_value_set_string_take(map, "reason",
                             fl_value_new_string(p->reason.c_str()));
  }
  if (!p->local_file_path.empty()) {
    fl_value_set_string_take(
        map, "localFilePath", fl_value_new_string(p->local_file_path.c_str()));
  }
  if (p->has_progress) {
    fl_value_set_string_take(map, "progress",
                             fl_value_new_float(p->progress));
  }
  fl_event_channel_send(p->state->event_channel, map, nullptr, nullptr);
  return G_SOURCE_REMOVE;
}

void PostEventFromWorker(const std::shared_ptr<PluginState>& state,
                         const std::string& task_id,
                         const std::string& status,
                         const std::string& phase,
                         double progress,
                         bool has_progress,
                         const std::string& message,
                         const std::string& reason,
                         const std::string& local_path) {
  if (!state || !state->alive.load()) {
    return;
  }
  auto* payload = new IdleEventPayload();
  payload->state = state;
  payload->task_id = task_id;
  payload->status = status;
  payload->phase = phase;
  payload->message = message;
  payload->reason = reason;
  payload->local_file_path = local_path;
  payload->progress = progress;
  payload->has_progress = has_progress;
  g_idle_add(DeliverIdleEvent, payload);
}

void OnBridgeProgress(const char* phase,
                      double progress,
                      const char* message,
                      void* user_data) {
  auto* ctx = static_cast<WorkerRunContext*>(user_data);
  if (!ctx || !ctx->state) {
    return;
  }
  PostEventFromWorker(ctx->state, ctx->task_id, "running",
                      phase ? phase : "", progress, true,
                      message ? message : "", "", "");
}

bool OnBridgeCancel(void* user_data) {
  auto* ctx = static_cast<WorkerRunContext*>(user_data);
  if (!ctx || !ctx->state) {
    return false;
  }
  return ctx->state->cancelled.load();
}

FlValue* ProbeHardwareValue(PluginState* state) {
  EnsureSoLoaded(state);

  struct utsname u = {};
  uname(&u);
  std::string arch = u.machine[0] != '\0' ? u.machine : "x86_64";
  double ram_gb = 0.0;
  double avail_mb = 0.0;
  ReadMemInfo(&ram_gb, &avail_mb);
  std::string cpu_model = ReadCpuModel();
  double free_disk_gb = ReadFreeDiskGb();

  std::string gpu_name;
  std::string backend_name = "CPU";
  double vram_gb = 0.0;
  bool has_vram = false;
  bool is_igpu = false;
  bool vulkan_available = false;

  if (state->probe_fn != nullptr) {
    AceStepBackendProbeInfo info = {};
    if (state->probe_fn(state->lib_dir.c_str(), &info) == 0) {
      gpu_name = info.gpu_name;
      backend_name = info.backend_name[0] != '\0' ? info.backend_name : "CPU";
      is_igpu = info.is_integrated_gpu;
      vulkan_available = info.vulkan_available;
      if (info.vram_total_bytes > 0) {
        vram_gb = static_cast<double>(info.vram_total_bytes) /
                  (1024.0 * 1024.0 * 1024.0);
        has_vram = true;
      }
    }
  } else {
    vulkan_available = HasSystemVulkanLoader();
  }

  FlValue* map = fl_value_new_map();
  fl_value_set_string_take(map, "osName", fl_value_new_string("linux"));
  fl_value_set_string_take(map, "arch", fl_value_new_string(arch.c_str()));
  fl_value_set_string_take(map, "cpuModel",
                           fl_value_new_string(cpu_model.c_str()));
  fl_value_set_string_take(map, "gpuName",
                           fl_value_new_string(gpu_name.c_str()));
  if (has_vram) {
    fl_value_set_string_take(map, "vramGb", fl_value_new_float(vram_gb));
  }
  fl_value_set_string_take(map, "ramGb", fl_value_new_float(ram_gb));
  fl_value_set_string_take(map, "freeDiskGb",
                           fl_value_new_float(free_disk_gb));
  fl_value_set_string_take(map, "vulkanAvailable",
                           fl_value_new_bool(vulkan_available));
  fl_value_set_string_take(map, "isIntegratedGpu",
                           fl_value_new_bool(is_igpu));
  fl_value_set_string_take(map, "backendName",
                           fl_value_new_string(backend_name.c_str()));
  fl_value_set_string_take(map, "metalSupported", fl_value_new_bool(false));
  fl_value_set_string_take(map, "isSimulator", fl_value_new_bool(false));
  fl_value_set_string_take(map, "availableMemoryMb",
                           fl_value_new_float(avail_mb));
  fl_value_set_string_take(
      map, "nativeEngineAvailable",
      fl_value_new_bool(state->run_fn != nullptr));
  if (!state->so_load_error.empty() && state->run_fn == nullptr) {
    fl_value_set_string_take(
        map, "engineLoadError",
        fl_value_new_string(state->so_load_error.c_str()));
  }
  return map;
}

gboolean DeliverProbeReply(gpointer user_data) {
  std::unique_ptr<ProbeReplyPayload> p(
      static_cast<ProbeReplyPayload*>(user_data));
  if (p && p->method_call) {
    if (p->state && p->state->alive.load() && p->value) {
      fl_method_call_respond_success(p->method_call, p->value, nullptr);
    }
    if (p->value) {
      fl_value_unref(p->value);
    }
    g_object_unref(p->method_call);
  }
  return G_SOURCE_REMOVE;
}

void HandleStartGeneration(const std::shared_ptr<PluginState>& state,
                           FlMethodCall* method_call) {
  EnsureSoLoaded(state.get());
  if (state->run_fn == nullptr) {
    std::string msg = "AceStep Linux native shared library is not installed";
    if (!state->so_load_error.empty()) {
      msg += " (" + state->so_load_error + ")";
    }
    fl_method_call_respond_error(
        method_call, "ENGINE_UNAVAILABLE", msg.c_str(), nullptr, nullptr);
    return;
  }

  FlValue* args = fl_method_call_get_args(method_call);
  std::string task_id = GetStringArg(args, "taskId");
  if (task_id.empty()) {
    fl_method_call_respond_error(method_call, "INVALID_ARGS", "Missing taskId",
                                 nullptr, nullptr);
    return;
  }

  {
    std::lock_guard<std::mutex> lock(state->state_mutex);
    if (!state->active_task_id.empty()) {
      fl_method_call_respond_error(
          method_call, "BUSY",
          "Another on-device synthesis task is already running", nullptr,
          nullptr);
      return;
    }
    if (state->worker.joinable()) {
      state->worker.join();
    }
    state->active_task_id = task_id;
    state->cancelled.store(false);
  }

  std::string dit_path = GetStringArg(args, "ditPath");
  std::string te_path = GetStringArg(args, "textEncoderPath");
  std::string vae_path = GetStringArg(args, "vaePath");
  std::string src_path = GetStringArg(args, "srcAudioPath");
  std::string out_wav_path = GetStringArg(args, "outWavPath");
  std::string caption = GetStringArg(args, "caption");
  std::string lyrics = GetStringArg(args, "lyrics");
  std::string vocal_language = GetStringArg(args, "vocalLanguage", "vi");
  std::string task_type = GetStringArg(args, "taskType", "text2music");
  std::string solver = GetStringArg(args, "solver", "euler");
  std::string device_override = GetStringArg(args, "deviceOverride");
  double duration_sec = GetDoubleArg(args, "durationSec", 30.0);
  int32_t inference_steps =
      static_cast<int32_t>(GetInt64Arg(args, "inferenceSteps", 32));
  double guidance_scale = GetDoubleArg(args, "guidanceScale", 4.0);
  double shift = GetDoubleArg(args, "shift", 3.0);
  double audio_cover_strength = GetDoubleArg(args, "audioCoverStrength", 0.75);
  double cover_noise_strength = GetDoubleArg(args, "coverNoiseStrength", 0.5);
  int64_t seed = GetInt64Arg(args, "seed", -1);
  int32_t vae_chunk = static_cast<int32_t>(GetInt64Arg(args, "vaeChunk", 256));
  int32_t vae_overlap =
      static_cast<int32_t>(GetInt64Arg(args, "vaeOverlap", 64));
  bool stream_layers = GetBoolArg(args, "streamLayers", true);
  bool stream_nocache = GetBoolArg(args, "streamNocache", false);
  int32_t stream_group_size =
      static_cast<int32_t>(GetInt64Arg(args, "streamGroupSize", 1));
  double cfg_end_ratio = GetDoubleArg(args, "cfgEndRatio", 1.0);
  bool keep_warm = GetBoolArg(args, "keepWarm", false);
  int32_t bpm = static_cast<int32_t>(GetInt64Arg(args, "bpm", 0));
  std::string keyscale = GetStringArg(args, "keyscale");
  std::string timesignature = GetStringArg(args, "timesignature");
  bool allow_fb_found = false;
  bool allow_cpu_fallback =
      GetBoolArg(args, "allowCpuFallback", true, &allow_fb_found);
  if (!allow_fb_found) {
    allow_cpu_fallback = true;
  }
  bool fa_found = false;
  bool use_fa = GetBoolArg(args, "useFlashAttention", true, &fa_found);
  if (!fa_found) {
    use_fa = true;
  }

  if (!out_wav_path.empty()) {
    EnsureDirectoriesForFile(out_wav_path);
  }

  g_autoptr(FlValue) ok = fl_value_new_bool(TRUE);
  fl_method_call_respond_success(method_call, ok, nullptr);

  LocalRunFn run_fn = state->run_fn;
  std::string backend_dir = state->lib_dir;

  state->worker = std::thread([state,
                               run_fn,
                               task_id,
                               dit_path,
                               te_path,
                               vae_path,
                               src_path,
                               out_wav_path,
                               caption,
                               lyrics,
                               vocal_language,
                               task_type,
                               solver,
                               device_override,
                               backend_dir,
                               duration_sec,
                               inference_steps,
                               guidance_scale,
                               shift,
                               audio_cover_strength,
                               cover_noise_strength,
                               seed,
                               vae_chunk,
                               vae_overlap,
                               stream_layers,
                               stream_nocache,
                               stream_group_size,
                               cfg_end_ratio,
                               keep_warm,
                               use_fa,
                               bpm,
                               keyscale,
                               timesignature,
                               allow_cpu_fallback]() {
    std::string transcoded_src = TryTranscodeToWav48kLinux(src_path, task_id);
    const std::string& effective_src =
        transcoded_src.empty() ? src_path : transcoded_src;
    AceStepLocalRequest req = {};
    req.dit_path = dit_path.c_str();
    req.text_encoder_path = te_path.c_str();
    req.vae_path = vae_path.c_str();
    req.src_audio_path =
        effective_src.empty() ? nullptr : effective_src.c_str();
    req.out_wav_path = out_wav_path.c_str();
    req.caption = caption.c_str();
    req.lyrics = lyrics.c_str();
    req.vocal_language = vocal_language.c_str();
    req.task_type = task_type.c_str();
    req.solver = solver.c_str();
    req.device_override =
        device_override.empty() ? nullptr : device_override.c_str();
    req.duration_sec = duration_sec;
    req.inference_steps = inference_steps;
    req.guidance_scale = guidance_scale;
    req.shift = shift;
    req.audio_cover_strength = audio_cover_strength;
    req.cover_noise_strength = cover_noise_strength;
    req.seed = seed;
    req.vae_chunk = vae_chunk;
    req.vae_overlap = vae_overlap;
    req.stream_layers = stream_layers;
    req.stream_nocache = stream_nocache;
    req.use_flash_attention = use_fa;
    req.backend_dir = backend_dir.empty() ? nullptr : backend_dir.c_str();
    req.stream_group_size = stream_group_size;
    req.cfg_end_ratio = cfg_end_ratio;
    req.keep_warm = keep_warm;
    req.bpm = bpm;
    req.keyscale = keyscale.empty() ? nullptr : keyscale.c_str();
    req.timesignature = timesignature.empty() ? nullptr : timesignature.c_str();
    req.allow_cpu_fallback = allow_cpu_fallback;

    WorkerRunContext ctx{state, task_id};
    char err_buf[512] = {0};
    int rc = run_fn(&req, OnBridgeProgress, OnBridgeCancel, &ctx, err_buf,
                    static_cast<int>(sizeof(err_buf)));
    if (!transcoded_src.empty()) {
      unlink(transcoded_src.c_str());
    }

    {
      std::lock_guard<std::mutex> lock(state->state_mutex);
      if (state->active_task_id == task_id) {
        state->active_task_id.clear();
      }
      state->cancelled.store(false);
    }

    if (rc == 0) {
      PostEventFromWorker(state, task_id, "done", "", 1.0, true, "", "",
                          out_wav_path);
    } else if (rc == 2) {
      PostEventFromWorker(state, task_id, "cancelled", "", 0.0, false, "",
                          err_buf[0] != '\0' ? err_buf : "cancelled", "");
    } else {
      PostEventFromWorker(
          state, task_id, "failed", "", 0.0, false, "",
          err_buf[0] != '\0' ? err_buf : "native generation failed", "");
    }
  });
}

void OnMethodCall(FlMethodChannel* channel,
                  FlMethodCall* method_call,
                  gpointer user_data) {
  auto state = g_plugin_state;
  if (!state) {
    fl_method_call_respond_not_implemented(method_call, nullptr);
    return;
  }
  const gchar* method = fl_method_call_get_name(method_call);
  if (g_strcmp0(method, "probeHardware") == 0) {
    FlMethodCall* call_ref = FL_METHOD_CALL(g_object_ref(method_call));
    if (state->probe_thread.joinable()) {
      state->probe_thread.join();
    }
    state->probe_thread = std::thread([state, call_ref]() {
      FlValue* val = ProbeHardwareValue(state.get());
      auto* payload = new ProbeReplyPayload();
      payload->state = state;
      payload->method_call = call_ref;
      payload->value = val;
      g_idle_add(DeliverProbeReply, payload);
    });
    return;
  }
  if (g_strcmp0(method, "isEngineAvailable") == 0) {
    EnsureSoLoaded(state.get());
    g_autoptr(FlValue) res = fl_value_new_bool(state->run_fn != nullptr);
    fl_method_call_respond_success(method_call, res, nullptr);
    return;
  }
  if (g_strcmp0(method, "excludeFromBackup") == 0) {
    g_autoptr(FlValue) res = fl_value_new_bool(TRUE);
    fl_method_call_respond_success(method_call, res, nullptr);
    return;
  }
  if (g_strcmp0(method, "setIdleTimerDisabled") == 0) {
    bool disabled =
        GetBoolArg(fl_method_call_get_args(method_call), "disabled", false);
    if (disabled) {
      state->idle_refcount++;
    } else if (state->idle_refcount > 0) {
      state->idle_refcount--;
    }
    if (state->gtk_app) {
      if (state->idle_refcount > 0 && state->inhibit_cookie == 0) {
        state->inhibit_cookie = gtk_application_inhibit(
            state->gtk_app, state->gtk_window, GTK_APPLICATION_INHIBIT_SUSPEND,
            "On-device music synthesis or model download");
      } else if (state->idle_refcount == 0 && state->inhibit_cookie != 0) {
        gtk_application_uninhibit(state->gtk_app, state->inhibit_cookie);
        state->inhibit_cookie = 0;
      }
    }
    g_autoptr(FlValue) res = fl_value_new_bool(TRUE);
    fl_method_call_respond_success(method_call, res, nullptr);
    return;
  }
  if (g_strcmp0(method, "startGeneration") == 0) {
    HandleStartGeneration(state, method_call);
    return;
  }
  if (g_strcmp0(method, "cancelGeneration") == 0) {
    std::string task_id =
        GetStringArg(fl_method_call_get_args(method_call), "taskId");
    std::lock_guard<std::mutex> lock(state->state_mutex);
    if (!state->active_task_id.empty() &&
        (task_id.empty() || state->active_task_id == task_id)) {
      state->cancelled.store(true);
    }
    g_autoptr(FlValue) res = fl_value_new_bool(TRUE);
    fl_method_call_respond_success(method_call, res, nullptr);
    return;
  }
  if (g_strcmp0(method, "releaseCache") == 0) {
    if (state->release_cache_fn) {
      state->release_cache_fn();
    }
    g_autoptr(FlValue) res = fl_value_new_bool(TRUE);
    fl_method_call_respond_success(method_call, res, nullptr);
    return;
  }
  fl_method_call_respond_not_implemented(method_call, nullptr);
}

FlMethodErrorResponse* OnListen(FlEventChannel* channel,
                                FlValue* args,
                                gpointer user_data) {
  auto state = g_plugin_state;
  if (state) {
    std::lock_guard<std::mutex> lock(state->sink_mutex);
    state->listening = true;
  }
  return nullptr;
}

FlMethodErrorResponse* OnCancel(FlEventChannel* channel,
                                FlValue* args,
                                gpointer user_data) {
  auto state = g_plugin_state;
  if (state) {
    std::lock_guard<std::mutex> lock(state->sink_mutex);
    state->listening = false;
  }
  return nullptr;
}

}

void local_ai_plugin_register(FlView* view) {
  local_ai_plugin_cleanup();

  g_autoptr(FlPluginRegistrar) registrar =
      fl_plugin_registry_get_registrar_for_plugin(FL_PLUGIN_REGISTRY(view),
                                                  "LocalAiPlugin");
  if (!registrar) {
    return;
  }
  FlBinaryMessenger* messenger = fl_plugin_registrar_get_messenger(registrar);
  if (!messenger) {
    return;
  }

  auto state = std::make_shared<PluginState>();
  GtkWidget* toplevel = gtk_widget_get_toplevel(GTK_WIDGET(view));
  if (GTK_IS_WINDOW(toplevel)) {
    state->gtk_window = GTK_WINDOW(toplevel);
    state->gtk_app = gtk_window_get_application(state->gtk_window);
  }
  std::string exe_dir = ReadExeDir();
  if (!exe_dir.empty()) {
    state->lib_dir = exe_dir + "/lib";
  }
  EnsureSoLoaded(state.get());

  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  state->method_channel = fl_method_channel_new(
      messenger, "com.ghita.hueheritagemusic/local_ai",
      FL_METHOD_CODEC(codec));
  state->event_channel = fl_event_channel_new(
      messenger, "com.ghita.hueheritagemusic/local_ai_events",
      FL_METHOD_CODEC(codec));

  g_plugin_state = state;
  fl_method_channel_set_method_call_handler(
      state->method_channel, OnMethodCall, nullptr, nullptr);
  fl_event_channel_set_stream_handlers(
      state->event_channel, OnListen, OnCancel, nullptr, nullptr);
}

void local_ai_plugin_cleanup() {
  auto state = g_plugin_state;
  g_plugin_state.reset();
  if (!state) {
    return;
  }
  state->alive.store(false);
  state->cancelled.store(true);
  {
    std::lock_guard<std::mutex> lock(state->sink_mutex);
    state->listening = false;
  }
  if (state->probe_thread.joinable()) {
    state->probe_thread.join();
  }
  if (state->worker.joinable()) {
    state->worker.join();
  }
  if (state->gtk_app && state->inhibit_cookie != 0) {
    gtk_application_uninhibit(state->gtk_app, state->inhibit_cookie);
    state->inhibit_cookie = 0;
  }
  state->idle_refcount = 0;
  if (state->method_channel) {
    fl_method_channel_set_method_call_handler(
        state->method_channel, nullptr, nullptr, nullptr);
    g_clear_object(&state->method_channel);
  }
  if (state->event_channel) {
    fl_event_channel_set_stream_handlers(
        state->event_channel, nullptr, nullptr, nullptr, nullptr);
    g_clear_object(&state->event_channel);
  }
  if (state->so_handle) {
    if (state->release_cache_fn) {
      state->release_cache_fn();
    }
    dlclose(state->so_handle);
    state->so_handle = nullptr;
    state->probe_fn = nullptr;
    state->run_fn = nullptr;
    state->release_cache_fn = nullptr;
  }
}
