import AVFoundation
import Cocoa
import FileProvider
import FlutterMacOS
import IOKit.ps
import UniformTypeIdentifiers

/// Anicel pen sidecar (pen program, PEN-4 — macOS).
///
/// Flutter's macOS embedder does not deliver tablet pressure/tilt from
/// external tablets (flutter/flutter#146387): Wacom-style drivers
/// synthesize mouse events whose NSEvent carries `.tabletPoint` data the
/// embedder drops. This monitor restores it: a LOCAL event monitor (this
/// app's events only — no accessibility permission involved) forwards
/// pressure/tilt onto the 'qa_pen/macos' event channel, the same
/// pressure-sidecar contract as the Windows Wintab bridge.
///
/// UNVERIFIED-ON-DEVICE: authored on the Windows workstation; needs one
/// macOS build + a tablet pass (the input inspector's 'mac p=' line is
/// the check). Runner-owned so no plugin registrant churn.
class PenSidecarStreamHandler: NSObject, FlutterStreamHandler {
  private var sink: FlutterEventSink?
  private var monitor: Any?

  func onListen(
    withArguments arguments: Any?,
    eventSink events: @escaping FlutterEventSink
  ) -> FlutterError? {
    sink = events
    // Tablet-capable events: dedicated tabletPoint events AND the mouse
    // events that carry a tablet subtype (how most drivers deliver).
    let mask: NSEvent.EventTypeMask = [
      .tabletPoint, .leftMouseDown, .leftMouseDragged,
    ]
    monitor = NSEvent.addLocalMonitorForEvents(matching: mask) {
      [weak self] event in
      self?.forward(event)
      return event
    }
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    if let monitor = monitor {
      NSEvent.removeMonitor(monitor)
    }
    monitor = nil
    sink = nil
    return nil
  }

  private func forward(_ event: NSEvent) {
    guard let sink = sink else { return }
    let isTablet =
      event.type == .tabletPoint || event.subtype == .tabletPoint
    guard isTablet else { return }
    sink([
      "pressure": Double(event.pressure),
      "tiltX": Double(event.tilt.x),
      "tiltY": Double(event.tilt.y),
      "timeMs": event.timestamp * 1000.0,
      "eraser": false,
    ])
  }
}

/// PICK-2/PICK-5: path grants on macOS.
///
/// macOS looks like Windows and behaves like iPadOS. It runs sandboxed
/// (`com.apple.security.app-sandbox` in both entitlement files), so a panel
/// selection extends the sandbox to EXACTLY the item picked and to nothing
/// beside it. Since the single-file format a project is ONE `.anicel` and
/// its recovery overlay lives in the app container, so the file itself is
/// the unit of permission for a PROJECT (PICK-6) — every save appends into
/// exactly the item picked. Folder mode remains for the folder-shaped picks
/// (cut-folder import, sequence export, the recordings directory, relink).
///
/// A referenced MEDIA file wants the same file-shaped grant for the
/// opposite reason: it is not written to, and asking the user to grant its
/// containing folder would be asking for more than the job needs. Hence two
/// modes over one grant vocabulary.
///
/// The two entitlements this needs are `files.user-selected.read-write` (or
/// the panel opens and every read of its result fails) and
/// `files.bookmarks.app-scope` (or a granted folder dies at relaunch).
///
/// UNVERIFIED-ON-DEVICE: authored on the Windows workstation like the pen
/// sidecar above. Needs one macOS build.
final class PathGrantHandler {
  /// Items this process holds a scope on, keyed by path — FILES as well as
  /// folders since PICK-5. Nothing removes entries — see the iOS twin for
  /// why: stopping a scope mid-session would pull the floor out from under
  /// the open project's own saves and carried-media reads.
  private var scopedItems: [String: URL] = [:]

  func handle(
    _ call: FlutterMethodCall, host: NSWindow?, _ result: @escaping FlutterResult
  ) {
    let arguments = call.arguments as? [String: Any]
    switch call.method {
    case "pickProjectFolder":
      pick(
        initialDirectory: arguments?["initialDirectory"] as? String,
        allowMultiple: arguments?["allowMultiple"] as? Bool ?? false,
        host: host, result: result)
    case "pickFiles":
      pickFiles(
        utis: arguments?["utis"] as? [String] ?? [],
        allowMultiple: arguments?["allowMultiple"] as? Bool ?? false,
        host: host, result: result)
    case "exportFile":
      exportFile(
        sourcePath: arguments?["sourcePath"] as? String,
        suggestedName: arguments?["suggestedName"] as? String,
        host: host, result: result)
    case "resolveBookmark":
      resolve(base64: arguments?["bookmark"] as? String, result: result)
    case "replaceFileCoordinated":
      // The iOS twin's coordinated replace, verbatim: a sandboxed macOS
      // app writing into a File Provider location meets the same refusal,
      // and the same coordinator is the sanctioned way through it.
      PathGrantHandler.replaceFileCoordinated(
        sourcePath: arguments?["sourcePath"] as? String,
        destinationPath: arguments?["destinationPath"] as? String,
        result: result)
    case "readFileCoordinated":
      PathGrantHandler.readFileCoordinated(
        sourcePath: arguments?["sourcePath"] as? String,
        destinationPath: arguments?["destinationPath"] as? String,
        result: result)
    case "requestFileDownload":
      PathGrantHandler.requestFileDownload(
        sourcePath: arguments?["sourcePath"] as? String, result: result)
    case "readInPlaceCoordinated":
      PathGrantHandler.readInPlaceCoordinated(
        sourcePath: arguments?["sourcePath"] as? String, result: result)
    case "touchFileCoordinated":
      PathGrantHandler.touchFileCoordinated(
        sourcePath: arguments?["sourcePath"] as? String, result: result)
    case "requestMicrophone":
      PathGrantHandler.requestMicrophone(result: result)
    default:
      // The channel's other methods are mobile-only on the Dart side —
      // `ensureInitialized` early-returns for every non-mobile platform and
      // the two all-files methods short-circuit for non-Android — so
      // answering them here would be unreachable code pretending to be a
      // contract.
      result(FlutterMethodNotImplemented)
    }
  }

  /// F-178: the audio capture grant, answered AFTER the user has spoken —
  /// the iOS twin's contract. The take must not roll while the system
  /// dialog is still up; a grant or a refusal already given answers at once
  /// (a refusal is undone in System Settings ▸ Privacy ▸ Microphone).
  static func requestMicrophone(result: @escaping FlutterResult) {
    AVCaptureDevice.requestAccess(for: .audio) { granted in
      DispatchQueue.main.async { result(granted) }
    }
  }

  func pick(
    initialDirectory: String?, allowMultiple: Bool, host: NSWindow?,
    result: @escaping FlutterResult
  ) {
    let panel = NSOpenPanel()
    panel.canChooseDirectories = true
    panel.canChooseFiles = false
    panel.allowsMultipleSelection = allowMultiple
    panel.canCreateDirectories = true
    if let initialDirectory, !initialDirectory.isEmpty {
      panel.directoryURL = URL(fileURLWithPath: initialDirectory)
    }
    present(panel: panel, host: host, result: result)
  }

