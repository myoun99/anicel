/// PICK-2: asking the OS for a location the app may keep writing to.
///
/// This file's original headline — "a project is not one file" — is the
/// world it was built for and no longer the world it serves. The single-file
/// format removed the `.assets/` sibling and moved the recovery snapshot
/// into the app container, so since PICK-6 the project FILE is the unit of
/// permission for open and Save As; folder grants remain for the jobs that
/// genuinely read a folder (cut-folder import, sequence export, the
/// desktop recordings/conform locations).
///
/// What comes back is deliberately not a bare `String?`. A null path today
/// means four different things — the user cancelled, the OS handed back a
/// `content://` tree with no filesystem path, the grant was refused, or the
/// channel is not implemented — and three of them deserve to be said out
/// loud to the user. Every existing `AppStorage` method collapses all of
/// them into a safe default with `on Object { … }`, which is why a failure
/// there is invisible; this one does not.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:file_selector/file_selector.dart' as file_selector;

import '../../core/on_a_worker.dart';
import '../../core/path_names.dart';
import '../../core/piece_read.dart';
import '../../core/progress_share.dart';
import 'app_documents.dart';
import 'asked_of_the_disk.dart' show foldersAmong;
import 'file_type_groups.dart';
import 'provider_documents.dart';
import 'session_scratch.dart';

/// How a folder request ended.
enum FolderPickStatus {
  /// The user chose a folder and the app may write to it.
  granted,

  /// The user backed out. Not an error — say nothing.
  cancelled,

  /// The OS gave a location with no filesystem path behind it: a Drive or
  /// Dropbox document provider on Android, an SD card, a USB stick.
  ///
  /// This is the case the save stack cannot serve: incremental saves rewrite
  /// a ZIP's central directory in place, which does not survive a
  /// `content://` URI. The user is told the location has no path rather
  /// than handed a project that silently fails to save.
  ///
  /// ⚠️Since PICK-7 a file with no path comes back as a [providerDocument],
  /// and a folder with none too since Android's folder window gave Google
  /// Drive (handing-many-outputs-to-a-drive-folder-is-refused-on-android):
  /// what is left is a provider that answers neither.
  noFilesystemPath,

  /// PICK-7: a FILE with no filesystem path behind it — a Drive or Dropbox
  /// document on Android — that the provider reads and writes through its
  /// URI ([FolderGrant.document]). A project opens one through a working
  /// copy ([ProviderDocuments]); a caller that needs a real file says what
  /// [noFilesystemPath] says.
  ///
  /// A FOLDER with none ([GrantKind.folder]) is the document at the top of
  /// its tree: documents are made in it and its files read through it
  /// ([ProviderDocuments.pourIntoFolder], [ProviderDocuments.filesIn]).
  providerDocument,

  /// The place was picked and would not take the bytes poured into it — a
  /// save window's document the provider refused to write. Distinct from
  /// [unavailable]: the window opened, and what it gave refused.
  refused,

  /// The platform channel is missing or threw. Distinct from [cancelled] so
  /// a broken build says so instead of looking like a user who changed their
  /// mind.
  unavailable,
}

/// Which picker produced a grant.
///
/// PICK-5: the one thing that genuinely differs between a file grant and a
/// folder grant. Coverage does NOT differ — `covers` is a single expression
/// for both, because a file grant is a subtree of size one and the prefix
/// clause dies on its own. What differs is which picker to raise when a
/// grant has to be re-established, and that is the whole of why this is
/// recorded.
enum GrantKind {
  file('file'),
  folder('folder');

  const GrantKind(this.jsonValue);

  final String jsonValue;

  /// Unknown or absent decodes to [folder]: every grant written before
  /// PICK-5 was a project folder.
  static GrantKind fromJson(Object? json) {
    for (final value in values) {
      if (value.jsonValue == json) {
        return value;
      }
    }
    return folder;
  }
}

/// A path the app has been granted, and the token that reopens it later.
@immutable
class FolderGrant {
  const FolderGrant({
    required this.status,
    this.path,
    this.bookmark,
    this.kind = GrantKind.folder,
  }) : document = null;

  const FolderGrant.cancelled()
    : status = FolderPickStatus.cancelled,
      path = null,
      bookmark = null,
      document = null,
      kind = GrantKind.folder;

  const FolderGrant.noFilesystemPath()
    : status = FolderPickStatus.noFilesystemPath,
      path = null,
      bookmark = null,
      document = null,
      kind = GrantKind.folder;

  const FolderGrant.unavailable()
    : status = FolderPickStatus.unavailable,
      path = null,
      bookmark = null,
      document = null,
      kind = GrantKind.folder;

  const FolderGrant.refused()
    : status = FolderPickStatus.refused,
      path = null,
      bookmark = null,
      document = null,
      kind = GrantKind.file;

  const FolderGrant.granted({
    required String this.path,
    this.bookmark,
    this.kind = GrantKind.folder,
  }) : status = FolderPickStatus.granted,
       document = null;

  const FolderGrant.providerDocument(
    ProviderDocument this.document, {
    this.kind = GrantKind.file,
  }) : status = FolderPickStatus.providerDocument,
       path = null,
       bookmark = null;

  final FolderPickStatus status;

  /// The document a [FolderPickStatus.providerDocument] names; null for
  /// every other answer.
  final ProviderDocument? document;

  /// Whether this grant was taken over a file or over a folder.
  final GrantKind kind;

  /// A real filesystem path `dart:io` can list and write. Non-null exactly
  /// when [status] is [FolderPickStatus.granted].
  final String? path;

  /// An Apple security-scoped bookmark, base64. Null on Windows, Linux and
  /// Android, where a path is durable on its own and needs no token.
  ///
  /// This is what makes a recent-projects entry outlive a relaunch: the path
  /// alone would be remembered and then refused.
  final String? bookmark;

  bool get isGranted => status == FolderPickStatus.granted;

  /// Whether this grant opens [candidate].
  ///
  /// ONE expression for both kinds. A file grant is a subtree of size one,
  /// so the prefix clause is simply never true for it — branching on [kind]
  /// here would be a second law to keep in step with the first for no gain.
  bool covers(String candidate) {
    final granted = path;
    if (granted == null) {
      return false;
    }
    final normalized = candidate.replaceAll('\\', '/');
    return normalized == granted || normalized.startsWith('$granted/');
  }

  /// How a grant is written into `project.json`, or null when it is not
  /// worth writing.
  ///
  /// The STATUS is not persisted: a stored grant is one that was granted,
  /// and a file recording "cancelled" would be a file recording nothing.
  ///
  /// ⛔ Only a grant with a BOOKMARK is stored. On Windows, Linux and
  /// Android a recorded path keeps working on its own, so writing one down
  /// would add a field that says what the path already says. On Apple the
  /// bookmark IS the grant — a path there is refused after a relaunch,
  /// which is the whole reason any of this is saved.
  Map<String, Object?>? toJson() {
    final granted = path;
    final token = bookmark;
    if (granted == null || token == null || token.isEmpty) {
      return null;
    }
    return {'path': granted, 'bookmark': token, 'kind': kind.jsonValue};
  }

  /// Null for anything that is not a complete stored grant — a hand-edited
  /// file, or one written by a build that spelled this differently. A
  /// missing grant costs a reconnect; a half-built one would be a path the
  /// app believes it may write to.
  static FolderGrant? fromJson(Object? json) {
    if (json is! Map) {
      return null;
    }
    final path = json['path'];
    final bookmark = json['bookmark'];
    if (path is! String ||
        path.isEmpty ||
        bookmark is! String ||
        bookmark.isEmpty) {
      return null;
    }
    return FolderGrant.granted(
      path: path.replaceAll('\\', '/'),
      bookmark: bookmark,
      kind: GrantKind.fromJson(json['kind']),
    );
  }

  /// The grant that opens [candidate], or null when none does.
  ///
  /// A helper rather than a `firstWhere` at each call site because the
  /// answer is "none" far more often than not — most paths on most
  /// platforms need no grant at all.
  static FolderGrant? covering(Iterable<FolderGrant> grants, String path) {
    for (final grant in grants) {
      if (grant.covers(path)) {
        return grant;
      }
    }
    return null;
  }
}

/// Paths handed over with nothing granted for them — a drop on the window,
/// the files the OS opened the app with: each a folder or a file, as the
/// disk says ([foldersAmong]).
Future<List<FolderGrant>> handedPaths(List<String> paths) async {
  final folders = await foldersAmong(paths);
  return [
    for (final path in paths)
      if (folders.contains(path))
        FolderGrant.granted(
          path: FolderPicker._normalize(path),
          kind: GrantKind.folder,
        )
      else
        handedFile(path),
  ];
}

/// The file at [path], handed over with nothing granted for it: one that is
/// known to be a file — what a folder lists, the file the viewer is showing —
/// spelled as a pick of it is ([FolderPicker._normalize]).
///
/// ↩️It kept the spelling it came in, and the import window named a file
/// Windows opened the app with `C:\Users\…` where 「開く」 named the same
/// file `C:/Users/…` (서피스 AI 실기 2026-10-23, card
/// open-door-windows-open-with).
FolderGrant handedFile(String path) => FolderGrant.granted(
  path: FolderPicker._normalize(path),
  kind: GrantKind.file,
);

/// A folder the one door opened: its name, what it was granted by, and the
/// files directly inside it, as each was handed on with the others.
typedef OpenedFolder = ({
  String name,
  FolderGrant grant,
  List<FolderGrant> files,
});

