import 'dart:async' show FutureOr;
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../core/path_names.dart' show fileNameOfPath;
import '../../services/persistence/app_documents.dart'
    show ensuredAppDocumentsDirectorySync;
import '../../services/persistence/asked_of_the_disk.dart' show filesListedIn;
import '../../services/persistence/file_type_groups.dart';
import '../../services/persistence/folder_grant.dart';
import '../../services/persistence/provider_documents.dart';
import '../brush/picked_file.dart' show PickedFile;
import '../dialogs/app_confirm_dialog.dart' show showAppNotice;
import '../dialogs/behind_the_wait_window.dart'
    show askedBehindTheWaitWindow, bringBehindTheWaitWindow;
import '../dialogs/folder_pick_flow.dart';
import '../dialogs/open_file_flow.dart' show noticeUnsupportedFiles;
import '../import/own_row_texts.dart';
import '../text/app_strings.dart';
import 'project_open_door.dart' show ProjectPick, projectPickOf;

/// What a door holds, sorted by where each goes ([openedAs]).
typedef SortedOpen = ({
  List<ProjectPick> projects,
  List<FolderGrant> media,
  List<FolderGrant> brushes,
  List<FolderGrant> fonts,
  List<FolderGrant> shortcuts,
  List<FolderGrant> presets,
  List<FolderGrant> settings,
  List<FolderGrant> sheets,
  List<FolderGrant> fxPlugins,
  List<String> refused,
  List<OpenedFolder> folders,
  List<String> unlisted,
});

/// [handed] sorted by the one judgement: a project opens in a tab, a
/// picture · movie · sound · PDF, a digital timesheet and a settings file
/// come in through the import window, a brush goes to the brush library, a
/// font to this device's fonts, a program's shortcut files into a preset, a
/// preset file to where what it holds is kept, an fx plugin into this
/// device's plugins — and what nothing opens is named.
///
/// A FOLDER is the files directly inside it, each sorted as it would be
/// were they picked together ([filesDirectlyIn]) — one on a disk, or one
/// with no path read through its documents: a Google Drive folder
/// Android's folder window gives (handing-many-outputs-to-a-drive-folder-
/// is-refused-on-android). `folders` holds each with the files that came of
/// it, and the name of one that cannot be listed is in `unlisted`.
///
/// 🗣️H93 (유저 2026-11-26): 「폴더열기로 할 시 지금 컷 규칙 뭔가 지정해서
/// 열텐데, 그거말고 그냥 여러파일선택 임포트를 폴더전체로 확장시킨느낌으로
/// 작동해서 규칙 따로 안두고 파일열기 로직 그대로 사용하도록. 진짜 단순하게
/// 폴더 모든내용 선택해서 임포트한단게 끝」 · Q1: 「그 폴더 바로 안의
/// 파일만」. ↩️A folder came in as a cut FOLDER: parsed by the delivery
/// rules into the layers of one cut, through a door of its own.
Future<SortedOpen> sortOpened(List<FolderGrant> handed) async {
  final projects = <ProjectPick>[];
  final refused = <String>[];
  // A grant goes with the others of what it opens as — a project's pick
  // with the projects, every other kind as the grant it came as.
  final grants = {for (final kind in OpenedAs.values) kind: <FolderGrant>[]};
  final (:picked, :folders, :unlisted) = await _openFolders(handed);
  for (final grant in picked) {
    final named = grant.document?.uri ?? grant.path;
    if (named == null) {
      continue;
    }
    switch (openedAs(named)) {
      case OpenedAs.project:
        projects.add(projectPickOf(grant)!);
      case final kind?:
        grants[kind]!.add(grant);
      case null:
        // Named as every pick's refusal names it: a file by its path, a
        // document by its own name (its URI says nothing).
        refused.add(grant.path ?? ProviderDocuments.nameOf(named));
    }
  }
  List<FolderGrant> openedAsA(OpenedAs kind) => grants[kind]!;
  return (
    projects: projects,
    media: openedAsA(OpenedAs.media),
    brushes: openedAsA(OpenedAs.brush),
    fonts: openedAsA(OpenedAs.font),
    shortcuts: openedAsA(OpenedAs.shortcuts),
    presets: openedAsA(OpenedAs.preset),
    settings: openedAsA(OpenedAs.settings),
    sheets: openedAsA(OpenedAs.timesheet),
    fxPlugins: openedAsA(OpenedAs.fxPlugin),
    refused: refused,
    folders: folders,
    unlisted: unlisted,
  );
}

/// [handed] with each folder in it opened: its files in its place
/// ([_filesIn]) and it among the [folders], or its name among the
/// [unlisted], where it cannot be listed.
Future<
  ({
    List<FolderGrant> picked,
    List<OpenedFolder> folders,
    List<String> unlisted,
  })
