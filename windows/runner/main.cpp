#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <gpu_engine/gpu_engine_plugin_c_api.h>
#include <windows.h>

#include <cstdlib>
#include <fstream>
#include <iterator>
#include <string>
#include <vector>

#include "flutter_window.h"
#include "utils.h"

namespace {

// What the search for the running window looks for, and what it finds.
struct RunningWindowSearch {
  std::wstring executable;
  HWND found = nullptr;
};

// Whether |window| belongs to a process that runs |executable|.
bool RunsTheExecutable(HWND window, const std::wstring& executable) {
  DWORD process_id = 0;
  ::GetWindowThreadProcessId(window, &process_id);
  HANDLE process =
      ::OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, FALSE, process_id);
  if (process == nullptr) {
    return false;
  }
  const std::wstring its = ExecutableOf(process);
  ::CloseHandle(process);
  // A path names a file case-blind on Windows.
  return !its.empty() &&
         ::CompareStringOrdinal(its.c_str(), -1, executable.c_str(), -1,
                                TRUE) == CSTR_EQUAL;
}

// 🗣️a-launch-with-a-file-joins-whatever-anicel-runs-Q1 (유저 2026-11-18):
// 「같은 실행 파일끼리만 넘긴다」 — only a window of THIS executable, the same
// path, takes the files. ↩️Any Anicel's did: a session's build started with
// a file for a measurement opened it as a tab of the user's working window,
// frozen or not (main PC 11-18, the Surface 11-17). A double-click in the
// Explorer still joins the window of the executable it is associated with.
BOOL CALLBACK FindTheRunningWindow(HWND window, LPARAM search_param) {
  auto* search = reinterpret_cast<RunningWindowSearch*>(search_param);
  if (::GetPropW(window, kRunningWindowProp) == nullptr ||
      !RunsTheExecutable(window, search->executable)) {
    return TRUE;
  }
  search->found = window;
  return FALSE;
}

// |file| as the running Anicel can find it: a path given from a command line
// is read against THIS process's folder, which the running one does not have.
std::string Absolute(const std::string& file) {
  const std::wstring wide = Utf16FromUtf8(file);
  if (wide.empty()) {
    return file;
  }
  const DWORD full_length =
      ::GetFullPathNameW(wide.c_str(), 0, nullptr, nullptr);
  if (full_length == 0) {
    return file;
  }
  std::wstring full(full_length, L'\0');
  if (::GetFullPathNameW(wide.c_str(), full_length, full.data(), nullptr) ==
      0) {
    return file;
  }
  return Utf8FromUtf16(full.c_str());
}

// 🗣️open-door-windows-open-with-Q1 (유저 2026-10-22: 「떠 있는 창의 새
// 탭으로」): the files this Anicel was started for go to the one already
// running, which brings itself forward — and this one ends. With no files,
// no running window of this executable (FindTheRunningWindow), or one that
// does not take them in time, this Anicel runs and opens them itself. flutter_window.cpp's kHandedFilesChannel says
// the rest.
bool HandToTheRunningWindow(const std::vector<std::string>& files) {
  if (files.empty()) {
    return false;
  }
  RunningWindowSearch search{ExecutableOf(::GetCurrentProcess())};
  if (search.executable.empty()) {
    return false;
  }
  ::EnumWindows(FindTheRunningWindow, reinterpret_cast<LPARAM>(&search));
  HWND running = search.found;
  if (running == nullptr) {
    return false;
  }
  std::string paths;
  for (const std::string& file : files) {
    paths += Absolute(file);
    paths.push_back('\0');
  }
  COPYDATASTRUCT data = {kHandedFilesTag, static_cast<DWORD>(paths.size()),
                         paths.data()};
  DWORD_PTR taken = FALSE;
  if (!::SendMessageTimeoutW(running, WM_COPYDATA, 0,
                             reinterpret_cast<LPARAM>(&data),
                             SMTO_ABORTIFHUNG, 5000, &taken) ||
      !taken) {
    return false;
  }
  BringForward(running);
  return true;
}

