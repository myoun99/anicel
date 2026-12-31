import 'package:flutter/material.dart';

import '../../core/path_names.dart' show fileNameOfPath;
import '../../core/progress_share.dart' show runShare;
import '../../models/clip_import_settings.dart';
import '../../models/import/import_warning.dart';
import '../../models/project.dart';
import '../../services/audio/audio_conform_pipeline.dart'
    show ProjectAssetLayout;
import '../../services/persistence/file_type_groups.dart'
    show projectOpenExtensions;
import '../../services/persistence/folder_grant.dart';
import '../../services/persistence/provider_documents.dart';
import '../../services/persistence/recent_projects.dart';
import '../../services/persistence/recent_projects_store.dart';
import '../../services/unread_parts.dart';
import '../dialogs/app_confirm_dialog.dart';
import '../dialogs/behind_the_wait_window.dart' show openBehindTheWaitWindow;
import '../dialogs/cloud_wait.dart';
import '../dialogs/dialog_verb.dart' show showDialogVerb;
import '../editor_session_manager.dart';
import '../import/clip_open_window.dart';
import '../import/import_warnings_notice.dart';
import '../open_projects.dart';
import '../session/project_file_door.dart' show readProjectFile;
import '../session/clip_import_door.dart' show readClipProject;
import '../session/tvpp_import_door.dart' show readTvppProject;
import '../text/app_strings.dart';
import '../text/model_vocabulary.dart' show ImportWarningWords;
import '../text/place_lines.dart' show rowPlaceLineOf;

/// A chosen project, plus the token that reopens it next launch.
///
/// The bookmark travels with the path because the recent-projects list is
/// worthless without it on Apple platforms — a stored path outside the app
/// container is refused after relaunch unless the app can produce the
/// security scope it was granted.
///
/// [placed] says the archive is ALREADY there: the scoped picker moves a
/// file the app wrote rather than handing back an empty destination, so
/// the bytes at [path] are the ones just serialized and writing them a
/// second time is at best waste — see [promptSaveProjectAs].
typedef ProjectPick = ({String path, String? folderBookmark, bool placed});

/// What a picked or handed project file opens as: its path — a provider
/// document's URI, which opens through a working copy (PICK-7) — and the
/// token that reopens it next launch, with nothing placed. Null for a
/// grant that names no file.
///
/// 🚨The bookmark rides through: on Apple a recents entry without it is
/// refused after relaunch, and nothing would say so until then.
ProjectPick? projectPickOf(FolderGrant grant) {
  if (grant.document case final document?) {
    return (path: document.uri, folderBookmark: null, placed: false);
  }
  final path = grant.path;
  if (path == null) {
    return null;
  }
  return (path: path, folderBookmark: grant.bookmark, placed: false);
}

/// How far a read or a bake has come, 0 … 1.
typedef _Progress = void Function(double fraction);

/// What a converting door hands back: the project the file becomes, and
/// the bake that fills the session born for it with the file's pictures.
typedef _Converted = ({
  Project project,
  Future<List<ImportWarning>> Function(
    EditorSessionManager session,
    _Progress onProgress,
  )
  bake,
});

/// One kind of file that converts into a project of its own: how it is
/// read, what the window says when the file is not one, and the key the
/// notice of what could not come over stands under.
final class _Conversion {
  const _Conversion({
    required this.read,
    required this.notOne,
    required this.noticeKey,
  });

  final Future<_Converted?> Function(
    String path,
    CloudWait wait,
    _Progress onRead,
  )
  read;
  final String Function() notOne;
  final String noticeKey;
}

/// The file at [path] by its NAME: a provider document's URI says nothing of
/// what it is (PICK-7).
bool _named(String path, String extension) =>
    ProviderDocuments.nameOf(path).toLowerCase().endsWith('.$extension');

/// How 「열기」 converts the file at [path] — null for one that opens as it is
/// ([projectOpenExtensions] names them for the window and the drop).
/// [clipCels] is where the layers inside a CLIP STUDIO file's cels come in.
_Conversion? _conversionOf(String path, {required ClipCelLayersAs clipCels}) =>
    switch (path) {
      _ when _named(path, 'tvpp') => _tvpp,
      _ when _named(path, 'clip') => _clipWith(clipCels),
      _ => null,
    };