/// The one place that asks for a writable directory.
///
/// Two platforms answer differently and the difference is not cosmetic:
///
/// - **Windows, Linux** hand out real paths with no permission attached, so
///   `file_selector`'s folder dialog is the whole story.
/// - **iOS, macOS, Android** each need a grant the app has to hold onto —
///   a security scope on Apple, a real path resolved out of a SAF tree on
///   Android — so they route through the `qa_storage` channel.
/// The user stopped waiting — for a file to arrive, or for an open to make
/// a project of it (a .anicel read, a .clip or .tvpp baked).
///
/// Its own type because it is not a failure: nothing was applied, nothing
/// is broken, and the door that raised the wait should close quietly
/// rather than say something went wrong.
class MaterializeCancelled implements Exception {
  const MaterializeCancelled();

  /// Stops the work here once [isCancelled] says the wait was stopped.
  static void throwIf(bool Function()? isCancelled) {
    if (isCancelled?.call() ?? false) {
      throw const MaterializeCancelled();
    }
  }

  @override
  String toString() => 'MaterializeCancelled';
}

/// The OS keeps the file at [path] from the app because the app has no
/// All-Files grant ([AppStorage.isAllFilesAccessGranted], Android's) — so
/// nothing is on its way, and a door says what is missing instead of
/// waiting.
///
/// ↩️A file that could not be read was one still coming, whatever kept it:
/// a path handed over with the grant off counted seconds of 「from the
/// cloud」 for good (card
/// `a-file-the-app-may-not-read-waits-as-if-from-the-cloud`, the Galaxy
/// Tab 2026-12-29).
class StorageNotGranted extends FileSystemException {
  const StorageNotGranted(String path) : super('no All-Files grant', path);
}

/// The clock one wait for a file runs on: how long the wait has gone on,
/// and a sleep of one slice that ends early when `sooner` does.
typedef WaitClock = ({
  Duration Function() elapsed,
  Future<void> Function(Duration slice, Future<void>? sooner) sleep,
});

/// What a wait tells the window it keeps, on every beat: how long it has
/// gone on, and whether the device says the file is still coming from where
/// it is kept — the things `cloudWaitLine` says.
/// 🪦It told how long since a byte last came too, for the 「nothing has
/// arrived」 words alone — gone with them (F-608, 유저 2026-11-23).
typedef WaitReport =
    void Function(Duration waited, {required bool fromTheCloud});

/// The reading stretch of a window's bar, across the passes a picked file's
/// bytes make before its door has read them.
///
/// 🗣️THE PERCENT FOLLOWS THE BYTES (F-608-Q2) — and on Android a document
/// with no filesystem path is copied in first (PICK-7), then read out of its
/// working copy: two passes, each half the stretch, so the bar rises while
/// the provider pours the bytes in and never runs back when the read
/// begins. A file read where it lies makes one pass, the whole stretch.
/// ↩️The copy told the bar nothing, and on a Galaxy Tab the window counted
/// seconds with no percent till the copy was done (F-608, 유저 2026-11-23:
/// 「퍼센테이지도안뜨고」).
final class ReadPasses {
  ReadPasses(this._onRead);

  final void Function(double fraction)? _onRead;
  bool _copiedIn = false;

  /// How much of the copy is in, 0–1.
  void copied(double fraction) {
    _copiedIn = true;
    _onRead?.call(runShare(fraction, from: 0, to: 0.5));
  }

  /// How much of the read is in, 0–1.
  void read(double fraction) => _onRead?.call(
    _copiedIn ? runShare(fraction, from: 0.5, to: 1) : fraction,
  );
}

/// How a file's bytes being made into something tell how far it is: [done]
/// steps of [of] ([FolderPicker.readOpenedFileInto]).
typedef MadeReport = void Function(int done, int of);

abstract final class FolderPicker {
  /// Test seam. The repo's convention for a Dart→native call is an
  /// injectable override rather than a mocked channel (`setMockMethodCallHandler`
  /// appears nowhere in this codebase), and the picker layer has almost no
  /// coverage to begin with, so the seam is the test strategy.
  ///
  /// ⚠️Reset in `test/flutter_test_config.dart` — a static set by one test
  /// file otherwise leaks into every file after it.
  @visibleForTesting
  static Future<FolderGrant> Function({String? initialDirectory})?
  debugFolderPicker;

  /// The same seam for [pickFiles]. Separate rather than one overloaded hook
  /// because a test that stubs the folder picker must not accidentally stub
  /// the file picker into returning a folder.
  ///
  /// ⚠️Reset in `test/flutter_test_config.dart`, like the two below.
  @visibleForTesting
  static Future<List<FolderGrant>> Function({
    required List<file_selector.XTypeGroup> acceptedTypeGroups,
    required bool allowMultiple,
  })?
  debugFilePicker;

  /// The same seam for [exportFile].
  ///
  /// ⚠️Reset in `test/flutter_test_config.dart`. A test that forgets this
  /// would have its fake MOVE a real file — export is the one picker with a
  /// side effect on disk.
  @visibleForTesting
  static Future<FolderGrant> Function({
    required String sourcePath,
    String? suggestedName,
  })?
  debugFileExporter;

  /// The same seam for [renameDocument].
  ///
  /// ⚠️Reset in `test/flutter_test_config.dart`.
  @visibleForTesting
  static Future<FolderGrant> Function(ProviderDocument document, String name)?
  debugDocumentRenamer;

  /// The same seam for [pickSaveDestination].
  ///
  /// ⚠️Reset in `test/flutter_test_config.dart`, like the seams above.
  @visibleForTesting
  static Future<FolderGrant> Function({
    required String suggestedName,
    String? initialDirectory,
  })?
  debugSaveDestinationPicker;

  /// The same seam for [exportFiles]. ⚠️Reset in
  /// `test/flutter_test_config.dart`: its native half writes a real file,
  /// like [debugFileExporter]'s.
  @visibleForTesting
  static Future<FolderGrant> Function(List<String> sourcePaths)?
  debugFilesExporter;

  /// Test seam for the OS these rules are read from.
  ///
  /// ⚠️Reset in `test/flutter_test_config.dart`, like [debugFolderPicker].
  @visibleForTesting
  static String? debugOperatingSystem;

  /// Test seam for [resolveBookmark].
  ///
  /// Reopening a stored bookmark is the one step of the grant story that
  /// cannot be reached from this workstation at all — it is native, on
  /// three platforms, none of them Windows — and it is also where the
  /// interesting answers live: a token that no longer resolves, and one
  /// that resolves to a DIFFERENT path because the file moved. Both decide
  /// whether a reference survives, so both need to be drivable.
  ///
  /// ⚠️Reset in `test/flutter_test_config.dart`, like the seams above.
  @visibleForTesting
  static Future<FolderGrant> Function(String bookmark, GrantKind kind)?
  debugBookmarkResolver;

  /// The OS these rules — and the photo library's (`PhotoPicker`) — are
  /// read from: the machine's, unless a test names one
  /// ([debugOperatingSystem]).
  static String get operatingSystem =>
      debugOperatingSystem ?? Platform.operatingSystem;

  /// Whether this platform hands out a folder grant that must be held, as
  /// opposed to a path that simply works.
  static bool get grantsAreScoped => scopedForPlatform(operatingSystem);

  // `referencesExpire` / `referencesExpireForPlatform` are GONE, and the
  // reason is worth keeping.
  //
  // They said: a path recorded on Apple stops working at the next relaunch
  // unless the grant that produced it was kept — which decided whether
  // importing by REFERENCE was safe by default, and is why Apple alone
  // started on Copy.
  //
  // Both halves of that stopped being true. Grants are kept now (they are
  // written into `project.json` and re-resolved on open), so a recorded
  // path survives. And the import default moved to Copy everywhere for an
  // unrelated reason — at the time, video could not be carried at all, so
  // the "3GB duplicate" fear that pushed the default the other way went
  // with it.
  //
  // ⚠️That last clause is HISTORY, not a fact about today: the per-kind
  // ceiling died 2026-08-14 and video carries now like anything else
  // ([MediaAsset.carried] is the whole answer; the kind only picks the
  // import default). It is written in the past tense because the sentence
  // above it is about why a predicate was deleted, and a reader who takes
  // it for the present would conclude a 3GB movie cannot be inside a
  // project file.
  //
  // ⚠️A predicate whose last consumer left is not merely unused: this one
  // would have gone on ANSWERING, and answering wrongly. Deleted rather
  // than left for someone to trust.

  /// The decision as a pure function of the OS name.
  ///
  /// Split out so a test can pin all five platforms from the Windows
  /// workstation. Asserted through the getter it could only ever be
  /// `expect(false, false)` here — and a test written as
  /// `expect(grantsAreScoped, Platform.isIOS || …)` restates the
  /// implementation, so reducing the getter to `Platform.isIOS` left it
  /// green while sending macOS and Android down the desktop branch, losing
  /// bookmarks on one and SAF resolution on the other.
  @visibleForTesting
  static bool scopedForPlatform(String operatingSystem) =>
      operatingSystem == 'ios' ||
      operatingSystem == 'macos' ||
      operatingSystem == 'android';

