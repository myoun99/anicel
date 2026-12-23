import 'package:flutter/widgets.dart';

import '../native/engine_refusals.dart';
import '../native/lost_screen.dart';
import '../services/persistence/anicel_project_archive.dart'
    show anicelProjectSuffix;
import '../services/persistence/session_scratch.dart';
import 'dialogs/app_confirm_dialog.dart'
    show NoticeDetails, askedWithWindows;
import 'editor_session_manager.dart';
import 'export/export_plan.dart' show sanitizeExportFileComponent;
import 'menu/editor_top_strip.dart'
    show
        promptSaveProjectAs,
        saveProjectShowingProgress,
        savedPastUnreadPictures;
import 'session/project_file_door.dart' show SaveAsked;
import 'text/app_strings.dart';

/// 🗣️a-lost-gpu-leaves-the-window-unpainted-Q1 (유저 2026-11-16): 「윈도 창으로
/// 알리고 저장하고 다시 시작할지 묻는다」 — 「화면을 그리는 그래픽 장치가
/// 멈췄습니다」 + [저장하고 다시 시작] [닫기]; 「파일이 있는 프로젝트는 그 파일에
/// 저장하고, 한 번도 저장 안 한 프로젝트는 윈도 저장 창으로 자리를 묻은 뒤, 앱을
/// 다시 켜서 같은 프로젝트들을 다시 연다」.
///
/// Asked once the screen's device went ([LostScreen]), with a window Windows
/// draws. [저장하고 다시 시작] saves every project of [sessions] that would
/// lose work — THE save a person's Save is, through its own doors, which ask
/// with Windows' windows once the screen went: into its file, or, never
/// saved, where the save window says — and starts Anicel again for every
/// project that has a file.
///
/// 🗣️Q9 (유저 2026-12-01, card the-screen-stands-again-but-the-apps-own-
/// pictures-do-not): 「프로젝트 파일은 두고 따로 남긴 뒤 알린다」 — a project
/// whose save would lose strokes with the device is not saved: it is KEPT
/// ASIDE in this run's outbox, Windows says so, and the run started again
/// asks whether to open it, as a project not saved
/// (`HomePage._askAboutLeftSaves`). One that loses none is saved as before.
///
/// ⚠️A project that did not save is said, and Anicel is not started again:
/// a save its file refuses lands in this run's failed copy, which a restart
/// would throw away (`ProjectFileDoor._saveSomewhere`). The question is
/// asked again, as it is after a save window closed without a place.
///
/// 🗣️Q5 (유저 2026-11-18): 「버튼하나 더 만들어서 저장하지 않고 종료 추가」 —
/// [저장하지 않고 종료] ends Anicel at once, nothing saved and nothing asked
/// again ([LostScreen.end]); [닫기] — and the window closed — take the
/// question down, and the app window's X asks it again (`HomePage`).
Future<void> keepTheWorkOfALostScreen(
  BuildContext context,
  List<EditorSessionManager> Function() sessions,
) async {
  final strings = AppText.strings;
  while (context.mounted) {
    final pressed = await LostScreen.askWithWindows(
      strings.screenWentTitle,
      strings.screenWentMessage,
      [
        strings.screenWentSaveAndRestart,
        strings.screenWentQuitWithoutSaving,
        strings.commonClose,
      ],
    );
    if (pressed == 1) {
      return LostScreen.end();
    }
    if (pressed != 0 ||
        !context.mounted ||
        await _savedAndStartedAgain(context, sessions())) {
      return;
    }
  }
}

/// Where a project's work went at [저장하고 다시 시작].
enum _Kept {
  /// Into its file — or nothing to lose.
  inItsFile,

  /// Aside, its file left as it was: its save would have lost strokes.
  aside,

  /// Nowhere: it did not save.
  not,
}

