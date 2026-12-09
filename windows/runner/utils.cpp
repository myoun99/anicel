#include "utils.h"

#include <commctrl.h>
#include <flutter_windows.h>
#include <io.h>
#include <stdio.h>
#include <windows.h>

#include <iostream>

void CreateAndAttachConsole() {
  if (::AllocConsole()) {
    FILE *unused;
    if (freopen_s(&unused, "CONOUT$", "w", stdout)) {
      _dup2(_fileno(stdout), 1);
    }
    if (freopen_s(&unused, "CONOUT$", "w", stderr)) {
      _dup2(_fileno(stdout), 2);
    }
    std::ios::sync_with_stdio();
    FlutterDesktopResyncOutputStreams();
  }
}

std::vector<std::string> GetCommandLineArguments() {
  // Convert the UTF-16 command line arguments to UTF-8 for the Engine to use.
  int argc;
  wchar_t** argv = ::CommandLineToArgvW(::GetCommandLineW(), &argc);
  if (argv == nullptr) {
    return std::vector<std::string>();
  }

  std::vector<std::string> command_line_arguments;

  // Skip the first argument as it's the binary name.
  for (int i = 1; i < argc; i++) {
    command_line_arguments.push_back(Utf8FromUtf16(argv[i]));
  }

  ::LocalFree(argv);

  return command_line_arguments;
}

std::string Utf8FromUtf16(const wchar_t* utf16_string) {
  if (utf16_string == nullptr) {
    return std::string();
  }
  unsigned int target_length = ::WideCharToMultiByte(
      CP_UTF8, WC_ERR_INVALID_CHARS, utf16_string,
      -1, nullptr, 0, nullptr, nullptr)
    -1; // remove the trailing null character
  int input_length = (int)wcslen(utf16_string);
  std::string utf8_string;
  if (target_length == 0 || target_length > utf8_string.max_size()) {
    return utf8_string;
  }
  utf8_string.resize(target_length);
  int converted_length = ::WideCharToMultiByte(
      CP_UTF8, WC_ERR_INVALID_CHARS, utf16_string,
      input_length, utf8_string.data(), target_length, nullptr, nullptr);
  if (converted_length == 0) {
    return std::string();
  }
  return utf8_string;
}

// ⛔ONE spelling: the splash and main.cpp each wrote their own till the
// lost screen's channel made a third (2026-11-18).
std::wstring Utf16FromUtf8(const std::string& utf8_string) {
  if (utf8_string.empty()) {
    return std::wstring();
  }
  const int length = ::MultiByteToWideChar(
      CP_UTF8, 0, utf8_string.data(), static_cast<int>(utf8_string.size()),
      nullptr, 0);
  std::wstring utf16_string(static_cast<size_t>(length), L'\0');
  ::MultiByteToWideChar(CP_UTF8, 0, utf8_string.data(),
                        static_cast<int>(utf8_string.size()),
                        utf16_string.data(), length);
  return utf16_string;
}

// The longest path Windows names a file by (\\?\ paths), in UTF-16 units.
constexpr size_t kLongestPath = 32768;

// ⛔ONE way to read it: the splash and the restart each read their own with
// GetModuleFileNameW till the handover asked of another process's
// (2026-11-18). The same call for both sides, so two paths of one file are
// spelled alike where they are compared.
std::wstring ExecutableOf(HANDLE process) {
  std::wstring path(MAX_PATH, L'\0');
  for (;;) {
    DWORD length = static_cast<DWORD>(path.size());
    if (::QueryFullProcessImageNameW(process, 0, path.data(), &length)) {
      path.resize(length);
      return path;
    }
    if (::GetLastError() != ERROR_INSUFFICIENT_BUFFER ||
        path.size() >= kLongestPath) {
      return std::wstring();
    }
    path.resize(path.size() * 2);
  }
}

// utils.h says why a run stays behind, and that these are the only calls in
// the runner that bring a window forward.
bool StaysBehind() {
  static const bool behind =
      ::GetEnvironmentVariableW(L"ANICEL_STAY_BEHIND", nullptr, 0) > 0;
  return behind;
}