  /// Whether this platform has a FILE COORDINATOR to appeal to.
  ///
  /// 🚨A DIFFERENT QUESTION from [grantsAreScoped], and letting one flag
  /// answer both is what this pair is here to stop. Android takes scoped
  /// grants and has no `NSFileCoordinator`: both coordinated helpers
  /// reach `notImplemented` there and answer false — which the open's
  /// wait would read as 「the provider has not finished downloading」 and
  /// retry against for a full minute, for a method that will never
  /// exist. The coordinator is Apple's, and only Apple's.
  static bool get hasFileCoordinator =>
      coordinatorForPlatform(operatingSystem);

  @visibleForTesting
  static bool coordinatorForPlatform(String operatingSystem) =>
      operatingSystem == 'ios' || operatingSystem == 'macos';

  /// Whether what a window answers is the ONE file the app may write — the
  /// same name with a suffix being a file it was never handed: Apple's
  /// sandbox grants the URL the window answered, and no other (cf28c8677).
  ///
  /// 🚨A DIFFERENT QUESTION from [grantsAreScoped]: Android takes scoped
  /// grants too, but a path its save window answers (All-Files access) is
  /// the app's to rename — which H73 (유저 2026-11-24, the Galaxy Tab) needs.
  /// And from [hasFileCoordinator], which names the same two platforms for
  /// a reason of its own. ↩️It was read off the answer's bookmark, which an
  /// Apple answer can lack (its bookmark failed, or a placed output's).
  static bool get picksAreSandboxed => sandboxedForPlatform(operatingSystem);

  @visibleForTesting
  static bool sandboxedForPlatform(String operatingSystem) =>
      operatingSystem == 'ios' || operatingSystem == 'macos';

  /// Whether [operatingSystem] has a SAVE WINDOW THAT ANSWERS WITH A PATH
  /// and makes nothing — which is what lets a file be asked its place
  /// before it exists ([pickSaveDestination]), and then be written there,
  /// straight. The desktops have one, macOS among them.
  ///
  /// 🗣️THE LAW IS THE TWO FACTS BELOW, NOT A LIST OF PLATFORMS (H112-Q5,
  /// 유저 2026-11-30: 「데스크톱은 0바이트 안만들어도 되니까 지금대로.
  /// 0바이트를 만들수밖에 없는 구조인 ios랑 안드만 만들고 옮기는걸로
  /// 통일한단거야」): a file is made first and moved onto its place only
  /// where no save window gives the place before it exists (iOS), or where
  /// the one that does makes the file, empty, the moment it is picked
  /// (Android). Everywhere else it is asked first and written where the
  /// window said. Android's one file is made in full BEFORE its window
  /// opens, as the iPad's is, rather than into what the window made
  /// (H112-Q4, 유저 2026-11-30: 「아이패드랑 통일한다는 규칙으로서」).
  /// ↩️macOS made its file in a room and moved it onto the answer
  /// (cf28c8677), so that nothing was made beside it; its writers now make
  /// nothing there instead.
  ///
  /// 🚨A DIFFERENT QUESTION from [grantsAreScoped], and macOS is the
  /// platform that answers yes to both: its window answers with a path, and
  /// that path — the one file, nothing beside it — is all the sandbox lets
  /// the app write. So two things stay as they were there. Save As does not
  /// ask through this window: a project goes on being saved where it lands,
  /// and that needs the bookmark its own runner mints with the pick
  /// ([exportFile]). And nothing may be written BESIDE the answer — no
  /// suffix added to its name, no folder made around it, no temp file next
  /// to it.
  ///
  /// ⚠️UNVERIFIED ON DEVICE for macOS: written on the Windows workstation.
  /// It leans on the file_selector plugin's save panel handing the sandbox
  /// the picked path, as it does for every sandboxed app that saves through
  /// it.
  static bool aSaveWindowAnswersAPathOn(String operatingSystem) =>
      _aSaveWindowGivesThePlaceFirstOn(operatingSystem) &&
      !_itsSaveWindowMakesTheFileOn(operatingSystem);

  /// Whether [operatingSystem] has a window that gives a file its place
  /// before the file exists. Apple never built one for iOS.
  static bool _aSaveWindowGivesThePlaceFirstOn(String operatingSystem) =>
      operatingSystem == 'windows' ||
      operatingSystem == 'linux' ||
      operatingSystem == 'macos' ||
      operatingSystem == 'android';

  /// Whether that window MAKES the file — empty — the moment a place is
  /// picked: Android's (`ACTION_CREATE_DOCUMENT`, [exportFile]).
  static bool _itsSaveWindowMakesTheFileOn(String operatingSystem) =>
      operatingSystem == 'android';

  /// [aSaveWindowAnswersAPathOn] on the machine the app runs on — what
  /// [pickSaveDestination] checks before it opens one.
  static bool get aSaveWindowAnswersAPath =>
      aSaveWindowAnswersAPathOn(operatingSystem);

  /// Asks the user for a folder.
  ///
  /// [initialDirectory] is a hint only; every platform is free to ignore it,
  /// and iOS always does — its document picker reopens wherever the user
  /// last was, which is the behaviour they expect from Files.
  static Future<FolderGrant> pick({String? initialDirectory}) async =>
      (await pickFolders(initialDirectory: initialDirectory)).first;

  /// [pick], for one folder or — [allowMultiple] — as many as the window
  /// lets the user take at once: Windows', macOS' and Linux' take several,
  /// Android's (`ACTION_OPEN_DOCUMENT_TREE`) and iOS' one. Never empty, as
  /// [pickFiles] is not.
  ///
  /// 🗣️I-233 (유저 2026-12-21): 「폴더열기, 단일선택밖에 안되는데 복수선택
  /// 가능한가?」
  ///
  /// ⚠️UNVERIFIED ON DEVICE for macOS: its panel is told here to take
  /// several, written on the Windows workstation.
  static Future<List<FolderGrant>> pickFolders({
    bool allowMultiple = false,
    String? initialDirectory,
  }) async {
    final override = debugFolderPicker;
    if (override != null) {
      return [await override(initialDirectory: initialDirectory)];
    }
    if (!grantsAreScoped) {
      // Desktop: a folder path is a folder path. No grant, no bookmark.
      return switch (await _pickedDirectories(
        initialDirectory,
        allowMultiple: allowMultiple,
      )) {
        null => const [FolderGrant.unavailable()],
        [] => const [FolderGrant.cancelled()],
        final picked => [
          for (final path in picked)
            FolderGrant.granted(path: _normalize(path)),
        ],
      };
    }
    return _invoke('pickProjectFolder', {
      'initialDirectory': initialDirectory,
      'allowMultiple': allowMultiple,
    }, GrantKind.folder);
  }

  /// PICK-5: asks the user for FILES, in place, with a grant on each.
  ///
  /// This exists because `file_selector` cannot serve a REFERENCE on either
  /// mobile platform. Both of its pickers copy:
  ///
  ///   - iOS opens the document picker in `.import` mode, which duplicates
  ///     the chosen file into the app sandbox and returns the copy.
  ///   - Android reads the `content://` document through
  ///     `getPathFromCopyOfFileFromUri`, which writes into `getCacheDir()`
  ///     with `deleteOnExit` on the directory.
  ///
  /// A media asset imported "by reference" therefore pointed at a temporary
  /// duplicate: the original was never referenced, no bookmark could be
  /// minted for it (the app never saw its URL), and the copy disappears on
  /// the next cache sweep. Copy-on-import happened to hide this on Apple —
  /// it copies the copy into the project, which survives — but a reference
  /// was broken from the start.
  ///
  /// Windows and Linux keep using the plugin: they hand back real paths,
  /// attach no permission, and copy nothing.
  static Future<List<FolderGrant>> pickFiles({
    required List<file_selector.XTypeGroup> acceptedTypeGroups,
    bool allowMultiple = false,
    String? initialDirectory,
  }) async {
    final override = debugFilePicker;
    if (override != null) {
      return override(
        acceptedTypeGroups: acceptedTypeGroups,
        allowMultiple: allowMultiple,
      );
    }
    if (!grantsAreScoped) {
      try {
        // `initialDirectory` is a desktop hint only — the Apple pickers
        // reopen wherever the user last was, which is the behaviour Files
        // trains them to expect. Under the same F-14 hint rule as the
        // other three dialogs ([askingAgainWithoutHint]): a hint the
        // platform refuses must not read as "no picker" on the OPEN door.
        final picked = await askingAgainWithoutHint(
          (hint) async => allowMultiple
              ? await file_selector.openFiles(
                  acceptedTypeGroups: acceptedTypeGroups,
                  initialDirectory: hint,
                )
              : <file_selector.XFile?>[
                  await file_selector.openFile(
                    acceptedTypeGroups: acceptedTypeGroups,
                    initialDirectory: hint,
                  ),
                ].whereType<file_selector.XFile>().toList(),
          initialDirectory,
        );
        if (picked.isEmpty) {
          return const [FolderGrant.cancelled()];
        }
        return [
          for (final file in picked)
            FolderGrant.granted(
              path: _normalize(file.path),
              kind: GrantKind.file,
            ),
        ];
      } on Object {
        return const [FolderGrant.unavailable()];
      }
    }
    return _invoke('pickFiles', {
      'utis': FileTypeGroups.utisFor(acceptedTypeGroups),
      'mimeTypes': FileTypeGroups.mimeTypesFor(acceptedTypeGroups),
      'allowMultiple': allowMultiple,
    }, GrantKind.file);
  }