  /// PICK-5: files, in place, with a scope on each.
  ///
  /// macOS reaches this through `file_selector_macos` today and that works —
  /// NSOpenPanel hands back the real URL, no copy involved. What it does NOT
  /// hand back is a bookmark, so a reference recorded from it dies at the
  /// next launch inside the sandbox. Same panel, one extra step.
  func pickFiles(
    utis: [String], allowMultiple: Bool, host: NSWindow?,
    result: @escaping FlutterResult
  ) {
    let panel = NSOpenPanel()
    panel.canChooseDirectories = false
    panel.canChooseFiles = true
    panel.allowsMultipleSelection = allowMultiple
    panel.canCreateDirectories = false
    // A cloud file comes back as it stands instead of downloading first
    // behind the panel's own spinner (유저 2026-09-27: 「프로젝트파일을
    // 열땐 우리 창으로 클라우드에서 다운중이라고 표시 … 그쪽으로
    // 통합하고싶어」). The default, true, refuses a file that is not local
    // and downloads it before the panel lets go; false leaves the download
    // and its progress to the app — which already has them: an open waits
    // in its window (FolderPicker.materializeOpenedFile), and a placement
    // on the import window's status line.
    panel.canDownloadUbiquitousContents = false
    // Left unset when the list is empty or none of it resolves — an empty
    // `allowedContentTypes` would grey out every file in the panel, which
    // reads as a broken dialog rather than as "no filter".
    if !utis.isEmpty {
      let types = utis.compactMap { UTType($0) }
      if !types.isEmpty {
        panel.allowedContentTypes = types
      }
    }
    present(panel: panel, host: host, result: result)
  }

  /// PICK-6: hands a finished file to the user's chosen location.
  ///
  /// macOS DOES have a save panel, so the inversion iOS forces is not needed
  /// here — but the CONTRACT is shared: Dart writes into the app container
  /// and asks for the file to be placed. Keeping one contract means Dart
  /// never has to know that one platform hands over a file and another hands
  /// back a path.
  ///
  /// The move happens here rather than in Dart because the sandbox extends
  /// to the panel's answer, and doing it while that answer is fresh is the
  /// simplest way to be sure the write is inside it.
  func exportFile(
    sourcePath: String?, suggestedName: String?, host: NSWindow?,
    result: @escaping FlutterResult
  ) {
    guard let sourcePath, !sourcePath.isEmpty else {
      result(["status": "unavailable"])
      return
    }
    let source = URL(fileURLWithPath: sourcePath)
    let panel = NSSavePanel()
    let name = suggestedName ?? source.lastPathComponent
    panel.nameFieldStringValue = name
    panel.canCreateDirectories = true
    // H73 (user 2026-11-24: "the extension is not added like on Windows —
    // solve it the same way on every platform"): what is written decides
    // the extension — the name Dart suggests — and a name typed bare still
    // ends in it. Everywhere else the APP appends it after the window
    // answers (`_withItsSuffix`, folder_pick_flow.dart); here it cannot:
    // the sandbox grants the one URL the panel answered, and the same name
    // with a suffix is a file the app was never handed (cf28c8677). So the
    // panel is told the type and appends it itself. Left unset where the
    // name has no extension, as `pickFiles` leaves an empty filter unset.
    let suffix = URL(fileURLWithPath: name).pathExtension
    if !suffix.isEmpty, let type = UTType(filenameExtension: suffix) {
      panel.allowedContentTypes = [type]
    }
    let complete: (NSApplication.ModalResponse) -> Void = { [weak self] response in
      guard response == .OK, let destination = panel.url else {
        result(["status": "cancelled"])
        return
      }
      guard let self else {
        result(["status": "unavailable"])
        return
      }
      do {
        // The panel already asked about overwriting; `moveItem` refuses a
        // destination that exists, so the yes it collected has to be acted
        // on here.
        if FileManager.default.fileExists(atPath: destination.path) {
          try FileManager.default.removeItem(at: destination)
        }
        try FileManager.default.moveItem(at: source, to: destination)
      } catch {
        result(["status": "unavailable"])
        return
      }
      result(self.grantPayload(for: destination))
    }
    if let host {
      panel.beginSheetModal(for: host, completionHandler: complete)
    } else {
      panel.begin(completionHandler: complete)
    }
  }

  private func present(
    panel: NSOpenPanel, host: NSWindow?, result: @escaping FlutterResult
  ) {
    let complete: (NSApplication.ModalResponse) -> Void = { [weak self] response in
      // The cancel reply comes FIRST and does not need self — a dropped
      // reply is an unkillable hang on the Dart side, not a visible error.
      guard response == .OK, !panel.urls.isEmpty else {
        result(["status": "cancelled"])
        return
      }
      guard let self else {
        result(["status": "unavailable"])
        return
      }
      result(self.grantPayload(for: panel.urls))
    }
    // A SHEET, not `begin`'s modeless panel. Modeless, it leaves the canvas
    // fully clickable underneath and can be sent behind a full-screen drawing
    // window — the user sees "nothing happened" and opens a second one.
    if let host {
      panel.beginSheetModal(for: host, completionHandler: complete)
    } else {
      panel.begin(completionHandler: complete)
    }
  }

  private func resolve(base64: String?, result: @escaping FlutterResult) {
    guard let base64, let data = Data(base64Encoded: base64) else {
      result(["status": "unavailable"])
      return
    }
    var isStale = false
    do {
      let url = try URL(
        resolvingBookmarkData: data, options: .withSecurityScope,
        relativeTo: nil, bookmarkDataIsStale: &isStale)
      // The payload carries a FRESH bookmark; `_openRecent` stores it, which
      // is what stops an app-scoped bookmark decaying until it one day
      // refuses and drops the user into the reconnect flow for no visible
      // reason. That is also why `isStale` needs no separate channel field.
      result(grantPayload(for: url, requiringScope: true))
    } catch {
      result(["status": "unavailable"])
    }
  }

  /// Takes the scope and mints a bookmark. The path it reports is an
  /// ordinary POSIX path — once the scope is open the sandbox extension
  /// applies process-wide, so the Dart save stack keeps using `dart:io`.
  /// Not private: what Finder hands says its files with it too
  /// ([HandedFilesDoor]).
  func grantPayload(for url: URL, requiringScope: Bool = false)
    -> [String: Any?]
  {
    let opened = url.startAccessingSecurityScopedResource()
    // See the iOS twin: a bookmark that resolves but will not open its scope
    // is not a grant.
    if requiringScope && !opened {
      return ["status": "unavailable"]
    }
    // Recorded unconditionally. A URL handed back by NSOpenPanel is NOT a
    // security-scoped URL — Powerbox extends the sandbox to the process
    // directly and `startAccessingSecurityScopedResource` returns false for
    // it — so keying the insert on that flag left `scopedItems` empty after
    // every fresh pick.
    // 🚨SAID TO BE A STRING: with the floor at iOS 16 / macOS 13 a URL has a
    // `path(percentEncoded:)` beside its `path`, and where Any is asked for
    // Swift takes the function — it builds, and the channel cannot carry one.
    // A picked file opened nothing, and no word was said (검증/맥 2026-12-29).
    let path: String = url.path
    scopedItems[path] = url
    var bookmark: String?
    do {
      // `.withSecurityScope` is the macOS spelling — the iOS runner uses
      // `.minimalBookmark`, and each throws on the other platform.
      let data = try url.bookmarkData(
        options: .withSecurityScope, includingResourceValuesForKeys: nil,
        relativeTo: nil)
      bookmark = data.base64EncodedString()
    } catch {
      bookmark = nil
    }
    // One payload shape for one item and for many — see the iOS twin.
    return ["status": "granted", "items": [["path": path, "bookmark": bookmark]]]
  }

