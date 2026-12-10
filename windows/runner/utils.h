#ifndef RUNNER_UTILS_H_
#define RUNNER_UTILS_H_

#include <windows.h>

#include <string>
#include <vector>

// Creates a console for the process, and redirects stdout and stderr to
// it for both the runner and the Flutter library.
void CreateAndAttachConsole();

// Takes a null-terminated wchar_t* encoded in UTF-16 and returns a std::string
// encoded in UTF-8. Returns an empty std::string on failure.
std::string Utf8FromUtf16(const wchar_t* utf16_string);

// Takes a std::string encoded in UTF-8 and returns a std::wstring encoded in
// UTF-16 — empty for an empty one.
std::wstring Utf16FromUtf8(const std::string& utf8_string);

// The full path of the executable |process| runs — this one's for
// GetCurrentProcess() — or empty where Windows does not say.
std::wstring ExecutableOf(HANDLE process);

// 🗣️a-measured-app-on-the-main-pc-takes-the-users-focus (관제 2026-12-02,
// 유저 「왜 앱을 백그라운드로 안띄우고 포커스 가져가는거야」 — and 10-31
// 「컴퓨터 건들거니까 마우스나 키보드 뺏지말아줘」): a run started with
// ANICEL_STAY_BEHIND set never takes the person at the machine. Every
// window it shows goes under the others, nothing is activated, and nothing
// asks for the foreground. `tool/qa/drive.ps1 launch` sets it: the one way
// a session starts the app on a machine somebody uses.
// 🧭THE PRODUCT'S RUNNER, NOT THE MEASUREMENT LANE'S PATCH (my call, the
// card left it to me): the patch (stroke-lag-probe.patch, 11-04) reached
// only the builds that carried it, while drive.ps1 drives master's builds,
// which showed and activated as a person's start does. And it covered the
// calls it knew of: on 11-16 a probe built with it still took the
// foreground once the user had been idle past the 200 s foreground lock.
// That is the case the switch is measured in (utils.cpp, KeepFromActivation:
// the window style is what holds; showing without activating was not
// enough). Here one
// switch reaches every build, and every call that can bring a window
// forward goes through the functions below, all in utils.cpp
// (`a_run_that_stays_behind_never_takes_the_foreground_test`). The cost is
// one environment read at the start; a person's start never sets it.
bool StaysBehind();

// Shows |window| as |command| (SW_SHOWNORMAL, SW_SHOWMAXIMIZED) asks. A run
// that stays behind shows it under every other window, not activated, and
// not maximized: Windows has no maximize that does not activate.
void ShowWindowAs(HWND window, int command);

// Gives |window| |placement|. A run that stays behind shows it unactivated.
void PlaceWindow(HWND window, WINDOWPLACEMENT placement);

// SetWindowPos. A run that stays behind never activates |window|, and moves
// it to the bottom where |after| asks for the top.
void SetWindowPosAs(HWND window, HWND after, int x, int y, int width,
                    int height, UINT flags);

// Restores |window| and brings it to the foreground. A run that stays
// behind leaves it where it stands.
void BringForward(HWND window);

// Makes |window|, just created, one that nothing activates but an explicit
// SetForegroundWindow (WS_EX_NOACTIVATE) — in a run that stays behind.
void KeepFromActivation(HWND window);

// Gives |content| the keyboard focus. A run that stays behind does so while
// its window is hidden, and once shown only when its window already is the
// foreground: SetFocus activates.
void FocusWithin(HWND content);

// Keeps a press posted to |view| held where the person's pointer is not on
// it — in a run that stays behind, which is driven by posted input
// (tool/qa/drive.ps1 act) while the person's pointer is wherever they are.
void KeepPostedPresses(HWND view);

// Gets the command line arguments passed in as a std::vector<std::string>,
// encoded in UTF-8. Returns an empty std::vector<std::string> on failure.
std::vector<std::string> GetCommandLineArguments();

#endif  // RUNNER_UTILS_H_