  /// PICK-6: hands a finished file to the location the user picks — the
  /// SCOPED platforms' half of Save As.
  ///
  /// **The file is written FIRST**, into the app container, and this places
  /// it. That order is not a preference — iOS has no save panel (Apple never
  /// built one), so "ask where, then write there" is not available, and
  /// Android's CREATE_DOCUMENT flow has the same shape.
  ///
  /// Desktop does NOT come here: it has a real save dialog, so
  /// [pickSaveDestination] answers with a path and the save writes there
  /// itself. It used to — this method staged the file in the system temp
  /// and `File.rename`d it into place, which cannot cross volumes, so Save
  /// As to any drive but the temp's failed outright (OS error 17, measured
  /// on this repo's workstation) and a Save As pointed at the LIVE project
  /// replaced it before the save could read its own cels. No surveyed pro
  /// desktop app moves a staged file between volumes; the convention is
  /// "dialog returns a path, the app writes there".
  ///
  /// ⚠️[sourcePath] is CONSUMED on success — the file is moved, not copied.
  /// Callers must treat the returned path as the only copy from then on.
  ///
  /// ★On Apple this is the mode that reaches Google Drive; folder mode does
  /// not ([[ipad-cloud-project-location]]). The bookmark that comes back is
  /// what lets every later save write there with no UI at all.
  static Future<FolderGrant> exportFile({
    required String sourcePath,
    String? suggestedName,
  }) async {
    final override = debugFileExporter;
    if (override != null) {
      return override(sourcePath: sourcePath, suggestedName: suggestedName);
    }
    if (!grantsAreScoped) {
      throw StateError(
        'exportFile is the scoped-platform Save As; the desktop flow asks '
        'pickSaveDestination for a path and writes there itself.',
      );
    }
    return (await _invoke('exportFile', {
      'sourcePath': sourcePath,
      'suggestedName': suggestedName ?? fileNameOfPath(sourcePath),
    }, GrantKind.file)).first;
  }

  /// [document] — one a save window made ([exportFile]) — called [name] by
  /// its provider: the document it is now, or null when the provider would
  /// not rename it.
  static Future<ProviderDocument?> renameDocument(
    ProviderDocument document,
    String name,
  ) async {
    final override = debugDocumentRenamer;
    final grant = override != null
        ? await override(document, name)
        : (await _invoke('renameDocument', {
            'uri': document.uri,
            'name': name,
          }, GrantKind.file)).first;
    final renamed = grant.document;
    if (renamed != null) {
      ProviderDocuments.remember(renamed);
    }
    return renamed;
  }

  /// [exportFile] for finished outputs: iOS's export mode, the mode that
  /// reaches Google Drive (drive-folder-windows-Q1, 유저 2026-09-27:
  /// 「내보내기가 끝나면 드라이브로 넘긴다 — 파일 창을 거쳐」), handed ONE
  /// file — several are a folder window's (H112-Q1, 유저 2026-11-30:
  /// 「단일파일은 일반저장, 복수는 폴더쪽」; ↩️it took them all in one picker,
  /// which replaced no file of the same name). The grant names where it
  /// landed. Granted, or the cancel / unavailable it met.
  ///
  /// The picker takes a COPY and the source stays the caller's: where it
  /// landed is not the app's to read — nothing holds its scope — and the
  /// share window beside a finished export hands on the file it was made as
  /// (`ShareSheet`). ↩️It was moved, until that window came.
  static Future<FolderGrant> exportFiles(List<String> sourcePaths) async {
    final override = debugFilesExporter;
    if (override != null) {
      return override(sourcePaths);
    }
    return (await _invoke('exportFiles', {
      'sourcePaths': sourcePaths,
    }, GrantKind.file)).first;
  }

  // 🪦`shareFiles` — Android's share sheet, the road several finished
  // outputs took there while no window placed more than one — is gone
  // (F-221, 유저 2026-10-06). It unpacked a folder into loose files, and it
  // only ever OFFERED them: whatever took them read them later, so they
  // could not be let go. Several files are asked a folder now, before they
  // are made (`outputsAskedTheirPlaceFirst`).

  /// The save window of the platforms that have one answering with a path
  /// ([aSaveWindowAnswersAPathOn]): nothing is created and nothing moves —
  /// whoever asked writes the file there itself. Save As on Windows and
  /// Linux does (temp beside the destination + rename, atomic against
  /// whatever it replaces — what every surveyed desktop pro tool does), and
  /// so does everything that writes one file where it is told.
  ///
  /// [acceptedTypeGroups] reaches the dialog's file-type filter. ⚠️The
  /// Windows plugin passes the filter to the dialog but never calls
  /// SetDefaultExtension, so a name typed bare comes back bare — the CALLER
  /// answers the suffix, and has to re-ask the replace question the dialog
  /// asked about the un-suffixed name.
  static Future<FolderGrant> pickSaveDestination({
    required String suggestedName,
    String? initialDirectory,
    List<file_selector.XTypeGroup> acceptedTypeGroups = const [],
  }) async {
    final override = debugSaveDestinationPicker;
    if (override != null) {
      return override(
        suggestedName: suggestedName,
        initialDirectory: initialDirectory,
      );
    }
    if (!aSaveWindowAnswersAPath) {
      throw StateError(
        '$operatingSystem has no save window that answers with a path; a '
        'file is made first and placed there (exportFile).',
      );
    }
    try {
      final location = await _pickedSaveLocation(
        suggestedName: suggestedName,
        initialDirectory: initialDirectory,
        acceptedTypeGroups: acceptedTypeGroups,
      );
      if (location == null) {
        return const FolderGrant.cancelled();
      }
      return FolderGrant.granted(
        path: _normalize(location.path),
        kind: GrantKind.file,
      );
    } on Object {
      return const FolderGrant.unavailable();
    }
  }

  /// The folders the user picked: `null` when the picker itself would not
  /// open, NONE when they cancelled, their paths otherwise.
  ///
  /// 🚨F-14 (유저 2026-08-24): 「윈도우에서 저장 시 드라이브에 저장하려고하면
  /// **폴더선택을 열 수 없었다고 뜨고 저장안됨**」. The hint is what refused:
  /// a directory the platform will not accept as a starting point throws out
  /// of `getDirectoryPath`, and the catch turned that into "no picker".
  ///
  /// ★[initialDirectory] is documented right here as a HINT — 「every
  /// platform is free to ignore it」 — so it may not be able to stop the
  /// picker from opening at all. It is dropped and asked again.
  /// Runs [ask] with the hint, and again WITHOUT it if the hint threw.
  ///
  /// ⛔The second attempt is not a retry of a failure — it is the same
  /// question with the optional half removed. A hint that the platform will
  /// not start in may not be able to stop the picker from opening at all.
  ///
  /// Rethrows when the hintless attempt fails too: that is a real refusal,
  /// and the callers turn it into [FolderPickStatus.unavailable].
  @visibleForTesting
  static Future<T> askingAgainWithoutHint<T>(
    Future<T> Function(String? initialDirectory) ask,
    String? initialDirectory,
  ) async {
    try {
      return await ask(initialDirectory);
    } on Object {
      if (initialDirectory == null) {
        rethrow;
      }
    }
    return ask(null);
  }

  static Future<List<String>?> _pickedDirectories(
    String? initialDirectory, {
    required bool allowMultiple,
  }) async {
    try {
      return await askingAgainWithoutHint(
        (hint) async => allowMultiple
            ? (await file_selector.getDirectoryPaths(
                initialDirectory: hint,
              )).nonNulls.toList()
            : [?await file_selector.getDirectoryPath(initialDirectory: hint)],
        initialDirectory,
      );
    } on Object {
      return null;
    }
  }

  /// [file_selector.getSaveLocation] under the same hint rule.
  static Future<file_selector.FileSaveLocation?> _pickedSaveLocation({
    required String suggestedName,
    String? initialDirectory,
    List<file_selector.XTypeGroup> acceptedTypeGroups = const [],
  }) => askingAgainWithoutHint(
    (hint) => file_selector.getSaveLocation(
      suggestedName: suggestedName,
      initialDirectory: hint,
      acceptedTypeGroups: acceptedTypeGroups,
    ),
    initialDirectory,
  );

  /// Reopens a stored [bookmark], re-acquiring the security scope. Returns
  /// a grant whose path may DIFFER from the original — a bookmark tracks
  /// its item, so this is how a moved or renamed project is followed rather
  /// than lost.
  ///
  /// [FolderPickStatus.unavailable] here means the bookmark is stale: the
  /// provider was reinstalled, the account changed, or the item is gone.
  /// The caller keeps the row and offers to reconnect instead of deleting
  /// what the user may still want.
  static Future<FolderGrant> resolveBookmark(
    String bookmark, {
    GrantKind kind = GrantKind.folder,
  }) async {
    final override = debugBookmarkResolver;
    if (override != null) {
      return override(bookmark, kind);
    }
    if (!grantsAreScoped) {
      return const FolderGrant.unavailable();
    }
    return (await _invoke('resolveBookmark', {
      'bookmark': bookmark,
    }, kind)).first;
  }

