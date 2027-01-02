import AVFoundation
import FileProvider
import Flutter
import UIKit
import UniformTypeIdentifiers

/// Anicel pen features (pen program, PEN-5 — iPadOS).
///
/// Apple Pencil classification/pressure already arrive natively through
/// Flutter (UITouch .pencil → stylus, hover included on M2/Pro); the
/// reinforcement here is the FEATURE layer the embedder has no channel
/// for: **UIPencilInteraction** — the Pencil double-tap — forwarded to
/// Dart on 'qa_pen/ios' with the SYSTEM-preferred action, so the app
/// honors the user's global Pencil setting.
///
/// UNVERIFIED-ON-DEVICE: authored on the Windows workstation; needs one
/// iPad build + a Pencil pass. Runner-owned — no plugin registrant
/// churn.
@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate,
  UIPencilInteractionDelegate
{
  private var penChannel: FlutterMethodChannel?
  private var pencilInteractionInstalled = false

  /// PICK-2 state. All three of these have to be PROPERTIES rather than
  /// locals: `UIDocumentPickerViewController` keeps only a weak reference to
  /// its delegate, the Flutter result outlives the call that created it, and
  /// a security scope stops the moment its URL is released.
  private var pickerDelegate: DocumentPickerDelegate?
  private var pendingPickResult: FlutterResult?

  /// Items this process currently holds a security scope on, keyed by
  /// path — FILES as well as folders since PICK-5. Nothing removes entries:
  /// a scope is cheap, the app grants a handful per session, and stopping
  /// one mid-session would pull the floor out from under the open project —
  /// every incremental save appends into the scoped `.anicel` itself, and
  /// carried-media reads stream out of it between saves.
  private var scopedItems: [String: URL] = [:]

  /// What the Files app opens Anicel with ([HandedFilesDoor]) — held here
  /// because the engine keeps its scene delegates weakly.
  lazy var handedFiles = HandedFilesDoor(grant: { [unowned self] url in
    self.grantPayload(for: url)
  })

  /// The pictures copied in other apps, and here for them — held for the
  /// channel's sake.
  private var osClipboard: OsClipboardWire?

  /// What UIKit handed the app's view, for the input inspector.
  private(set) var osInput: OsInputWire?

  /// What is tried of the Pencil, as the app says.
  private var penTrials: PenTrialsWire?

  /// The share window finished files are handed on through — held for the
  /// channel's sake.
  private var shareSheet: ShareSheetWire?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    let result = super.application(
      application, didFinishLaunchingWithOptions: launchOptions)
    installPencilInteractionIfPossible()
    keepTheScreenOn(application)
    return result
  }

  /// I-104 (user 2026-10-15: 「아이패드같은거 조작안하면 화면 꺼지는데 …
  /// 안꺼지도록」; I-104-Q1, 2026-10-16: on the iPad and Android, always
  /// while the app is in front). iOS honours the switch only for the app in
  /// front, so leaving the app hands the screen back to Auto-Lock with
  /// nothing to undo here. It is said again every time the app becomes
  /// active, so nothing that turned it off while the app was away — a
  /// system screen the app presented, say — outlasts the return.
  ///
  /// UNVERIFIED-ON-DEVICE like the rest of this file.
  private func keepTheScreenOn(_ application: UIApplication) {
    application.isIdleTimerDisabled = true
    _ = NotificationCenter.default.addObserver(
      forName: UIApplication.didBecomeActiveNotification,
      object: nil,
      queue: .main
    ) { _ in
      UIApplication.shared.isIdleTimerDisabled = true
    }
  }

  override func applicationDidBecomeActive(_ application: UIApplication) {
    super.applicationDidBecomeActive(application)
    // The root view can attach after launch — retry until installed.
    installPencilInteractionIfPossible()
  }

  /// Tells the brush that the pen ledger holds a force UIKit has measured
  /// since, for a sample it was handed as an estimate: a stroke's opening
  /// waits for those, and else would look for them only as the pen's next
  /// sample came.
  func sayForcesCorrected() {
    penChannel?.invokeMethod("forcesCorrected", arguments: nil)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    let handedRegistrar = engineBridge.pluginRegistry.registrar(
      forPlugin: "AnicelHandedFiles")!
    handedFiles.stand(messenger: handedRegistrar.messenger())
    handedRegistrar.addSceneDelegate(handedFiles)
    let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "QaPen")
    penChannel = FlutterMethodChannel(
      name: "qa_pen/ios", binaryMessenger: registrar!.messenger())
    // SAVE-1d: the storage channel (compile-unverified on this machine,
    // like the pen sidecars): the app documents home for the save/open
    // surfaces. Folder security-scope bookmarks join with the real iPad
    // validation pass.
    let storageRegistrar = engineBridge.pluginRegistry.registrar(forPlugin: "QaStorage")
    let storageChannel = FlutterMethodChannel(
      name: "qa_storage", binaryMessenger: storageRegistrar!.messenger())
    storageChannel.setMethodCallHandler { call, result in
      switch call.method {
      case "appDocumentsPath":
        let documents = FileManager.default.urls(
          for: .documentDirectory, in: .userDomainMask
        ).first!
        let home: String = documents.appendingPathComponent("Anicel").path
        result(home)
      case "appSupportPath":
        guard let base = AppSupportFolder.base() else { return result(nil) }
        let path: String = base.path
        result(path)
      // The all-files-access pair is Android-only on the Dart side (it
      // short-circuits for every other platform), so no case here — the
      // macOS twin's stance: answering would be unreachable code
      // pretending to be a contract.
      case "pickProjectFolder":
        self.pickProjectFolder(result: result)
      case "pickFiles":
        let arguments = call.arguments as? [String: Any]
        self.pickFiles(
          utis: arguments?["utis"] as? [String] ?? [],
          allowMultiple: arguments?["allowMultiple"] as? Bool ?? false,
          result: result)
      case "exportFile":
        let arguments = call.arguments as? [String: Any]
        let sourcePath = arguments?["sourcePath"] as? String
        self.exportFiles(
          sourcePaths: sourcePath.map { [$0] } ?? [], grants: true,
          result: result)
      case "exportFiles":
        let arguments = call.arguments as? [String: Any]
        self.exportFiles(
          sourcePaths: arguments?["sourcePaths"] as? [String] ?? [],
          grants: false, result: result)
      case "resolveBookmark":
        let arguments = call.arguments as? [String: Any]
        self.resolveBookmark(
          base64: arguments?["bookmark"] as? String, result: result)
      case "replaceFileCoordinated":
        let arguments = call.arguments as? [String: Any]
        AppDelegate.replaceFileCoordinated(
          sourcePath: arguments?["sourcePath"] as? String,
          destinationPath: arguments?["destinationPath"] as? String,
          result: result)
      case "readFileCoordinated":
        let arguments = call.arguments as? [String: Any]
        AppDelegate.readFileCoordinated(
          sourcePath: arguments?["sourcePath"] as? String,
          destinationPath: arguments?["destinationPath"] as? String,
          result: result)
      case "requestFileDownload":
        let arguments = call.arguments as? [String: Any]
        AppDelegate.requestFileDownload(
          sourcePath: arguments?["sourcePath"] as? String, result: result)
      case "readInPlaceCoordinated":
        let arguments = call.arguments as? [String: Any]
        AppDelegate.readInPlaceCoordinated(
          sourcePath: arguments?["sourcePath"] as? String, result: result)
      case "touchFileCoordinated":
        let arguments = call.arguments as? [String: Any]
        AppDelegate.touchFileCoordinated(
          sourcePath: arguments?["sourcePath"] as? String, result: result)
      case "requestMicrophone":
        AppDelegate.requestMicrophone(result: result)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    let clipboardRegistrar = engineBridge.pluginRegistry.registrar(
      forPlugin: "AnicelOsClipboard")
    osClipboard = OsClipboardWire(messenger: clipboardRegistrar!.messenger())
    let inputRegistrar = engineBridge.pluginRegistry.registrar(
      forPlugin: "AnicelOsInput")
    osInput = OsInputWire(messenger: inputRegistrar!.messenger())
    let trialsRegistrar = engineBridge.pluginRegistry.registrar(
      forPlugin: "AnicelPenTrials")
    penTrials = PenTrialsWire(
      messenger: trialsRegistrar!.messenger(),
      view: { [weak self] in self?.topViewController()?.view })
    let shareRegistrar = engineBridge.pluginRegistry.registrar(
      forPlugin: "AnicelShareSheet")
    shareSheet = ShareSheetWire(
      messenger: shareRegistrar!.messenger(),
      presenter: { [weak self] in self?.topViewController() })
    // I-103-Q1: the battery the top strip shows — the one question
    // DeviceBattery asks every platform.
    let batteryRegistrar = engineBridge.pluginRegistry.registrar(forPlugin: "AnicelBattery")
    let batteryChannel = FlutterMethodChannel(
      name: "anicel/battery", binaryMessenger: batteryRegistrar!.messenger())
    batteryChannel.setMethodCallHandler { call, result in
      switch call.method {
      case "read":
        result(AppDelegate.batteryReading())
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  /// The battery as `DeviceBattery.readingOf` reads it — "percent", and
  /// "charging" for ON POWER (charging or already full: the bolt the status
  /// bar draws) — or nil where UIKit cannot say (the simulator).
  ///
  /// UNVERIFIED-ON-DEVICE like the rest of this file.
  static func batteryReading() -> [String: Any]? {
    let device = UIDevice.current
    device.isBatteryMonitoringEnabled = true
    let level = device.batteryLevel
    let state = device.batteryState
    if level < 0 || state == .unknown {
      return nil
    }
    return [
      "percent": Int((level * 100).rounded()),
      "charging": state == .charging || state == .full,
    ]
  }

  /// F-178: the record permission, answered AFTER the user has spoken — the
  /// take must not roll while the system dialog is still up. A grant or a
  /// refusal already given answers at once (iOS never asks twice; a refusal
  /// is undone in Settings).
  static func requestMicrophone(result: @escaping FlutterResult) {
    let answer: (Bool) -> Void = { granted in
      DispatchQueue.main.async { result(granted) }
    }
    AVAudioApplication.requestRecordPermission(completionHandler: answer)
  }

  /// Overwrites [destinationPath] with [sourcePath]'s bytes through an
  /// `NSFileCoordinator` — the access discipline File Provider documents
  /// (Drive, Dropbox…) actually honour for writers outside their own app.
  ///
  /// 실측 (08-26, iPhone + Google Drive): plain `dart:io` writes into a
  /// placed file are refused outright, so the Dart save falls back to
  /// this — a complete archive is written app-locally first and REPLACES
  /// the provider file whole. `forReplacing` tells the coordinator (and
  /// through it the provider) that the item's content is being swapped,
  /// which is also the write shape a syncing provider can upload sanely.
  ///
  /// Runs off the main thread: coordination BLOCKS until the provider
  /// yields the file, and the picker UI (or a sync in flight) may hold it
  /// for a while.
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
          result(["status": "unavailable", "message": failure.localizedDescription])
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

  /// The READ twin of the above, for the same reason: a File Provider
  /// document (Drive, Dropbox…) can be a non-materialised placeholder,
  /// and a plain `dart:io` read of one fails even inside an open
  /// security scope. Coordinated reading is what tells the provider to
  /// download; the bytes are staged into [destinationPath] (the app's
  /// own tmp), which Dart then reads like any local file.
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

  /// Asks the provider for [sourcePath]'s CURRENT content and copies
  /// nothing: the item is opened inside a coordinated read and closed
  /// again, and the Dart caller then reads it where it lies.
  ///
  /// 🚨THE COORDINATED READ IS THE ASK. `requestFileDownload` above is
  /// iCloud's API and every other File Provider ignores it, so an iPad
  /// opening a Drive project in place read the copy Drive had cached from
  /// its own first save (2026-09-13: one cut of twelve, while the desktop's
  /// revision sat in the cloud). Coordination is what the system turns
  /// into the provider's fetch, and the only lever an app has. Blocks
  /// until the provider yields, which is why it runs off the main thread.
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
          result(["status": "unavailable", "message": failure.localizedDescription])
        } else {
          result(["status": "granted", "items": [["path": sourcePath]]])
        }
      }
    }
  }

  /// Tells the coordinator — and through it a File Provider — that
  /// [sourcePath]'s content changed: a coordinated write whose block only
  /// sets the modification date. The app appended in place with plain
  /// `dart:io`, which a provider never sees; the coordination is the
  /// message (M-1: strokes on disk, nothing uploaded). A local file, with
  /// no presenter and no provider, pays for nothing but the call.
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
          result(["status": "unavailable", "message": failure.localizedDescription])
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
          result(["status": "unavailable", "message": failure.localizedDescription])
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

  // MARK: - PICK-2/PICK-5: path grants

  /// Presents the system document picker in FOLDER mode.
  ///
  /// Since the single-file format a PROJECT never needs this — a project is
  /// one `.anicel`, and open/Save As grant the file itself (PICK-6). Folder
  /// mode remains for the picks that are genuinely folder-shaped: cut-folder
  /// import, image-sequence export, the recordings directory, relink's
  /// "find them under this folder".
  ///
  /// For those, this is the only surface on iPadOS through which Dropbox and
  /// other providers are reachable at all: they are File Provider extensions,
  /// and no API lets a third-party app enumerate them. (Google Drive declines
  /// folder mode outright — measured on iOS 26.5.2 — which is why file mode
  /// below is the one that reaches it.)
  private func pickProjectFolder(result: @escaping FlutterResult) {
    let picker = UIDocumentPickerViewController(
      forOpeningContentTypes: [UTType.folder], asCopy: false)
    present(picker: picker, allowMultiple: false, result: result)
  }

  /// PICK-5: presents the picker in FILE mode, **in place**.
  ///
  /// The whole reason this exists rather than `file_selector`: that plugin
  /// opens the picker in `.import` mode, which COPIES the chosen file into
  /// the app sandbox and hands back the copy's path. A media asset imported
  /// "by reference" would then reference a temporary duplicate — the
  /// original is never touched, no bookmark can be minted for it (the app
  /// never sees its URL), and the copy is swept when the OS reclaims tmp.
  ///
  /// `asCopy: false` is the whole fix: the file stays where the user put it,
  /// the app receives its real URL, and a security-scoped bookmark can be
  /// minted from that URL so the reference survives a relaunch.
  ///
  /// ⚠️A Drive file not yet on the device keeps the picker spinning before
  /// it lets go (유저 2026-09-27, import on Apple). That wait is the
  /// picker's own: it asks the provider for the file as the user picks
  /// (Apple's Document Provider guide — providePlaceholder and
  /// startProvidingItem "may be triggered as the user interacts with the
  /// document picker view controller"), and iOS gives the app no switch
  /// for it, where macOS's NSOpenPanel does (canDownloadUbiquitousContents,
  /// set in the macOS runner). Every door that picks a file here — the
  /// project's and the import's — waits the same way.
  private func pickFiles(
    utis: [String], allowMultiple: Bool, result: @escaping FlutterResult
  ) {
    // An empty filter means "anything a document can be". `public.data` is
    // the conformance every file answers to; without it iOS greys out the
    // entire browser and the user cannot pick at all.
    let identifiers = utis.isEmpty ? ["public.data"] : utis
    // An identifier the system does not know maps to nil rather than
    // throwing — and a picker built from an EMPTY type list shows nothing,
    // so the fallback matters more than it looks.
    let types = identifiers.compactMap { UTType($0) }
    let picker = UIDocumentPickerViewController(
      forOpeningContentTypes: types.isEmpty ? [UTType.data] : types,
      asCopy: false)
    present(picker: picker, allowMultiple: allowMultiple, result: result)
  }

  /// PICK-6: hands a finished file to the user's chosen location.
  ///
  /// iOS has no save panel — Apple never built one — so "Save As" cannot ask
  /// for a destination and then write there. The shape is inverted: the app
  /// writes the file in its own container FIRST, then offers it, and the
  /// picker reports where it landed.
  ///
  /// Save As's file is MOVED (`asCopy: false`). A copy would leave the
  /// container file behind as a duplicate the user never asked for, and the
  /// app would be holding the wrong one of the two.
  ///
  /// ★This mode reaches Google Drive, which folder mode does not (measured
  /// on iOS 26.5.2 — the system's own "Save to Files" lands there). That is
  /// the whole reason Save As can stop asking for a folder.
  ///
  /// ⚠️ The channel's `suggestedName` is deliberately unused here:
  /// `forExporting` shows the FILE's own name, so the Dart side stages the
  /// file under its final name first — a caller whose staged name differs
  /// from its suggestedName gets the staged name on this platform.
  ///
  /// A LIST since drive-folder-windows-Q1 (유저 2026-09-27: 「내보내기가 끝나면
  /// 드라이브로 넘긴다 — 파일 창을 거쳐」), and an export hands it ONE file
  /// since H112-Q1 (유저 2026-11-30: 「단일파일은 일반저장, 복수는 폴더쪽」):
  /// several go to a folder window, which replaces a file of the same name.
  /// ↩️An export passed all its outputs, files and folders alike, to ONE
  /// picker here — and iOS kept a copy beside each same name.
  ///
  /// [grants]: Save As needs the destination's bookmark — it is what lets
  /// every later save write there with no UI at all — so its answer takes
  /// the scope and mints one. Handed-over outputs are never written again,
  /// and a scope per output would leak a kernel sandbox extension for each
  /// frame of a sequence; their answer only says where they landed. With no
  /// scope the app cannot read them there, so they are COPIED and the file
  /// they were made as stays the app's, for the share window
  /// (`ShareSheetWire`) — Dart lets go of it.
  private func exportFiles(
    sourcePaths: [String], grants: Bool, result: @escaping FlutterResult
  ) {
    let urls = sourcePaths.filter { !$0.isEmpty }.map { URL(fileURLWithPath: $0) }
    guard !urls.isEmpty else {
      result(["status": "unavailable"])
      return
    }
    let picker = UIDocumentPickerViewController(
      forExporting: urls, asCopy: !grants)
    present(picker: picker, allowMultiple: false, grants: grants, result: result)
  }

  /// The one place a picker reaches the screen. Shared so the folder and file
  /// modes cannot drift apart on the two things that are easy to get wrong:
  /// refusing a concurrent request, and reporting a presentation that never
  /// took.
  private func present(
    picker: UIDocumentPickerViewController, allowMultiple: Bool,
    grants: Bool = true, result: @escaping FlutterResult
  ) {
    // REFUSE a second request rather than replacing the first. Replacing it
    // would drop the only strong reference to delegate #1 — the picker's own
    // `delegate` is weak — leaving picker #1 on screen, unable to report
    // anything, and `topViewController()` would then try to present picker #2
    // ON TOP of it. On the realistic trigger (a fast double-tap while #1 is
    // still animating in) UIKit refuses the presentation, no callback ever
    // fires, and the Dart future never completes for the life of the process.
    if pendingPickResult != nil {
      result(["status": "cancelled"])
      return
    }
    pendingPickResult = result

    let delegate = DocumentPickerDelegate(owner: self, grants: grants)
    pickerDelegate = delegate
    picker.delegate = delegate
    picker.allowsMultipleSelection = allowMultiple

    guard let presenter = topViewController(), presenter.presentedViewController == nil
    else {
      finishPick(["status": "unavailable"])
      return
    }
    // A non-nil completion so a presentation that never took is an ERROR
    // rather than a future that hangs. UIKit calls this after the animation;
    // if the picker is not on screen by then, nothing else will report.
    presenter.present(picker, animated: true) { [weak self, weak picker] in
      guard let self, picker?.presentingViewController == nil else { return }
      self.finishPick(["status": "unavailable"])
    }
  }

  /// Called by the delegate. Central so both the pick and the cancel paths
  /// clear the same two properties.
  fileprivate func finishPick(_ payload: [String: Any?]) {
    let pending = pendingPickResult
    pendingPickResult = nil
    pickerDelegate = nil
    pending?(payload)
  }

  /// Takes the scope, mints a bookmark, and reports the POSIX path.
  ///
  /// The path is the point. Once the scope is open the sandbox extension
  /// applies to the underlying vnode for the whole process, so Dart's
  /// `dart:io` writes inside this tree with no further ceremony — the save
  /// stack does not learn a new API, it just works where it did not before.
  fileprivate func grantPayload(for url: URL, requiringScope: Bool = false)
    -> [String: Any?]
  {
    let opened = url.startAccessingSecurityScopedResource()
    // A bookmark for a provider that signed out, or a volume no longer
    // mounted, RESOLVES without throwing and then refuses to open its scope.
    // Reporting that as "granted" hands Dart a path every write will bounce:
    // the project opens, the next save appends into the archive, and each
    // `dart:io` write dies inside a try that was written for a path that
    // was supposed to be writable. The status vocabulary already has the
    // right word for it.
    if requiringScope && !opened {
      return ["status": "unavailable"]
    }
    // Recorded whether or not a scope was needed — holding the URL is what
    // keeps a real scope alive, and a picked (as opposed to resolved) URL
    // does not always report one.
    // 🚨Said to be a String — see the macOS twin.
    let path: String = url.path
    scopedItems[path] = url
    var bookmark: String?
    do {
      // `.minimalBookmark` is the iOS spelling; `.withSecurityScope` is
      // macOS-only and throws here.
      let data = try url.bookmarkData(
        options: .minimalBookmark, includingResourceValuesForKeys: nil,
        relativeTo: nil)
      bookmark = data.base64EncodedString()
    } catch {
      // An item with no bookmark still works for this session; only the
      // stored grant is poorer for it.
      bookmark = nil
    }
    // ONE shape for one and for many. A picker that can return several URLs
    // and one that cannot would otherwise hand Dart two payload dialects,
    // and the channel has no compiler to notice when one of the three
    // platform runners is left speaking the old one.
    return ["status": "granted", "items": [["path": path, "bookmark": bookmark]]]
  }

  /// The same, for a pick that may have returned several URLs.
  ///
  /// A URL that fails to grant is DROPPED rather than failing the batch: the
  /// user picked five files and four of them work, so importing four beats
  /// reporting nothing. All five failing is still `unavailable`.
  fileprivate func grantPayload(for urls: [URL]) -> [String: Any?] {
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

  /// Reopens a granted item from a stored bookmark — a file since PICK-5,
  /// a folder before it. `URL(resolvingBookmarkData:)` does not distinguish
  /// them, so neither does this.
  ///
  /// The resolved path may DIFFER from the one that was bookmarked — that is
  /// the feature. A bookmark tracks the item, so a project the user moved
  /// or renamed is followed rather than lost.
  private func resolveBookmark(base64: String?, result: @escaping FlutterResult) {
    guard let base64, let data = Data(base64Encoded: base64) else {
      result(["status": "unavailable"])
      return
    }
    var isStale = false
    do {
      let url = try URL(
        resolvingBookmarkData: data, options: [], relativeTo: nil,
        bookmarkDataIsStale: &isStale)
      // A stale bookmark still resolves; it just wants reminting. The payload
      // carries the FRESH bookmark and `_openRecent` stores it, so an entry
      // that keeps being opened keeps its token young.
      result(grantPayload(for: url, requiringScope: true))
    } catch {
      // Provider reinstalled, account changed, folder deleted. The caller
      // keeps the row and offers to reconnect rather than dropping it.
      result(["status": "unavailable"])
    }
  }

  /// The presenting view controller.
  ///
  /// `window` is unreliable under the UIScene lifecycle this app adopts, so
  /// the connected scenes are the fallback rather than the other way round.
  private func topViewController() -> UIViewController? {
    var root = window?.rootViewController
    if root == nil {
      for scene in UIApplication.shared.connectedScenes {
        guard let windowScene = scene as? UIWindowScene else { continue }
        for candidate in windowScene.windows where candidate.isKeyWindow {
          root = candidate.rootViewController
          break
        }
        if root != nil { break }
      }
    }
    while let presented = root?.presentedViewController {
      root = presented
    }
    return root
  }

  private func installPencilInteractionIfPossible() {
    // Reaches for `topViewController()` rather than `window` because this
    // app declares a `UIApplicationSceneManifest`: under the scene lifecycle
    // the window belongs to the scene delegate and `FlutterAppDelegate.window`
    // is nil, so the old `window?.rootViewController` guard never passed and
    // the Pencil double-tap silently never installed. The picker code needed
    // the same fallback, so they now share it.
    guard !pencilInteractionInstalled,
      let view = topViewController()?.view
    else { return }
    let interaction = UIPencilInteraction()
    interaction.delegate = self
    view.addInteraction(interaction)
    pencilInteractionInstalled = true
  }

  /// Pencil double-tap: forward the SYSTEM preference so Dart maps it
  /// the way the user configured the Pencil globally.
  func pencilInteractionDidTap(_ interaction: UIPencilInteraction) {
    let preferred = UIPencilInteraction.preferredTapAction
    let action: String
    // `.showInkAttributes` arrived with Apple Pencil Pro and is declared
    // `API_AVAILABLE(ios(17.5))`. Naming an unavailable enum element in a
    // switch PATTERN is a compile ERROR in Swift, not a warning, and the
    // deployment target here is 17.0 — so this case has to be tested
    // outside the switch or `AppDelegate.swift` does not build at all.
    if #available(iOS 17.5, *), preferred == .showInkAttributes {
      action = "showInkAttributes"
    } else {
      switch preferred {
      case .switchEraser: action = "switchEraser"
      case .switchPrevious: action = "switchPrevious"
      case .showColorPalette: action = "showColorPalette"
      case .ignore: action = "ignore"
      @unknown default: action = "switchEraser"
      }
    }
    penChannel?.invokeMethod("pencilTap", arguments: ["action": action])
  }
}