>
_openFolders(List<FolderGrant> handed) async {
  final picked = <FolderGrant>[];
  final folders = <OpenedFolder>[];
  final unlisted = <String>[];
  for (final grant in handed) {
    if (grant.kind != GrantKind.folder) {
      picked.add(grant);
      continue;
    }
    final name = grant.document?.name ?? fileNameOfPath(grant.path ?? '');
    final files = await _filesIn(grant);
    if (files == null) {
      unlisted.add(name);
      continue;
    }
    folders.add((name: name, grant: grant, files: files));
    picked.addAll(files);
  }
  return (picked: picked, folders: folders, unlisted: unlisted);
}

/// The files directly inside the folder [folder] grants, by the one law
/// whichever it is: on a disk ([filesDirectlyIn]), or a provider's with no
/// path, read through its documents ([ProviderDocuments.filesIn]) and each
/// taken as the document it is (PICK-7) — by name, both. Null where it
/// cannot be listed.
Future<List<FolderGrant>?> _filesIn(FolderGrant folder) async {
  switch (folder) {
    case FolderGrant(:final path?):
      return filesDirectlyIn(path);
    case FolderGrant(:final document?):
      final files = await ProviderDocuments.filesIn(document);
      files?.sort((a, b) => _byName(a.name, b.name));
      return files == null
          ? null
          : [for (final file in files) FolderGrant.providerDocument(file)];
    default:
      return const [];
  }
}

/// The files directly inside [folder] — a folder inside it brings nothing
/// (H93-Q1) — as a drop hands each ([handedFile]), by name; null where it
/// cannot be listed.
Future<List<FolderGrant>?> filesDirectlyIn(String folder) async {
  final files = await filesListedIn(folder);
  files?.sort(_byName);
  return files == null ? null : [for (final file in files) handedFile(file)];
}

/// The order a folder's files come in: by name, blind to case, and by the
/// exact name where that ties.
int _byName(String a, String b) {
  final byName = a.toLowerCase().compareTo(b.toLowerCase());
  return byName != 0 ? byName : a.compareTo(b);
}

/// What of [sorted] comes in through the import window: the media, the
/// digital timesheets beside them or alone — a row for each sheet (🗣️유저
/// 2026-12-19: 「임포트시 같이있으면 반영 옵션항목 두고 기본값 반영」) — and a
/// settings file too, its settings rows of it (🗣️I-142-Q6: 「임포트 창에
/// 설정 파일의 행으로」 — 「최대한 통일하고싶은게 이유」) — with the grant of
/// each folder on a disk they came from, for the token the run reads them
/// under; nothing where none of it does.
List<FolderGrant> intoTheImportWindow(SortedOpen sorted) => [
  ...sorted.media,
  ...sorted.sheets,
  ...sorted.settings,
  if ([sorted.media, sorted.sheets, sorted.settings]
      .any((files) => files.isNotEmpty))
    for (final folder in sorted.folders)
      if (folder.grant.path != null) folder.grant,
];

/// The folders of [sorted] as the import window takes them, each a bundle of
/// its own (🗣️I-233, 유저 2026-12-21: 「폴더열기는 폴더 하나를 폴더타입
/// 컷으로서 만들어서 들이도록」): by the files of theirs that go there — a
/// settings file is the device's, not a cut's, and stands in none.
List<OpenedFolder> foldersIntoTheImportWindow(SortedOpen sorted) {
  final going = Set<FolderGrant>.identity()
    ..addAll(sorted.media)
    ..addAll(sorted.sheets);
  return [
    for (final (:name, :grant, :files) in sorted.folders)
      if (files.any(going.contains))
        (name: name, grant: grant, files: files.where(going.contains).toList()),
  ];
}

/// 「파일 열기」's pick: every kind some door takes, several at once — a
/// file nothing takes is named by the pick itself, and a document with no
/// filesystem path is taken as one (PICK-7).
///
/// A DESKTOP starting folder, and the SYNC twin on purpose: async `dart:io`
/// never completes under the widget-test clock, and this is the first line
/// of the open flow. Withheld wherever grants are scoped — on macOS the
/// sandbox makes `$HOME` the container, so this would point at
/// `~/Library/Containers/…/Documents/Anicel` and the panel would open
/// inside the sandbox on every Open. With no hint the Apple pickers restore
/// wherever the user last was, which is what Files trains them to expect.
/// (The project Open's hint; the import window's own pick had none.)
Future<List<FolderGrant>> pickFilesToOpen(BuildContext context) =>
    pickFileGrantsForUser(
      context,
      supportedExtensions: openableExtensions,
      allowMultiple: true,
      acceptsDocuments: true,
      initialDirectory: FolderPicker.grantsAreScoped
          ? null
          : ensuredAppDocumentsDirectorySync(),
    );