  /// The shape every coordinated call has: honour the test seam, answer
  /// false where there is no coordinator, else ask the channel and report
  /// whether it landed.
  ///
  /// ⛔THE SEAM AND THE GUARD ARE THE SAME LAW. Written out per method,
  /// a new coordinated call arrives with a channel invocation and no
  /// `hasFileCoordinator` guard — which on a desktop build is a
  /// MissingPluginException instead of a false. [override] is the seam
  /// already bound to its arguments, so one funnel serves a call that
  /// names two paths and a call that names one.
  static Future<bool> _askCoordinator(
    String method,
    Map<String, Object?> arguments,
    Future<bool> Function()? override,
  ) async {
    if (override != null) {
      return override();
    }
    if (!hasFileCoordinator) {
      return false;
    }
    final answer = await _invoke(method, arguments, GrantKind.file);
    return answer.first.isGranted;
  }

  static Future<bool> _coordinated(
    String method,
    Future<bool> Function({
      required String sourcePath,
      required String destinationPath,
    })?
    override, {
    required String sourcePath,
    required String destinationPath,
  }) => _askCoordinator(
    method,
    {'sourcePath': sourcePath, 'destinationPath': destinationPath},
    override == null
        ? null
        : () =>
              override(sourcePath: sourcePath, destinationPath: destinationPath),
  );

  /// Test seam for [readInPlaceCoordinated]. ⚠️Reset in
  /// `test/flutter_test_config.dart`.
  static Future<bool> Function(String path)? debugCoordinatedInPlaceReader;

  /// Reads [path] through the platform's file COORDINATION and copies
  /// NOTHING — the coordinated read the open needed all along.
  ///
  /// 🚨★★★A COORDINATED READ IS HOW A FILE PROVIDER IS ASKED FOR THE
  /// CURRENT ITEM. [requestFileDownload] speaks iCloud's API and every
  /// other provider ignores it, so on 2026-09-13 an iPad opening a Drive
  /// project「in place」read the copy Drive had cached from the iPad's own
  /// first save — one cut of twelve — while the desktop's revision sat in
  /// the cloud. A plain `dart:io` read never involves the provider;
  /// coordination does, and it is the only lever an app has (the M-1
  /// family: an uncoordinated write is one the provider never uploads).
  /// The native side opens the item inside the coordination block and
  /// closes it again; the bytes are then read where they lie.
  static Future<bool> readInPlaceCoordinated(String path) {
    final override = debugCoordinatedInPlaceReader;
    return _askCoordinator(
      'readInPlaceCoordinated',
      {'sourcePath': path},
      override == null ? null : () => override(path),
    );
  }

  /// Test seam for [touchFileCoordinated]. ⚠️Reset in
  /// `test/flutter_test_config.dart`.
  static Future<bool> Function(String path)? debugCoordinatedToucher;

  /// Tells the platform's file COORDINATION that [path]'s content changed
  /// — a coordinated write whose block writes nothing, after an append the
  /// app made in place.
  ///
  /// 🚨★★★ONE LAW FOR A GRANTED PATH: where the platform has a coordinator,
  /// every write ends in it. An append is a plain `dart:io` write into the
  /// item; a File Provider learns of a change through coordination and
  /// through nothing else, so a save that appended and stopped there was a
  /// save the provider never uploaded — the strokes were there on reopen
  /// and Drive's modified date never moved (M-1, 2026-09-11). A local file
  /// pays nothing here: with no presenter and no provider, the coordinator
  /// runs the empty block and returns.
  ///
  /// ⛔NOT「when the path is a provider item」. That was the first draft —
  /// a native check of `NSFileProviderManager` choosing the road per file —
  /// and it was two rules for one write, with a test of which that this
  /// app has no business inventing (유저 2026-09-13: 「규칙 통합이 아니라
  /// 두 개 준비하는 걸로 보이는데」). Coordination costs a local file
  /// nothing, so nothing is asked.
  static Future<bool> touchFileCoordinated(String path) {
    final override = debugCoordinatedToucher;
    return _askCoordinator(
      'touchFileCoordinated',
      {'sourcePath': path},
      override == null ? null : () => override(path),
    );
  }

  /// Test seam for [replaceFileCoordinated] — the channel is unreachable
  /// from a Dart test the same way every picker above is.
  /// ⚠️Reset in `test/flutter_test_config.dart`.
  static Future<bool> Function({
    required String sourcePath,
    required String destinationPath,
  })?
  debugCoordinatedReplacer;

  /// Overwrites [destinationPath] with [sourcePath]'s bytes through the
  /// platform's file COORDINATION (NSFileCoordinator) — the access
  /// discipline File Provider documents actually honour for outside
  /// writers. The save fallback for providers that refuse plain in-place
  /// writes (실측 08-26, iPhone + Google Drive). Answers whether the
  /// replace landed; false on the platforms that have no coordinator.
  static Future<bool> replaceFileCoordinated({
    required String sourcePath,
    required String destinationPath,
  }) async {
    return _coordinated(
      'replaceFileCoordinated',
      debugCoordinatedReplacer,
      sourcePath: sourcePath,
      destinationPath: destinationPath,
    );
  }

  /// Test seam for [readFileCoordinated], for the same reason as the
  /// replacer's. ⚠️Reset in `test/flutter_test_config.dart`.
  static Future<bool> Function({
    required String sourcePath,
    required String destinationPath,
  })?
  debugCoordinatedReader;

  /// Stages [sourcePath]'s bytes into [destinationPath] through the
  /// platform's file COORDINATION — the read twin of
  /// [replaceFileCoordinated]. A File Provider document (Drive,
  /// Dropbox…) can be a non-materialised placeholder that a plain
  /// `dart:io` read refuses even inside an open security scope (실측
  /// 08-26, iPhone + Google Drive .tvpp); coordinated reading is what
  /// makes the provider download it. False on the platforms that have
  /// no coordinator — callers fall back to nothing, their direct read
  /// already failed.
  static Future<bool> readFileCoordinated({
    required String sourcePath,
    required String destinationPath,
  }) async {
    return _coordinated(
      'readFileCoordinated',
      debugCoordinatedReader,
      sourcePath: sourcePath,
      destinationPath: destinationPath,
    );
  }

  /// ONE law for every user-picked file the app opens, whatever its
  /// format and whatever platform it came from: hand back a path a plain
  /// read will actually serve.
  ///
  /// 🚨IT ASKS AND WAITS — IT DOES NOT COPY. A File Provider document
  /// (Drive, Dropbox…) can be a placeholder that exists and refuses the
  /// first read while the fetch it just triggered runs on (실측 08-27,
  /// iPhone: the first open said 「잠시 후 다시 시도해 주세요」, the second
  /// opened the same file). One-shot code turns that into a notice, and
  /// the notice makes the USER the retry loop. So this asks the platform
  /// to bring the bytes down ([requestFileDownload]) and then re-probes
  /// THE PICK ITSELF until it reads.
  ///
  /// ⛔It used to stage a local copy instead, and that was the wrong
  /// shape twice over (유저 2026-08-27: 「사본은 왠만하면 만들고싶지
  /// 않아」). The cloud client is already keeping a local copy — ours
  /// would be the same bytes a second time, 10GB for a 5GB project — and
  /// nobody owned its lifetime: the `.anicel` door left it in the system
  /// temp for the OS to sweep while every cel ref pointed inside it.
  ///
  /// The staged road survives as an ALARMED last resort: `staged: true`
  /// is the caller's cue to say so on screen, so a build that still
  /// needs it is visible rather than quietly slower. If it never fires
  /// in the field, it comes out. ↩️Its copy is made in this run's room
  /// now ([SessionScratch.openedFolder]), which gives it the run's
  /// lifetime — loose in the system temp, nothing ever removed one.
  ///
  /// ⚠️A pick with NO ENTRY gets no wait and no ask — nothing is on its
  /// way to a path that does not exist — but it does get the one staged
  /// attempt, because 「exists」 is the platform answering about a
  /// placeholder and a wrong answer there must cost an attempt rather
  /// than the whole road.
  ///
  /// 🚨THE WAIT HAS NO DEADLINE WHEN SOMEONE CAN STOP IT (유저
  /// 2026-08-27: 「상한을 두는 게 아니라 … 유저가 보고 판단해서 취소
  /// 버튼을 누르게 하는 게 자연스럽고 공개적이지 않을까」). A clock cannot
  /// tell a slow line from a dead one — it only guesses, and every guess
  /// either kills a download that would have finished or keeps a dead one
  /// on screen. The person watching can tell, so [onWaiting] keeps them
  /// informed and [isCancelled] is the escape.
  ///
  /// [within] is therefore a BACKSTOP, not the mechanism: null means no
  /// deadline, and it is REFUSED without [isCancelled], because a wait
  /// nobody can stop and no clock ends is a hang with a nice name. A door
  /// with a window passes null; a door without one keeps the default.
  ///
  /// [step] is the PROBE spacing, named so tests can compress it — how
  /// often the file is asked, which backs off. What [onWaiting] reports is
  /// the elapsed time, on its own steady beat.
  ///
  /// [onCopied] hears how much of a document copied in is in, 0–1
  /// ([ReadPasses.copied]) — only where the bytes come through a copy whose
  /// size the provider gave.
  static Future<({String path, bool staged})> materializeOpenedFile(
    String path, {
    Duration? within = _backstop,
    Duration step = _firstStep,
    WaitReport? onWaiting,
    bool Function()? isCancelled,
    void Function(double fraction)? onCopied,
  }) async {
    return _materialize(
      path,
      _Wait(
        within: within,
        step: step,
        onWaiting: onWaiting,
        isCancelled: isCancelled,
      ),
      onCopied,
    );
  }

