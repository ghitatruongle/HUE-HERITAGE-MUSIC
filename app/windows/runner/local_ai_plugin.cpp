#include "local_ai_plugin.h"

#include "acestep_bridge.h"

#include <flutter/event_stream_handler_functions.h>
#include <flutter/standard_method_codec.h>
#include <intrin.h>

#include <cstring>
#include <filesystem>

namespace {

std::string WideToUtf8(const std::wstring& w) {
  if (w.empty()) {
    return "";
  }
  int len = WideCharToMultiByte(CP_UTF8, 0, w.c_str(), static_cast<int>(w.size()),
                                nullptr, 0, nullptr, nullptr);
  if (len <= 0) {
    return "";
  }
  std::string out(static_cast<size_t>(len), '\0');
  WideCharToMultiByte(CP_UTF8, 0, w.c_str(), static_cast<int>(w.size()),
                      &out[0], len, nullptr, nullptr);
  return out;
}

std::wstring Utf8ToWide(const std::string& s) {
  if (s.empty()) {
    return L"";
  }
  int len = MultiByteToWideChar(CP_UTF8, 0, s.c_str(), static_cast<int>(s.size()),
                                nullptr, 0);
  if (len <= 0) {
    return L"";
  }
  std::wstring out(static_cast<size_t>(len), L'\0');
  MultiByteToWideChar(CP_UTF8, 0, s.c_str(), static_cast<int>(s.size()),
                      &out[0], len);
  return out;
}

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

std::string TryTranscodeToWav48kWin(const std::string& src_path,
                                    const std::string& task_id) {
  if (src_path.empty() || IsDirectAudioExt(src_path)) {
    return "";
  }
  wchar_t tmp_dir[MAX_PATH * 2];
  DWORD tlen = GetTempPathW(MAX_PATH * 2, tmp_dir);
  if (tlen == 0 || tlen >= MAX_PATH * 2) {
    return "";
  }
  std::string out_path =
      WideToUtf8(std::wstring(tmp_dir, tlen)) + "hhm_cov_" + task_id + ".wav";
  std::wstring cmd = L"ffmpeg -y -hide_banner -loglevel error -i \"" +
                     Utf8ToWide(src_path) +
                     L"\" -t 78 -ar 48000 -ac 2 -c:a pcm_s16le \"" +
                     Utf8ToWide(out_path) + L"\"";
  std::vector<wchar_t> cmd_buf(cmd.begin(), cmd.end());
  cmd_buf.push_back(L'\0');
  STARTUPINFOW si = {};
  si.cb = sizeof(si);
  PROCESS_INFORMATION pi = {};
  if (!CreateProcessW(nullptr, cmd_buf.data(), nullptr, nullptr, FALSE,
                      CREATE_NO_WINDOW, nullptr, nullptr, &si, &pi)) {
    return "";
  }
  DWORD wait_rc = WaitForSingleObject(pi.hProcess, 60000);
  DWORD exit_code = 1;
  if (wait_rc == WAIT_OBJECT_0) {
    GetExitCodeProcess(pi.hProcess, &exit_code);
  } else {
    TerminateProcess(pi.hProcess, 1);
  }
  CloseHandle(pi.hThread);
  CloseHandle(pi.hProcess);
  if (exit_code == 0 &&
      GetFileAttributesW(Utf8ToWide(out_path).c_str()) !=
          INVALID_FILE_ATTRIBUTES) {
    return out_path;
  }
  DeleteFileW(Utf8ToWide(out_path).c_str());
  return "";
}

std::string FormatWinError(DWORD err_code) {
  if (err_code == 0) {
    return "";
  }
  LPWSTR buf = nullptr;
  DWORD len = FormatMessageW(
      FORMAT_MESSAGE_ALLOCATE_BUFFER | FORMAT_MESSAGE_FROM_SYSTEM |
          FORMAT_MESSAGE_IGNORE_INSERTS,
      nullptr, err_code, MAKELANGID(LANG_NEUTRAL, SUBLANG_DEFAULT),
      reinterpret_cast<LPWSTR>(&buf), 0, nullptr);
  std::string msg = "Win32 error " + std::to_string(err_code);
  if (len > 0 && buf != nullptr) {
    std::string detail = WideToUtf8(std::wstring(buf, len));
    while (!detail.empty() &&
           (detail.back() == '\r' || detail.back() == '\n' ||
            detail.back() == ' ')) {
      detail.pop_back();
    }
    if (!detail.empty()) {
      msg += ": " + detail;
    }
  }
  if (buf) {
    LocalFree(buf);
  }
  return msg;
}

using ProbeBackendFn = int (*)(const char*, AceStepBackendProbeInfo*);
using LocalRunFn = int (*)(const AceStepLocalRequest*,
                           acestep_progress_cb,
                           acestep_cancel_cb,
                           void*,
                           char*,
                           int);

struct WorkerRunContext {
  LocalAiPlugin* plugin;
  std::string task_id;
  std::atomic<bool>* cancelled;
};

std::wstring GetExecutableDirWide() {
  wchar_t buf[MAX_PATH * 4];
  DWORD len = GetModuleFileNameW(nullptr, buf, MAX_PATH * 4);
  if (len == 0 || len >= MAX_PATH * 4) {
    return L"";
  }
  std::wstring full(buf, len);
  size_t pos = full.find_last_of(L"\\/");
  if (pos == std::wstring::npos) {
    return L"";
  }
  return full.substr(0, pos);
}

std::wstring GetEnvWide(const wchar_t* name) {
  DWORD len = GetEnvironmentVariableW(name, nullptr, 0);
  if (len == 0) {
    return L"";
  }
  std::wstring val(len, L'\0');
  DWORD got = GetEnvironmentVariableW(name, &val[0], len);
  if (got == 0) {
    return L"";
  }
  if (!val.empty() && val.back() == L'\0') {
    val.pop_back();
  }
  return val;
}

void EnsureDirectoriesForFileUtf8(const std::string& file_path) {
  std::wstring wpath = Utf8ToWide(file_path);
  size_t slash = wpath.find_last_of(L"\\/");
  if (slash == std::wstring::npos) {
    return;
  }
  std::wstring dir = wpath.substr(0, slash);
  for (size_t i = 0; i < dir.size(); i++) {
    if (dir[i] == L'/' || dir[i] == L'\\') {
      if (i > 2 || (i == 2 && dir[1] != L':')) {
        std::wstring sub = dir.substr(0, i);
        if (!sub.empty()) {
          CreateDirectoryW(sub.c_str(), nullptr);
        }
      }
    }
  }
  if (!dir.empty()) {
    CreateDirectoryW(dir.c_str(), nullptr);
  }
}

std::string ReadCpuBrandString() {
#if defined(_M_AMD64) || defined(_M_IX86)
  int info[4] = {0};
  __cpuid(info, static_cast<int>(0x80000000U));
  unsigned int max_ext = static_cast<unsigned int>(info[0]);
  if (max_ext < 0x80000004U) {
    return "x64 CPU";
  }
  char brand[64] = {0};
  int regs[4] = {0};
  __cpuid(regs, static_cast<int>(0x80000002U));
  memcpy(brand, regs, sizeof(regs));
  __cpuid(regs, static_cast<int>(0x80000003U));
  memcpy(brand + 16, regs, sizeof(regs));
  __cpuid(regs, static_cast<int>(0x80000004U));
  memcpy(brand + 32, regs, sizeof(regs));
  std::string raw(brand);
  size_t start = raw.find_first_not_of(' ');
  if (start == std::string::npos) {
    return "x64 CPU";
  }
  size_t end = raw.find_last_not_of(' ');
  return raw.substr(start, end - start + 1);
#else
  return "Windows ARM64 CPU";
#endif
}

std::string ReadNativeArch() {
  SYSTEM_INFO si = {};
  GetNativeSystemInfo(&si);
  if (si.wProcessorArchitecture == PROCESSOR_ARCHITECTURE_AMD64) {
    return "AMD64";
  }
  if (si.wProcessorArchitecture == PROCESSOR_ARCHITECTURE_ARM64) {
    return "ARM64";
  }
  return "x86";
}

std::string GetStringArg(const flutter::EncodableMap& map,
                         const char* key,
                         const std::string& def = "") {
  auto it = map.find(flutter::EncodableValue(key));
  if (it == map.end()) {
    return def;
  }
  if (const auto* s = std::get_if<std::string>(&it->second)) {
    return *s;
  }
  return def;
}

double GetDoubleArg(const flutter::EncodableMap& map,
                    const char* key,
                    double def) {
  auto it = map.find(flutter::EncodableValue(key));
  if (it == map.end()) {
    return def;
  }
  if (const auto* d = std::get_if<double>(&it->second)) {
    return *d;
  }
  auto iv = it->second.TryGetLongValue();
  if (iv.has_value()) {
    return static_cast<double>(*iv);
  }
  return def;
}

int64_t GetInt64Arg(const flutter::EncodableMap& map,
                    const char* key,
                    int64_t def) {
  auto it = map.find(flutter::EncodableValue(key));
  if (it == map.end()) {
    return def;
  }
  auto iv = it->second.TryGetLongValue();
  if (iv.has_value()) {
    return *iv;
  }
  if (const auto* d = std::get_if<double>(&it->second)) {
    return static_cast<int64_t>(*d);
  }
  return def;
}

bool GetBoolArg(const flutter::EncodableMap& map,
                const char* key,
                bool def,
                bool* found = nullptr) {
  auto it = map.find(flutter::EncodableValue(key));
  if (it == map.end()) {
    if (found) {
      *found = false;
    }
    return def;
  }
  if (const auto* b = std::get_if<bool>(&it->second)) {
    if (found) {
      *found = true;
    }
    return *b;
  }
  if (found) {
    *found = false;
  }
  return def;
}

void OnBridgeProgress(const char* phase,
                      double progress,
                      const char* message,
                      void* user_data) {
  auto* ctx = static_cast<WorkerRunContext*>(user_data);
  if (!ctx || !ctx->plugin) {
    return;
  }
  LocalAiPlugin::PendingEvent ev;
  ev.task_id = ctx->task_id;
  ev.status = "running";
  ev.phase = phase ? phase : "";
  ev.message = message ? message : "";
  ev.progress = progress;
  ev.has_progress = true;
  ctx->plugin->QueueEvent(std::move(ev));
}

bool OnBridgeCancel(void* user_data) {
  auto* ctx = static_cast<WorkerRunContext*>(user_data);
  if (!ctx || !ctx->cancelled) {
    return false;
  }
  return ctx->cancelled->load();
}

}