  /// The same, for a pick that may have returned several URLs. A URL that
  /// fails to grant is dropped rather than failing the batch.
  private func grantPayload(for urls: [URL]) -> [String: Any?] {
    if urls.isEmpty {
      return ["status": "cancelled"]
    }
    var items: [[String: Any?]] = []
    for url in urls {
      let payload = grantPayload(for: url)
      if let granted = payload["items"] as? [[String: Any?]] {
        items.append(contentsOf: granted)
      }
    }
    return items.isEmpty
      ? ["status": "unavailable"] : ["status": "granted", "items": items]
  }

  /// Overwrites [destinationPath] with [sourcePath]'s bytes through an
  /// `NSFileCoordinator` — see the iOS twin for the whole story (실측
  /// 08-26, iPhone + Google Drive: plain writes into a provider file are
  /// refused; the coordinated replace is the sanctioned way through).
  static func replaceFileCoordinated(
    sourcePath: String?, destinationPath: String?,
    result: @escaping FlutterResult
  ) {
    guard let sourcePath, let destinationPath else {
      result(["status": "unavailable"])
      return
    }
    DispatchQueue.global(qos: .userInitiated).async {
      let source = URL(fileURLWithPath: sourcePath)
      let destination = URL(fileURLWithPath: destinationPath)
      let coordinator = NSFileCoordinator(filePresenter: nil)
      var coordinationError: NSError?
      var writeError: Error?
      // Both items are coordinated: the source is MOVING, the destination
      // is being REPLACED — which is what tells a provider「the same item,
      // new content」rather than「one deleted, another created」.
      coordinator.coordinate(
        writingItemAt: source, options: .forMoving,
        writingItemAt: destination, options: .forReplacing,
        error: &coordinationError
      ) { from, to in
        do {
          // A MOVE first. Beside the destination (the save's own temp) it
          // is the rename a direct save costs — no second copy of the
          // archive. The copy is the road for a source on another volume
          // (this run's staging room, under a file-scoped grant), where a
          // move would be a copy anyway.
          if FileManager.default.fileExists(atPath: to.path) {
            _ = try FileManager.default.replaceItemAt(to, withItemAt: from)
          } else {
            try FileManager.default.moveItem(at: from, to: to)
          }
        } catch {
          do {
            let data = try Data(contentsOf: from, options: .mappedIfSafe)
            try data.write(to: to, options: .atomic)
          } catch {
            writeError = error
          }
        }
      }
      let failure = coordinationError ?? (writeError as NSError?)
      DispatchQueue.main.async {
        if let failure {
          result([
            "status": "unavailable", "message": failure.localizedDescription,
          ])
        } else {
          // The ONE payload dialect: `items`, for one and for many alike.
          // Speaking `path` here made every coordinated call decode as
          // UNAVAILABLE in Dart — the replace ran, the file landed, and
          // the app told the user the location had refused it.
          result(["status": "granted", "items": [["path": destinationPath]]])
        }
      }
    }
  }

  /// The READ twin: a File Provider document can be a non-materialised
  /// placeholder, and a plain read of one fails even inside an open
  /// security scope. Coordinated reading tells the provider to download;
  /// the bytes are staged into [destinationPath] for Dart to read.
  /// Asks the provider to bring a file's bytes down, and COPIES NOTHING.
  ///
  /// 유저 2026-08-27: 「사본은 왠만하면 만들고싶지않아」. The request used
  /// to live inside [readFileCoordinated], which meant the only way to
  /// trigger a download was to stage a second copy of a file the cloud
  /// client is already keeping locally — the same bytes twice, and a
  /// temp file whose lifetime nobody owned. Asked on its own, the open
  /// can simply WAIT for the item the user picked and then read it where
  /// it lies.
  ///
  /// Best-effort by design: this is the documented request for iCloud and
  /// File Provider items and it throws for a plain local file, where
  /// there was nothing to fetch in the first place. Either way the answer
  /// is the same — ask, then let the caller's own reads decide when the
  /// file is ready, which is the one signal every platform agrees on.
  static func requestFileDownload(
    sourcePath: String?, result: @escaping FlutterResult
  ) {
    guard let sourcePath else {
      result(["status": "unavailable"])
      return
    }
    DispatchQueue.global(qos: .userInitiated).async {
      let source = URL(fileURLWithPath: sourcePath)
      try? FileManager.default.startDownloadingUbiquitousItem(at: source)
      DispatchQueue.main.async {
        result(["status": "granted", "items": [["path": sourcePath]]])
      }
    }
  }

  /// The iOS twin's in-place coordinated read, verbatim: the item is
  /// opened inside a coordinated read and closed again — the ask a File
  /// Provider actually answers with its current content — and nothing is
  /// copied. A `~/Library/CloudStorage` document under Drive for desktop
  /// meets the same provider discipline a sandboxed app meets on iOS.
  static func readInPlaceCoordinated(
    sourcePath: String?, result: @escaping FlutterResult
  ) {
    guard let sourcePath else {
      result(["status": "unavailable"])
      return
    }
    DispatchQueue.global(qos: .userInitiated).async {
      let source = URL(fileURLWithPath: sourcePath)
      try? FileManager.default.startDownloadingUbiquitousItem(at: source)
      let coordinator = NSFileCoordinator(filePresenter: nil)
      var coordinationError: NSError?
      var readError: Error?
      coordinator.coordinate(
        readingItemAt: source, options: [],
        error: &coordinationError
      ) { url in
        do {
          let handle = try FileHandle(forReadingFrom: url)
          try handle.close()
        } catch {
          readError = error
        }
      }
      let failure = coordinationError ?? (readError as NSError?)
      DispatchQueue.main.async {
        if let failure {
          result([
            "status": "unavailable", "message": failure.localizedDescription,
          ])
        } else {
          result(["status": "granted", "items": [["path": sourcePath]]])
        }
      }
    }
  }

  /// The iOS twin's coordinated touch, verbatim: a coordinated write whose
  /// block only sets the modification date, after an append the app made
  /// in place — the coordination is what a File Provider hears (M-1).
  static func touchFileCoordinated(
    sourcePath: String?, result: @escaping FlutterResult
  ) {
    guard let sourcePath else {
      result(["status": "unavailable"])
      return
    }
    DispatchQueue.global(qos: .userInitiated).async {
      let url = URL(fileURLWithPath: sourcePath)
      let coordinator = NSFileCoordinator(filePresenter: nil)
      var coordinationError: NSError?
      coordinator.coordinate(
        writingItemAt: url, options: [], error: &coordinationError
      ) { url in
        try? FileManager.default.setAttributes(
          [.modificationDate: Date()], ofItemAtPath: url.path)
      }
      DispatchQueue.main.async {
        if let failure = coordinationError {
          result([
            "status": "unavailable", "message": failure.localizedDescription,
          ])
        } else {
          result(["status": "granted", "items": [["path": sourcePath]]])
        }
      }
    }
  }