  /// [materializeOpenedFile]'s road, on a wait that may go on past it —
  /// [readOpenedFile] reads the bytes in under the same one.
  static Future<({String path, bool staged})> _materialize(
    String path,
    _Wait wait,
    void Function(double fraction)? onCopied,
  ) async {
    // 🚨★★★ONE WAIT, ONE CLOCK, ONE CANCEL (F-135, 유저 2026-09-15: 「우선
    // 프로젝트 열 때 여는중 이라고만뜨는데」). The provider's fetch and the
    // pick becoming readable are ONE wait to the person watching. The fetch
    // used to be awaited bare, before the clock existed — and on an iPad it
    // IS the long part (a 94MB project on Drive): the window said only
    // 「여는 중…」, never that it was waiting for the cloud, and Cancel did
    // nothing until the provider let go. Every wait in here goes through
    // [_Wait.tick]: stopped when the person stops it, reported as it grows,
    // and bounded only by its backstop. 🧪Measured the same day: once the
    // bytes are local, the app's own read and apply of that project take
    // ~160ms — this wait is what the window is for.
    //
    // ⚠️No percent for the fetch: iOS gives an app no progress for another
    // app's File Provider download (the subscriber API is macOS-only), so the
    // line says what is being waited for and for how long — never a number
    // it cannot know.
    //
    // 🚨★★★A DOCUMENT WITH NO FILESYSTEM PATH IS COPIED IN — AND THAT IS
    // THIS WAIT TOO (PICK-7, 유저 2026-09-27). Drive on Android hands out a
    // `content://` document, and the archive reader needs a file it can
    // seek in, so the bytes come into the document's working copy
    // ([ProviderDocuments]) under the same clock, the same cancel and the
    // same line as a cloud placeholder's wait: to the person watching it is
    // the same wait. Not `staged` — the working copy is the road, not the
    // alarmed last resort below.
    if (ProviderDocuments.isDocumentUri(path)) {
      final copy = ProviderDocuments.copyIn(path);
      // The bar follows the bytes poured in where the provider gave the
      // document's size (F-608, 유저 2026-11-23: 「퍼센테이지도안뜨고」).
      // ⚠️Bytes a provider holds back till it has them all — fetched where
      // the app cannot see — read as 0 till then: never a number it cannot
      // know.
      // The size is ANSWERED, not awaited: a provider asked it now answers
      // beside the copy, under the wait and its cancel, and the bar starts
      // once it has (board recent-drive-document-opens-without-percent).
      // ⚠️An answer that comes after the copy is over says nothing: the
      // read's half of the bar may have begun.
      int? length;
      var over = false;
      final told = onCopied;
      unawaited(
        copy.length.then((size) {
          if (over) {
            return;
          }
          length = size;
          if (size != null) {
            told?.call(0);
          }
        }),
      );
      try {
        final done = await wait.outlast(
          copy.done,
          between: told == null
              ? null
              : () async {
                  final of = length;
                  if (of != null) {
                    told(doneShare(await copy.moved(), of));
                  }
                },
        );
        if (!done) {
          throw FileSystemException('still coming when the wait ran out', path);
        }
      } on Object {
        over = true;
        copy.stop();
        rethrow;
      }
      over = true;
      if (await copy.done) {
        if (length != null) {
          told?.call(1);
        }
        return (path: copy.destination, staged: false);
      }
      throw FileSystemException(await copy.refusal ?? 'unavailable', path);
    }
    // 🎯THE PROVIDER IS ASKED BEFORE THE FILE IS BELIEVED. A materialised
    // item reads at once — and it may be the copy the provider cached last
    // time, not what the cloud holds now (2026-09-13: twelve cuts on the
    // desktop, one on the iPad, same path). The coordinated read is what
    // makes the provider bring the current item; it copies nothing, and
    // where there is no coordinator it is not asked at all.
    // ⚠️A Cancel here leaves the native coordination to finish on its own
    // thread: its block only opens the item and closes it again, so there is
    // nothing to undo — only nothing left to wait for. Past the backstop the
    // pick is probed all the same.
    if (hasFileCoordinator) {
      wait.fromTheCloud = true;
      await wait.outlast(readInPlaceCoordinated(path));
    }
    final here = await arrivalOf(path);
    if (here == FileArrival.whole) {
      return (path: path, staged: false);
    }
    if (here == FileArrival.refused &&
        !await AppStorage.isAllFilesAccessGranted()) {
      throw StorageNotGranted(path);
    }
    if (await File(path).exists()) {
      // Ask the platform to fetch it, then wait for the PICK to be ALL here
      // — no copy anywhere in this wait.
      wait.fromTheCloud = true;
      await requestFileDownload(path);
      while (await wait.tick()) {
        final arrival = await arrivalOf(path);
        if (arrival == FileArrival.whole) {
          return (path: path, staged: false);
        }
      }
    }
    final name = fileNameOfPath(path);
    final dot = name.lastIndexOf('.');
    final extension = dot < 0 ? '' : name.substring(dot);
    // 🚨IN THIS RUN'S ROOM, NOT LOOSE IN THE SYSTEM TEMP (2026-10-08). The
    // project door reads its cels out of this copy for as long as the
    // session is open, so no read could delete it when it was done, and
    // nothing else ever did: every copy stayed in the temp for good. The
    // room goes with the run — a normal exit removes it, and the next launch
    // sweeps the room of a run that died.
    final room = SessionScratch.openedFolder();
    Directory(room).createSync(recursive: true);
    final staged =
        '$room/anicel-open-${DateTime.now().microsecondsSinceEpoch}$extension';
    if (await readFileCoordinated(sourcePath: path, destinationPath: staged) &&
        await arrivalOf(staged) == FileArrival.whole) {
      return (path: staged, staged: true);
    }
    // A copy that never arrived whole is nobody's to read.
    try {
      File(staged).deleteSync();
    } on FileSystemException {
      // Never written, or held: the room goes with the run either way.
    }
    throw FileSystemException(await _whyUnread(path), path);
  }

  /// Why the pick at [path] did not read, as a warning's detail says it
  /// (H72: 「읽을수없다」 named no reason, so the Galaxy Tab's road could not
  /// be told from a photo of it).
  static Future<String> _whyUnread(String path) async {
    if (!await File(path).exists()) {
      return 'no file at its path';
    }
    return switch (await arrivalOf(path)) {
      FileArrival.nothing => 'none of it could be read',
      FileArrival.refused => 'the system refused the read',
      FileArrival.partway => 'only part of it arrived',
      FileArrival.whole => 'it arrived only after the wait',
    };
  }

  /// Lets go of [source]'s copy when it is the staged one
  /// ([materializeOpenedFile]'s last resort) — quietly: a copy already
  /// gone, or still held, is the run's room's to sweep. A pick read where
  /// it is stays where it is.
  static Future<void> letGoOfStagedCopy(({String path, bool staged}) source) {
    if (!source.staged) {
      return Future.value();
    }
    return File(source.path).delete().then<void>((_) {}, onError: (_) {});
  }

  /// What [answer] says, waited for as a picked file is: [onWaiting] hears
  /// the wait's beats, and a person who stops it is let go
  /// ([MaterializeCancelled]) — the answer left to come to nobody.
  static Future<T> outlast<T>(
    Future<T> answer, {
    required WaitReport onWaiting,
    required bool Function() isCancelled,
  }) async {
    await _Wait(
      within: null,
      step: _firstStep,
      onWaiting: onWaiting,
      isCancelled: isCancelled,
    ).outlast(answer);
    return answer;
  }

  /// The default backstop of a wait nobody can stop ([materializeOpenedFile]).
  static const Duration _backstop = Duration(minutes: 10);

  /// The first probe spacing, which then backs off ([_Wait.tick]).
  static const Duration _firstStep = Duration(milliseconds: 250);

  /// [path] brought down and READ IN under one wait: its bytes, and where
  /// they were read from.
  ///
  /// 🚨★★★THE READ IS THE WAIT TOO (F-608 ①, 유저 2026-11-16: a TVPaint file
  /// that lived only on Google Drive was dropped in, and the window said
  /// only 「여는 중」 while it came down). Drive on Windows says nothing of a
  /// file the cloud still holds: its attributes read Normal downloaded or
  /// not, and both of [arrivalOf]'s ends answer in 2 ms (실측 11-16 · 11-17)
  /// — so the materializer found it whole, and the download ran inside the
  /// door's own read, which no wait was watching. The bytes are the one
  /// honest signal there, so they are read in pieces ON THE WAIT'S CLOCK:
  /// the line counts while the file comes down, and the bar follows its
  /// pieces.
  /// 🧪Free on a file that is here: 137 MB in 4 MB pieces read in 75–115 ms
  /// against ~100 ms for one `readAsBytes` (서피스 11-17).
  ///
  /// A door that can be stopped waits as long as the file takes, and one
  /// that cannot keeps [_backstop] — the rule each door wrote out beside its
  /// own call.
  ///
  /// [onRead] is told how much of the file is in, as its 0–1 — before the
  /// first piece and after every one: the reading stretch of the window's
  /// bar, shared with a provider document's copy where there is one
  /// ([ReadPasses]).
  /// 🗣️THE PERCENT FOLLOWS THE BYTES (F-608-Q2, 유저 2026-11-17: 「그냥
  /// 통일적으로 심플하게 퍼센테이지만 근본적으로 늘면됨 … 내려받는중에
  /// 퍼센테이지가 조금이라도 안느는게 문제」). ↩️Till then a door's bar
  /// moved only as its cels were baked, so it stood still for as long as the
  /// file took to come down.
  static Future<({String path, bool staged, Uint8List bytes})> readOpenedFile(
    String path, {
    WaitReport? onWaiting,
    bool Function()? isCancelled,
    void Function(double fraction)? onRead,
  }) async {
    final read = await readOpenedFileInto(
      path,
      then: _theBytes,
      onWaiting: onWaiting,
      isCancelled: isCancelled,
      onRead: onRead,
    );
    return (path: read.path, staged: read.staged, bytes: read.made);
  }

