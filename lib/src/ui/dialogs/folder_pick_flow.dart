import 'dart:async';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';

import '../../core/path_names.dart';
import '../../services/persistence/app_documents.dart';
import '../../services/persistence/app_export_settings.dart'
    show ExportDestination, ExportHandOver, ExportIntoFolder, ExportToFile;
import '../../services/persistence/folder_grant.dart';
import '../../services/persistence/move_into_folder.dart';
import '../../services/persistence/provider_documents.dart';
import '../../services/persistence/session_scratch.dart';
import '../text/app_strings.dart';
import '../text/model_vocabulary.dart';
import '../widgets/app_window.dart';
import 'open_file_flow.dart';
import 'app_confirm_dialog.dart';

/// Whether a folder pick has to clear a storage grant before it may even
/// open the picker.
///
/// Android alone: everywhere else the OS either attaches no permission to
/// a path (Windows, Linux) or grants one with the pick itself (iOS,
/// macOS). Pure over the OS name so BOTH answers can be pinned from the
/// Windows workstation this app is written on — the same seam
/// `FolderPicker.scopedForPlatform` uses, and for the same reason: a test
/// asserting `Platform.isAndroid` here would be asserting `false == false`.
bool folderPickNeedsStorageGrant(String operatingSystem) =>
    operatingSystem == 'android';

/// Test seam for the OS the flow branches on.
///
/// The gate's whole job is to keep an Android user out of a picker that
/// would refuse every folder, and the notice it raises had NO coverage
/// after the in-app browser (its only test consumer) was deleted. Reset in
/// `test/flutter_test_config.dart` — a top-level left set by one file
/// would hand its answer to every file after it.
@visibleForTesting
String? debugOperatingSystemOverride;

String get _operatingSystem =>
    debugOperatingSystemOverride ?? Platform.operatingSystem;

/// PICK-2: the folder request with its failures spoken out loud, keeping
/// the whole grant.
///
/// [FolderPicker.pick] deliberately reports distinct outcomes; this is
/// where the ones worth saying become words. It exists because the
/// alternative — every caller writing `if (path == null) return;` — turns a
/// missing storage permission and a broken channel into the same
/// nothing-happened, which is precisely the failure mode the old
/// `on Object { safe default }` habit produced.
///
/// The grant, not its path: a relink records the BOOKMARK as well (on Apple
/// platforms a recorded path is refused after a relaunch without the token
/// it was granted), and a Drive folder has no path at all.
///
/// [acceptsDocuments] answers the question [pickFileGrantsForUser]'s does,
/// of a FOLDER: can the caller work through one with no filesystem path —
/// Google Drive's, which Android's folder window lists (handing-many-
/// outputs-to-a-drive-folder-is-refused-on-android)? Outputs are poured
/// into one ([ProviderDocuments.pourIntoFolder]) and its files are opened
/// ([ProviderDocuments.filesIn]); a relink cannot, for a relink's reason.
/// ↩️A folder with no path was told 「이 위치에는 폴더 경로가 없습니다」
/// wherever it was picked (유저 2026-12-04: 「지금은 가능한걸 불가능하다고
/// 닫아버리고있는거같아서」).
///
/// Null when the user backed out or was told why they cannot use what they
/// chose.
Future<FolderGrant?> pickFolderGrantForUser(
  BuildContext context, {
  String? initialDirectory,
  bool acceptsDocuments = false,
}) async => (await _pickedFolders(
  context,
  allowMultiple: false,
  initialDirectory: initialDirectory,
  acceptsDocuments: acceptsDocuments,
)).firstOrNull;

/// [pickFolderGrantForUser] for the folders 「폴더 열기」 opens: as many as
/// the system's window takes at once ([FolderPicker.pickFolders]), Drive's
/// among them. Empty where that one is null.
Future<List<FolderGrant>> pickFoldersToOpen(BuildContext context) =>
    _pickedFolders(context, allowMultiple: true, acceptsDocuments: true);

Future<List<FolderGrant>> _pickedFolders(
  BuildContext context, {
  required bool allowMultiple,
  String? initialDirectory,
  required bool acceptsDocuments,
}) async {
  // Android resolves the system tree back to a real path, and that probe
  // fails without the All-Files grant — which would surface as "this
  // location has no folder path" and send the user hunting for a different
  // folder when the folder was never the problem. Ask first.
  if (!await _storageGrantCleared(context)) {
    return const [];
  }
  final grants = await FolderPicker.pickFolders(
    allowMultiple: allowMultiple,
    initialDirectory: initialDirectory,
  );
  if (!context.mounted) {
    return const [];
  }
  // A failure arrives as ONE grant carrying the status, as [pickFiles]' does.
  final first = await _spokenFor(
    context,
    grants.first,
    acceptsDocuments: acceptsDocuments,
  );
  return first == null ? const [] : grants;
}

/// PICK-5: the same flow for FILES, keeping the grants whole.
///
/// Every caller here used to reach `file_selector` directly, and on both
/// mobile platforms that plugin COPIES the chosen file — into the iOS
/// sandbox (`.import` mode) or into `getCacheDir()` on Android — and hands
/// back the copy. An asset imported "by reference" therefore referenced a
/// temporary duplicate that the next cache sweep removes. Routing through
/// [FolderPicker.pickFiles] is what makes a reference reference the file
/// the user actually chose.
///
/// 🚨 The GRANT is the difference between a reference that survives a
/// relaunch and one that does not. `pickFiles` mints a security-scoped
/// bookmark on Apple platforms, and a path-only spelling of this call
/// threw it away at the door — so an asset imported by REFERENCE recorded
/// a path, and a recorded path on iOS or macOS is refused the next time
/// the app starts. Every piece of the machine existed; the answer simply
/// never reached the code that could write it down. ⚠️That spelling is
/// GONE (2026-09-10: nothing in the app called it, and a door that drops
/// the token is a door someone reaches for by accident) — there is one
/// file door and it hands back what it was granted, paths included.
///
/// Opening a PROJECT wants it for the same reason: a recent-projects entry
/// is refused after relaunch unless the app can produce the token it was
/// granted.
///
/// [acceptsDocuments] answers ONE question — can the caller work from a
/// file with no filesystem path (PICK-7, Drive on Android)? The media
/// import can: it reads one through a copy of its own and carries it
/// (유저 2026-09-27: 「안한것 다 해줘. 임포트 드라이브로 할때라던가」). A
/// relink cannot — a reference has to point at a file that is still there
/// next time — and is told what a Drive folder is told.
///
/// Empty when the user backed out or was told why they cannot use what
/// they chose.
Future<List<FolderGrant>> pickFileGrantsForUser(
  BuildContext context, {
  required List<String> supportedExtensions,
  bool allowMultiple = false,
  bool acceptsDocuments = false,
  String? initialDirectory,
}) async {
  final grants = await _pickedFileGrants(
    context,
    allowMultiple: allowMultiple,
    initialDirectory: initialDirectory,
  );
  if (grants == null || !context.mounted) {
    return const [];
  }
  return _grantsTheCallerTakes(
    context,
    grants,
    supportedExtensions,
    acceptsDocuments: acceptsDocuments,
  );
}