/// PICK-2: the document picker's delegate.
///
/// A separate object rather than a conformance on `AppDelegate` because
/// `UIDocumentPickerViewController.delegate` is WEAK — an inline conformance
/// would work by accident (the app delegate happens to live forever) and stop
/// working the day this moves. The owner holds it for exactly as long as a
/// pick is open.
///
/// It lives in this file rather than its own for the reason spelled out
/// below `AnicelViewController`: the Xcode project lists its sources
/// explicitly, so a new .swift would compile-silently-not-exist.
///
/// UNVERIFIED-ON-DEVICE: authored on the Windows workstation like the Pencil
/// interaction. Needs one iPad pass — and the load-bearing question that pass
/// answers is whether `dart:io` can write inside the granted scope, because
/// the entire folder-grant design rests on it.
private final class DocumentPickerDelegate: NSObject, UIDocumentPickerDelegate {
  init(owner: AppDelegate, grants: Bool) {
    self.owner = owner
    self.grants = grants
  }

  private weak var owner: AppDelegate?

  /// Whether the answer opens each item's scope and mints its bookmark —
  /// see `exportFiles` for the one pick that must not.
  private let grants: Bool

  func documentPicker(
    _ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]
  ) {
    guard let owner else { return }
    // Every URL, not just the first: file mode allows multiple selection and
    // dropping the rest here would look like the picker ignoring the user.
    owner.finishPick(grants ? owner.grantPayload(for: urls) : placedPayload(for: urls))
  }

  /// Where handed-over outputs landed — the paths alone.
  private func placedPayload(for urls: [URL]) -> [String: Any?] {
    if urls.isEmpty {
      return ["status": "cancelled"]
    }
    let items: [[String: Any?]] = urls.map { url in
      let path: String = url.path
      return ["path": path, "bookmark": nil]
    }
    return ["status": "granted", "items": items]
  }

  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
    owner?.finishPick(["status": "cancelled"])
  }
}