  static Uint8List _theBytes(Uint8List bytes, MadeReport _) => bytes;

  /// [path] read in under its wait as [readOpenedFile] reads it — and what
  /// [then] makes of its bytes, made beside them.
  ///
  /// ⚡THE BYTES ARE READ ON A WORKER, and [then] runs there on them (card
  /// F-621 ⑤): the window's isolate holds none of them and does none of
  /// that work. ↩️A .tvpp came in whole on the window's isolate and was
  /// read into a project there — 5.7 s of a 1.5 GB project with the window
  /// standing still at 50% (유저 2026-11-19: 「50%되고나면 앱이 멈추고
  /// 5초쯤지나면 다시진행되」). The wait stays here: every piece the worker
  /// takes in asks this isolate first ([onAWorkerAsking]), which is the
  /// arrival, the percent, and the stop — a stopped read takes no piece
  /// after the one in flight.
  ///
  /// The wait is over once every byte is in: [then]'s own time is the
  /// app's, not the cloud's, and [onMade] hears how far it is, as the steps
  /// [then] counts. [then] crosses to the worker, so it is a function of
  /// what it is handed alone (`onAWorkerReporting`'s 🚨).
  static Future<({String path, bool staged, T made})> readOpenedFileInto<T>(
    String path, {
    required T Function(Uint8List bytes, MadeReport report) then,
    WaitReport? onWaiting,
    bool Function()? isCancelled,
    void Function(double fraction)? onRead,
    void Function(double fraction)? onMade,
  }) async {
    final wait = _Wait(
      within: isCancelled == null ? _backstop : null,
      step: _firstStep,
      onWaiting: onWaiting,
      isCancelled: isCancelled,
    );
    final passes = ReadPasses(onRead);
    final source = await _materialize(path, wait, passes.copied);
    // The device holds it no longer: what is waited for now is the read.
    wait.fromTheCloud = false;
    final allIn = Completer<void>();
    var gaveUp = false;
    final made = onAWorkerAsking<(int, int, bool), bool, T>(
      (question) {
        final (done, of, making) = question;
        if (making) {
          onMade?.call(doneShare(done, of));
          return true;
        }
        if (gaveUp) {
          return false;
        }
        passes.read(doneShare(done, of));
        if (done >= of && !allIn.isCompleted) {
          allIn.complete();
        }
        return true;
      },
      _readInPieces(source.path, then),
    );
    // A read that fails ends the wait as its last byte would; what it ends
    // in is read below.
    unawaited(
      made.then<void>((_) {}, onError: (Object _) {}).whenComplete(() {
        if (!allIn.isCompleted) {
          allIn.complete();
        }
      }),
    );
    try {
      if (!await wait.outlast(allIn.future)) {
        throw FileSystemException('파일을 읽지 못했습니다', path);
      }
    } on Object {
      // Stopped, or past the backstop: the piece in flight is the last.
      gaveUp = true;
      rethrow;
    }
    return (path: source.path, staged: source.staged, made: await made);
  }

  /// The job [readOpenedFileInto] sends: the file at [path] read a piece at
  /// a time ([PieceRead]), each piece asked about first — how many bytes of
  /// how many are in — then [then] of its bytes, its steps told as it goes.
  /// Made HERE, so it carries nothing of its caller's scope.
  static Future<T> Function(Future<bool> Function((int, int, bool)) ask)
  _readInPieces<T>(
    String path,
    T Function(Uint8List bytes, MadeReport report) then,
  ) => (ask) async {
    final file = await File(path).open();
    final Uint8List bytes;
    try {
      final read = PieceRead(await file.length());
      if (!await ask((0, read.bytes.length, false))) {
        throw FileSystemException('파일을 읽지 못했습니다', path);
      }
      while (!read.done) {
        final got = await (debugReadPiece ?? _readPiece)(
          file,
          read.bytes,
          read.from,
          read.to,
        );
        if (!read.took(got)) {
          throw const FileSystemException('파일이 제 길이보다 먼저 끝났습니다');
        }
        if (!await ask((read.from, read.bytes.length, false))) {
          throw FileSystemException('파일을 읽지 못했습니다', path);
        }
      }
      bytes = read.bytes;
    } finally {
      await file.close();
    }
    // Told, not asked: what is being made is the app's own, and nothing
    // the wait could stop.
    return then(bytes, (done, of) => unawaited(ask((done, of, true))));
  };

  static Future<int> _readPiece(
    RandomAccessFile file,
    Uint8List into,
    int from,
    int to,
  ) => file.readInto(into, from, to);

  /// Test seam for one piece of [readOpenedFile]'s read, so a test can hold
  /// a piece the way the cloud does.
  /// ⚠️Reset in `test/flutter_test_config.dart`.
  static Future<int> Function(
    RandomAccessFile file,
    Uint8List into,
    int from,
    int to,
  )?
  debugReadPiece;

  /// Test seam for the clock each wait starts — so the beat the window is
  /// told can be counted in no real time. A pin that waited four real
  /// seconds went red on a busy machine: the timers slipped past a second
  /// and the true clock skipped one (board
  /// `the-cloud-wait-clock-pin-skips-a-second-under-load`).
  /// ⚠️Reset in `test/flutter_test_config.dart`.
  static WaitClock Function()? debugWaitClock;

  /// Test seam for [requestFileDownload]. ⚠️Reset in
  /// `test/flutter_test_config.dart`.
  static Future<void> Function(String path)? debugDownloadRequester;

  /// Asks the platform to bring [path]'s bytes down, copying nothing.
  ///
  /// Best-effort and deliberately answer-less: the platforms that have
  /// this request answer it asynchronously anyway, and the only signal
  /// worth acting on is the one every platform shares — whether the file
  /// reads yet. Silent everywhere else, where there was nothing to
  /// fetch.
  static Future<void> requestFileDownload(String path) async {
    final override = debugDownloadRequester;
    if (override != null) {
      return override(path);
    }
    if (!hasFileCoordinator) {
      return;
    }
    await _invoke('requestFileDownload', {'sourcePath': path}, GrantKind.file);
  }

  /// How much of [path] has actually ARRIVED.
  ///
  /// 🚨★★★「바이트가 하나 있다」와 「이 파일이 다 왔다」는 다른 질문이다
  /// (F-142, 유저 2026-09-16: 「드라이브프로그램에서 아직 다운로드가
  /// 안됬는데 … 그냥 열어버린 느낌이 있음. 제대로 확인」).
  ///
  /// This asked the FIRST byte and called that readable. A cloud
  /// placeholder fills from the FRONT, so the first byte lands early and
  /// the open believed a file whose tail was still in the cloud — and on
  /// Windows there is no coordinator to appeal to ([hasFileCoordinator] is
  /// Apple's only), so this probe is the WHOLE answer there.
  ///
  /// Both ends are asked now: the front says something is arriving, the
  /// LAST byte says all of it has. ⚠️Existence was already known to answer
  /// the wrong question; so did one byte.
  static Future<FileArrival> arrivalOf(String path) async {
    final override = debugArrival;
    if (override != null) {
      return override(path);
    }
    var front = false;
    RandomAccessFile? file;
    try {
      final open = file = await File(path).open();
      return await arrivalFrom(
        length: open.length,
        byteAt: (offset) async {
          await open.setPosition(offset);
          final byte = await open.read(1);
          if (offset == 0 && byte.isNotEmpty) {
            front = true;
          }
          return byte.isNotEmpty;
        },
      );
    } on FileSystemException catch (refusal) {
      // The refusal came from the tail, so something IS here.
      return front
          ? FileArrival.partway
          : refusal is PathAccessException
          ? FileArrival.refused
          : FileArrival.nothing;
    } finally {
      await file?.close();
    }
  }

  /// The two-ended question itself, over whatever can answer it.
  ///
  /// 🚨Split out so the LAW can be pinned. A placeholder that holds its
  /// front and refuses its tail is the platform's behaviour and no local
  /// filesystem can be made to imitate it — a test that goes through
  /// [debugArrival] proves only that the seam works, and a probe that
  /// quietly stopped asking the last byte would sail through it.
  static Future<FileArrival> arrivalFrom({
    required Future<int> Function() length,
    required Future<bool> Function(int offset) byteAt,
  }) async {
    if (!await byteAt(0)) {
      return FileArrival.nothing;
    }
    // The LAST byte, because a placeholder fills from the FRONT.
    return await byteAt(await length() - 1)
        ? FileArrival.whole
        : FileArrival.partway;
  }

  /// Test seam for [arrivalOf]. A placeholder's refusal is the platform's
  /// answer and no local filesystem can be made to give it — the same
  /// reason [debugCoordinatedInPlaceReader] exists.
  /// ⚠️Reset in `test/flutter_test_config.dart`.
  static Future<FileArrival> Function(String path)? debugArrival;