LocalAiPlugin::LocalAiPlugin(flutter::BinaryMessenger* messenger, HWND hwnd)
    : messenger_(messenger), hwnd_(hwnd) {
  exe_dir_w_ = GetExecutableDirWide();
  exe_dir_ = WideToUtf8(exe_dir_w_);
  EnsureDllLoaded();

  const auto* codec = &flutter::StandardMethodCodec::GetInstance();
  method_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          messenger_, "com.ghita.hueheritagemusic/local_ai", codec);
  event_channel_ =
      std::make_unique<flutter::EventChannel<flutter::EncodableValue>>(
          messenger_, "com.ghita.hueheritagemusic/local_ai_events", codec);

  method_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        const std::string& method = call.method_name();
        if (method == "probeHardware") {
          auto shared_res = std::shared_ptr<
              flutter::MethodResult<flutter::EncodableValue>>(
              std::move(result));
          std::lock_guard<std::mutex> lock(probe_mutex_);
          JoinProbeThread();
          probe_thread_ = std::thread([this, shared_res]() mutable {
            flutter::EncodableMap payload = ProbeHardware();
            {
              std::lock_guard<std::mutex> elock(event_mutex_);
              pending_probes_.push_back({shared_res, std::move(payload)});
            }
            if (hwnd_) {
              PostMessageW(hwnd_, kLocalAiEventMessage, 0, 0);
            }
          });
          return;
        }
        if (method == "isEngineAvailable") {
          EnsureDllLoaded();
          result->Success(flutter::EncodableValue(run_fn_raw_ != nullptr));
          return;
        }
        if (method == "excludeFromBackup") {
          result->Success(flutter::EncodableValue(true));
          return;
        }
        if (method == "setIdleTimerDisabled") {
          bool disabled = false;
          if (call.arguments()) {
            if (const auto* map =
                    std::get_if<flutter::EncodableMap>(call.arguments())) {
              disabled = GetBoolArg(*map, "disabled", false);
            }
          }
          if (disabled) {
            idle_refcount_++;
          } else if (idle_refcount_ > 0) {
            idle_refcount_--;
          }
          sleep_disabled_ = idle_refcount_ > 0;
          SetThreadExecutionState(
              sleep_disabled_ ? (ES_CONTINUOUS | ES_SYSTEM_REQUIRED)
                              : ES_CONTINUOUS);
          result->Success(flutter::EncodableValue(true));
          return;
        }
        if (method == "startGeneration") {
          if (!call.arguments()) {
            result->Error("INVALID_ARGS", "Missing arguments");
            return;
          }
          const auto* map = std::get_if<flutter::EncodableMap>(call.arguments());
          if (!map) {
            result->Error("INVALID_ARGS", "Invalid argument map");
            return;
          }
          HandleStartGeneration(*map, std::move(result));
          return;
        }
        if (method == "cancelGeneration") {
          std::string task_id;
          if (call.arguments()) {
            if (const auto* map =
                    std::get_if<flutter::EncodableMap>(call.arguments())) {
              task_id = GetStringArg(*map, "taskId");
            }
          }
          std::lock_guard<std::mutex> lock(state_mutex_);
          if (!active_task_id_.empty() &&
              (task_id.empty() || active_task_id_ == task_id)) {
            cancelled_.store(true);
          }
          result->Success(flutter::EncodableValue(true));
          return;
        }
        if (method == "releaseCache") {
          if (release_cache_fn_raw_) {
            using ReleaseCacheFn = void (*)();
            auto release_fn =
                reinterpret_cast<ReleaseCacheFn>(release_cache_fn_raw_);
            release_fn();
          }
          result->Success(flutter::EncodableValue(true));
          return;
        }
        result->NotImplemented();
      });

  auto stream_handler = std::make_unique<
      flutter::StreamHandlerFunctions<flutter::EncodableValue>>(
      [this](const flutter::EncodableValue* arguments,
             std::unique_ptr<flutter::EventSink<flutter::EncodableValue>>&&
                 events)
          -> std::unique_ptr<
              flutter::StreamHandlerError<flutter::EncodableValue>> {
        std::lock_guard<std::mutex> lock(sink_mutex_);
        event_sink_ = std::move(events);
        return nullptr;
      },
      [this](const flutter::EncodableValue* arguments)
          -> std::unique_ptr<
              flutter::StreamHandlerError<flutter::EncodableValue>> {
        std::lock_guard<std::mutex> lock(sink_mutex_);
        event_sink_.reset();
        return nullptr;
      });
  event_channel_->SetStreamHandler(std::move(stream_handler));
}