/// The PROJECT door's pick (PICK-7): one file — and a file with no
/// filesystem path is taken too, as the provider document it is. A project
/// opens one through a working copy ([ProviderDocuments]).
///
/// Null when the user backed out or was told why they cannot use what
/// they chose.
Future<FolderGrant?> pickProjectGrantForUser(
  BuildContext context, {
  required List<String> supportedExtensions,
  String? initialDirectory,
}) async {
  final grants = await _pickedFileGrants(
    context,
    allowMultiple: false,
    initialDirectory: initialDirectory,
  );
  if (grants == null || !context.mounted) {
    return null;
  }
  final taken = await _grantsTheCallerTakes(
    context,
    grants,
    supportedExtensions,
    acceptsDocuments: true,
  );
  return taken.isEmpty ? null : taken.first;
}

/// The pick itself, behind the storage gate, with a failure that answers
/// for the whole batch said out loud — null when there is nothing to take.
Future<List<FolderGrant>?> _pickedFileGrants(
  BuildContext context, {
  required bool allowMultiple,
  String? initialDirectory,
}) async {
  // The same gate as the folder flow, for the same reason: Android resolves
  // the system document back to a real path, and that probe fails without
  // the All-Files grant.
  if (!await _storageGrantCleared(context)) {
    return null;
  }
  // 🚨★★★**NO TYPE FILTER — the dialog shows everything.** 유저 2026-08-29:
  // 「픽커는 어떤플랫폼이든 어떤 확장자던 선택할수 있게하고, 대응만
  // 지원안되는 확장자면 그 때 해당 파일 지원안된다고 안내창 띄우게」.
  //
  // ⛔`acceptedTypeGroups` used to come in from every caller, and it
  // answered TWO questions with one value: what the dialog SHOWS and what
  // the caller ACCEPTS. Those are different questions and the user has
  // separated them — a greyed-out file is a wall with no explanation,
  // while a notice can name the file and the formats.
  final grants = await FolderPicker.pickFiles(
    acceptedTypeGroups: const [],
    allowMultiple: allowMultiple,
    initialDirectory: initialDirectory,
  );
  if (!context.mounted) {
    return null;
  }
  // Never empty, and a failure arrives as ONE grant carrying the status —
  // so the first entry answers for the batch. A document answers for
  // itself ([_grantsTheCallerTakes]): a batch can hold real files beside it.
  if (grants.first.document == null &&
      await _spokenFor(context, grants.first) == null) {
    return null;
  }
  return grants;
}

/// What the caller takes of [grants]: the files of a kind it supports —
/// judged by NAME, a document's own, since its URI says nothing of what it
/// is — and the documents only where [acceptsDocuments]. What it turns away
/// is said once for the documents and once for the unsupported files.
///
/// A document taken is REMEMBERED here, by its name: every step after the
/// pick has only its URI, and the copy it is read from is named after it
/// ([ProviderDocuments.copyIn]) — an asset or a tab called by a URI's id
/// would be the result of a caller forgetting.
Future<List<FolderGrant>> _grantsTheCallerTakes(
  BuildContext context,
  List<FolderGrant> grants,
  List<String> supportedExtensions, {
  required bool acceptsDocuments,
}) async {
  final accepted = <FolderGrant>[];
  final refused = <String>[];
  var documentsRefused = false;
  for (final grant in grants) {
    final document = grant.document;
    if (document != null && !acceptsDocuments) {
      documentsRefused = true;
      continue;
    }
    final name = grant.path ?? document?.name;
    if (name == null) {
      continue;
    }
    if (fileIsSupported(name, supportedExtensions)) {
      if (document != null) {
        ProviderDocuments.remember(document);
      }
      accepted.add(grant);
    } else {
      refused.add(name);
    }
  }
  if (documentsRefused) {
    await _showNoFilesystemPathNotice(context);
    if (!context.mounted) {
      return const [];
    }
  }
  if (refused.isNotEmpty) {
    await noticeUnsupportedFiles(context, refused, supportedExtensions);
  }
  return accepted;
}

/// PICK-6: hands a finished file to the location the user picks — the road
/// of the SCOPED platforms, which have no save dialog that answers with a
/// path: the file is made first and the OS places it. Save As goes through
/// it there, and so does every file that is handed over once it is made.
///
/// ⚠️[sourcePath] is CONSUMED on success — the file is MOVED, not copied.
/// From then on the returned grant's path is the only copy.
///
/// The grant is returned whole rather than as a path, because Save As is
/// exactly the caller that needs the bookmark: it is what lets every later
/// save write there with no UI at all.
///
/// [keepsSavingThere] is [placeStagedFileForUser]'s question — will the
/// caller go on saving into what it placed? — and it is what Android's
/// storage grant hangs on. A file that is SAVED AGAIN is rewritten in place
/// through its real path, and Android resolves none without the grant, so
/// that caller is asked for it before the window opens. A file that is
/// handed over and never written again is poured into the document the
/// window made, which asks no grant at all.
///
/// ↩️Every caller was asked for the grant, because this was Save As's road
/// alone when the gate went in (2026-08-14); the exports that came to use
/// it inherited a permission nothing of theirs needed.
Future<FolderGrant?> exportFileForUser(
  BuildContext context, {
  required String sourcePath,
  required bool keepsSavingThere,
  String? suggestedName,
}) async {
  if (keepsSavingThere && !await _storageGrantCleared(context)) {
    return null;
  }
  final grant = await FolderPicker.exportFile(
    sourcePath: sourcePath,
    suggestedName: suggestedName,
  );
  if (!context.mounted) {
    return null;
  }
  // A document is a place the bytes LANDED (PICK-7: poured in through the
  // provider), not a refusal.
  final placed = await _spokenFor(context, grant, acceptsDocuments: true);
  if (placed == null || !context.mounted) {
    return placed;
  }
  return _placedWithItsSuffix(
    context,
    placed,
    suggestedName ?? fileNameOfPath(sourcePath),
  );
}

/// What became of finished outputs handed to the user
/// ([handOverFilesForUser]).
sealed class HandOver {
  const HandOver();
}

/// They stand where the user put them — moved there, or poured into the
/// document a save window made. What was handed over is spent.
final class HandOverPlaced extends HandOver {
  const HandOverPlaced({required this.files, this.loneFileName});

  /// Where each FILE of them can be read from now — its path, or the URI of
  /// a document that has none. What iOS's export picker took a copy of is
  /// read where it was made: where the copy landed is not the app's to read
  /// ([FolderPicker.exportFiles]).
  final List<String> files;

  /// The name ONE file landed under — the window's to choose, not the
  /// app's: a name typed over in Android's save window, or the one iOS
  /// gives a copy it keeps beside a file of the same name (H112, the Galaxy
  /// Tab: the run's sentence named the file it had made, not the one that
  /// stood there). Null for several, and for a folder's.
  final String? loneFileName;
}

/// The user let them go — backing out of the window is not that, it is
/// asked about ([placedOrLetGo]) — or the caller was torn down.
final class HandOverDeclined extends HandOver {
  const HandOverDeclined();
}