final _tvpp = _Conversion(
  read: (path, wait, onRead) async {
    final read = await readTvppProject(
      tvppPath: path,
      onWaiting: wait.report,
      isCancelled: wait.isCancelled,
      onRead: onRead,
    );
    if (read == null) {
      return null;
    }
    return (
      project: read.project,
      bake: (EditorSessionManager session, _Progress onProgress) =>
          session.tvppDoor.bake(
            read,
            onProgress: onProgress,
            isCancelled: wait.isCancelled,
          ),
    );
  },
  notOne: () => AppText.strings.imNotTvpp,
  noticeKey: 'tvpp-import-warnings-notice',
);

_Conversion _clipWith(ClipCelLayersAs celLayers) => _Conversion(
  read: (path, wait, onRead) async {
    final read = await readClipProject(
      (path: path, celLayers: celLayers),
      onWaiting: wait.report,
      isCancelled: wait.isCancelled,
      onRead: onRead,
    );
    if (read == null) {
      return null;
    }
    return (
      project: read.project,
      bake: (EditorSessionManager session, _Progress onProgress) =>
          session.clipDoor.bake(
            read,
            onProgress: onProgress,
            isCancelled: wait.isCancelled,
          ),
    );
  },
  notOne: () => AppText.strings.imNotClip,
  noticeKey: 'clip-import-warnings-notice',
);

/// A project file read into the session born for it: whether it was read
/// out of a staged copy, and whether a newer Anicel wrote it.
typedef _ProjectRead = ({
  EditorSessionManager session,
  bool staged,
  bool newer,
});

/// THE OPEN DOOR — the one way a picked project file becomes a tab, with
/// every guard on the way. Every entrance comes through it: the Project
/// menu's Open, a Recent row, and a project file dropped on the window
/// (F-247). It was the top strip's own until the drop needed it.
final class ProjectOpenDoor {
  ProjectOpenDoor(this.projects);

  final OpenProjects projects;

  /// Opens [picks] one after another, each in a tab of its own, as [open]
  /// opens one. None is read before the person has said how the CLIP STUDIO
  /// files among them come in, and none opens where they back out of that.
  Future<void> openAll(BuildContext context, List<ProjectPick> picks) async {
    if (await _askedOfClips(context, picks) case final clipCels?) {
      for (final pick in picks) {
        if (context.mounted) {
          await _open(context, pick, clipCels);
        }
      }
    }
  }

  /// Where the layers inside the cels of the CLIP STUDIO files among [picks]
  /// come in, asked once for them all ([ClipOpenWindow]) and kept as what the
  /// next is offered — unasked where there is none, and null where the
  /// person backed out.
  Future<ClipCelLayersAs?> _askedOfClips(
    BuildContext context,
    List<ProjectPick> picks,
  ) async {
    final last = ClipImportSettings.settings.value.celLayers;
    if (!picks.any((pick) => _named(pick.path, 'clip'))) {
      return last;
    }
    final said = await showDialogVerb<ClipCelLayersAs>(
      context,
      (_) => ClipOpenWindow(last: last),
    );
    if (said != null) {
      projects.active.appSettings.setClipImportSettings(
        ClipImportSettings(celLayers: said),
      );
    }
    return said;
  }

  /// Opens [pick] in a tab of its own, from a staged copy if the file will
  /// not read in place, and records it in Recents afterwards.
  ///
  /// Shared with the Recent-projects rows on purpose: opening from Recent is
  /// the ONE-TAP common case PICK-4 exists to make, and every guard this
  /// door has has to be on that path too.
  ///
  /// 🪦It offered autosave RECOVERY first until 2026-09-08, and that is the
  /// whole of what it lost.
  ///
  /// 🪦And the UNSAVED-WORK GATE stood here while opening REPLACED the
  /// project on screen — 「opening ANOTHER project closes this one as surely
  /// as the window's X」. 유저 2026-09-26 (I-7): 「프로젝트 열기로 열면 지금
  /// 프로젝트가 교체되는데 새로 여는걸로」. Opening closes nothing now, so
  /// there is nothing to ask; the question went to the tab's ✕.
  Future<void> open(BuildContext context, ProjectPick pick) =>
      openAll(context, [pick]);