LocalAiPlugin::~LocalAiPlugin() {
  if (method_channel_) {
    method_channel_->SetMethodCallHandler(nullptr);
  }
  if (event_channel_) {
    event_channel_->SetStreamHandler(nullptr);
  }
  {
    std::lock_guard<std::mutex> lock(sink_mutex_);
    event_sink_.reset();
  }
  cancelled_.store(true);
  JoinProbeThread();
  JoinWorker();
  idle_refcount_ = 0;
  if (sleep_disabled_) {
    SetThreadExecutionState(ES_CONTINUOUS);
    sleep_disabled_ = false;
  }
  if (dll_module_) {
    if (release_cache_fn_raw_) {
      using ReleaseCacheFn = void (*)();
      auto release_fn = reinterpret_cast<ReleaseCacheFn>(release_cache_fn_raw_);
      release_fn();
    }
    FreeLibrary(dll_module_);
    dll_module_ = nullptr;
    probe_fn_raw_ = nullptr;
    run_fn_raw_ = nullptr;
    release_cache_fn_raw_ = nullptr;
  }
}

void LocalAiPlugin::EnsureDllLoaded() {
  if (dll_module_ || exe_dir_w_.empty()) {
    return;
  }
  std::wstring dll_path = exe_dir_w_ + L"\\acestep_local.dll";
  DWORD attr = GetFileAttributesW(dll_path.c_str());
  if (attr == INVALID_FILE_ATTRIBUTES) {
    dll_load_error_ = "acestep_local.dll not found";
    return;
  }
  HMODULE mod = LoadLibraryExW(
      dll_path.c_str(), nullptr,
      LOAD_LIBRARY_SEARCH_DLL_LOAD_DIR | LOAD_LIBRARY_SEARCH_DEFAULT_DIRS);
  if (!mod) {
    DWORD first_err = GetLastError();
    mod = LoadLibraryW(dll_path.c_str());
    if (!mod) {
      DWORD second_err = GetLastError();
      dll_load_error_ = FormatWinError(second_err != 0 ? second_err : first_err);
      return;
    }
  }
  void* run_fn = reinterpret_cast<void*>(GetProcAddress(mod, "acestep_local_run"));
  void* probe_fn = reinterpret_cast<void*>(GetProcAddress(mod, "acestep_probe_backend"));
  void* release_fn = reinterpret_cast<void*>(GetProcAddress(mod, "acestep_local_release_cache"));
  if (!run_fn || !probe_fn) {
    dll_load_error_ = "Missing required exports in acestep_local.dll";
    FreeLibrary(mod);
    return;
  }
  dll_load_error_.clear();
  dll_module_ = mod;
  run_fn_raw_ = run_fn;
  probe_fn_raw_ = probe_fn;
  release_cache_fn_raw_ = release_fn;
}