/// The windows that can take finished outputs.
enum HandOverRoad {
  /// iOS's export picker: ONE file, and the mode that reaches Google Drive
  /// (실측 2026-08-13 — folder mode does not).
  exportPicker,

  /// Android's save window: ONE file, anywhere a document can be made —
  /// Google Drive included.
  saveWindow,

  /// A folder window, and the outputs moved there: the road for SEVERAL
  /// finished outputs, which only a queue ends on — several jobs of one
  /// file each (F-221-Q5, 유저 2026-10-06: 「큐가 끝날때 한번 위치 묻는건
  /// 어떻지?」). iOS's folder window does not reach Google Drive
  /// ([aFolderWindowMissesGoogleDriveOn]); Android's does, and the outputs
  /// are poured into its documents ([_placedInFolder]).
  ///
  /// ↩️iOS handed several over through its export picker until H112-Q1
  /// (유저 2026-11-30: 「단일파일은 일반저장, 복수는 폴더쪽」): that window
  /// reaches Drive, and it replaces no file of the same name — iOS keeps
  /// both, and the app cannot touch what stood there.
  folderWindow,
}

/// The road finished outputs take to the user on [operatingSystem] —
/// [oneFile] when they are a single file. Pure over the OS name so every
/// road can be pinned from the Windows workstation this is written on,
/// the seam [folderPickNeedsStorageGrant] uses for the same reason.
///
/// ⛔ONLY THE PLATFORMS THAT HAND OVER HAVE A ROAD. A desktop is asked
/// before anything is made, whatever it is ([outputsAskedTheirPlaceFirst]),
/// so nothing finished waits for a window there — asking for its road is a
/// caller that made outputs it had nowhere to put.
///
/// 🪦Two roads went with F-221 (유저 2026-10-06, 「최종통일안」): Android's
/// share sheet for several files — it unpacked a folder into loose files,
/// and only OFFERED them — and the desktops' 「make, then a folder window
/// moves them」.
HandOverRoad handOverRoadFor(
  String operatingSystem, {
  required bool oneFile,
}) => switch (operatingSystem) {
  'ios' || 'android' when !oneFile => HandOverRoad.folderWindow,
  'ios' => HandOverRoad.exportPicker,
  'android' => HandOverRoad.saveWindow,
  _ => throw StateError(
    '$operatingSystem is asked where outputs go before they are made; '
    'nothing is handed over there.',
  ),
};

/// Whether outputs can be asked their place BEFORE they are made on
/// [operatingSystem] — [oneFile] when the run writes a single file.
///
/// The ORDER is the OS's (F-221, closed 2026-10-06 — 유저: 「최대한
/// 멀티플랫폼 통일하고싶음」): a place is asked at the earliest moment the
/// platform lets it be asked.
///
/// - ONE FILE is asked first where a save window answers with a path and
///   makes nothing ([FolderPicker.aSaveWindowAnswersAPathOn], which keeps
///   the law H112-Q5 set): the desktops, macOS among them (유저: 「맥도
///   그럼 윈도랑 통일할수있으면 통일」). Android's save window makes the
///   file the moment a place is picked, and iOS has no window that asks
///   before: 「ios는 어차피 먼저 위치지정이 안된단거지」.
/// - SEVERAL are asked a folder first everywhere — iOS too (H112-Q1, 유저
///   2026-11-30: 「단일파일은 일반저장, 복수는 폴더쪽」), though its folder
///   window cannot reach Google Drive: the order line says so where that is
///   so ([aFolderWindowMissesGoogleDriveOn]). ↩️iOS made several first and
///   handed them over (F-221-Q2), which reached Drive and replaced no file
///   of the same name.
///
/// Pure over the OS name, as [handOverRoadFor] is, so every platform's
/// answer is pinned from the workstation this is written on.
bool outputsAskedTheirPlaceFirst(
  String operatingSystem, {
  required bool oneFile,
}) => !oneFile || FolderPicker.aSaveWindowAnswersAPathOn(operatingSystem);

/// [outputsAskedTheirPlaceFirst] on the machine the app runs on.
bool outputsAskedTheirPlaceFirstHere({required bool oneFile}) =>
    outputsAskedTheirPlaceFirst(_operatingSystem, oneFile: oneFile);

/// Whether a folder window on [operatingSystem] cannot reach Google Drive:
/// iOS's folder mode will not open a Drive folder (실측 2026-08-13). A
/// desktop's lists the folder its Drive client keeps on disk, and
/// Android's lists Drive itself, whose folder is poured into through its
/// documents (handing-many-outputs-to-a-drive-folder-is-refused-on-android
/// — the Galaxy Tab, 유저 2026-12-04: 「폴더피커에서 구글드라이브쪽
/// 선택할수있게됫거든」). ↩️Android was one of the two: its tree window did
/// not list Drive, and a folder with no path was turned away when it did.
///
/// What the export window's order line warns of where several outputs are
/// asked a folder (H112-Q2, 유저 2026-11-30: 「아이패드판이나 그런쪽엔
/// 셀출력같은 폴더피커쓰는곳에서 … 드라이브에 못내보냅니다 이런식으로?」).
/// Pure over the OS name, as [outputsAskedTheirPlaceFirst] is.
bool aFolderWindowMissesGoogleDriveOn(String operatingSystem) =>
    operatingSystem == 'ios';

/// [aFolderWindowMissesGoogleDriveOn] on the machine the app runs on.
bool get aFolderWindowMissesGoogleDriveHere =>
    aFolderWindowMissesGoogleDriveOn(_operatingSystem);

/// The two windows [askWhereOutputsGo] opens, as functions: a folder
/// window, answering its grant — a path, or a folder with none
/// ([FolderGrant.document]) — and a save window offering a name, answering
/// a path; each answering null when the user backed out.
///
/// The system's, unless a caller hands the door its own (the export
/// window's test seam). ⛔The windows are handed in, never an ANSWER: which
/// window opens, and whether one opens at all, is the door's to say for
/// every caller.
typedef OutputPlaceWindows = ({
  Future<FolderGrant?> Function(String? initialDirectory) folder,
  Future<String?> Function(String suggestedName, String? initialDirectory)
  file,
});