  Future<void> _open(
    BuildContext context,
    ProjectPick pick,
    ClipCelLayersAs clipCels,
  ) async {
    final path = pick.path;
    if (_conversionOf(path, clipCels: clipCels) case final conversion?) {
      await _openConverted(context, path, conversion);
      return;
    }
    // A file already open is SHOWN, not opened again: two sessions on one
    // file would be two writers on one archive. A document's session is
    // bound to its working copy.
    if (projects.boundTo(ProviderDocuments.workingCopyOf(path) ?? path)
        case final open?) {
      await projects.activate(open);
      return;
    }
    final opened = await _readInATab(context, path);
    if (opened == null || !context.mounted) {
      return;
    }
    await _afterOpened(
      context,
      pick,
      session: opened.session,
      staged: opened.staged,
    );
  }

  /// Opens [path], a save a run that ended left behind
  /// (`SessionScratch.takeSavesLeftByRunsThatEnded`), in a tab of its own
  /// as a project with no place ([ProjectFile.placeToSave]).
  ///
  /// 🗣️a-picker-over-the-app-crashes-the-gles-raster-on-1103-Q2 (유저
  /// 2026-11-26): 「저장 안 된 새 프로젝트처럼 연다」 — named as it was
  /// being saved, with no place: Save asks where as Save As does, a close
  /// asks to save. The read [open] reads; ⛔not in Recents — the file is
  /// the app's, in a room the next launch sweeps, not one the user placed.
  Future<void> openWithoutAPlace(BuildContext context, String path) async {
    final opened = await _readInATab(context, path, placeless: true);
    if (opened == null || !context.mounted) {
      return;
    }
    await _sayPluginsNotOnDevice(context, opened.session);
  }

  /// [path] read behind the wait window and adopted in a tab of its own —
  /// or null, with the tabs as they were, where the read failed (said) or
  /// was cancelled.
  Future<_ProjectRead?> _readInATab(
    BuildContext context,
    String path, {
    bool placeless = false,
  }) async {
    final ({_ProjectRead value})? opened;
    try {
      opened = await openBehindTheWaitWindow<_ProjectRead>(
        context,
        (wait, report) =>
            _readProject(path, wait, report, placeless: placeless),
      );
    } on Object catch (error) {
      // The archive's own complaint — a file that would not parse.
      if (context.mounted) {
        showFileError(context, error);
      }
      return null;
    }
    if (opened == null) {
      return null;
    }
    final session = opened.value.session;
    if (!context.mounted) {
      projects.discard(session);
      return null;
    }
    projects.adopt(session);
    // Said once it stands in its tab, in one notice: what this build passed
    // over is not shown, and Save asks where (ProjectFileDoor.settle) — and
    // the elements of kinds it has no word for stand as warnings, by name
    // (🗣️-Q3 12-10, card files-open-across-versions-from-the-public-release:
    // 「열 때 알림 한 번」).
    final unread = unreadPartsOf(session.repository.requireProject());
    if (opened.value.newer || unread.isNotEmpty) {
      await showAppNotice(
        context,
        windowKey: ValueKey<String>(
          opened.value.newer
              ? 'opened-newer-format-notice'
              : 'opened-unread-parts-notice',
        ),
        title: AppText.strings.commonNotice,
        message: [
          if (opened.value.newer) AppText.strings.openedNewerFormat,
          if (unread.isNotEmpty) AppText.strings.unreadParts(unread),
        ].join('\n\n'),
      );
    }
    if (context.mounted) {
      await _askOfTheEmptiedRows(context, session);
    }
    return opened.value;
  }