/// THE ONE DOOR. F-282 (유저 2026-10-09): 「열기랑 임포트랑 되도록 하나로
/// 합치고싶고, 드래그앤드롭으로 파일 여는거라던가 풀에 등록할떄? 등 관련
/// 임포트 전부 점검하는게 목표」 · 「최대한 통일하고싶음」. Every way a file
/// comes in hands what it holds here — the menu's 「파일 열기」 and
/// 「폴더 열기」, a drop on the window, the media panel's ＋, the viewer's
/// 「미디어에 등록」 — and one judgement ([sortOpened]) says where each goes.
///
/// ↩️Each door judged on its own until then: the menu's Open took projects
/// alone, its 「가져오기/배치…」 opened the window on nothing, a drop let
/// any file into the window — and the window registered what it could not
/// name as a picture.
///
/// One order, whatever came: what nothing opens is said first, then what
/// the libraries took, then the import window — and the projects once it
/// has closed (F-247, 유저 2026-09-30: its files go into the project the
/// drop landed on, which an open would take off the screen).
final class OpenedFilesDoor {
  const OpenedFilesDoor({
    required this.openProjects,
    required this.importWindow,
    required this.bringBrushes,
    required this.bringFont,
    required this.bringShortcuts,
    required this.bringPresets,
    required this.bringFxPlugins,
  });

  /// Opens each pick in a tab of its own — the shell's Open door, which
  /// holds the tabs a project opens into.
  final Future<void> Function(List<ProjectPick> picks) openProjects;

  /// The import window over [picked], answering once it has closed — the
  /// files of each of [folders] among them, and what those that come in as
  /// rows of their own hold in [ownRowTexts].
  /// [toPool]: it was a pool's door that was knocked on — the media panel's
  /// ＋ or the viewer's 「미디어에 등록」 — so the window registers.
  final Future<void> Function(
    List<FolderGrant> picked, {
    required List<OpenedFolder> folders,
    required OwnRowTexts ownRowTexts,
    required bool toPool,
  })
  importWindow;

  /// Brings the brush file [name], holding [bytes], into the library — what
  /// to say of it.
  final Future<String?> Function(String name, Uint8List bytes) bringBrushes;

  /// Brings the font file holding [bytes] into this device's fonts — what to
  /// say of it.
  final Future<String?> Function(Uint8List bytes) bringFont;

  /// Makes the shortcut files [files] into presets (I-107) — what to say of
  /// them. All at once: one program's files that come in together make one
  /// preset.
  final Future<List<String>> Function(List<PickedFile> files) bringShortcuts;

  /// Adds the presets of the file [name], holding [bytes], each to its own
  /// (`bringPresetFile`) — what to say of it.
  final Future<String?> Function(String name, Uint8List bytes) bringPresets;

  /// Installs the fx plugin file [name], holding [bytes], once the person
  /// has said yes to what it says of itself (I-132) — what to say of it.
  final Future<String?> Function(String name, Uint8List bytes)
  bringFxPlugins;

  /// Takes [handed] in, each where the judgement sends it.
  Future<void> open(
    BuildContext context,
    FutureOr<List<FolderGrant>> handed, {
    bool toPool = false,
  }) async {
    final sorted = await _sorted(context, handed);
    if (sorted == null || !context.mounted) {
      return;
    }
    if (sorted.refused.isNotEmpty) {
      await noticeUnsupportedFiles(context, sorted.refused, openableExtensions);
      if (!context.mounted) {
        return;
      }
    }
    final said = [
      for (final name in sorted.unlisted) AppText.strings.imUnreadable(name),
      // One that holds only folders opens as nothing (H93-Q1), and says so.
      for (final folder in sorted.folders)
        if (folder.files.isEmpty) AppText.strings.imFolderHasNoFile(folder.name),
      if (_intoTheLibraries(sorted))
        ...await bringBehindTheWaitWindow(context, () => _bringAll(sorted)),
    ];
    if (!context.mounted) {
      return;
    }
    if (said.isNotEmpty) {
      await showAppNotice(
        context,
        title: AppText.strings.commonNotice,
        message: said.join('\n'),
        windowKey: const ValueKey<String>('opened-into-libraries-notice'),
      );
      if (!context.mounted) {
        return;
      }
    }
    final intoTheWindow = intoTheImportWindow(sorted);
    if (intoTheWindow.isNotEmpty) {
      final ownRowTexts = await _ownRowTextsOf(context, sorted);
      if (!context.mounted) {
        return;
      }
      await importWindow(
        intoTheWindow,
        folders: foldersIntoTheImportWindow(sorted),
        ownRowTexts: ownRowTexts,
        toPool: toPool,
      );
      if (!context.mounted) {
        return;
      }
    }
    if (sorted.projects.isNotEmpty) {
      await openProjects(sorted.projects);
    }
  }