/// THE DOOR EVERY EXPORT ASKS ITS PLACE AT (F-221, 유저 2026-10-06: 「최대한
/// 멀티플랫폼 통일하고싶음」 — 「입구만 통일하면 됨」): what is about to be
/// written says which window, and the platform says when.
///
/// - [loneFileName] is the name of the ONE file the run writes, or null
///   when it writes several. One file is asked a save window, that name
///   written in it; several are asked a folder.
/// - A platform that can be asked before the files are made is asked HERE
///   ([outputsAskedTheirPlaceFirst]), and the answer is an [ExportPlace].
///   One that cannot answers [ExportHandOver] without a window: its
///   outputs are made first and handed over ([handOverFilesForUser]).
/// - A folder with no path — a Drive folder Android's window gives — is no
///   place a run writes into: the answer is an [ExportHandOver] INTO it,
///   the outputs made in the run's room and poured in once they are made,
///   with no window then.
///
/// Null when the user backed out of the window, or was told why what they
/// chose cannot be used. [initialDirectory] is where the window opens — a
/// hint, as everywhere.
Future<ExportDestination?> askWhereOutputsGo(
  BuildContext context, {
  required String? loneFileName,
  String? initialDirectory,
  OutputPlaceWindows? windows,
}) async {
  final oneFile = loneFileName != null;
  if (!outputsAskedTheirPlaceFirst(_operatingSystem, oneFile: oneFile)) {
    return const ExportHandOver();
  }
  final ask = windows ?? _systemPlaceWindows(context);
  if (oneFile) {
    final file = await ask.file(loneFileName, initialDirectory);
    return file == null ? null : ExportToFile(file);
  }
  return switch (await ask.folder(initialDirectory)) {
    FolderGrant(:final path?) => ExportIntoFolder(path),
    FolderGrant(:final document?) => ExportHandOver(into: document),
    _ => null,
  };
}

/// The system's two windows ([OutputPlaceWindows]).
///
/// PICK-2: not `getDirectoryPath`, which gave a SAF tree URI on Android
/// and threw on iOS — the folder comes through the app's own folder pick,
/// which is also what opens the folder to this run on macOS (the pick is
/// the grant; nothing is kept of it, because nothing is written there once
/// the run is over).
OutputPlaceWindows _systemPlaceWindows(BuildContext context) => (
  folder: (initialDirectory) => pickFolderGrantForUser(
    context,
    initialDirectory: initialDirectory,
    acceptsDocuments: true,
  ),
  file: (suggestedName, initialDirectory) async => (await pickSaveFileForUser(
    context,
    suggestedName: suggestedName,
    initialDirectory: initialDirectory,
  ))?.path,
);

/// Hands finished outputs — [paths], files or folders — to wherever the
/// user picks, AFTER they were made (drive-folder-windows-Q1, 유저
/// 2026-09-27: 「내보내기가 끝나면 드라이브로 넘긴다 — 파일 창을 거쳐」):
/// all a platform that cannot be asked first can do, and the one way an
/// export reaches Google Drive on iOS. The road is [handOverRoadFor]'s.
///
/// Backing out of the window lets nothing go: it is opened again until the
/// outputs are placed or the user says to let them go ([placedOrLetGo]).
///
/// The caller owns [paths] afterwards: gone when [HandOverPlaced] (moved,
/// or poured or copied and theirs to clear), and theirs to let go when
/// [HandOverDeclined].
///
/// [into] is a folder with no path the outputs were asked BEFORE they were
/// made ([askWhereOutputsGo]): they go into it with no window — and only
/// what that leaves, after a failure, is asked a place again.
Future<HandOver> handOverFilesForUser(
  BuildContext context, {
  required List<String> paths,
  ProviderDocument? into,
}) async {
  // What a hand-over that failed half way left where it was made — the
  // rest is where the user put it.
  List<String> left() => [
    for (final path in paths)
      if (FileSystemEntity.typeSync(path) != FileSystemEntityType.notFound)
        path,
  ];
  var asked = into;
  final files = <String>[];
  final placed = await placedOrLetGo(
    context,
    () {
      final folder = asked;
      asked = null;
      return folder == null
          ? _placedThroughItsRoad(context, left(), files.add)
          : _placedInFolder(
              left(),
              FolderGrant.providerDocument(folder, kind: GrantKind.folder),
              files.add,
            );
    },
    anythingLeft: () => left().isNotEmpty,
  );
  if (placed == null) {
    return const HandOverDeclined();
  }
  // A grant is the answer of a window that places ONE file
  // ([HandOverRoad.exportPicker], [HandOverRoad.saveWindow]); a folder
  // window answers its folder, under which every name stands as made.
  return HandOverPlaced(
    files: files,
    loneFileName: switch (placed) {
      FolderGrant(document: ProviderDocument(:final name)) => name,
      FolderGrant(:final path?) => fileNameOfPath(path),
      _ => null,
    },
  );
}

/// [paths] through the window their road opens, once: where they landed,
/// or null when nothing was placed — the user backed out of the window, or
/// was told why it could not take them. [onFile] hears where each FILE of
/// them can be read from, as it is placed ([HandOverPlaced.files]).
Future<Object?> _placedThroughItsRoad(
  BuildContext context,
  List<String> paths,
  void Function(String file) onFile,
) async {
  final oneFile =
      paths.length == 1 && FileSystemEntity.isFileSync(paths.single);
  switch (handOverRoadFor(_operatingSystem, oneFile: oneFile)) {
    case HandOverRoad.exportPicker:
      final grant = await FolderPicker.exportFiles(paths);
      if (!context.mounted) {
        return null;
      }
      final placed = await _spokenFor(context, grant);
      if (placed != null) {
        onFile(paths.single);
      }
      return placed;
    case HandOverRoad.saveWindow:
      final placed = await exportFileForUser(
        context,
        sourcePath: paths.single,
        // Handed over, and never written again.
        keepsSavingThere: false,
      );
      if (placed?.path ?? placed?.document?.uri case final file?) {
        onFile(file);
      }
      return placed;
    case HandOverRoad.folderWindow:
      final folder = await pickFolderGrantForUser(
        context,
        acceptsDocuments: true,
      );
      return folder == null ? null : _placedInFolder(paths, folder, onFile);
  }
}

/// [paths] moved into the folder [folder] grants, each under its own name:
/// where it has a path, as a move into a folder on a disk; where it is a
/// provider's with none (Google Drive's), poured into its documents
/// ([ProviderDocuments.pourIntoFolder]) — ONE law a folder takes outputs
/// by, whichever it is.
///
/// Answers the folder — its path, or its document — and never a grant: a
/// grant answers where ONE file landed ([handOverFilesForUser]).
Future<Object> _placedInFolder(
  List<String> paths,
  FolderGrant folder,
  void Function(String file) onFile,
) async {
  for (final source in paths) {
    switch (folder) {
      case FolderGrant(:final path?):
        moveIntoFolder(source, path, onFile: onFile);
      case FolderGrant(:final document?):
        await ProviderDocuments.pourIntoFolder(
          source,
          document,
          onFile: (file) => onFile(file.uri),
        );
      default:
        throw ArgumentError.value(folder.status, 'folder', 'is no folder');
    }
  }
  return folder.path ?? folder.document!;
}