// 🗣️connection-round-checklist-Q4 (유저 2026-11-06): 「환경설정에 GPU 고르기를
// 넣는다 — 자동 · 절전 · 고성능」. The engine takes its GPU preference when it
// is made, before Dart runs, so the runner reads the choice from the very
// settings file Preferences ▸ System writes — not a copy left for the
// runner, which could say something else. Dart's `AppGpuSettingsStore`
// writes it as {"version":1,"preference":"<AppGpuPreference name>"}
// (`the_runner_reads_the_gpu_setting_test` holds the spelling on both
// sides). A missing, unreadable or unknown file is no preference: the OS
// picks, as it did before there was a choice.
// 🗣️files-open-across-versions-from-the-public-release-Q8 (유저 12-10 「GPU
// 파일만 판 방 밖에」): the file is in the container, outside every
// version's settings room, so a raised version's first launch reads the
// choice too. ↩️It was in this version's room from -Q7, and that one launch
// took no preference — Dart copies the room before it only after this has
// read. Every version reads this one file, so a shape stamped later than
// the one this build knows is no preference, as Dart reads it
// (`liftVersionedSettingsDocument`).
flutter::GpuPreference GpuPreferenceOfTheSettings() {
  wchar_t app_data[MAX_PATH];
  const DWORD length =
      ::GetEnvironmentVariable(L"APPDATA", app_data, MAX_PATH);
  if (length == 0 || length >= MAX_PATH) {
    return flutter::GpuPreference::NoPreference;
  }
  std::ifstream file(std::wstring(app_data, length) +
                         L"\\anicel\\gpu_settings.json",
                     std::ios::binary);
  const std::string text((std::istreambuf_iterator<char>(file)),
                         std::istreambuf_iterator<char>());
  // The stamp is the number after the version key, where there is one.
  const std::string stamp = "\"version\"";
  const size_t stamped = text.find(stamp);
  const size_t colon = stamped == std::string::npos
                           ? stamped
                           : text.find(':', stamped + stamp.size());
  if (colon != std::string::npos && std::atoi(text.c_str() + colon + 1) > 1) {
    return flutter::GpuPreference::NoPreference;
  }
  // The key's value is the next quoted word after it.
  const std::string key = "\"preference\"";
  const size_t at = text.find(key);
  const size_t open =
      at == std::string::npos ? at : text.find('"', at + key.size());
  const size_t close =
      open == std::string::npos ? open : text.find('"', open + 1);
  if (close == std::string::npos) {
    return flutter::GpuPreference::NoPreference;
  }
  const std::string name = text.substr(open + 1, close - open - 1);
  if (name == "lowPower") {
    return flutter::GpuPreference::LowPowerPreference;
  }
  if (name == "highPerformance") {
    return flutter::GpuPreference::HighPerformancePreference;
  }
  return flutter::GpuPreference::NoPreference;
}

}  // namespace

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  // Attach to console when present (e.g., 'flutter run') or create a
  // new console when running with a debugger.
  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

  // Initialize COM, so that it is available for use in the library and/or
  // plugins.
  ::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);

  flutter::DartProject project(L"data");
  // A frame's one picture is patched where it stands through Flutter GPU
  // (one-picture-per-frame, D7-2-Q3 유저 2026-10-24) — off unless asked for.
  project.set_enable_flutter_gpu(true);
  project.set_gpu_preference(GpuPreferenceOfTheSettings());

  std::vector<std::string> command_line_arguments =
      GetCommandLineArguments();
  if (HandToTheRunningWindow(command_line_arguments)) {
    ::CoUninitialize();
    return EXIT_SUCCESS;
  }

  // 🗣️관제 2026-12-02 23:42 (card a-warm-launch-takes-a-second-longer-
  // than-build-1105): 「엔진의 장치는 첫 프레임 뒤 · 드라이버만 시작 직후
  // 미리」 -- the GPU driver comes up on a thread of its own from here, as
  // Flutter's engine starts, on the adapter the same preference has Flutter
  // take; the GPU engine's device still opens after the first frame
  // (관제 2026-11-08 20:54). 🔬Surface Pro 11, 12-02: ready at 2.33 s, not
  // 3.22 s; started as the plugin registers, 2.87-3.04 s -- too late
  // (packages/gpu_engine/windows/gpu_engine_plugin_c_api.cpp has the
  // rest). Not before the files are handed on: that process ends at once.
  GpuEnginePluginCApiWarmTheDriver(
      static_cast<FlutterDesktopGpuPreference>(project.gpu_preference()));
  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  FlutterWindow window(project);
  Win32Window::Point origin(10, 10);
  Win32Window::Size size(1280, 720);
  if (!window.Create(L"Anicel", origin, size)) {
    return EXIT_FAILURE;
  }
  window.SetQuitOnClose(true);

  ::MSG msg;
  while (::GetMessage(&msg, nullptr, 0, 0)) {
    ::TranslateMessage(&msg);
    ::DispatchMessage(&msg);
  }

  ::CoUninitialize();
  return EXIT_SUCCESS;
}