/// open-door-files-app (tapping-an-anicel-file-in-the-files-app-opens-an-
/// empty-project, 유저 2026-11-26: 「아이패드에서 애니셀파일을 ios 파일앱으로
/// 직접클릭하면 … 해당파일 읽는게아니라 그냥 새 앱 기동되서 빈
/// 초기프로젝트야. 전플랫폼도 확인해서」): what the Files app opens Anicel
/// with goes through the one door a pick goes through — said on the channel
/// Android and the Windows runner say their handed files on
/// (lib/src/native/handed_files.dart), each file as a pick says it
/// (`grantPayload`: its scope opened, its bookmark minted), held until the
/// first frame: before it nothing in Dart hears the channel, as on Android
/// (`MainActivity.hand`).
///
/// iOS says the file one of two ways: to the scene connecting when Anicel
/// was not running, in its connection options; to the scene already up,
/// in `scene(_:openURLContexts:)`. The FlutterSceneDelegate the Info.plist
/// names hands both to the engine's scene delegates
/// (`addSceneDelegate`), as a plugin hears them — this is one.
///
/// A handed file is answered as handled, so the engine does not also send
/// it to Dart as a route (deep linking is on unless the Info.plist turns it
/// off) — on Android `flutter_deeplinking_enabled` is off for that.
///
/// test/architecture/a_file_the_files_app_hands_goes_through_the_door_test.dart
/// reads these.
///
/// UNVERIFIED-ON-DEVICE like the rest of this file: CI runs no iOS start —
/// the TestFlight build answers, the Files app tapped with Anicel running
/// and with it not.
final class HandedFilesDoor: NSObject, FlutterSceneLifeCycleDelegate {
  init(grant: @escaping (URL) -> [String: Any?]) {
    self.grant = grant
  }