void LocalAiPlugin::JoinProbeThread() {
  if (probe_thread_.joinable() &&
      probe_thread_.get_id() != std::this_thread::get_id()) {
    probe_thread_.join();
  }
}

void LocalAiPlugin::JoinWorker() {
  if (worker_.joinable()) {
    worker_.join();
  }
}

void LocalAiPlugin::QueueEvent(PendingEvent ev) {
  {
    std::lock_guard<std::mutex> lock(event_mutex_);
    pending_events_.push_back(std::move(ev));
  }
  if (hwnd_) {
    PostMessageW(hwnd_, kLocalAiEventMessage, 0, 0);
  }
}

void LocalAiPlugin::ProcessPendingEvents() {
  std::vector<PendingProbeResult> probe_batch;
  std::vector<PendingEvent> batch;
  {
    std::lock_guard<std::mutex> lock(event_mutex_);
    probe_batch.swap(pending_probes_);
    batch.swap(pending_events_);
  }

  for (auto& pr : probe_batch) {
    if (pr.result) {
      pr.result->Success(flutter::EncodableValue(pr.payload));
    }
  }

  if (batch.empty()) {
    return;
  }

  std::lock_guard<std::mutex> sink_lock(sink_mutex_);
  if (!event_sink_) {
    return;
  }
  for (const auto& ev : batch) {
    flutter::EncodableMap payload;
    payload[flutter::EncodableValue("taskId")] =
        flutter::EncodableValue(ev.task_id);
    payload[flutter::EncodableValue("status")] =
        flutter::EncodableValue(ev.status);
    if (!ev.phase.empty()) {
      payload[flutter::EncodableValue("phase")] =
          flutter::EncodableValue(ev.phase);
    }
    if (!ev.message.empty()) {
      payload[flutter::EncodableValue("message")] =
          flutter::EncodableValue(ev.message);
    }
    if (!ev.reason.empty()) {
      payload[flutter::EncodableValue("reason")] =
          flutter::EncodableValue(ev.reason);
    }
    if (!ev.local_file_path.empty()) {
      payload[flutter::EncodableValue("localFilePath")] =
          flutter::EncodableValue(ev.local_file_path);
    }
    if (ev.has_progress) {
      payload[flutter::EncodableValue("progress")] =
          flutter::EncodableValue(ev.progress);
    }
    event_sink_->Success(flutter::EncodableValue(payload));
  }
}