  static func readFileCoordinated(
    sourcePath: String?, destinationPath: String?,
    result: @escaping FlutterResult
  ) {
    guard let sourcePath, let destinationPath else {
      result(["status": "unavailable"])
      return
    }
    DispatchQueue.global(qos: .userInitiated).async {
      let source = URL(fileURLWithPath: sourcePath)
      let destination = URL(fileURLWithPath: destinationPath)
      // Say out loud what the coordinated read below only implies: BRING
      // THE BYTES DOWN. Best-effort by design — this is the documented
      // request for iCloud and File Provider items, and it throws for a
      // plain local file, where the read that follows needs nothing. It
      // does not make the fetch instant, which is why the Dart caller
      // waits rather than treating one refusal as the answer.
      try? FileManager.default.startDownloadingUbiquitousItem(at: source)
      let coordinator = NSFileCoordinator(filePresenter: nil)
      var coordinationError: NSError?
      var readError: Error?
      coordinator.coordinate(
        readingItemAt: source, options: [],
        error: &coordinationError
      ) { url in
        do {
          let data = try Data(contentsOf: url, options: .mappedIfSafe)
          try data.write(to: destination, options: .atomic)
        } catch {
          readError = error
        }
      }
      let failure = coordinationError ?? (readError as NSError?)
      DispatchQueue.main.async {
        if let failure {
          result([
            "status": "unavailable", "message": failure.localizedDescription,
          ])
        } else {
          // The ONE payload dialect: `items`, for one and for many alike.
          // Speaking `path` here made every coordinated call decode as
          // UNAVAILABLE in Dart — the replace ran, the file landed, and
          // the app told the user the location had refused it.
          result(["status": "granted", "items": [["path": destinationPath]]])
        }
      }
    }
  }
}

/// The names of the menu's items AppKit answers itself — hide and quit — in
/// the app's language. Flutter's menu copies each of them off the xib's,
/// found by its action, name and all (FlutterMenuPlugin), so the xib's own
/// items are named, before Dart sets the menu that copies them.
///
/// UNVERIFIED-ON-DEVICE: authored on the Windows workstation.
final class MenuNames {
  private let channel: FlutterMethodChannel

  /// The xib's items, kept: the menu Dart sets stands in their place.
  private var items: [NSMenuItem] = []

  init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(
      name: "anicel/menu_names", binaryMessenger: messenger)
    channel.setMethodCallHandler { [weak self] call, result in
      guard call.method == "sayNames",
        let names = call.arguments as? [String: String]
      else {
        result(FlutterMethodNotImplemented)
        return
      }
      self?.say(names)
      result(nil)
    }
  }

  private func say(_ names: [String: String]) {
    if items.isEmpty {
      items = NSApp.mainMenu?.items ?? []
    }
    name(items, names)
  }

  private func name(_ items: [NSMenuItem], _ names: [String: String]) {
    for item in items {
      if let action = item.action,
        let name = names[NSStringFromSelector(action)]
      {
        item.title = name
      }
      if let inner = item.submenu {
        name(inner.items, names)
      }
    }
  }
}

/// The keys a name is written with in the Mac's own save and open windows:
/// ⌘A, ⌘C, ⌘V, ⌘X and ⌘Z.
///
/// Those windows have no such keys of their own: a Mac app gives them by the
/// items of its Edit menu, and this app has none (🗣️유저 2026-12-19,
/// 「「Anicel」 하나만 남긴다」) — ⌘A did nothing in the save window's name
/// (검증/맥 2027-01-01). So they are lent to the one menu while such a
/// window has the keys, unseen, and taken back as it lets them go: ⛔never
/// there over the app's own window, whose keys are Dart's.
///
/// UNVERIFIED-ON-DEVICE: authored on the Windows workstation.
final class FileWindowKeys {
  private let items: [NSMenuItem] = [
    ("undo:", "z"), ("cut:", "x"), ("copy:", "c"), ("paste:", "v"),
    ("selectAll:", "a"),
  ].map { action, key in
    // ⌘ is what an item's key is pressed with unless it says otherwise, and
    // no target is whichever box has the caret.
    let item = NSMenuItem(
      title: "", action: NSSelectorFromString(action), keyEquivalent: key)
    item.isHidden = true
    item.allowsKeyEquivalentWhenHidden = true
    return item
  }

  /// Kept while lent: Flutter hangs a whole new menu each time the app says
  /// its own again, and a word said as the window comes up — a wait window
  /// closing behind it — took the five away with the old one (검증/맥
  /// 2027-01-01, in the app).
  private var menuChanges: NSKeyValueObservation?

  init() {
    // An open window is a save window to AppKit (NSOpenPanel).
    let center = NotificationCenter.default
    center.addObserver(
      forName: NSWindow.didBecomeKeyNotification, object: nil, queue: nil
    ) { [weak self] note in
      if note.object is NSSavePanel { self?.lend() }
    }
    center.addObserver(
      forName: NSWindow.didResignKeyNotification, object: nil, queue: nil
    ) { [weak self] note in
      if note.object is NSSavePanel { self?.takeBack() }
    }
  }

  private func lend() {
    putInTheMenu()
    menuChanges = NSApp.observe(\.mainMenu) { [weak self] _, _ in
      self?.putInTheMenu()
    }
  }

  private func takeBack() {
    menuChanges = nil
    takeOut()
  }

  private func putInTheMenu() {
    takeOut()
    guard let menu = NSApp.mainMenu?.items.first?.submenu else { return }
    items.forEach(menu.addItem)
  }

  private func takeOut() {
    for item in items {
      item.menu?.removeItem(item)
    }
  }
}

/// I-103-Q2 (user 2026-10-16: 「데스크톱만 켜고 끄기, 모바일은 지금처럼 늘
/// 전체 화면」): the window's full screen — the Mac's own, its Space, the
/// menu bar and the Dock giving way. Thrown when Dart asks, and REPORTED
/// whenever it is thrown — the green button throws the same switch without
/// asking anyone — so the app's mark follows the window, never the asking.
///
/// UNVERIFIED-ON-DEVICE: authored on the Windows workstation.
final class FullScreenSwitch: NSObject {
  private weak var window: NSWindow?
  private let channel: FlutterMethodChannel

  init(window: NSWindow, messenger: FlutterBinaryMessenger) {
    self.window = window
    channel = FlutterMethodChannel(
      name: "anicel/window", binaryMessenger: messenger)
    super.init()
    // The window AppKit lets go full screen, whatever the xib left it.
    window.collectionBehavior.insert(.fullScreenPrimary)
    channel.setMethodCallHandler { [weak self] call, result in
      guard call.method == "setFullScreen", let on = call.arguments as? Bool
      else {
        result(FlutterMethodNotImplemented)
        return
      }
      self?.set(on)
      result(nil)
    }
    NotificationCenter.default.addObserver(
      self, selector: #selector(entered),
      name: NSWindow.didEnterFullScreenNotification, object: window)
    NotificationCenter.default.addObserver(
      self, selector: #selector(exited),
      name: NSWindow.didExitFullScreenNotification, object: window)
  }

  /// Throws the switch where the window stands otherwise — the report comes
  /// from the window once it has gone — and where it already stands so,
  /// says so at once.
  private func set(_ on: Bool) {
    guard let window else {
      return
    }
    if window.styleMask.contains(.fullScreen) == on {
      report(on)
    } else {
      window.toggleFullScreen(nil)
    }
  }

  @objc private func entered() {
    report(true)
  }

  @objc private func exited() {
    report(false)
  }

  private func report(_ on: Bool) {
    channel.invokeMethod("fullScreenChanged", arguments: on)
  }
}

/// I-116 (user, 2026-10-21: 「닫고 열때 마지막크기/위치로 열고싶음」): says
/// where the window stands once it has moved or changed size, and puts it
/// back there at the next start before the first frame
/// (lib/src/native/window_place.dart). The frame is said from the top left
/// of the main screen, as the other desktops say theirs; a Mac has no
/// maximized apart from its frame, so it never says one. A frame no screen
/// shows any longer is left where the window would open; a full-screen
/// window says nothing.
///
/// UNVERIFIED-ON-DEVICE: authored on the Windows workstation.
final class WindowPlaceKeeper: NSObject {
  private weak var window: NSWindow?
  private let channel: FlutterMethodChannel