/// Saves every project of [sessions] that would lose work, and starts
/// Anicel again for every one that has a file — answering false, and
/// starting nothing, where one did not save: that is said, and the
/// question asked again. What is kept aside is said before it starts.
Future<bool> _savedAndStartedAgain(
  BuildContext context,
  List<EditorSessionManager> sessions,
) async {
  final strings = AppText.strings;
  final files = <String>[];
  final unsaved = <String>[];
  final aside = <String>[];
  for (final session in sessions) {
    final name = session.repository.requireProject().name;
    switch (await _kept(context, session)) {
      case _Kept.inItsFile:
        if (session.projectFile.placeToSave case final path?) {
          files.add(path);
        }
      case _Kept.aside:
        aside.add(name);
      case _Kept.not:
        unsaved.add(name);
    }
    if (!context.mounted) {
      return true;
    }
  }
  if (unsaved.isNotEmpty) {
    await askedWithWindows(
      strings.commonNotice,
      strings.screenWentNotSaved,
      [NoticeDetails(unsaved)],
      [strings.commonClose],
    );
    return false;
  }
  if (aside.isNotEmpty) {
    await askedWithWindows(
      strings.commonNotice,
      strings.screenWentStrokesLost,
      [NoticeDetails(aside)],
      [strings.commonClose],
    );
  }
  final heldItsRoom = SessionScratch.letTheRoomGo();
  if (!await LostScreen.startAgainFor(files)) {
    if (heldItsRoom) {
      SessionScratch.ensureThisRunsFolder();
    }
    await askedWithWindows(
      strings.commonNotice,
      strings.screenWentNotStarted,
      const [],
      [strings.commonClose],
    );
  }
  return true;
}

/// Where [session]'s work goes: nowhere to put it where it would lose
/// nothing torn down; aside where its save would lose strokes with the
/// device; else saved now.
///
/// 🚨The canvas engine's device goes with the screen's — a reset takes the
/// whole adapter — and a save reads the drawings back from that engine. So
/// the save stands on an engine not gone first ([EngineRefusals]). ⛔Not
/// saved again where the save's own read was the first to hear it go: a
/// save on a gone device writes the work all the same, from the copies
/// (`a_save_after_the_device_is_gone_keeps_the_work_test`) — but a tile
/// whose copy had not come, and whose landing is not made again there,
/// is written as the picture it landed on, and that is what Q9 keeps out
/// of the file (`ProjectFileDoor.tilesItsSaveWouldLose`).
Future<_Kept> _kept(
  BuildContext context,
  EditorSessionManager session,
) async {
  if (!session.projectFile.wouldLoseWork()) {
    return _Kept.inItsFile;
  }
  await EngineRefusals.standOnAnEngineNotGone();
  if (!context.mounted) {
    return _Kept.not;
  }
  if (session.projectDoor.tilesItsSaveWouldLose() > 0) {
    return await _keptAside(context, session) ? _Kept.aside : _Kept.not;
  }
  return await _savedOnce(context, session) ? _Kept.inItsFile : _Kept.not;
}

/// [session] saved as a person's Save saves it: into its file, or where
/// the save window says.
Future<bool> _savedOnce(
  BuildContext context,
  EditorSessionManager session,
) async {
  if (session.projectFile.placeToSave case final path?) {
    return saveProjectShowingProgress(context, session, path);
  }
  await promptSaveProjectAs(context, session);
  return !session.projectFile.wouldLoseWork();
}

/// [session]'s work written whole into this run's outbox, its file — if it
/// has one — not written: the copy Save As stages
/// (`ProjectFileDoor.writeArchiveCopy`), which changes nothing of the
/// session. Named as the
/// project, in a room of the project's own, so asking again writes the
/// same copy again rather than a second.
///
/// ⚠️저장's call, not the user's (2026-12-01): its file is not among those
/// Anicel starts again with — the work is the copy, and the run started
/// again asks about the copy; the file stands as it was, where it was.
Future<bool> _keptAside(
  BuildContext context,
  EditorSessionManager session,
) async {
  final project = session.repository.requireProject();
  final path =
      '${SessionScratch.outboxFolder()}/kept-${project.id.value}/'
      '${sanitizeExportFileComponent(project.name)}$anicelProjectSuffix';
  try {
    final kept = await savedPastUnreadPictures(
      context,
      session,
      (leavingOut) => session.projectDoor.writeArchiveCopy(
        path,
        asked: SaveAsked.byAPerson,
        leavingOut: leavingOut,
      ),
    );
    return kept != null;
  } on Object {
    return false;
  }
}