flutter::EncodableMap LocalAiPlugin::ProbeHardware() {
  EnsureDllLoaded();

  MEMORYSTATUSEX ms = {};
  ms.dwLength = sizeof(ms);
  double ram_gb = 0.0;
  double avail_mb = 0.0;
  if (GlobalMemoryStatusEx(&ms)) {
    ram_gb = static_cast<double>(ms.ullTotalPhys) / (1024.0 * 1024.0 * 1024.0);
    avail_mb = static_cast<double>(ms.ullAvailPhys) / (1024.0 * 1024.0);
  }

  std::wstring disk_probe = GetEnvWide(L"APPDATA");
  if (disk_probe.empty()) {
    disk_probe = exe_dir_w_;
  }
  double free_disk_gb = 0.0;
  if (!disk_probe.empty()) {
    ULARGE_INTEGER avail_bytes = {};
    if (GetDiskFreeSpaceExW(disk_probe.c_str(), &avail_bytes, nullptr, nullptr)) {
      free_disk_gb = static_cast<double>(avail_bytes.QuadPart) /
                     (1024.0 * 1024.0 * 1024.0);
    }
  }

  std::string arch = ReadNativeArch();
  std::string cpu_model = ReadCpuBrandString();
  std::string gpu_name;
  std::string backend_name = "CPU";
  double vram_gb = 0.0;
  bool has_vram = false;
  bool is_igpu = false;
  bool vulkan_available = false;

  if (probe_fn_raw_ != nullptr) {
    AceStepBackendProbeInfo info = {};
    auto probe_fn = reinterpret_cast<ProbeBackendFn>(probe_fn_raw_);
    if (probe_fn(exe_dir_.c_str(), &info) == 0) {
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
    std::wstring sys_dir(MAX_PATH, L'\0');
    UINT sys_len = GetSystemDirectoryW(&sys_dir[0], MAX_PATH);
    if (sys_len > 0 && sys_len < MAX_PATH) {
      sys_dir.resize(sys_len);
      std::wstring vk_dll = sys_dir + L"\\vulkan-1.dll";
      vulkan_available = GetFileAttributesW(vk_dll.c_str()) != INVALID_FILE_ATTRIBUTES;
    }
  }

  flutter::EncodableMap out;
  out[flutter::EncodableValue("osName")] = flutter::EncodableValue("windows");
  out[flutter::EncodableValue("arch")] = flutter::EncodableValue(arch);
  out[flutter::EncodableValue("cpuModel")] = flutter::EncodableValue(cpu_model);
  out[flutter::EncodableValue("gpuName")] = flutter::EncodableValue(gpu_name);
  if (has_vram) {
    out[flutter::EncodableValue("vramGb")] = flutter::EncodableValue(vram_gb);
  }
  out[flutter::EncodableValue("ramGb")] = flutter::EncodableValue(ram_gb);
  out[flutter::EncodableValue("freeDiskGb")] =
      flutter::EncodableValue(free_disk_gb);
  out[flutter::EncodableValue("vulkanAvailable")] =
      flutter::EncodableValue(vulkan_available);
  out[flutter::EncodableValue("isIntegratedGpu")] =
      flutter::EncodableValue(is_igpu);
  out[flutter::EncodableValue("backendName")] =
      flutter::EncodableValue(backend_name);
  out[flutter::EncodableValue("metalSupported")] =
      flutter::EncodableValue(false);
  out[flutter::EncodableValue("isSimulator")] = flutter::EncodableValue(false);
  out[flutter::EncodableValue("availableMemoryMb")] =
      flutter::EncodableValue(avail_mb);
  out[flutter::EncodableValue("nativeEngineAvailable")] =
      flutter::EncodableValue(run_fn_raw_ != nullptr);
  if (!dll_load_error_.empty() && run_fn_raw_ == nullptr) {
    out[flutter::EncodableValue("engineLoadError")] =
        flutter::EncodableValue(dll_load_error_);
  }
  return out;
}

void LocalAiPlugin::HandleStartGeneration(
    const flutter::EncodableMap& args,
    std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
  EnsureDllLoaded();
  if (run_fn_raw_ == nullptr) {
    std::string msg = "AceStep native engine DLL is not installed";
    if (!dll_load_error_.empty()) {
      msg += " (" + dll_load_error_ + ")";
    }
    result->Error("ENGINE_UNAVAILABLE", msg);
    return;
  }

  std::string task_id = GetStringArg(args, "taskId");
  if (task_id.empty()) {
    result->Error("INVALID_ARGS", "Missing taskId");
    return;
  }

  {
    std::lock_guard<std::mutex> lock(state_mutex_);
    if (!active_task_id_.empty()) {
      result->Error("BUSY", "Another on-device synthesis task is already running");
      return;
    }
    JoinWorker();
    active_task_id_ = task_id;
    cancelled_.store(false);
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
    EnsureDirectoriesForFileUtf8(out_wav_path);
  }

  result->Success(flutter::EncodableValue(true));

  auto run_fn = reinterpret_cast<LocalRunFn>(run_fn_raw_);
  std::string backend_dir = exe_dir_;

  worker_ = std::thread([this,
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
    std::string transcoded_src = TryTranscodeToWav48kWin(src_path, task_id);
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

    WorkerRunContext ctx{this, task_id, &cancelled_};
    char err_buf[512] = {0};
    int rc = run_fn(&req, OnBridgeProgress, OnBridgeCancel, &ctx, err_buf,
                    static_cast<int>(sizeof(err_buf)));
    if (!transcoded_src.empty()) {
      DeleteFileW(Utf8ToWide(transcoded_src).c_str());
    }

    {
      std::lock_guard<std::mutex> lock(state_mutex_);
      if (active_task_id_ == task_id) {
        active_task_id_.clear();
      }
      cancelled_.store(false);
    }

    PendingEvent ev;
    ev.task_id = task_id;
    if (rc == 0) {
      ev.status = "done";
      ev.progress = 1.0;
      ev.has_progress = true;
      ev.local_file_path = out_wav_path;
    } else if (rc == 2) {
      ev.status = "cancelled";
      ev.reason = err_buf[0] != '\0' ? err_buf : "cancelled";
    } else {
      ev.status = "failed";
      ev.reason = err_buf[0] != '\0' ? err_buf : "native generation failed";
    }
    QueueEvent(std::move(ev));
  });
}