/// A FINISHED OUTPUT IS ASKED ITS PLACE UNTIL IT HAS ONE, OR THE USER LETS
/// IT GO (F-221-Q6, 유저 2026-10-07: 「취소하면 바로 묻는다 — [다시 고르기]
/// · [버리기]」).
///
/// [window] opens the window the output is handed over through and answers
/// where it landed — or null when nothing was placed: the user backed out,
/// was told why what they chose cannot be used, or would not give Android
/// the grant its folder window needs. The output is still where it was
/// made then, and it took a whole run to make — so nothing but the answer
/// to [_wouldPickAgain] lets it go, and 「다시 고르기」 opens the same
/// window again.
///
/// Null when the user let it go — or the caller was torn down, and what it
/// made goes with it.
///
/// ↩️Backing out of the window used to BE letting go: one stray press of
/// its cancel, or a grant the user had to leave the app to give, and the
/// export had to be run again (F-221-Q2).
///
/// 🗣️AND A HAND-OVER THAT FAILS IS ASKED THE SAME (F-221-Q7, 유저
/// 2026-10-08: 「오류 때도 같은 질문 — 남은 것만 [다시 고르기] · [버리기]」).
/// What [window] throws is said in the question, and 「다시 고르기」 opens
/// the window for what is still here — [anythingLeft]: a move that failed
/// half way has put the rest where the user chose, and there it stays.
/// ↩️It was the caller's to say, and what was left went with the error.
/// A failure that left nothing to place is still the caller's: there is
/// nothing to ask about.
Future<T?> placedOrLetGo<T extends Object>(
  BuildContext context,
  Future<T?> Function() window, {
  required bool Function() anythingLeft,
}) async {
  while (true) {
    Object? failed;
    try {
      final placed = await window();
      if (placed != null || !context.mounted) {
        return placed;
      }
    } on Object catch (error) {
      if (!context.mounted || !anythingLeft()) {
        rethrow;
      }
      failed = error;
    }
    if (!await _wouldPickAgain(context, failed: failed)) {
      return null;
    }
  }
}

/// The question a backed-out hand-over is put: the window again, or let
/// what was made go. It stands until one of the two is pressed — walking
/// away from it would be a third answer, and that one throws the output
/// away without anyone having said so.
///
/// True for 「다시 고르기」. ⛔ONLY 「버리기」 ANSWERS FALSE while the caller
/// stands: a window taken down from outside (a pop meant for some other
/// route) answered nothing, and the window is opened again rather than the
/// output let go.
///
/// After a hand-over that [failed], the question first says why — in the
/// line a failed export run ends on, above the question and not folded
/// under it: it is what the person is being asked about.
Future<bool> _wouldPickAgain(BuildContext context, {Object? failed}) async {
  final strings = AppText.strings;
  final again = await askUntilAnswered(
    context,
    ConfirmQuestion(
      keys: (
        window: const ValueKey<String>('hand-over-pending-dialog'),
        decline: const ValueKey<String>('hand-over-pending-discard'),
        accept: const ValueKey<String>('hand-over-pending-pick-again'),
      ),
      // The export window's own name and mark: this is still that export.
      title: strings.exExport,
      titleIcon: Icons.upload_file_outlined,
      message: switch (failed) {
        null => strings.exHandOverPending,
        // The place's refusal is its own cause, said as a refused save
        // window says it — not the provider's own error text.
        ProviderDocumentRefused() =>
          '${strings.placeRefused}\n${strings.exHandOverPending}',
        _ => '${strings.exFailed(failed)}\n${strings.exHandOverPending}',
      },
    ),
    accept: ConfirmChoice(strings.exHandOverPickAgain),
    decline: ConfirmChoice(
      strings.exHandOverDiscard,
      emphasis: AppWindowActionEmphasis.danger,
    ),
  );
  return again != false && context.mounted;
}

/// ONE FILE's place through the system save window — the DESKTOP half of
/// Save As, and of everything else that writes one file where it is told:
/// the window answers with a path, nothing is created, and the caller
/// writes there itself (see [FolderPicker.pickSaveDestination] for why
/// desktop stopped staging a file and moving it). The grant is for that
/// path, or null when the user backed out — of the window, or of the
/// question below.
///
/// On Windows and Linux the name the window answers with is not yet the
/// file's:
///
/// 1. **THE SUFFIX IS THE CALLER'S.** Windows shows the type filter and
///    never appends the extension it names
///    ([FolderPicker.pickSaveDestination]), so a name typed bare comes back
///    bare. The extension is [suggestedName]'s — what is being written
///    decides it, not what was typed — and it is appended where missing.
/// 2. **THE REPLACE QUESTION IS ASKED AGAIN (F-14).** Appending claims a
///    DIFFERENT path than the one the window's own replace prompt asked
///    about — 「type Foo over an existing Foo.anicel」 was a silent
///    overwrite — so when the suffixed name is taken, the question is asked
///    about it.
///
/// ⚠️Where the pick is a GRANT (macOS's sandbox) the answer is taken as it
/// stands: the path the window answered is the one path the app may write,
/// and the same name with a suffix is a file it was never handed
/// ([FolderPicker.picksAreSandboxed]). The suffix is the window's there —
/// it is told the type ([_typesTheWindowIsTold]).
///
/// ⛔THE ONE DOOR TO THE SAVE WINDOW. ↩️There was a barer one beside it
/// (`pickSaveDestinationForUser`: the pick, said out loud, and no more),
/// and its three callers each answered the two points above for
/// themselves: Save As answered both; the brush export answered the first
/// and wrote over whatever stood at the suffixed name; the WAV export
/// answered neither, and a name typed bare was written bare. An export's
/// lone file is the fourth to ask (F-221, 2026-10-07) — so the answers are
/// here, and the barer door is gone.
Future<FolderGrant?> pickSaveFileForUser(
  BuildContext context, {
  required String suggestedName,
  String? initialDirectory,
  List<XTypeGroup> acceptedTypeGroups = const [],
}) async {
  final answer = await FolderPicker.pickSaveDestination(
    suggestedName: suggestedName,
    initialDirectory: initialDirectory,
    // The type's name is the app's word, so it speaks the app's language
    // (F-273) — the window around it is the system's, and speaks its own.
    acceptedTypeGroups: [
      for (final group in _typesTheWindowIsTold(
        acceptedTypeGroups,
        suggestedName,
      ))
        group.labelledFor(AppText.language),
    ],
  );
  if (!context.mounted) {
    return null;
  }
  final grant = await _spokenFor(context, answer);
  final picked = grant?.path;
  if (picked == null || !context.mounted) {
    return null;
  }
  final suffixed = FolderPicker.picksAreSandboxed
      ? null
      : _withItsSuffix(picked, suggestedName);
  if (suffixed == null) {
    return grant;
  }
  if (!await _mayTake(context, suffixed)) {
    return null;
  }
  return FolderGrant.granted(
    path: suffixed,
    bookmark: grant!.bookmark,
    kind: GrantKind.file,
  );
}

/// The file types [pickSaveFileForUser]'s window is told: the caller's, or
/// — where the caller named none and the pick is a GRANT (macOS) — the type
/// of [suggestedName]'s extension.
///
/// H73 (유저 2026-11-24: 「전플랫폼 통일식으로 해결」): a name typed bare
/// ends in the extension of what is written. Where the pick is a path the
/// app appends it after the window answers ([_withItsSuffix]); a grant is
/// the one path the app may write (cf28c8677), so there the WINDOW has to:
/// macOS's save panel appends the extension of the type it is told, and an
/// export of one picture or movie told it none. ⛔Not handed to Windows or
/// Linux: their window only filters by it, and what it lists is not this
/// round's to change.
List<XTypeGroup> _typesTheWindowIsTold(
  List<XTypeGroup> named,
  String suggestedName,
) {
  final suffix = _suffixOf(suggestedName);
  if (named.isNotEmpty ||
      suffix.isEmpty ||
      !FolderPicker.picksAreSandboxed) {
    return named;
  }
  final extension = suffix.substring(1);
  return [XTypeGroup(label: extension.toUpperCase(), extensions: [extension])];
}