  private let handedFilesChannel = "anicel/handed_files"
  private let openHanded = "open"
  private let grant: (URL) -> [String: Any?]
  private var handedFiles: FlutterMethodChannel?
  private var heldForTheFirstFrame: [[String: Any?]]? = []

  func stand(messenger: FlutterBinaryMessenger) {
    handedFiles = FlutterMethodChannel(
      name: handedFilesChannel, binaryMessenger: messenger)
  }

  @objc(scene:willConnectToSession:options:)
  func scene(
    _ scene: UIScene, willConnectTo session: UISceneSession,
    options connectionOptions: UIScene.ConnectionOptions?
  ) -> Bool {
    return hand(connectionOptions?.urlContexts ?? [])
  }

  @objc(scene:openURLContexts:)
  func scene(
    _ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>
  ) -> Bool {
    return hand(URLContexts)
  }

  /// Called by `AnicelViewController` once Flutter has drawn.
  func firstFrame() {
    guard let held = heldForTheFirstFrame else { return }
    heldForTheFirstFrame = nil
    if !held.isEmpty {
      handedFiles?.invokeMethod(openHanded, arguments: held)
    }
  }

  private func hand(_ contexts: Set<UIOpenURLContext>) -> Bool {
    var items: [[String: Any?]] = []
    for url in contexts.map({ $0.url }) where url.isFileURL {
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
      handedFiles?.invokeMethod(openHanded, arguments: items)
    }
    return true
  }
}