  /// What [sorted]'s sheets and settings hold, read before the import window
  /// opens on their rows — behind the one wait window, as what a library
  /// takes is ([_bringAll]). A document is not among them: the window has it
  /// copied first.
  static Future<OwnRowTexts> _ownRowTextsOf(
    BuildContext context,
    SortedOpen sorted,
  ) async {
    final paths = [
      for (final grant in [...sorted.sheets, ...sorted.settings]) ?grant.path,
    ];
    return paths.isEmpty
        ? const {}
        : await bringBehindTheWaitWindow(context, () => ownRowTextsOf(paths));
  }

  /// [handed] sorted ([sortOpened]) — behind the open's wait window where a
  /// disk is asked for it: whether a path is a folder ([handedPaths]), what
  /// a folder holds. Null where the person stopped waiting.
  static Future<SortedOpen?> _sorted(
    BuildContext context,
    FutureOr<List<FolderGrant>> handed,
  ) async {
    if (handed is List<FolderGrant> &&
        handed.every((grant) => grant.kind == GrantKind.file)) {
      return sortOpened(handed);
    }
    Future<SortedOpen> asked() async => sortOpened(await handed);
    return (await askedBehindTheWaitWindow(context, asked()))?.value;
  }

  /// Whether any of [sorted] goes into a library — a brush, a font, a
  /// preset, an fx plugin, a program's shortcuts.
  static bool _intoTheLibraries(SortedOpen sorted) => [
    sorted.brushes,
    sorted.fonts,
    sorted.presets,
    sorted.fxPlugins,
    sorted.shortcuts,
  ].any((files) => files.isNotEmpty);

  /// [sorted]'s files read and brought into their libraries, behind the one
  /// wait window (H82 🗣️유저 2026-11-24: 「뭐든 임포트면 통일해서 뜨게」) —
  /// what each said.
  Future<List<String>> _bringAll(SortedOpen sorted) async {
    final shortcuts = [
      for (final grant in sorted.shortcuts) await readGrantedFile(grant),
    ];
    return [
      for (final grant in sorted.brushes)
        await bringGranted(grant, bringBrushes),
      for (final grant in sorted.fonts)
        await bringGranted(grant, (_, bytes) => bringFont(bytes)),
      for (final grant in sorted.presets)
        await bringGranted(grant, bringPresets),
      for (final grant in sorted.fxPlugins)
        await bringGranted(grant, bringFxPlugins),
      for (final (:name, :bytes) in shortcuts)
        if (bytes == null) AppText.strings.imUnreadable(name),
      if (shortcuts.any((file) => file.bytes != null))
        ...await bringShortcuts([
          for (final (:name, :bytes) in shortcuts)
            if (bytes != null) (name: name, bytes: bytes),
        ]),
    ].nonNulls.toList();
  }

  /// [grant]'s bytes handed to [bring] under the file's own name — what it
  /// said, or why the file could not be read.
  ///
  /// ONE step for a file a library takes, whichever door it came by: this
  /// door's, and a library window's own 「불러오기…」 (the company papers',
  /// the fx presets') — two doors on screen, one way in (🗣️유저 2026-11-24:
  /// 「동일한 코드로 부르도록」).
  static Future<String?> bringGranted(
    FolderGrant grant,
    Future<String?> Function(String name, Uint8List bytes) bring,
  ) async {
    final (:name, :bytes) = await readGrantedFile(grant);
    return bytes == null
        ? AppText.strings.imUnreadable(name)
        : bring(name, bytes);
  }

  /// [grant]'s bytes under the file's own name — none where it could not be
  /// read.
  static Future<({String name, Uint8List? bytes})> readGrantedFile(
    FolderGrant grant,
  ) async {
    final named = grant.document?.uri ?? grant.path!;
    final name = ProviderDocuments.nameOf(named);
    try {
      return (name: name, bytes: await _bytesOf(grant));
    } on Object {
      return (name: name, bytes: null);
    }
  }

  /// What [grant] holds: the file at its path, or — a document with no
  /// filesystem path (PICK-7) — its working copy, let go of once read.
  static Future<Uint8List> _bytesOf(FolderGrant grant) async {
    final path = grant.path;
    if (path != null) {
      return File(path).readAsBytes();
    }
    final read = await FolderPicker.readOpenedFile(grant.document!.uri);
    ProviderDocuments.letGo(read.path);
    await FolderPicker.letGoOfStagedCopy(
      (path: read.path, staged: read.staged),
    );
    return read.bytes;
  }
}
