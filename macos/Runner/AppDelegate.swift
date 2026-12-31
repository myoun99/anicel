import Cocoa
import FlutterMacOS

@main
class AppDelegate: FlutterAppDelegate {
  /// The question an asked quit puts to the user (「save?」), from the asking
  /// till it is answered.
  let quitQuestion = QuitQuestion()

  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    return true
  }

  override func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
    return true
  }

  /// ⌘Q, the Dock's Quit, a log-out — and the window's red button, which
  /// asks for the same (`CloseIsQuit`). FlutterAppDelegate holds the app
  /// back and has Dart ask.
  override func applicationShouldTerminate(_ sender: NSApplication)
    -> NSApplication.TerminateReply
  {
    return quitQuestion.ask { super.applicationShouldTerminate(sender) }
  }
}

/// ONE QUESTION AT A TIME: a quit asked for again while the first one's
/// question is still on screen is no answer to it.
///
/// 🚨Flutter takes it for one. From the first asking its termination handler
/// says the app should end (`_shouldTerminate`, FlutterEngine.mm of 3.47.4),
/// so whatever asks again before Dart has answered — the second click of a
/// double one on the red button, ⌘Q twice — ended the app at once, with the
/// work the question was about.
///
/// Dart says when the question is answered
/// (lib/src/native/mac_quit_question.dart): the quit Flutter itself asks for
/// on a 「yes」 comes after that, and goes through.
///
/// UNVERIFIED-ON-DEVICE: authored on the Windows workstation.
final class QuitQuestion {
  private var channel: FlutterMethodChannel?
  private weak var window: NSWindow?
  private var stands = false
  private var isBeingPut = false

  /// Whether the user is asked: a quit with nothing to lose is answered
  /// without a word, and its window stays where it was put away.
  private var isOnScreen = false

  func hear(messenger: FlutterBinaryMessenger, over window: NSWindow) {
    self.window = window
    let channel = FlutterMethodChannel(
      name: "anicel/quit_question", binaryMessenger: messenger)
    channel.setMethodCallHandler { [weak self] call, result in
      switch call.method {
      case "asked":
        self?.isOnScreen = true
        self?.bringUp()
        result(nil)
      case "answered":
        self?.stands = false
        self?.isOnScreen = false
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    self.channel = channel
  }

  /// The window the question stands in, in front: hidden or in the Dock it
  /// asked where nobody saw, and the quit looked like no answer at all (card
  /// a-mac-app-out-of-sight-asks-about-saving-where-nobody-sees, seen on the
  /// Mac 2027-01-01).
  private func bringUp() {
    NSApp.unhide(nil)
    if let window = window {
      if window.isMiniaturized {
        window.deminiaturize(nil)
      }
      window.makeKeyAndOrderFront(nil)
    }
    NSApp.activate(ignoringOtherApps: true)
  }

  func ask(_ put: () -> NSApplication.TerminateReply)
    -> NSApplication.TerminateReply
  {
    // Asked from within the putting, it is Flutter's own: before Dart is up
    // there is no one to ask, and the app just ends.
    if stands && !isBeingPut {
      // Put away again with the question on it.
      if isOnScreen {
        bringUp()
      }
      return .terminateCancel
    }
    stands = true
    isBeingPut = true
    defer { isBeingPut = false }
    return put()
  }
}