/// a-picture-copied-elsewhere-pastes-into-the-canvas (user 2026-12-20): the
/// pictures other apps copy, and the ones this one copies for them
/// (lib/src/native/os_clipboard.dart says what is asked of every runner).
///
/// iPadOS tells an app of its own copies alone: the pasteboard counts every
/// one, and that count is looked at once a second — beside this app in Split
/// View another one copies with this one in front all the while.
///
/// ⛔Nothing but `read` reads: iPadOS asks the person whether the app may
/// paste from the other one, and `hasImages`, `hasStrings` and the count ask
/// nothing.
///
/// UNVERIFIED-ON-DEVICE like the rest of this file.
@MainActor
final class OsClipboardWire: NSObject {
  private let channel: FlutterMethodChannel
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
      timeInterval: 1, target: self, selector: #selector(tellOfACopy),
      userInfo: nil, repeats: true)
    look.tolerance = 0.2
  }

  @objc private func tellOfACopy() {
    if UIPasteboard.general.changeCount != told {
      channel.invokeMethod("changed", arguments: state())
    }
  }

  private func state() -> [String: Any] {
    let pasteboard = UIPasteboard.general
    told = pasteboard.changeCount
    return [
      "change": told,
      "picture": pasteboard.hasImages,
      "words": pasteboard.hasStrings,
    ]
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
      UIPasteboard.general.setData(
        png.data, forPasteboardType: UTType.png.identifier)
      result(state())
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  /// The picture handed over once the person has answered, and nothing where
  /// they refused.
  private func read(_ result: @escaping FlutterResult) {
    let providers = UIPasteboard.general.itemProviders
    guard
      let provider = providers.first(where: {
        $0.canLoadObject(ofClass: UIImage.self)
      })
    else {
      result(nil)
      return
    }
    let png = UTType.png.identifier
    if provider.hasItemConformingToTypeIdentifier(png) {
      provider.loadDataRepresentation(forTypeIdentifier: png) { data, _ in
        OsClipboardWire.answer(data, result)
      }
    } else {
      provider.loadObject(ofClass: UIImage.self) { picture, _ in
        let picture = picture as? UIImage
        OsClipboardWire.answer(
          picture.flatMap(OsClipboardWire.uprightPng(of:)), result)
      }
    }
  }

  /// [picture] as a PNG, which has no word for which way is up: a photo
  /// taken on its side is drawn upright first.
  nonisolated private static func uprightPng(of picture: UIImage) -> Data? {
    if picture.imageOrientation == .up {
      return picture.pngData()
    }
    let format = UIGraphicsImageRendererFormat()
    format.scale = picture.scale
    return UIGraphicsImageRenderer(size: picture.size, format: format)
      .pngData { _ in picture.draw(at: .zero) }
  }

  nonisolated private static func answer(
    _ png: Data?, _ result: @escaping FlutterResult
  ) {
    DispatchQueue.main.async {
      result(png.map { FlutterStandardTypedData(bytes: $0) })
    }
  }
}

