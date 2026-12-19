#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/encodable_value.h>
#include <flutter/flutter_view_controller.h>
#include <flutter/method_channel.h>

#include <memory>
#include <optional>
#include <vector>

#include "launch_splash.h"
#include "lost_screen.h"
#include "win32_window.h"

// What a second Anicel hands the running one (main.cpp): the running window
// carries kRunningWindowProp from its first frame on, and takes the paths in
// a WM_COPYDATA tagged kHandedFilesTag — UTF-8, each one ended by a NUL.
// flutter_window.cpp's kHandedFilesChannel says why.
inline constexpr wchar_t kRunningWindowProp[] = L"Anicel.TakesHandedFiles";
inline constexpr ULONG_PTR kHandedFilesTag = 0x414E4345;  // 'ANCE'

// A window that does nothing but host a Flutter view.
class FlutterWindow : public Win32Window {
 public:
  // Creates a new FlutterWindow hosting a Flutter view running |project|.
  explicit FlutterWindow(const flutter::DartProject& project);
  virtual ~FlutterWindow();

 protected:
  // Win32Window:
  bool OnCreate() override;
  void OnDestroy() override;
  LRESULT MessageHandler(HWND window, UINT const message, WPARAM const wparam,
                         LPARAM const lparam) noexcept override;

 private:
  // Asks the app whether |window| may close, and closes it when the app lets
  // go. The WM_CLOSE case in MessageHandler says why the runner asks.
  void AskTheAppToClose(HWND window);

  // Lets Dart switch |view|'s IME on while a text field holds the keyboard
  // and off everywhere else. The channel's constants say why.
  void ListenForTheIme(HWND view);

  // Lets Dart put this window full screen and back (I-103-Q2). The
  // channel's constants say why.
  void ListenForFullScreen();

  // Lets Dart say its launch stages on the splash (I-106).
  void ListenForLaunchStages();

  // Watches the device the screen draws on, says on the channel when it
  // goes, and lets Dart ask with Windows' windows and start again
  // (lost_screen.h).
  void ListenForTheScreen();

  // Watches a device of its own on the adapter the engine says it draws on
  // now — at the start, and once the engine stood again (a removed device's
  // watch says no more).
  void WatchTheScreen();

  // A word that the screen's device or context went: said to Dart by
  // |method|, as it is said today — or, where the engine restores, held for
  // the engine's answer (the constants by kScreenContextRestored say why).
  void HearTheScreenGo(const char* method, WPARAM reason, LPARAM seen_at);

  // The engine's answer to the word held, or none in time: |stands| where
  // it renders again in a context made anew.
  void HearTheEngineAnswer(bool stands);

  // Puts this window full screen over its monitor, or back where it stood,
  // and says on the channel which it is now.
  void SetFullScreen(bool on);

  // Lets Dart hand back where the last run left this window, and hears
  // where it stands (I-116). The channel's constants say why.
  void ListenForPlace();

  // Puts this window's normal rect at |normal|, maximized or not — hidden
  // still until the first frame, which shows it so.
  void SetPlace(const RECT& normal, bool maximized);

  // Says on the channel where this window stands, unless it is hidden,
  // minimized or full screen.
  void SayPlace();

  // Says to Dart the paths a second Anicel handed this window in |data|.
  void SayHandedFiles(const COPYDATASTRUCT& data);

  // The view's key messages on their way to the engine: a modifier Windows
  // has let go of is let go of in the engine too (F-411). The constants by
  // kLetGoWithWindows say why. And its mouse moves: one with a button down
  // that no mouse pressed goes no further (IsAMoveNoMouseMade).
  static LRESULT CALLBACK LetGoWithWindows(HWND view, UINT message,
                                           WPARAM wparam, LPARAM lparam,
                                           UINT_PTR id, DWORD_PTR window);

  // A modifier key-down handed to the engine and not yet let go of: the key
  // and its shape — the scan code and the extended bit, which name the
  // physical key the engine records.
  struct HeldModifier {
    WPARAM key;
    LPARAM shape;
  };
  std::vector<HeldModifier> held_modifiers_;

  // Whether the last mouse press handed to the view was one Windows made
  // from a pen or a touch, and no button has come up since — what tells a
  // move with a button down no mouse pressed (IsAMoveNoMouseMade).
  bool pointer_press_held_ = false;

  // Whether a pen or a finger came up off the view and the mouse echo
  // Windows sends after it has not come yet — what tells that echo, handed
  // to this window while a dialog blocks it, from a real click there
  // (IsAClickOnABlockedWindow, F-718).
  bool echo_owed_ = false;

  // The project to run.
  flutter::DartProject project_;

  // The Flutter instance hosted by this window.
  std::unique_ptr<flutter::FlutterViewController> flutter_controller_;

  // Where Dart says a text field took or let go of the keyboard.
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
      ime_channel_;

  // Where Dart asks for full screen, and hears what the window did.
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
      window_channel_;

  // Where Dart hands the window its place back, and hears where it stands.
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
      place_channel_;

  // Where Dart says its launch stages.
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
      launch_channel_;

  // Where Dart hears the files a second Anicel handed this window.
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
      files_channel_;

  // Where Dart hears that the screen's device went, asks with Windows'
  // windows and starts again — and what watches the device.
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
      screen_channel_;
  std::unique_ptr<ScreenWatch> screen_watch_;

  // The first word of a loss, held while an engine that restores answers:
  // the method it is said to Dart by, its reason and the moment it was seen.
  struct HeldWord {
    const char* method;
    WPARAM reason;
    LPARAM seen_at;
  };
  std::optional<HeldWord> held_word_;

  // When the screen last stood again (ms since 1970 UTC): a word seen
  // before it is of the loss that was answered — the old watch's, posted
  // before it was let go of.
  LPARAM stood_again_at_ = 0;

  // Whether the window covers its monitor, and how it stood before — its
  // place, its size, whether it was maximized, and its frame's style.
  bool full_screen_ = false;
  WINDOWPLACEMENT placement_before_full_screen_ = {sizeof(WINDOWPLACEMENT)};
  LONG_PTR style_before_full_screen_ = 0;

  // Whether the first frame shows the window maximized, as the last run
  // left it; whether a placement is being handed back right now; whether
  // the user is dragging the frame.
  bool show_maximized_ = false;
  bool placing_ = false;
  bool sizing_ = false;

  // Whether the app has drawn a frame, and so has someone to answer a close.
  bool app_can_answer_ = false;

  // Stands on screen from before the engine starts until its first frame.
  LaunchSplash launch_splash_;
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