/// What a save window [placed] [suggestedName]'s file as — renamed to end
/// in [suggestedName]'s extension where the name the user typed left it
/// out, as [pickSaveFileForUser] names what it is about to write.
///
/// 🗣️H73 (유저 2026-11-24): 「갤탭에서 다른이름저장통해 png같은거 저장시
/// 확장자지우고 이름지정해서 저장하면 윈도우처럼 자동으로 확장자 안붙음.
/// 전플랫폼 통일식으로 해결」 — Android's save window makes the document
/// under the name typed, extension or not; the app names it, not the OS.
///
/// ⚠️What a GRANT placed ([FolderPicker.picksAreSandboxed]) stands as it
/// is, as [pickSaveFileForUser] takes one: it is the one file the app was
/// handed. Its suffix is the window's: iOS's places the file under its own
/// name, and macOS's panel is told the type and appends it (`exportFile`,
/// macos/Runner/MainFlutterWindow.swift). A taken name the user does not
/// replace leaves the file under the name typed — what stood there is not
/// written over.
Future<FolderGrant> _placedWithItsSuffix(
  BuildContext context,
  FolderGrant placed,
  String suggestedName,
) async {
  if (placed.document case final document?) {
    final name = _withItsSuffix(document.name, suggestedName);
    if (name == null) {
      return placed;
    }
    final renamed = await FolderPicker.renameDocument(document, name);
    return renamed == null ? placed : FolderGrant.providerDocument(renamed);
  }
  final path = placed.path;
  final suffixed = path == null || FolderPicker.picksAreSandboxed
      ? null
      : _withItsSuffix(path, suggestedName);
  if (suffixed == null || !await _mayTake(context, suffixed)) {
    return placed;
  }
  try {
    File(path!).renameSync(suffixed);
  } on FileSystemException {
    return placed;
  }
  return FolderGrant.granted(path: suffixed, kind: GrantKind.file);
}

/// [picked] — the name, or the path, a save window answered with — ending
/// in the extension [suggestedName] ends in: what is being written decides
/// it, not what was typed. Null when it ends in it already — or in another
/// spelling of it ([_otherSpellings]) — or there is none to end in.
String? _withItsSuffix(String picked, String suggestedName) {
  final suffix = _suffixOf(suggestedName);
  final wanted = suffix.toLowerCase();
  final name = picked.toLowerCase();
  final spellings = [
    wanted,
    for (final MapEntry(:key, :value) in _otherSpellings.entries)
      if (value == wanted) key,
  ];
  return suffix.isEmpty || spellings.any(name.endsWith)
      ? null
      : '$picked$suffix';
}

/// The other spelling of an extension the app writes, to the one it
/// writes: a name typed in it already names that format, and is written
/// as it was typed.
///
/// 🗣️Card a-tif-name-is-saved-as-tif-tiff (검증/서피스 12-12, I-214
/// 판정 곁): 「x.tif」 typed for a TIFF was written 「x.tif.tiff」. `.tif`
/// is a TIFF's, as `.jpeg` is a JPG's — the two the app writes that have
/// one (`imageFileExtensions` reads both of each).
const Map<String, String> _otherSpellings = {'.tif': '.tiff', '.jpeg': '.jpg'};

/// Whether [suffixed] — a name the app made, not one the window asked
/// about — may be written: nothing stands there, or the user said to
/// replace it (F-14).
Future<bool> _mayTake(BuildContext context, String suffixed) async =>
    !File(suffixed).existsSync() ||
    await askToReplace(context, [fileNameOfPath(suffixed)]);

/// Whether the files called [names], which stand where the app is about to
/// write, may be written over: one question for however many (F-14).
///
/// 🗣️유저 2026-12-30 (a-pool-file-is-taken-out-as-it-is-Q1): 「한 번
/// 묻는다」 — several pool files into a folder asked nothing, and wrote over
/// a file of the user's own.
Future<bool> askToReplace(BuildContext context, List<String> names) async {
  final strings = AppText.strings;
  final one = names.length == 1;
  final replace = await askConfirm(
    context,
    ConfirmQuestion(
      keys: (
        window: const ValueKey<String>('save-as-replace-dialog'),
        decline: const ValueKey<String>('save-as-replace-cancel'),
        accept: const ValueKey<String>('save-as-replace-confirm'),
      ),
      title: one ? strings.replaceFileTitle : strings.replaceFilesTitle,
      titleIcon: Icons.save_as_outlined,
      message: one
          ? strings.replaceFileMessageTemplate.replaceAll(
              '{name}',
              names.single,
            )
          : strings.replaceFilesMessage(names.length),
      details: [if (!one) NoticeDetails(names, open: true)],
    ),
    accept: ConfirmChoice(
      strings.commonReplace,
      emphasis: AppWindowActionEmphasis.danger,
    ),
  );
  return replace == true && context.mounted;
}

/// The extension [name] ends in, its dot included — empty for a name that
/// has none (a leading dot is a name, not an extension).
String _suffixOf(String name) {
  final dot = name.lastIndexOf('.');
  return dot <= 0 || dot == name.length - 1 ? '' : name.substring(dot);
}

/// Android alone has to clear a storage grant before a picker is worth
/// opening — everywhere else the OS either attaches no permission to a path
/// (Windows, Linux) or grants one with the pick itself (iOS, macOS).
///
/// Returns false when the caller should stop (the user was told why).
Future<bool> _storageGrantCleared(BuildContext context) async {
  if (!folderPickNeedsStorageGrant(_operatingSystem) ||
      await AppStorage.isAllFilesAccessGranted()) {
    return true;
  }
  if (!context.mounted) {
    return false;
  }
  await showStorageGrantNotice(context);
  return false;
}

/// The one place a pick's outcome becomes words.
///
/// Three entry points used to spell this switch out themselves, which is
/// how a fourth (export) would have quietly grown a fourth dialect of "the
/// user backed out" — and the whole reason [FolderGrant] reports four
/// distinct outcomes is that three of them deserve to be said out loud.
Future<FolderGrant?> _spokenFor(
  BuildContext context,
  FolderGrant grant, {
  bool acceptsDocuments = false,
}) async {
  switch (grant.status) {
    case FolderPickStatus.granted:
      return grant;
    case FolderPickStatus.providerDocument:
      if (acceptsDocuments) {
        return grant;
      }
      await _showNoFilesystemPathNotice(context);
      return null;
    case FolderPickStatus.cancelled:
      // 🗣️유저 2026-11-26 (cancelling-the-open-folder-picker-shows-the-
      // google-drive-folder-warning-Q1): 「취소면 아무 안내도 없음」 —
      // backing out is not an event, a folder pick's among them. ↩️A
      // cancelled FOLDER pick on iOS · macOS · Android said once a session
      // that Google Drive gives no folder (PICK-6, 08-14; Android 09-27):
      // a person looking for Drive arrives here as one who changed their
      // mind, and read as Drive refusing a cancel. Such a person is now
      // told nothing — the cost the answer took.
      return null;
    case FolderPickStatus.noFilesystemPath:
      await _showNoFilesystemPathNotice(context);
      return null;
    case FolderPickStatus.refused:
      await showAppNotice(
        context,
        title: AppText.strings.commonNotice,
        message: AppText.strings.placeRefused,
      );
      return null;
    case FolderPickStatus.unavailable:
      await showAppNotice(
        context,
        title: AppText.strings.commonNotice,
        message: AppText.strings.folderPickUnavailable,
      );
      return null;
  }
}