/// a-finished-film-is-handed-to-another-app-Q1 (유저 2026-12-24: 「폰과
/// 태블릿에만 둔다」): finished files to another app, through the device's own
/// share window (lib/src/native/share_sheet.dart).
///
/// UNVERIFIED-ON-DEVICE like the rest of this file.
@MainActor
final class ShareSheetWire: NSObject {
  private let channel: FlutterMethodChannel
  private let presenter: () -> UIViewController?

  init(
    messenger: FlutterBinaryMessenger,
    presenter: @escaping () -> UIViewController?
  ) {
    channel = FlutterMethodChannel(
      name: "anicel/share_sheet", binaryMessenger: messenger)
    self.presenter = presenter
    super.init()
    channel.setMethodCallHandler { [weak self] call, result in
      switch call.method {
      case "open":
        let said = call.arguments as? [String: Any]
        let opened = self?.open(
          files: said?["files"] as? [String] ?? [],
          from: said?["from"] as? [Double] ?? [])
        result(opened == true ? "opened" : "refused")
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  /// Whether the window went up. [from] is the button it was pressed at —
  /// left, top, width, height — which the iPad hangs it on: one hung on
  /// nothing ends the app there.
  private func open(files: [String], from: [Double]) -> Bool {
    guard !files.isEmpty, from.count == 4,
      let top = self.presenter(), top.presentedViewController == nil
    else {
      return false
    }
    let sheet = UIActivityViewController(
      activityItems: files.map { URL(fileURLWithPath: $0) },
      applicationActivities: nil)
    sheet.popoverPresentationController?.sourceView = top.view
    sheet.popoverPresentationController?.sourceRect = CGRect(
      x: from[0], y: from[1], width: from[2], height: from[3])
    top.present(sheet, animated: true)
    return true
  }
}

/// What UIKit handed the app's view, as UIKit stamped it, for the input
/// inspector's OS lines, its presses and its strokes
/// (lib/src/native/os_input_trace.dart says the message): each touch, each
/// move and each lift, and when the view was handed it.
///
/// 🗣️F-748 (유저 2026-12-25): the canvas's zoom buttons answer the Pencil
/// late on the iPad and a finger at once. A press acts at its lift, and
/// UIKit may keep a lift from a view for as long as a gesture recognizer on
/// it is undecided — so whether it was late before the app had it is the
/// first thing to know, and nothing past this place can say.
///
/// Said only while the inspector watches ("watch", true or false): unwatched
/// a touch costs one test.
///
/// UNVERIFIED-ON-DEVICE like the rest of this file.
@MainActor
final class OsInputWire {
  private let channel: FlutterMethodChannel
  private var watched = false

  init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(
      name: "anicel/os_input", binaryMessenger: messenger)
    channel.setMethodCallHandler { [weak self] call, result in
      if call.method == "watch" {
        self?.watched = call.arguments as? Bool == true
        result(nil)
      } else {
        result(FlutterMethodNotImplemented)
      }
    }
  }

  /// `touches` came to [view] now, for `action`, with `event`.
  func say(
    _ touches: Set<UITouch>, _ action: String, _ event: UIEvent?,
    in view: UIView?
  ) {
    guard watched else { return }
    let handed = ProcessInfo.processInfo.systemUptime
    let frame = Self.frame(of: view)
    for touch in touches {
      let place = touch.location(in: view)
      var said: [String: Any] = [
        "stream": "pen",
        "tool": touch.type == .pencil ? "pencil" : "finger",
        "action": action,
        "pressure": Double(touch.force),
        "least": 0.0,
        "most": Double(touch.maximumPossibleForce),
        "t": Int64(touch.timestamp * 1000),
        // As the engine stamps the app's own event of it.
        "stamp": Int64(touch.timestamp * 1_000_000),
        "handed": Int64(handed * 1_000_000),
        "x": Double(place.x),
        "y": Double(place.y),
      ]
      said.merge(frame) { _, new in new }
      said.merge(Self.places(of: touch, event, in: view)) { _, new in new }
      channel.invokeMethod("heard", arguments: said)
    }
  }

  /// Every place UIKit has for `touch`: its own, those of the samples it
  /// merged into it and of those it guesses are to come — each when, where in
  /// [view] and where in it when asked for finer —, where it is in the window,
  /// and how wide it lies.
  ///
  /// 🗣️F-611 (유저 2026-12-28): an iPhone's finger is told with some 3 points
  /// of play along each axis, and this asks whether UIKit knows better
  /// anywhere.
  private static func places(
    of touch: UITouch, _ event: UIEvent?, in view: UIView?
  ) -> [String: Any] {
    func told(_ sample: UITouch) -> [Double] {
      let place = sample.location(in: view)
      let finer = sample.preciseLocation(in: view)
      return [
        sample.timestamp * 1_000_000,
        Double(place.x), Double(place.y),
        Double(finer.x), Double(finer.y),
      ]
    }
    let window = touch.location(in: nil)
    return [
      // UIKit keeps one UITouch for a contact's life.
      "contact": Int(bitPattern: ObjectIdentifier(touch)),
      "own": told(touch),
      "window": [Double(window.x), Double(window.y)],
      "radius": Double(touch.majorRadius),
      "merged": (event?.coalescedTouches(for: touch) ?? []).map(told),
      "guessed": (event?.predictedTouches(for: touch) ?? []).map(told),
    ]
  }

  /// What came of the two wishes [PenTrialsWire] tells, in the frame [view]
  /// is being told of a touch in: whether it began ahead of this, and whether
  /// it is to be seen a beat sooner. Nothing before iPadOS 18, which has no
  /// word of it.
  private static func frame(of view: UIView?) -> [String: Any] {
    guard #available(iOS 18.0, *), let view = view,
      let info = UIUpdateInfo.current(for: view)
    else { return [:] }
    return [
      "within": info.isPerformingLowLatencyPhases,
      "sooner": info.isImmediatePresentationExpected,
    ]
  }
}

/// What is tried of the Pencil that is iPadOS's to give, as the app says
/// (lib/src/native/runners_pen_trials.dart): UIKit is asked, each by itself,
/// to hand over what a Pencil said since a frame began within it
/// (`wantsLowLatencyEventDispatch`), and to have a frame seen a beat of the
/// screen sooner (`wantsImmediatePresentation`). Before iPadOS 18 there is no
/// asking, and nothing changes.
///
/// ⚠️Both are wishes. What comes of them the touches say
/// (`OsInputWire.frame(of:)`), to the input inspector.
///
/// UNVERIFIED-ON-DEVICE like the rest of this file.
@MainActor
final class PenTrialsWire {
  private static let within = "pencilWithinTheFrame"
  private static let sooner = "pictureSooner"

  private let channel: FlutterMethodChannel
  private let view: () -> UIView?
  private var on: Set<String> = []

  /// What the wishes are told by for as long as there is one: a
  /// `UIUpdateLink`, by a name every iPadOS has.
  private var link: AnyObject?

  init(messenger: FlutterBinaryMessenger, view: @escaping () -> UIView?) {
    self.view = view
    channel = FlutterMethodChannel(
      name: "anicel/pen_trials", binaryMessenger: messenger)
    channel.setMethodCallHandler { [weak self] call, result in
      guard [Self.within, Self.sooner].contains(call.method) else {
        result(FlutterMethodNotImplemented)
        return
      }
      self?.turn(call.method, call.arguments as? Bool == true)
      result(nil)
    }
  }

  private func turn(_ trial: String, _ goes: Bool) {
    if goes { on.insert(trial) } else { on.remove(trial) }
    guard #available(iOS 18.0, *) else { return }
    guard let link = (self.link as? UIUpdateLink) ?? stand() else { return }
    link.wantsLowLatencyEventDispatch = on.contains(Self.within)
    link.wantsImmediatePresentation = on.contains(Self.sooner)
    link.isEnabled = !on.isEmpty
    self.link = on.isEmpty ? nil : link
  }

  /// A link of the app's view. ⚠️It has something to do in a frame, if
  /// nothing at all: Apple's own has, and says nowhere that one without is
  /// heeded.
  @available(iOS 18.0, *)
  private func stand() -> UIUpdateLink? {
    guard let view = self.view() else { return nil }
    let link = UIUpdateLink(view: view)
    link.addAction { _, _ in }
    return link
  }
}

/// The app's Flutter view controller, subclassed for what UIKit asks a view
/// controller alone: the home indicator, the screen's edges, the touches as
/// they land — and what the Pencil may write in.
///
/// It lives in this file rather than its own because the Xcode project
/// lists sources explicitly (no synchronized folder group) — a new .swift
/// would need a hand-written pbxproj entry to be compiled at all.
///
/// Seen on an iPhone 17 Pro Max (iOS 27.2.1, 2027-01-01): the storyboard
/// picks this class up.
class AnicelViewController: FlutterViewController {
  override func viewDidLoad() {
    super.viewDidLoad()
    // What the Files app handed before Flutter drew (HandedFilesDoor).
    setFlutterViewDidRenderCallback {
      (UIApplication.shared.delegate as? AppDelegate)?.handedFiles.firstFrame()
    }
    thePencilWritesInTheFieldInHandAlone()
  }

  /// The Pencil is a pen on this screen, and handwriting only in the field
  /// being typed in.
  ///
  /// iPadOS reads the Pencil as handwriting (Scribble) wherever a view says
  /// it may, and quick marks of a Pencil it so reads do not all reach the
  /// app: web canvases lose whole strokes till Scribble is turned off
  /// (WebKit 217430, Excalidraw 3955), a UIKit canvas lost its Pencil's
  /// touches till it said where writing may begin (egoist/mygo 3134, seen
  /// on an iPad Pro). Flutter says it may anywhere: its text input plugin
  /// puts a UIIndirectScribbleInteraction on this whole view, which asks
  /// Dart at a Pencil's touch whether a text field lies near
  /// (`setUpIndirectScribbleInteraction`) — on the canvas and on every
  /// button.
  ///
  /// So that one is taken off, and a drawing app's own answer is given in
  /// its place (Apple, WWDC 2020 10106: a canvas suppresses Scribble by
  /// `scribbleInteraction(_:shouldBeginAt:)`). ⚠️What it costs: a field is
  /// tapped before it is written in — the Pencil written straight into one
  /// not open yet writes nothing.
  ///
  /// ⛔Not what makes the Pencil's quick presses late on the iPad (board
  /// F-748), which this was written for: with Scribble off in Settings they
  /// were as late (유저 2026-12-25, 「손글씨끄고 연타해도 똑같았어」). Kept by
  /// the user's word the same day: 「우리가 한 고침은 의미있다고 생각해서
  /// 냅둬도 괜찮을거같은데」.
  ///
  /// UNVERIFIED-ON-DEVICE like the rest of this file.
  private func thePencilWritesInTheFieldInHandAlone() {
    // By name: the class is generic over its delegate, and Flutter's is not
    // ours to name.
    if let huntsForFields = NSClassFromString("UIIndirectScribbleInteraction") {
      for interaction in view.interactions
      where interaction.isKind(of: huntsForFields) {
        view.removeInteraction(interaction)
      }
    }
    view.addInteraction(UIScribbleInteraction(delegate: self))
  }

  /// 🚨No: asked to hide the indicator, iOS lets the first swipe from the
  /// bottom edge leave the app, whatever
  /// `preferredScreenEdgesDeferringSystemGestures` answers below. Said
  /// here, since Flutter's view controller answers yes while the immersive
  /// mode `main()` sets is on.
  ///
  /// ↩️It was yes, to give the band at the bottom back to the work. With the
  /// edge deferred the indicator is not in it either: after four seconds at
  /// rest the last 230 rows of the screen are the same pixels both ways
  /// (iPhone 17 Pro Max, iOS 27.2.1, 2027-01-01).
  override var prefersHomeIndicatorAutoHidden: Bool {
    return false
  }

  /// The bottom edge's swipe asks twice before it leaves the app: the first
  /// wakes the home indicator and reaches the app, the second goes home —
  /// as games do (🗣️유저 2026-12-03, board
  /// a-swipe-from-the-bottom-edge-asks-twice-before-leaving: 「폰 아래쪽 위로
  /// 스와이프했을때 앱 나가진다 … 게임들은 그거 어느정도 대응해서」 — Q1 「iOS
  /// 와 안드로이드 둘 다」). Android already does, by the immersive sticky
  /// mode `main()` sets; Flutter's view controller leaves this answer to
  /// UIKit's default, none.
  ///
  /// It holds only while the indicator is not asked to hide (above): on the
  /// iPhone the swipe stayed in the app five times of five without that, and
  /// left it four of four with it.
  override var preferredScreenEdgesDeferringSystemGestures: UIRectEdge {
    return .bottom
  }

  /// The Dart-side immersive mode is the primary switch for the status
  /// bar; saying it here too keeps the two from arguing across rotations
  /// and app switches.
  override var prefersStatusBarHidden: Bool {
    return true
  }

  // MARK: The pen ledger (H43)
  //
  // UIKit states, for every Apple Pencil sample, whether its force is still
  // an ESTIMATE (the Pencil's Bluetooth report has not landed), and later
  // sends the measured force through touchesEstimatedPropertiesUpdated.
  // Flutter's engine keeps neither: it reads `touch.force` once and never
  // hears the update, so the first samples of every stroke were painted
  // with UIKit's stand-in — the heavy start the user reported (H43,
  // 2026-09-26). Each call below hands the touches to the GPU engine's
  // QaPenLedger (native/pen) BEFORE super, so the ledger holds the sample by
  // the time Flutter's pointer event reaches the brush, which asks it
  // through FFI.
  //
  // Looked up by name, not linked by symbol: without the engine the calls
  // do nothing and touches flow exactly as before.
  //
  // 🚨LOOKED UP AGAIN UNTIL FOUND, THEN KEPT (connection-round-checklist H,
  // 2026-11-08): the class is registered as the engine's library loads, and
  // Flutter copies that framework into the app and links nothing to it —
  // Dart loads it at its first call into the engine. A touch before that
  // finds no class; kept as nil, as it was while the C ledger was linked
  // into the app, it would leave the ledger unfed for the app's life.
  //
  // UNVERIFIED-ON-DEVICE like the rest of this file: the input inspector's
  // `ledger` line says whether the brush heard it.
  //
  // THE POINTS THE OS SAW (H56, 2026-11-14): a touch's callback is one
  // datum to Flutter, and the samples UIKit merged into it
  // (`coalescedTouches(for:)`) the engine never asks for. With the event
  // and Flutter's view in hand the ledger writes each touch's samples as
  // its message's points (native/pen points.rs) and keeps each in the
  // ledger by its own time; the brush reads them as it reads the touch.

  private static var penLedgerFound: AnyObject?

  private static var penLedger: AnyObject? {
    if penLedgerFound == nil {
      penLedgerFound = NSClassFromString("QaPenLedger").map { $0 as AnyObject }
    }
    return penLedgerFound
  }

  private func noteToPenLedger(_ touches: Set<UITouch>, _ event: UIEvent?) {
    guard let ledger = Self.penLedger else { return }
    if let event = event, let view = viewIfLoaded {
      _ = ledger.perform(
        NSSelectorFromString("notePoints:"),
        with: [touches as NSSet, event, view] as NSArray)
    } else {
      _ = ledger.perform(NSSelectorFromString("noteTouches:"), with: touches)
    }
  }

  private func sayToTheInspector(
    _ touches: Set<UITouch>, _ action: String, _ event: UIEvent?
  ) {
    (UIApplication.shared.delegate as? AppDelegate)?.osInput?
      .say(touches, action, event, in: viewIfLoaded)
  }

  override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
    sayToTheInspector(touches, "DOWN", event)
    noteToPenLedger(touches, event)
    super.touchesBegan(touches, with: event)
  }

  override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
    sayToTheInspector(touches, "MOVE", event)
    noteToPenLedger(touches, event)
    super.touchesMoved(touches, with: event)
  }