  static Future<List<FolderGrant>> _invoke(
    String method,
    Map<String, Object?> arguments,
    GrantKind kind,
  ) async {
    try {
      return decodeChannelAnswer(
        await AppStorage.channel.invokeMapMethod<Object?, Object?>(
          method,
          arguments,
        ),
        kind: kind,
      );
    } on Object {
      return const [FolderGrant.unavailable()];
    }
  }

  /// Turns a native answer into a grant.
  ///
  /// Pure, and public to tests on purpose. This is the part most likely to
  /// be wrong and the part hardest to reach: the channel is only consulted
  /// on the three scoped platforms, so on the Windows workstation this app
  /// is written on the branch that decodes it is unreachable through
  /// [pick]. Left inline it would ship untested.
  ///
  /// The status is a STRING rather than an absent path because the four
  /// outcomes are not interchangeable — a cancel and a Drive folder with no
  /// filesystem path want different words on screen. An unrecognised status
  /// becomes [FolderPickStatus.unavailable] rather than quietly a cancel, so
  /// a native that grows a case Dart has not learned yet is loud instead of
  /// looking like a user who changed their mind.
  /// NEVER empty: a failure arrives as a single grant carrying the status,
  /// so no caller has to decide what an empty list would have meant.
  ///
  /// The payload shape is `{status, items: [{path, bookmark}]}` for one item
  /// and for many alike — and an item with no path but a `uri` (with the
  /// provider's `name` and `size`) is a [FolderPickStatus.providerDocument]. A single-item dialect would have been smaller here
  /// and a standing hazard there — the channel has no compiler to notice
  /// when one of the three platform runners keeps speaking the old one.
  @visibleForTesting
  static List<FolderGrant> decodeChannelAnswer(
    Map<Object?, Object?>? answer, {
    GrantKind kind = GrantKind.folder,
  }) {
    if (answer == null) {
      return const [FolderGrant.unavailable()];
    }
    switch (answer['status']) {
      case 'granted':
        final items = answer['items'];
        if (items is! List) {
          // A native that says "granted" and forgets the items is broken,
          // not successful.
          return const [FolderGrant.unavailable()];
        }
        final grants = [for (final item in items) ?itemGrant(item, kind)];
        return grants.isEmpty ? const [FolderGrant.unavailable()] : grants;
      case 'cancelled':
        return const [FolderGrant.cancelled()];
      case 'noFilesystemPath':
        return const [FolderGrant.noFilesystemPath()];
      case 'refused':
        return const [FolderGrant.refused()];
      default:
        return const [FolderGrant.unavailable()];
    }
  }

  /// One item of a granted answer: a path, or — PICK-7 — a file with no path
  /// that the provider still reads and writes, under a status of its own so
  /// no caller can take its URI for a path. Null for an item that names
  /// neither: it is dropped rather than becoming a grant every caller would
  /// have to guard.
  ///
  /// What another app hands Android is said in these items too, one per
  /// file (`HandedFiles`): a share is a pick made for the app.
  static FolderGrant? itemGrant(Object? item, GrantKind kind) {
    if (item is! Map) {
      return null;
    }
    final path = item['path'];
    if (path is String && path.isNotEmpty) {
      final bookmark = item['bookmark'];
      return FolderGrant.granted(
        path: _normalize(path),
        bookmark: bookmark is String && bookmark.isNotEmpty ? bookmark : null,
        kind: kind,
      );
    }
    final document = ProviderDocument.ofItem(item);
    return document == null
        ? null
        : FolderGrant.providerDocument(document, kind: kind);
  }

  static String _normalize(String path) => path.replaceAll('\\', '/');
}

/// How much of a picked file is HERE — the answers a cloud pick can give,
/// and the reason 「읽을 수 있다」 was never the right question (F-142).
///
/// ⚠️[partway] is not a failure: it is a file on its way, and the wait goes
/// on for it.
enum FileArrival {
  /// Not a byte of it. The placeholder exists and refuses the read it has
  /// just started.
  nothing,

  /// Not a byte of it, and the OS says the app may not read it. ⚠️Not by
  /// itself the end of a wait: Windows says it of a file another program
  /// holds too, a cloud client's among them.
  refused,

  /// The front reads and the end does not — it is coming down.
  partway,

  /// Both ends read, so what lies between them is here too.
  whole,
}

/// ONE wait for a picked file: one clock, one cancel, one steady beat — for
/// every stretch of it, from the provider's fetch to the read that brings
/// the bytes in ([FolderPicker.readOpenedFile]).
///
/// 🚨★★★TWO QUESTIONS, TWO VALUES (F-141, 유저 2026-09-16: 「클라우드에서
/// 내려받는중 표시가 1,2,3초가 아니라 1,3,5초마다? 보임」).
///
/// 「얼마나 자주 물어볼까」와 「얼마나 지났나」는 다른 질문인데, 누적치
/// 하나가 둘 다에 답하고 있었다: the probe spacing doubles so a slow fetch
/// is not asked a hundred times a minute, and the window was shown that
/// spacing's running total — so the line it drew skipped seconds (0 · 0 ·
/// 1 · 3 · 5 · 7) as the spacing grew. The clock is the clock now, and the
/// backoff is only the backoff.
///
/// 🪦It kept when a byte last arrived too, for 「얼마나 조용했나」 (F-608 ①,
/// 2026-11-17) — read only by the 「nothing has arrived」 words, which went
/// (F-608, 유저 2026-11-23: 「그냥 도착안했다고 안뜨게하는게 젤
/// 확실할거같은데」).
final class _Wait {
  _Wait({
    required this.within,
    required Duration step,
    required this.onWaiting,
    required this.isCancelled,
  }) : _pause = step {
    if (within == null && isCancelled == null) {
      throw ArgumentError.value(
        within,
        'within',
        'a wait with no deadline needs a way to be cancelled',
      );
    }
  }

  /// The backstop; null when someone can stop the wait instead.
  final Duration? within;
  final WaitReport? onWaiting;
  final bool Function()? isCancelled;
  final WaitClock _clock = (FolderPicker.debugWaitClock ?? _realClock)();
  Duration _pause;

  /// Whether the device says the file is not here yet — an iPad's provider
  /// holding the coordinated read, or a placeholder asked to come down —
  /// rather than bytes coming in that the app can see (F-621-Q2, 유저
  /// 2026-11-19: 「투명하게만 하면되」).
  /// ⚠️A document poured in (Android, PICK-7) is bytes coming in: the app
  /// cannot tell its provider's network from its cache, so the cloud would
  /// be a guess there.
  bool fromTheCloud = false;

  static const Duration _maxStep = Duration(seconds: 2);

  /// How often a waiting window is told the time. ⛔It does NOT back off
  /// with [_maxStep]: a clock that skipped seconds is exactly what F-141
  /// reported.
  static const Duration _reportEvery = Duration(seconds: 1);

  /// One tick of the wait; false once [within] has passed. A wait that has
  /// something to finish passes it as [sooner] and ends the tick early when
  /// it does — and a tick ended that way reports nothing, because an
  /// instant answer is not a wait. The timer goes with it, so nothing is
  /// left ticking behind an answered question.
  ///
  /// ⚠️It sleeps in [_reportEvery] slices and reports each one, so the beat
  /// the window draws stays steady while [_pause] backs off. A [sooner] that
  /// wins is the caller's [settled] to notice — [outlast] raises its flag
  /// before that future completes, so the slice loop cannot spin on an
  /// already-finished future.
  Future<bool> tick({Future<void>? sooner, bool Function()? settled}) async {
    var slept = Duration.zero;
    while (true) {
      MaterializeCancelled.throwIf(isCancelled);
      final within = this.within;
      if (within != null && _clock.elapsed() >= within) {
        return false;
      }
      final left = _pause - slept;
      final slice = left < _reportEvery ? left : _reportEvery;
      await _clock.sleep(slice, sooner);
      if (settled?.call() ?? false) {
        return true;
      }
      slept += slice;
      onWaiting?.call(_clock.elapsed(), fromTheCloud: fromTheCloud);
      if (slept >= _pause) {
        // Doubling, capped: the common case lands within a second or two.
        _pause = _pause * 2;
        if (_pause > _maxStep) {
          _pause = _maxStep;
        }
        return true;
      }
    }
  }

  /// Ticks until [work] is done — true — or [within] has passed — false.
  /// [between] runs after every tick, to look at how the work is going.
  ///
  /// What [work] ends in is its caller's to read: a failure ends the wait
  /// as an answer does.
  Future<bool> outlast(
    Future<Object?> work, {
    Future<void> Function()? between,
  }) async {
    var answered = false;
    final settled = work
        .then<void>((_) {}, onError: (Object _) {})
        .whenComplete(() => answered = true);
    while (!answered) {
      if (!await tick(sooner: settled, settled: () => answered)) {
        return false;
      }
      await between?.call();
    }
    return true;
  }

  /// The clock a wait runs on: a stopwatch started with it, and a timer for
  /// each slice — which `sooner` ends early, taking the timer with it.
  static WaitClock _realClock() {
    final stopwatch = Stopwatch()..start();
    return (
      elapsed: () => stopwatch.elapsed,
      sleep: (slice, sooner) async {
        final over = Completer<void>();
        final timer = Timer(slice, over.complete);
        await (sooner == null
            ? over.future
            : Future.any<void>([sooner, over.future]));
        timer.cancel();
      },
    );
  }
}