/// Only reachable on Android: iOS and macOS grant a real path through the
/// security scope, so a document provider there is a working folder rather
/// than a dead end — and on Android only where the caller cannot work
/// through a document (a relink: a reference points at a path).
///
/// 🗣️THE CAUSE, SHORT (유저 2026-12-04: 「앱이 바뀌면 낡는메시지 말고, 그냥
/// 원인만 심플하게. 권한이 없습니다 뭐 이런식? 권한 없다하면 앱에서 권한
/// 추가가능한가 이런의문생기니까」): what blocked it, and no way round it.
/// ↩️It said 「이 위치에는 폴더 경로가 없습니다」 over the sync-app guidance
/// the in-app browser carried in its footer (Autosync, FolderSync) — a
/// way round that ages as the apps do, under a cause that was the app's
/// way of writing and not the place's.
Future<void> _showNoFilesystemPathNotice(BuildContext context) {
  final strings = AppText.strings;
  return showDialog<void>(
    context: context,
    builder: (context) => AppConfirmDialog(
      windowKey: const ValueKey<String>('folder-no-path-dialog'),
      title: strings.folderNoPathTitle,
      titleIcon: Icons.cloud_off_outlined,
      message: strings.folderNoPathMessage,
      actions: [
        AppWindowAction(
          label: strings.commonClose,
          actionKey: const ValueKey<String>('folder-no-path-close'),
          emphasis: AppWindowActionEmphasis.primary,
          onPressed: () => Navigator.of(context).pop(),
        ),
      ],
    ),
  );
}

/// The All-Files grant, which the in-app browser used to own. Deleting that
/// browser without moving this would have left Android users with a picker
/// that silently refuses every folder outside the app's own directory.
///
/// A file opened with no picker before it — handed over by path, or a
/// Recent row — meets it when the read is refused ([StorageNotGranted]).
Future<void> showStorageGrantNotice(BuildContext context) {
  final strings = AppText.strings;
  return showDialog<void>(
    context: context,
    builder: (context) => AppConfirmDialog(
      windowKey: const ValueKey<String>('storage-grant-dialog'),
      // `fileStorageOffNotice` is a two-clause sentence, authored as a BODY
      // — it was the browser's banner text. Using it as a heading and then
      // filling the body with the cloud-sync notice made the one dialog
      // whose job is "grant storage access" answer a different question.
      title: strings.folderStorageOffTitle,
      titleIcon: Icons.folder_off_outlined,
      message: strings.fileStorageOffNotice,
      actions: [
        AppWindowAction(
          label: strings.commonCancel,
          actionKey: const ValueKey<String>('storage-grant-cancel'),
          onPressed: () => Navigator.of(context).pop(),
        ),
        AppWindowAction(
          label: strings.fileOpenSettings,
          actionKey: const ValueKey<String>('storage-grant-settings'),
          emphasis: AppWindowActionEmphasis.primary,
          onPressed: () {
            Navigator.of(context).pop();
            unawaited(AppStorage.requestAllFilesAccess());
          },
        ),
      ],
    ),
  );
}

/// Hands the user a file called [suggestedName], written by [write], and
/// answers where it landed — or null when it failed, or the user would not
/// have it: backed out of the save window that asks before it is made, or
/// let it go once it was ([placedOrLetGo]).
///
/// 🚨★★★**THE SAME TWO HALVES AS SAVE AS, WITHOUT THE PROJECT.** Save As
/// grew both roads and then wrapped them in project-specific work — staging
/// the archive, adopting the placed path, minting a bookmark for later
/// saves. An export has none of that: the file leaves and is never written
/// to again.
///
/// So the roads are the same and the reasons are the ones already written
/// down: desktop has a save panel, so [pickSaveFileForUser] answers
/// with a path and this writes there, macOS's among them (H112-Q5,
/// [FolderPicker.aSaveWindowAnswersAPathOn]). iOS has none — Apple never
/// built one — and Android's makes the file the moment a place is picked,
/// so there the file is written into the app container FIRST and
/// [exportFileForUser] moves it where the picker says.
///
/// ⛔The container copy is deleted on the desktop road and MOVED on the
/// scoped one, so neither leaves a second copy behind (유저 08-27: 「사본
/// 남으면 진짜 용서안할게」) — the scoped half IS
/// [placeStagedFileForUser] now, shared with Save As, which is what the
/// heading above always claimed and this used to re-implement by hand.
///
/// ⚠️No bookmark comes back on purpose. A caller that wanted to write there
/// again would be a caller that should have used Save As.
///
/// 🚨**[write] takes a PATH, not bytes.** Some exports are hundreds of
/// megabytes — an hour of dialogue is 691MB of PCM — and a signature that
/// took a `Uint8List` would have re-created, in a brand new place, exactly
/// the whole-file allocation the carry and staging rounds spent themselves
/// removing. It answers false when it could not produce a real file, and
/// then nothing is handed over.
Future<String?> handWrittenFileToUser(
  BuildContext context, {
  required String suggestedName,
  required Future<bool> Function(String path) write,
  List<XTypeGroup> acceptedTypeGroups = const [],
}) async {
  if (!writtenFileIsStagedFirst) {
    final grant = await pickSaveFileForUser(
      context,
      suggestedName: suggestedName,
      acceptedTypeGroups: acceptedTypeGroups,
    );
    final picked = grant?.path;
    if (picked == null) {
      return null;
    }
    // Straight to the destination — the desktop law, and the reason Save
    // As stopped staging and moving (a cross-volume rename cannot work). A
    // write that failed leaves nothing of its own there — and takes away
    // nothing that stood there: ↩️a write that failed before it began had
    // the user's own file deleted.
    final stood = File(picked).existsSync();
    if (await write(picked)) {
      return picked;
    }
    if (!stood) {
      _discardQuietly(File(picked));
    }
    return null;
  }
  final grant = await placeStagedFileForUser(
    context,
    suggestedName: suggestedName,
    write: write,
  );
  // A document (PICK-7) is where it landed too — by its URI, having no
  // path.
  return grant?.path ?? grant?.document?.uri;
}