  init(window: NSWindow, messenger: FlutterBinaryMessenger) {
    self.window = window
    channel = FlutterMethodChannel(
      name: "anicel/window_place", binaryMessenger: messenger)
    super.init()
    channel.setMethodCallHandler { [weak self] call, result in
      guard call.method == "setPlace",
        let frame = call.arguments as? [String: Any],
        let left = frame["left"] as? Double,
        let top = frame["top"] as? Double,
        let width = frame["width"] as? Double,
        let height = frame["height"] as? Double
      else {
        result(FlutterMethodNotImplemented)
        return
      }
      self?.set(left: left, top: top, width: width, height: height)
      result(nil)
    }
    for name in [
      NSWindow.didMoveNotification, NSWindow.didEndLiveResizeNotification,
      NSWindow.didResizeNotification,
    ] {
      NotificationCenter.default.addObserver(
        self, selector: #selector(moved), name: name, object: window)
    }
  }

  /// The height Cocoa's bottom-up frames are turned over by.
  private var mainHeight: CGFloat {
    NSScreen.screens.first?.frame.height ?? 0
  }

  private func set(left: Double, top: Double, width: Double, height: Double) {
    let frame = NSRect(
      x: left, y: mainHeight - top - height, width: width, height: height)
    guard let window,
      NSScreen.screens.contains(where: { $0.visibleFrame.intersects(frame) })
    else {
      return
    }
    window.setFrame(frame, display: false)
  }

  /// Once a drag has ended: the steps of a live resize are not said.
  @objc private func moved() {
    guard let window, !window.inLiveResize,
      !window.styleMask.contains(.fullScreen)
    else {
      return
    }
    let frame = window.frame
    channel.invokeMethod(
      "placeChanged",
      arguments: [
        "left": Double(frame.minX),
        "top": Double(mainHeight - frame.maxY),
        "width": Double(frame.width),
        "height": Double(frame.height),
        "maximized": false,
      ])
  }
}

/// I-54 ⓔ · F-441: the cursors of one size — the pen, the fill's bucket, the
/// eyedropper — as the system's own, so they move at the system's speed with
/// nothing of the app's frame in their way (user 2026-09-30: 「os커서를
/// 바꿈으로서 앱이랑 관계없이 빠르게」). This engine takes no picture for a
/// cursor — its `flutter/mousecursor` handler wears the system's kinds alone
/// — so the runner does, over 'anicel/cursor' with the two calls Windows's
/// engine takes (lib/src/ui/brush/drawing_cursor.dart): a picture is made
/// once a look and size and answered with its name, then worn by that name.
/// It comes as premultiplied RGBA in the screen's pixels, with the screen's
/// `scale`; the cursor is that picture at the points it makes.
///
/// ⚠️The engine's view puts back the cursor ITS handler wore last on a
/// `cursorUpdate:`, which only a platform view's tracking area sends it
/// (FlutterMutatorView). This app shows no platform view; one that did
/// would see the picture give way there to the cursor worn before it.
///
/// UNVERIFIED-ON-DEVICE: authored on the Windows workstation.
final class PictureCursors {
  private let channel: FlutterMethodChannel
  private var cursors: [String: NSCursor] = [:]

  init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(
      name: "anicel/cursor", binaryMessenger: messenger)
    channel.setMethodCallHandler { [weak self] call, result in
      // Answered whatever happens: a call never answered leaves Dart
      // waiting for good.
      guard let self else {
        result(nil)
        return
      }
      self.handle(call, result)
    }
  }

  private func handle(_ call: FlutterMethodCall, _ result: FlutterResult) {
    guard let arguments = call.arguments as? [String: Any],
      let name = arguments["name"] as? String
    else {
      result(FlutterMethodNotImplemented)
      return
    }
    switch call.method {
    case "createCustomCursor":
      guard let cursor = PictureCursors.cursor(of: arguments) else {
        result(
          FlutterError(
            code: "argument", message: "not a cursor's picture", details: nil))
        return
      }
      cursors[name] = cursor
      result(name)
    case "setCustomCursor":
      guard let cursor = cursors[name] else {
        result(
          FlutterError(
            code: "argument", message: "no cursor is named \(name)",
            details: nil))
        return
      }
      cursor.set()
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  /// The picture handed over, as a cursor at the screen's points.
  private static func cursor(of arguments: [String: Any]) -> NSCursor? {
    guard let buffer = arguments["buffer"] as? FlutterStandardTypedData,
      let width = arguments["width"] as? Int,
      let height = arguments["height"] as? Int,
      let hotX = arguments["hotX"] as? Double,
      let hotY = arguments["hotY"] as? Double,
      let scale = arguments["scale"] as? Double,
      width > 0, height > 0, scale > 0,
      buffer.data.count == width * height * 4,
      // Alpha last and premultiplied: the order the picture comes in.
      let picture = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
        isPlanar: false, colorSpaceName: .deviceRGB,
        bytesPerRow: width * 4, bitsPerPixel: 32),
      let pixels = picture.bitmapData
    else {
      return nil
    }
    buffer.data.copyBytes(to: pixels, count: buffer.data.count)
    let points = NSSize(
      width: Double(width) / scale, height: Double(height) / scale)
    picture.size = points
    let image = NSImage(size: points)
    image.addRepresentation(picture)
    // The hot spot from the picture's top left, as NSCursor reads it.
    return NSCursor(
      image: image, hotSpot: NSPoint(x: hotX / scale, y: hotY / scale))
  }
}

/// The picture that stands in the middle of the screen from the moment the
/// app is launched until its first frame (I-106-Q3/Q4/Q5, user 2026-10-20:
/// the teal A and the white name, nothing behind them — the desktop shows
/// through — on every desktop). The picture is drawn by tool/app_art.
///
/// UNVERIFIED-ON-DEVICE: authored on the Windows workstation.
final class LaunchSplash {
  private var panel: NSPanel?

  /// I-106 (user, 2026-10-21): under the name, what the launch is doing,
  /// small and faint — 「Anicel 아래에 어느정도 붙고, 글자크기도 좀 작게 …
  /// 있는듯 없는듯한 느낌으로」 — with dots that turn once a second. Its
  /// middle and type size as shares of the picture's height
  /// (tool/app_art/render_app_art_test.dart), and its ink; spelled again in
  /// windows/runner/launch_splash.cpp and linux/runner/launch_splash.cc.
  private static let stageCenter: CGFloat = 210.0 / 232.0
  private static let stageSize: CGFloat = 8.0 / 232.0
  private static let stageInk = NSColor(white: 1, alpha: 0.6)
  private static let stageShadow: Float = 0.3
  private static let dotTurn: CFTimeInterval = 1
  private static let mostDots = 3

  /// What the last launch left (lib/src/native/launch_splash.dart,
  /// LaunchSplash.labelsFileName under appSupportFilePath's base).
  private var faceFiles = ""
  private var stageNames: [String] = []

  private var stageLayers: [CATextLayer] = []
  private var fontFaceFiles: String?
  private var font: CTFont?