  /// Whether the pictures the file still holds of a row deleted from under
  /// the ones linked with it go back on those ([EmptiedRows]) — asked, never
  /// done unsaid, and asked until it is answered: walking away would let the
  /// next save take them out of the file.
  Future<void> _askOfTheEmptiedRows(
    BuildContext context,
    EditorSessionManager session,
  ) async {
    final emptied = session.projectDoor.emptiedRows;
    if (emptied.rows.isEmpty) {
      return;
    }
    final strings = AppText.strings;
    final project = session.repository.requireProject();
    final putBack = await askUntilAnswered(
      context,
      ConfirmQuestion(
        keys: confirmDialogKeys('emptied-rows'),
        title: strings.emptiedRowsTitle,
        message: '${strings.emptiedRowsBody}\n\n${strings.emptiedRowsLost}',
        details: [
          NoticeDetails(
            [
              for (final (:track, :cut, :row, :pictures) in emptied.rows)
                strings.emptiedRow(
                  rowPlaceLineOf(project, (track: track, cut: cut, layer: row)),
                  pictures.length,
                ),
            ],
            heading: strings.emptiedRowsHeading,
            open: true,
          ),
        ],
      ),
      accept: ConfirmChoice(strings.emptiedRowsPutBack),
      decline: ConfirmChoice(strings.emptiedRowsOpenAsIs),
    );
    return switch (putBack) {
      true => emptied.putBack(),
      false => emptied.letGo(),
      null => null,
    };
  }

  /// The read itself, from wherever the bytes are, and the session born for
  /// what it read — not in a tab yet, so a read that fails or a wait that is
  /// cancelled leaves the tabs exactly as they were, with no session made.
  ///
  /// The same materializer every open uses: a File Provider pick can be a
  /// placeholder a plain read refuses, and the archive reader needs random
  /// access — so an unreadable pick opens from a staged local copy, and the
  /// session is bound back to the real file so saves land there.
  Future<_ProjectRead> _readProject(
    String path,
    CloudWait wait,
    void Function(double) report, {
    required bool placeless,
  }) async {
    final passes = ReadPasses(report);
    final source = await FolderPicker.materializeOpenedFile(
      path,
      within: null,
      onWaiting: wait.report,
      isCancelled: wait.isCancelled,
      onCopied: passes.copied,
    );
    // The materializer is done with the file. A drive that says nothing of
    // a file the cloud still holds (F-608 ①) brings it down inside the read
    // that follows — so the bar is that read's bytes (F-608-Q2), after a
    // provider document's copy where there was one.
    wait.ended();
    final read = await readProjectFile(
      source.path,
      // Only when they differ: binding is what says「saves go back THERE」,
      // and a session reading its own file has nowhere else.
      bindTo: source.staged ? path : null,
      isCancelled: wait.isCancelled,
      onRead: passes.read,
    );
    final session = projects.prepare(read.project);
    try {
      session.projectDoor.settle(read, placeless: placeless);
    } on Object {
      projects.discard(session);
      rethrow;
    }
    return (
      session: session,
      staged: source.staged,
      newer: read.savedByANewerAnicel,
    );
  }

  /// The four things that follow a SUCCESSFUL open: Recents, the word
  /// about a staged copy, the word about the plugins this device has not,
  /// the word about a legacy assets folder.
  Future<void> _afterOpened(
    BuildContext context,
    ProjectPick pick, {
    required EditorSessionManager session,
    required bool staged,
  }) async {
    final path = pick.path;
    // Recorded AFTER the open succeeds, not at pick time: a file that
    // fails to parse has no business sitting at the top of the menu.
    // `path` rather than the staged copy — reading out of a copy still
    // means the user opened the project, not the copy.
    recordRecentProject(
      RecentProject(path: path, folderBookmark: pick.folderBookmark),
    );
    if (staged) {
      // Said out loud on purpose (유저 2026-08-27): the wait is meant to
      // make this road unreachable, so a build that still takes it must be
      // visible rather than quietly slower. A copy also means every cel
      // ref points into a temp file for the session — the one case where
      // the user deserves to know before they draw.
      await showAppNotice(
        context,
        windowKey: const ValueKey<String>('opened-from-staged-copy'),
        title: AppText.strings.commonNotice,
        message:
            '제자리에서 읽지 못해 임시 사본으로 열었습니다 — '
            '이 문구가 보이면 알려주세요.',
      );
      if (!context.mounted) {
        return;
      }
    }
    await _sayPluginsNotOnDevice(context, session);
    if (!context.mounted) {
      return;
    }
    // A project from a build that kept its media in a sibling folder.
    // Said AFTER the open, because a file that failed to parse has no
    // media to absorb and the folder is still the only copy. A provider
    // document (PICK-7) has no folder around it to hold one.
    if (ProviderDocuments.isDocumentUri(path)) {
      return;
    }
    final layout = ProjectAssetLayout(path);
    if (layout.hasLegacyAssetsDirectory) {
      final name = fileNameOfPath(layout.assetsDirectory);
      await showAppNotice(
        context,
        windowKey: const ValueKey<String>('legacy-assets-folder-notice'),
        title: AppText.strings.commonNotice,
        message: AppText.strings.projectLegacyAssetsFolder.replaceAll(
          '{name}',
          name,
        ),
      );
    }
  }