void ShowWindowAs(HWND window, int command) {
  if (!StaysBehind()) {
    ::ShowWindow(window, command);
    return;
  }
  ::SetWindowPos(window, HWND_BOTTOM, 0, 0, 0, 0,
                 SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE | SWP_SHOWWINDOW);
}

void PlaceWindow(HWND window, WINDOWPLACEMENT placement) {
  if (StaysBehind() && placement.showCmd != SW_HIDE) {
    placement.showCmd = SW_SHOWNOACTIVATE;
  }
  ::SetWindowPlacement(window, &placement);
}

void SetWindowPosAs(HWND window, HWND after, int x, int y, int width,
                    int height, UINT flags) {
  if (StaysBehind()) {
    after = after == HWND_TOP ? HWND_BOTTOM : after;
    flags |= SWP_NOACTIVATE;
  }
  ::SetWindowPos(window, after, x, y, width, height, flags);
}

// 🧪MEASURED 2026-12-03 00:09–00:29, drive.ps1 launch on the main PC while
// the user was away (no input for 900–2100 s, past the 200 s foreground
// lock), the foreground an Explorer window: without this style the app's
// main window took the foreground in 6 launches of 6, while still HIDDEN
// (FLUTTER_RUNNER_WIN32_WINDOW, visible=False, within a second of the
// start), whether or not SetChildContent's SetFocus ran while it was
// hidden; with it, 8 launches of 8 kept the person's window in front, the
// app first shown under it and drawing there. The hide-and-show calls
// above alone did not hold it.
void KeepFromActivation(HWND window) {
  if (!StaysBehind()) {
    return;
  }
  ::SetWindowLongPtr(window, GWL_EXSTYLE,
                     ::GetWindowLongPtr(window, GWL_EXSTYLE) |
                         WS_EX_NOACTIVATE);
}

void BringForward(HWND window) {
  if (StaysBehind()) {
    return;
  }
  if (::IsIconic(window)) {
    ::ShowWindow(window, SW_RESTORE);
  }
  ::SetForegroundWindow(window);
}

// 🗣️release-promo-video-Q3 · Q4 (유저 2026-12-09: the app's window alone is
// recorded on the main PC, on its left monitor, input posted — and 10-31
// 「컴퓨터 건들거니까 마우스나 키보드 뺏지말아줘」): the engine asks Windows
// to say when the pointer leaves the view at every move it is handed
// (TrackMouseEvent), and with the person's pointer elsewhere Windows says so
// at once — the press a posted move carries is let go, and the next move is
// a new one. 🔬12-09 on the main PC, the person's pointer on another
// monitor: three posted strokes drew nothing (E:/anicel-promo/trial, takes
// 3–4) while clicks went through; with this, the same strokes drew (takes
// 5–10). So a run that stays behind hears no leave: the view keeps what it
// was last handed till the next posted message.
namespace {

LRESULT CALLBACK HearingNoLeave(HWND view, UINT message, WPARAM wparam,
                                LPARAM lparam, UINT_PTR, DWORD_PTR) {
  if (message == WM_MOUSELEAVE) {
    return 0;
  }
  return ::DefSubclassProc(view, message, wparam, lparam);
}

constexpr UINT_PTR kHearingNoLeave = 0x412;

}  // namespace

void KeepPostedPresses(HWND view) {
  if (!StaysBehind()) {
    return;
  }
  ::SetWindowSubclass(view, HearingNoLeave, kHearingNoLeave, 0);
}

// The view takes the focus while its window is hidden (KeepFromActivation
// keeps that from activating it, measured), so posted keys reach it; once
// shown, only when its window already is the foreground.
void FocusWithin(HWND content) {
  const HWND window = ::GetAncestor(content, GA_ROOT);
  if (StaysBehind() && ::IsWindowVisible(window) &&
      ::GetForegroundWindow() != window) {
    return;
  }
  ::SetFocus(content);
}
