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
  private var stands = false
  private var isBeingPut = false

  func hear(messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(
      name: "anicel/quit_question", binaryMessenger: messenger)
    channel.setMethodCallHandler { [weak self] call, result in
      guard call.method == "answered" else {
        result(FlutterMethodNotImplemented)
        return
      }
      self?.stands = false
      result(nil)
    }
    self.channel = channel
  }

  func ask(_ put: () -> NSApplication.TerminateReply)
    -> NSApplication.TerminateReply
  {
    // Asked from within the putting, it is Flutter's own: before Dart is up
    // there is no one to ask, and the app just ends.
    if stands && !isBeingPut {
      return .terminateCancel
    }
    stands = true
    isBeingPut = true
    defer { isBeingPut = false }
    return put()
  }
}