  /// Shows the splash centred on [screen]. Shows nothing when the picture
  /// is missing — the app starts the same without it.
  func show(on screen: NSScreen?) {
    readLabels()
    guard
      let image = NSImage(named: "LaunchSplash"),
      let screen = screen ?? NSScreen.main
    else { return }
    // I-106-Q6 (user, 2026-10-20): half as tall as the screen's short
    // side — 「짧은 변의 50%로하면 가로일땐 높이의 50%」 — so a turned
    // monitor gets the same picture. Spelled again in
    // windows/runner/launch_splash.cpp and linux/runner/launch_splash.cc.
    let area = screen.visibleFrame
    let height = min(area.width, area.height) / 2
    let width = height * image.size.width / image.size.height
    let frame = NSRect(
      x: area.midX - width / 2, y: area.midY - height / 2,
      width: width, height: height)
    let panel = NSPanel(
      contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
      backing: .buffered, defer: false)
    panel.isOpaque = false
    panel.backgroundColor = .clear
    panel.hasShadow = false
    let bounds = NSRect(origin: .zero, size: frame.size)
    let content = NSView(frame: bounds)
    content.wantsLayer = true
    let view = NSImageView(frame: bounds)
    view.image = image
    view.imageScaling = .scaleProportionallyUpOrDown
    content.addSubview(view)
    // The name, then one layer a dot.
    stageLayers = (0...LaunchSplash.mostDots).map { _ in
      let layer = CATextLayer()
      layer.contentsScale = screen.backingScaleFactor
      layer.shadowColor = NSColor.black.cgColor
      layer.shadowOpacity = LaunchSplash.stageShadow
      layer.shadowRadius = 0
      layer.shadowOffset = CGSize(width: 0, height: -height / 232)
      content.layer?.addSublayer(layer)
      return layer
    }
    panel.contentView = content
    panel.orderFrontRegardless()
    self.panel = panel
    // Drawn now: the run loop is about to be busy starting the engine.
    panel.display()
    CATransaction.flush()
  }

  /// Says the runner's own stage [index] (0 the engine, 1 the plugins) by
  /// the name the last launch left. The first launch has none yet: the
  /// line stays empty, its place kept, until Dart speaks.
  func sayRunnerStage(_ index: Int) {
    if index < stageNames.count {
      say(faceFiles: faceFiles, name: stageNames[index])
    }
  }

  /// Says a stage in the face of [faceFiles] (tab-separated, relative to
  /// flutter_assets; empty is the OS's face).
  func say(faceFiles: String, name: String) {
    guard let panel = panel, let nameLayer = stageLayers.first else { return }
    let height = panel.frame.height
    if fontFaceFiles != faceFiles {
      fontFaceFiles = faceFiles
      font = LaunchSplash.face(faceFiles, size: height * LaunchSplash.stageSize)
    }
    guard let font = font else { return }
    let attributes: [NSAttributedString.Key: Any] = [
      .font: font, .foregroundColor: LaunchSplash.stageInk,
    ]
    let nameText = NSAttributedString(string: name, attributes: attributes)
    let dotText = NSAttributedString(string: ".", attributes: attributes)
    let nameSize = nameText.size()
    let dotSize = dotText.size()
    let middle = height * (1 - LaunchSplash.stageCenter)
    let bottom = middle - nameSize.height / 2
    // The name stands still; the dots grow to its right.
    let left = (panel.frame.width - nameSize.width) / 2

    CATransaction.begin()
    CATransaction.setDisableActions(true)
    nameLayer.string = nameText
    nameLayer.frame = CGRect(
      x: left, y: bottom, width: nameSize.width, height: nameSize.height)
    let now = CACurrentMediaTime()
    for (i, dot) in stageLayers.dropFirst().enumerated() {
      dot.string = dotText
      dot.frame = CGRect(
        x: left + nameSize.width + CGFloat(i) * dotSize.width, y: bottom,
        width: dotSize.width, height: nameSize.height)
      // 「1초마다 .을 붙이고 초기화하고」: dot i shows from second i of each
      // three, on the window server, so it turns while the main thread
      // starts the engine. A new stage starts again from one dot.
      dot.removeAllAnimations()
      if i > 0 {
        let turn = CAKeyframeAnimation(keyPath: "opacity")
        turn.calculationMode = .discrete
        turn.values = [0, 1]
        let shows = Double(i) / Double(LaunchSplash.mostDots)
        turn.keyTimes = [0, NSNumber(value: shows), 1]
        turn.duration = LaunchSplash.dotTurn * Double(LaunchSplash.mostDots)
        turn.repeatCount = .infinity
        turn.beginTime = now
        dot.add(turn, forKey: "turn")
      }
    }
    CATransaction.commit()
    CATransaction.flush()
  }

  func close() {
    panel?.orderOut(nil)
    panel = nil
    stageLayers = []
  }

  private func readLabels() {
    let environment = ProcessInfo.processInfo.environment
    guard let base = environment["APPDATA"] ?? environment["HOME"],
      let text = try? String(
        contentsOfFile: base + "/anicel/launch-labels.txt", encoding: .utf8)
    else { return }
    var lines = text.components(separatedBy: "\n")
    faceFiles = lines.removeFirst()
    stageNames = lines.filter { !$0.isEmpty }
  }

  /// The face's files in order — the first speaks, the rest fill in what
  /// it lacks, then the OS — or the OS's own face when there are none.
  private static func face(_ faceFiles: String, size: CGFloat) -> CTFont {
    let assets = Bundle.main.privateFrameworksURL?
      .appendingPathComponent("App.framework/Resources/flutter_assets")
    let descriptors: [CTFontDescriptor] = faceFiles
      .split(separator: "\t")
      .compactMap { file in
        guard let url = assets?.appendingPathComponent(String(file)) else {
          return nil
        }
        let found = CTFontManagerCreateFontDescriptorsFromURL(url as CFURL)
        return (found as? [CTFontDescriptor])?.first
      }
    guard let first = descriptors.first else {
      return NSFont.systemFont(ofSize: size) as CTFont
    }
    let cascaded = CTFontDescriptorCreateCopyWithAttributes(
      first,
      [kCTFontCascadeListAttribute: Array(descriptors.dropFirst())]
        as CFDictionary)
    return CTFontCreateWithFontDescriptor(cascaded, size, nil)
  }
}

/// a-picture-copied-elsewhere-pastes-into-the-canvas (user 2026-12-20): the
/// pictures other programs copy, and the ones this one copies for them
/// (lib/src/native/os_clipboard.dart says what is asked of every runner).
///
/// AppKit tells nobody of a copy: its pasteboard counts them, and that count
/// is looked at twice a second — a screenshot taken onto the clipboard
/// leaves this app in front, so coming to the front is no moment to wait
/// for.
///
/// A file copied in Finder is no picture, though its icon lies beside it.
///
/// UNVERIFIED-ON-DEVICE: authored on the Windows workstation.
final class OsClipboardWire: NSObject {
  private let channel: FlutterMethodChannel
  private let pasteboard = NSPasteboard.general
  private var told = -1

  init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(
      name: "anicel/os_clipboard", binaryMessenger: messenger)
    super.init()
    channel.setMethodCallHandler { [weak self] call, result in
      // Answered whatever happens: a call never answered leaves Dart
      // waiting for good.
      guard let self else {
        result(nil)
        return
      }
      self.handle(call, result)
    }
    let look = Timer.scheduledTimer(
      timeInterval: 0.5, target: self, selector: #selector(tellOfACopy),
      userInfo: nil, repeats: true)
    look.tolerance = 0.2
  }

  @objc private func tellOfACopy() {
    if pasteboard.changeCount != told {
      channel.invokeMethod("changed", arguments: state())
    }
  }