/// Whether [handWrittenFileToUser] writes its file into the app FIRST, for
/// the OS picker to place after — where no save window asks the place
/// before it is made (iOS, Android: [FolderPicker.aSaveWindowAnswersAPath],
/// the law [outputsAskedTheirPlaceFirst] answers the export window's one
/// file by). Read through the picker's own OS, as the save window it opens
/// is.
///
/// A caller that says what its write is doing asks it here, so its words
/// follow the road the door takes: on this road a finished write is READY,
/// not saved — the picker can still be backed out of (유저 2026-08-31:
/// 「로딩창뜨고, 준비가 완료됐습니다 띄우고 … 픽커 완료되고 나서
/// 로딩/저장완료 안내창 띄우는게 직관적」).
///
/// ↩️It was [FolderPicker.grantsAreScoped], which sent macOS down iOS's road
/// — the app wrote first and a picker placed it — while the export window's
/// one file asked macOS's save window first (F-221 ③, 유저 2026-10-06:
/// 「맥도 그럼 윈도랑 통일할수있으면 통일」). The macOS runner showed the two
/// apart (2026-10-15, board mac-one-file-hand-over-still-makes-first).
bool get writtenFileIsStagedFirst => !FolderPicker.aSaveWindowAnswersAPath;

/// THE SCOPED ROAD: writes a file called [suggestedName] into a staging
/// directory of its own via [write], hands it to the OS picker, and
/// answers the grant for wherever it landed — or null when [write] failed,
/// the caller went away, or the user would not have it placed.
///
/// ⛔The staged copy is deleted on the desktop road and MOVED on this one,
/// so neither leaves a second copy behind (유저 08-27: 「사본 남으면 진짜
/// 용서안할게」).
///
/// 🚨**[write] takes a PATH, not bytes.** Some exports are hundreds of
/// megabytes — an hour of dialogue is 691MB of PCM — and a signature that
/// took a `Uint8List` would have re-created, in a brand new place, exactly
/// the whole-file allocation the carry and staging rounds spent themselves
/// removing. It answers false when it could not produce a real file, and
/// then nothing is handed over.
///
/// ⚠️The DESKTOP halves are deliberately NOT here. They ask through the one
/// save window ([pickSaveFileForUser]) and then part ways: Save As keeps
/// the path for the atomic temp+rename save that follows, an export writes
/// at it at once. Two laws, and a flag choosing between them would be the
/// invented kind.
///
/// [keepsSavingThere] answers ONE question — will the caller go on saving
/// into what it placed? Only Save As does, and three things follow from
/// the answer. Android's storage grant is asked of that caller alone
/// ([exportFileForUser]). Where the picker answered with a document that
/// has no filesystem path (PICK-7, Drive on Android), the staged file is
/// poured into it and then either becomes that document's working copy —
/// moved, never copied, and answered as a path — or goes with the staging
/// folder like any other placed file. And what will NOT be saved again is
/// a finished output, with nothing of it anywhere but this staging folder:
/// backing out of its window is asked about before it is let go
/// ([placedOrLetGo]). Save As backs out to a project that is still open,
/// and is asked nothing.
Future<FolderGrant?> placeStagedFileForUser(
  BuildContext context, {
  required String suggestedName,
  required Future<bool> Function(String stagingPath) write,
  bool keepsSavingThere = false,
}) async {
  // Its own directory so the cleanup below cannot reach anything else —
  // in this run's outbox, not the temp: a run that ends while the window
  // is up leaves what it staged where the next launch looks for it
  // ([SessionScratch.takeSavesLeftByRunsThatEnded]).
  // 🗣️a-picker-over-the-app-crashes-the-gles-raster-on-1103-Q1 (유저
  // 2026-11-25): 「앱죽으면 권고대로. 열겟습니까? 예 아니오. 아니오하면
  // 버리게?」 ↩️It was `anicel_stage_` in the temp, and a run killed with
  // the window up left a whole project there that nothing ever looked for
  // — and the window had already made its 0-byte file at the place picked.
  final stagingDirectory = _stagingRoom();
  // 🚨EVERY WAY OUT TAKES THE ONE CLEANUP, A THROW INCLUDED (2026-10-08).
  // It was written out on each road that returned, so a writer or a window
  // that THREW left the whole staged file in the temp for good — the
  // second copy 「사본 남으면 진짜 용서안할게」 forbids.
  try {
    final staged = File('${stagingDirectory.path}/$suggestedName');
    if (!await write(staged.path)) {
      return null;
    }
    if (!context.mounted) {
      return null;
    }
    Future<FolderGrant?> window() => exportFileForUser(
      context,
      sourcePath: staged.path,
      suggestedName: suggestedName,
      keepsSavingThere: keepsSavingThere,
    );
    final grant = keepsSavingThere
        ? await window()
        : await placedOrLetGo(context, window, anythingLeft: staged.existsSync);
    final document = grant?.document;
    return keepsSavingThere && document != null
        ? FolderGrant.granted(
            path: ProviderDocuments.adoptAsWorkingCopy(document, staged.path),
            kind: GrantKind.file,
          )
        : grant;
  } finally {
    // On success the staged file was MOVED out and only the empty directory
    // is left; backed out of or let go it is still in it — and poured into
    // a document it is still in it too, unless it became the working copy.
    // Same cleanup.
    _discardStaging(stagingDirectory);
  }
}

/// [handWrittenFileToUser] for several files at once: ONE folder is asked,
/// and [write] writes them all into the folder it is given — the one picked,
/// or, where that has no path (a Drive folder), a staging room of the app's
/// they are handed over from ([askWhereOutputsGo], [handOverFilesForUser]).
///
/// Nothing is written when the user backs out of the window.
Future<void> handWrittenFilesToUser(
  BuildContext context, {
  required Future<void> Function(String folder) write,
}) async {
  final place = await askWhereOutputsGo(context, loneFileName: null);
  switch (place) {
    case ExportIntoFolder(:final folderPath):
      await write(folderPath);
    case ExportHandOver(:final into):
      final staging = _stagingRoom();
      try {
        await write(staging.path);
        final made = [for (final file in staging.listSync()) file.path];
        if (made.isNotEmpty && context.mounted) {
          await handOverFilesForUser(context, paths: made, into: into);
        }
      } finally {
        _discardStaging(staging);
      }
    case ExportToFile() || null:
      return;
  }
}

/// A folder of its own in this run's outbox, for what is made before it is
/// placed.
Directory _stagingRoom() => Directory(
  '${SessionScratch.outboxFolder()}${Platform.pathSeparator}'
  'stage-${DateTime.now().microsecondsSinceEpoch}',
)..createSync(recursive: true);

/// A leaked file must never fail an export — or a cancel, which is the path
/// that reaches it most often. The DESKTOP road's cleanup: it writes
/// straight to the destination, so what it sweeps is one file it created
/// there, never a directory.
void _discardQuietly(File file) {
  try {
    if (file.existsSync()) {
      file.deleteSync();
    }
  } on Object {
    // The container is the app's to sweep if this ever loses the race.
  }
}

/// Removes the staging directory. A leak here must never fail a save — or a
/// cancel, which is the path that reaches it most often.
void _discardStaging(Directory directory) {
  try {
    directory.deleteSync(recursive: true);
  } on Object {
    // Temp is the OS's to reclaim if this ever loses the race.
  }
}
