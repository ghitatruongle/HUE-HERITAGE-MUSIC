#ifndef RUNNER_LOCAL_AI_PLUGIN_H_
#define RUNNER_LOCAL_AI_PLUGIN_H_

#include <windows.h>

#include <flutter/binary_messenger.h>
#include <flutter/encodable_value.h>
#include <flutter/event_channel.h>
#include <flutter/event_sink.h>
#include <flutter/method_channel.h>

#include <atomic>
#include <memory>
#include <mutex>
#include <string>
#include <thread>
#include <vector>

inline constexpr UINT kLocalAiEventMessage = WM_APP + 42;

class LocalAiPlugin {
 public:
  struct PendingEvent {
    std::string task_id;
    std::string status;
    std::string phase;
    std::string message;
    std::string reason;
    std::string local_file_path;
    double progress = 0.0;
    bool has_progress = false;
  };

  LocalAiPlugin(flutter::BinaryMessenger* messenger, HWND hwnd);
  ~LocalAiPlugin();

  LocalAiPlugin(const LocalAiPlugin&) = delete;
  LocalAiPlugin& operator=(const LocalAiPlugin&) = delete;

  void ProcessPendingEvents();
  void QueueEvent(PendingEvent ev);

 private:
  struct PendingProbeResult {
    std::shared_ptr<flutter::MethodResult<flutter::EncodableValue>> result;
    flutter::EncodableMap payload;
  };

  void EnsureDllLoaded();
  flutter::EncodableMap ProbeHardware();
  void HandleStartGeneration(
      const flutter::EncodableMap& args,
      std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result);
  void JoinWorker();
  void JoinProbeThread();

  flutter::BinaryMessenger* messenger_;
  HWND hwnd_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> method_channel_;
  std::unique_ptr<flutter::EventChannel<flutter::EncodableValue>> event_channel_;

  HMODULE dll_module_ = nullptr;
  void* probe_fn_raw_ = nullptr;
  void* run_fn_raw_ = nullptr;
  void* release_cache_fn_raw_ = nullptr;
  std::string dll_load_error_;
  std::string exe_dir_;
  std::wstring exe_dir_w_;

  std::mutex sink_mutex_;
  std::unique_ptr<flutter::EventSink<flutter::EncodableValue>> event_sink_;

  std::mutex event_mutex_;
  std::vector<PendingEvent> pending_events_;
  std::vector<PendingProbeResult> pending_probes_;

  std::mutex probe_mutex_;
  std::thread probe_thread_;

  std::mutex state_mutex_;
  std::string active_task_id_;
  std::atomic<bool> cancelled_{false};
  std::thread worker_;
  int idle_refcount_ = 0;
  bool sleep_disabled_ = false;
};

#endif