  private func state() -> [String: Any] {
    told = pasteboard.changeCount
    let picture =
      pasteboard.availableType(from: [.fileURL]) == nil
      && pasteboard.availableType(from: [.png, .tiff]) != nil
    let words = pasteboard.availableType(from: [.string]) != nil
    return ["change": told, "picture": picture, "words": words]
  }

  private func handle(
    _ call: FlutterMethodCall, _ result: @escaping FlutterResult
  ) {
    switch call.method {
    case "state":
      result(state())
    case "read":
      read(result)
    case "put":
      guard let png = call.arguments as? FlutterStandardTypedData else {
        result(nil)
        return
      }
      pasteboard.clearContents()
      let took = pasteboard.setData(png.data, forType: .png)
      result(took ? state() : nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func read(_ result: @escaping FlutterResult) {
    if let png = pasteboard.data(forType: .png) {
      result(FlutterStandardTypedData(bytes: png))
      return
    }
    guard let tiff = pasteboard.data(forType: .tiff) else {
      result(nil)
      return
    }
    // A screen's worth takes a while to write as a PNG.
    DispatchQueue.global(qos: .userInitiated).async {
      let png = NSBitmapImageRep(data: tiff)?
        .representation(using: .png, properties: [:])
      DispatchQueue.main.async {
        result(png.map { FlutterStandardTypedData(bytes: $0) })
      }
    }
  }
}

/// open-door-files-app (tapping-an-anicel-file-in-the-files-app-opens-an-
/// empty-project, 유저 2026-11-26: 「… 전플랫폼도 확인해서」): what Finder
/// opens Anicel with — a double-click, 「다음으로 열기」, a drop on the Dock
/// icon — goes through the one door a pick goes through, said on the
/// channel Android and the Windows runner say their handed files on
/// (lib/src/native/handed_files.dart), each file as a pick says it
/// (`PathGrantHandler.grantPayload`), held until the first frame Dart says
/// on `anicel/launch` (the one first-frame hook this embedder has): before
/// it nothing in Dart hears the channel, as on Android
/// (`MainActivity.hand`). Finder does not put the file in the launch's
/// arguments, as Windows does: AppKit says it to the app delegate, and
/// FlutterAppDelegate hands it to its lifecycle delegates — this is one.
///
/// test/architecture/a_file_the_files_app_hands_goes_through_the_door_test.dart
/// reads these.
///
/// UNVERIFIED-ON-DEVICE: authored on the Windows workstation like the rest
/// of this file; the Mac runner compiles it (apple-engine-tests.yml), and
/// nobody has run it. Needs one Mac: a project double-clicked with Anicel
/// running and with it not.
final class HandedFilesDoor: NSObject, FlutterAppLifecycleDelegate {
  init(
    messenger: FlutterBinaryMessenger,
    grant: @escaping (URL) -> [String: Any?]
  ) {
    handedFiles = FlutterMethodChannel(
      name: handedFilesChannel, binaryMessenger: messenger)
    self.grant = grant
  }

  private let handedFilesChannel = "anicel/handed_files"
  private let openHanded = "open"
  private let handedFiles: FlutterMethodChannel
  private let grant: (URL) -> [String: Any?]
  private var heldForTheFirstFrame: [[String: Any?]]? = []

  // THE SWIFT NAME IS handleOpen(_:), THE SELECTOR handleOpenURLs: (board
  // the-mac-build-stops-at-a-swift-name-the-handed-files-door-wears,
  // 2026-11-30): the header declares `- (BOOL)handleOpenURLs:(NSArray<NSURL*>*)`
  // with no NS_SWIFT_NAME (FlutterAppLifecycleDelegate.h, 3.47.4), and Swift
  // drops the "URLs" its [URL] argument already says. Round 1105's Mac build
  // stopped on the other spelling: "'handleOpenURLs' has been renamed to
  // 'handleOpen(_:)'". The @objc pins the selector FlutterAppDelegate asks.
  @objc(handleOpenURLs:)
  func handleOpen(_ urls: [URL]) -> Bool {
    var items: [[String: Any?]] = []
    for url in urls where url.isFileURL {
      if let granted = grant(url)["items"] as? [[String: Any?]] {
        items.append(contentsOf: granted)
      }
    }
    if items.isEmpty {
      return false
    }
    if heldForTheFirstFrame != nil {
      heldForTheFirstFrame?.append(contentsOf: items)
    } else {
      handedFiles.invokeMethod(openHanded, arguments: items)
    }
    return true
  }

  func firstFrame() {
    guard let held = heldForTheFirstFrame else { return }
    heldForTheFirstFrame = nil
    if !held.isEmpty {
      handedFiles.invokeMethod(openHanded, arguments: held)
    }
  }
}

/// The window's red button asks the app to quit, as ⌘Q does, and closes
/// nothing: the window has to stand for 「save?」 to be asked in it, and stays
/// where the answer is 「cancel」. A quit that is granted takes it along.
///
/// ↩️With no one to say so AppKit closed the window first, and the app was
/// asked to end for having no window left
/// (`applicationShouldTerminateAfterLastWindowClosed`).
///
/// UNVERIFIED-ON-DEVICE: authored on the Windows workstation.
final class CloseIsQuit: NSObject, NSWindowDelegate {
  func windowShouldClose(_ sender: NSWindow) -> Bool {
    NSApp.terminate(sender)
    return false
  }
}

class MainFlutterWindow: NSWindow {
  /// Held here: a window keeps its delegate weakly.
  private let closeIsQuit = CloseIsQuit()

  private let penStreamHandler = PenSidecarStreamHandler()

  private let launchSplash = LaunchSplash()

  /// Held for the channel's sake, like the handlers beside it.
  private var fullScreenSwitch: FullScreenSwitch?
  private var menuNames: MenuNames?
  private let fileWindowKeys = FileWindowKeys()
  private var windowPlaceKeeper: WindowPlaceKeeper?
  private var pictureCursors: PictureCursors?
  private var osClipboard: OsClipboardWire?

  /// Held as a property for the same reason `penStreamHandler` is: the
  /// channel keeps no strong reference, and this object owns the open
  /// security scopes.
  private let pathGrantHandler = PathGrantHandler()

  /// Held here: FlutterAppDelegate keeps its lifecycle delegates weakly.
  private var handedFilesDoor: HandedFilesDoor?

  /// Where a first run's window stands: the xib's size — the one the Windows
  /// and the Linux windows open at (the_window_keeps_its_place_test.dart) —
  /// or what the screen has of it, in the middle. A run after that is put
  /// where the last one was left ([WindowPlaceKeeper]).
  private var firstFrame: NSRect {
    guard let room = (self.screen ?? NSScreen.main)?.visibleFrame else {
      return self.frame
    }
    let width = min(self.frame.width, room.width)
    let height = min(self.frame.height, room.height)
    return NSRect(
      x: room.midX - width / 2, y: room.midY - height / 2,
      width: width, height: height)
  }

  /// ⌘M and ⌃⌘F, the two keys every Mac window answers, which a Mac app has
  /// off its Window and View menus. This one has neither — the bar is the
  /// app's one menu (유저 2026-12-19) — so the window hears them itself.
  ///
  /// A key comes here once Dart has left it (FlutterKeyboardManager hands it
  /// to the next responder), so one an action of the app's has taken is that
  /// action's.
  ///
  /// UNVERIFIED-ON-DEVICE: authored on the Windows workstation.
  override func keyDown(with event: NSEvent) {
    let held = event.modifierFlags.intersection([.command, .control, .option, .shift])
    // The letter the key has with ⌘ held, as a menu matches it: a Korean or a
    // Japanese keyboard writes its own without.
    let letter =
      event.characters(byApplyingModifiers: .command)?.lowercased() ?? ""
    switch (letter, held) {
    case ("m", [.command]):
      self.performMiniaturize(nil)
    case ("f", [.command, .control]):
      self.toggleFullScreen(nil)
    default:
      super.keyDown(with: event)
    }
  }

  override func awakeFromNib() {
    // Before the engine starts: starting it is the wait the splash covers.
    // The window stays ordered in — so the full screen the last run left
    // can be thrown before the first frame — but unseen and untouchable
    // until that frame.
    launchSplash.show(on: self.screen)
    launchSplash.sayRunnerStage(0)
    self.alphaValue = 0
    self.ignoresMouseEvents = true

    if !FramesOnTheGPU.hold() {
      NSLog("anicel: Flutter's frames are not held to what its buffers bear")
    }
    let flutterViewController = FlutterViewController()
    let windowFrame = firstFrame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    // The red button, and what a quit asks before it is one.
    self.delegate = closeIsQuit
    (NSApp.delegate as? AppDelegate)?.quitQuestion.hear(
      messenger: flutterViewController.engine.binaryMessenger, over: self)

    // The pen sidecar stream (PEN-4).
    let penChannel = FlutterEventChannel(
      name: "qa_pen/macos",
      binaryMessenger: flutterViewController.engine.binaryMessenger)
    penChannel.setStreamHandler(penStreamHandler)

    // I-103-Q2: the window's full screen, switched and reported.
    fullScreenSwitch = FullScreenSwitch(
      window: self,
      messenger: flutterViewController.engine.binaryMessenger)

    // The menu's items that are AppKit's, named in the app's language.
    menuNames = MenuNames(
      messenger: flutterViewController.engine.binaryMessenger)

    // I-116: where the window stands, kept and put back.
    windowPlaceKeeper = WindowPlaceKeeper(
      window: self,
      messenger: flutterViewController.engine.binaryMessenger)

    // I-54 ⓔ · F-441: the cursors of one size, worn as the system's.
    pictureCursors = PictureCursors(
      messenger: flutterViewController.engine.binaryMessenger)

    // The pictures copied in other programs, and here for them.
    osClipboard = OsClipboardWire(
      messenger: flutterViewController.engine.binaryMessenger)

    // PICK-2: the storage channel. macOS had none — `AppStorage` early
    // -returned for every non-mobile platform — so this is the first time
    // the desktop Apple build can be asked for anything.
    let storageChannel = FlutterMethodChannel(
      name: "qa_storage",
      binaryMessenger: flutterViewController.engine.binaryMessenger)
    // The HANDLER is captured, not the window. `[weak self]` here meant a
    // closed window (NSWindow.isReleasedWhenClosed defaults to true) would
    // return without ever invoking `result`, and a method call that is never
    // replied to leaves the Dart future pending for good — a hang, not an
    // error. PathGrantHandler holds no reference back, so there is no cycle.
    let handler = pathGrantHandler
    storageChannel.setMethodCallHandler { [weak self] call, result in
      handler.handle(call, host: self, result)
    }

    // What Finder opens Anicel with (HandedFilesDoor) — heard from before
    // the launch finishes, which is when AppKit says a double-clicked file.
    let handedFilesDoor = HandedFilesDoor(
      messenger: flutterViewController.engine.binaryMessenger,
      grant: { url in handler.grantPayload(for: url) })
    self.handedFilesDoor = handedFilesDoor
    (NSApp.delegate as? FlutterAppLifecycleProvider)?
      .addApplicationLifecycleDelegate(handedFilesDoor)

    // I-103-Q1: the battery the top strip shows — the one question
    // DeviceBattery asks every platform. A Mac without one answers nil, and
    // the strip keeps no place for it.
    let batteryChannel = FlutterMethodChannel(
      name: "anicel/battery",
      binaryMessenger: flutterViewController.engine.binaryMessenger)
    batteryChannel.setMethodCallHandler { call, result in
      switch call.method {
      case "read":
        result(MainFlutterWindow.batteryReading())
      default:
        result(FlutterMethodNotImplemented)
      }
    }

    // a-held-flip-key-steps-once-on-the-ipad-Q1 (user 2026-11-27,
    // app-os-pace): the pace the app repeats a key held at — the Mac's own
    // keyboard settings (lib/src/native/os_key_repeat.dart).
    let keyRepeatChannel = FlutterMethodChannel(
      name: "anicel/key_repeat",
      binaryMessenger: flutterViewController.engine.binaryMessenger)
    keyRepeatChannel.setMethodCallHandler { call, result in
      switch call.method {
      case "read":
        result(MainFlutterWindow.keyRepeatPace())
      default:
        result(FlutterMethodNotImplemented)
      }
    }

    // I-106: the stages Dart runs — [face files, name] — and the first
    // frame, which this embedder has no hook for
    // (lib/src/native/launch_splash.dart says why).
    let launchChannel = FlutterMethodChannel(
      name: "anicel/launch",
      binaryMessenger: flutterViewController.engine.binaryMessenger)
    launchChannel.setMethodCallHandler { [weak self] call, result in
      switch call.method {
      case "stage":
        guard let said = call.arguments as? [String], said.count == 2 else {
          result(FlutterMethodNotImplemented)
          return
        }
        self?.launchSplash.say(faceFiles: said[0], name: said[1])
        result(nil)
      case "firstFrame":
        self?.alphaValue = 1
        self?.ignoresMouseEvents = false
        // After the window shows, so the screen is never left with neither.
        self?.launchSplash.close()
        self?.handedFilesDoor?.firstFrame()
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }

    launchSplash.sayRunnerStage(1)
    RegisterGeneratedPlugins(registry: flutterViewController)

    super.awakeFromNib()
  }

  /// The internal battery as `DeviceBattery.readingOf` reads it —
  /// "percent", and "charging" for ON POWER (on the adapter, charging or
  /// already full) — or nil on a Mac that has none.
  ///
  /// UNVERIFIED-ON-DEVICE: authored on the Windows workstation.
  /// The pace as `OsKeyRepeat.paceOf` reads it, in milliseconds: how long
  /// a key is held before its first repeat, and between its repeats.
  ///
  /// UNVERIFIED-ON-DEVICE: authored on the Windows workstation.
  static func keyRepeatPace() -> [String: Any] {
    return [
      "delay": NSEvent.keyRepeatDelay * 1000,
      "interval": NSEvent.keyRepeatInterval * 1000,
    ]
  }

  static func batteryReading() -> [String: Any]? {
    let snapshot = IOPSCopyPowerSourcesInfo().takeRetainedValue()
    let sources = IOPSCopyPowerSourcesList(snapshot).takeRetainedValue() as Array
    for source in sources {
      guard
        let description = IOPSGetPowerSourceDescription(snapshot, source)?
          .takeUnretainedValue() as? [String: Any],
        description[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
        let current = description[kIOPSCurrentCapacityKey] as? Int,
        let most = description[kIOPSMaxCapacityKey] as? Int,
        most > 0
      else {
        continue
      }
      let state = description[kIOPSPowerSourceStateKey] as? String
      return [
        "percent": min(100, current * 100 / most),
        "charging": state == kIOPSACPowerValue,
      ]
    }
    return nil
  }
}