  override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
    sayToTheInspector(touches, "UP", event)
    noteToPenLedger(touches, event)
    super.touchesEnded(touches, with: event)
  }

  override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
    sayToTheInspector(touches, "CANCEL", event)
    noteToPenLedger(touches, event)
    super.touchesCancelled(touches, with: event)
  }

  override func touchesEstimatedPropertiesUpdated(_ touches: Set<UITouch>) {
    _ = Self.penLedger?.perform(
      NSSelectorFromString("updateTouches:"), with: touches)
    super.touchesEstimatedPropertiesUpdated(touches)
    (UIApplication.shared.delegate as? AppDelegate)?.sayForcesCorrected()
  }
}

extension AnicelViewController: UIScribbleInteractionDelegate {
  /// Whether the Pencil landing at [location] may be read as handwriting:
  /// in the field being typed in, whose view Flutter lays over it
  /// (`FlutterTextInputPlugin.setEditableSizeAndTransform`), and nowhere
  /// else.
  func scribbleInteraction(
    _ interaction: UIScribbleInteraction, shouldBeginAt location: CGPoint
  ) -> Bool {
    guard let field = Self.fieldInHand(within: view) else { return false }
    return field.convert(field.bounds, to: view).contains(location)
  }

  /// The text field that holds the keyboard, if one within [view] does.
  private static func fieldInHand(within view: UIView) -> UIView? {
    if view.isFirstResponder && view is UITextInput { return view }
    for inner in view.subviews {
      if let field = fieldInHand(within: inner) { return field }
    }
    return nil
  }
}