  /// 🗣️I-132-Q28 a: 「열 때 경고 한 줄(「없는 플러그인: 이름」)」 — the
  /// plugins the opened project's effects are of that this device has not,
  /// by name, once. Their lanes stay as they were, greyed, and draw nothing
  /// until one is installed.
  Future<void> _sayPluginsNotOnDevice(
    BuildContext context,
    EditorSessionManager session,
  ) async {
    final missing = await session.fxPlugins.missingFrom(
      session.repository.requireProject(),
    );
    if (missing.isEmpty || !context.mounted) {
      return;
    }
    await showAppNotice(
      context,
      windowKey: const ValueKey<String>('fx-plugins-not-on-device-notice'),
      title: AppText.strings.commonNotice,
      message: AppText.strings.fxPluginsNotOnDevice([
        for (final plugin in missing) plugin.name,
      ]),
    );
  }

  /// A file that converts into a project of its own opens AS A PROJECT, in
  /// a tab of its own like any open (I-7) — the user's rule for a .tvpp,
  /// which holds several cuts, and a .clip's every timeline is a cut too.
  /// No recents entry — the result is a NEW unsaved project until its first
  /// save.
  Future<void> _openConverted(
    BuildContext context,
    String path,
    _Conversion conversion,
  ) async {
    // Decoding and baking a whole project is a save-sized wait; a frozen
    // screen before the cuts appear reads as a hang (hands-on, 288's 96
    // frames × 19 layers).
    final opened =
        await openBehindTheWaitWindow<
          ({EditorSessionManager session, List<ImportWarning> warnings})?
        >(context, (wait, report) => _convert(path, conversion, wait, report));
    if (opened == null) {
      return;
    }
    final converted = opened.value;
    if (converted == null) {
      if (context.mounted) {
        showFileError(context, conversion.notOne());
      }
      return;
    }
    if (!context.mounted) {
      projects.discard(converted.session);
      return;
    }
    projects.adopt(converted.session);
    if (converted.warnings.isNotEmpty) {
      await showImportWarnings(
        context,
        windowKey: ValueKey<String>(conversion.noticeKey),
        warnings: [
          for (final warning in converted.warnings)
            warning.partsFor(AppText.language),
        ],
      );
    }
  }

  /// The file read as [conversion] reads it, and the session born for the
  /// project it became with every picture baked into it — not in a tab
  /// yet, the .anicel open's reason. Null when the file is not one.
  ///
  /// Its bar is two even stretches ([runShare]): the file read — by its
  /// bytes, so it moves while the file comes down (F-608-Q2) — and then
  /// its pictures baked.
  Future<({EditorSessionManager session, List<ImportWarning> warnings})?>
  _convert(
    String path,
    _Conversion conversion,
    CloudWait wait,
    void Function(double) report,
  ) async {
    final read = await conversion.read(
      path,
      wait,
      (fraction) => report(runShare(fraction, from: 0, to: 0.5)),
    );
    if (read == null) {
      return null;
    }
    final session = projects.prepare(read.project);
    try {
      final warnings = await read.bake(session, (fraction) {
        // Baking has started, so the waiting line has nothing left to say.
        wait.ended();
        report(runShare(fraction, from: 0.5, to: 1));
      });
      return (session: session, warnings: warnings);
    } on Object {
      projects.discard(session);
      rethrow;
    }
  }
}