/// The folder the app's own files live in: its settings, its palettes and
/// presets, the projects it opened last, and the rooms of its runs.
///
/// iOS starts an app with no `APPDATA`, `HOME` or `USERPROFILE`, so Dart's
/// `appSupportFilePath` fell to the temporary folder, which iOS may empty
/// while the app is shut (card ios-settings-live-in-the-temporary-folder,
/// 2027-01-02) — what Android's `filesDir` answers there.
enum AppSupportFolder {
  /// Application Support, which iOS keeps — what 1.0.1 left in the temporary
  /// folder moved into it first, once: where nothing of the app's stands yet.
  ///
  /// Nil where the folder is not to be had, or what stands in the temporary
  /// one would not move: Dart falls to that one then, as it did, and the next
  /// launch asks again. ⛔Answered all the same, the app would begin anew
  /// beside the user's settings, and find a folder of its own there ever
  /// after.
  static func base() -> URL? {
    let files = FileManager.default
    guard
      let support = try? files.url(
        for: .applicationSupportDirectory, in: .userDomainMask,
        appropriateFor: nil, create: true)
    else { return nil }
    return base(in: support, movingFrom: files.temporaryDirectory)
  }

  static func base(in support: URL, movingFrom temporary: URL) -> URL? {
    let files = FileManager.default
    let own = support.appendingPathComponent("anicel", isDirectory: true)
    let before = temporary.appendingPathComponent("anicel", isDirectory: true)
    if !files.fileExists(atPath: own.path),
      files.fileExists(atPath: before.path)
    {
      do {
        try files.moveItem(at: before, to: own)
      } catch {
        return nil
      }
    }
    leaveOutOfBackups(["Sessions", "ShaderCache"], of: own)
    return support
  }

  /// Marks the rooms [names] of [own] as no part of a backup: what a run
  /// makes again or takes along into the project's file, and Apple asks that
  /// a backup not carry. They are made first — a mark stands on a folder
  /// that is there.
  private static func leaveOutOfBackups(_ names: [String], of own: URL) {
    for name in names {
      var room = own.appendingPathComponent(name, isDirectory: true)
      try? FileManager.default.createDirectory(
        at: room, withIntermediateDirectories: true)
      var left = URLResourceValues()
      left.isExcludedFromBackup = true
      try? room.setResourceValues(left)
    }
  }
}
