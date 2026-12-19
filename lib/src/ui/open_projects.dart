import 'dart:async';

import 'package:flutter/foundation.dart';

import '../core/item_beside.dart';
import '../models/project.dart';
import '../services/persistence/same_file.dart';
import 'editor_session_manager.dart';
import 'session/cut_clipboard.dart' show CutClipboard;
import 'text/app_strings.dart';

/// What the [n]th untitled project of this run is called — 「제목 없음 2」, in
/// the program's language: its tab, and the project itself until a file
/// names it.
String untitledProjectName(int n) =>
    AppText.strings.untitledProjectTab.replaceAll('{n}', '$n');

/// The projects open in this window — a SESSION per project, one of them on
/// screen.
///
/// 🗣️유저 2026-09-26 (I-7): 「여러 프로젝트 열수있게할거야 … 상단띠에 프로젝트
/// 리스트있고 닫기버튼있고. 그래서 새 프로젝트는 현재 프로젝트 냅두고 새로
/// 여는거야 … 프로젝트 열기로 열면 지금 프로젝트가 교체되는데 새로 여는걸로」.
/// So New, Open and the recent list each add a tab and never replace one,
/// and a tab's close button is the only close there is.
///
/// ⛔A tab is a whole SESSION, not a project swapped in and out of one. The
/// session is where a project's history, stores, selections and caches
/// live; carrying several projects through one session would be the
/// replace-and-reset the Open door did, whose resets kept missing state.
///
/// What this object owns is the LIST, which tab is shown, and what each tab
/// may cache. Making a session and letting one go are the shell's ([open]
/// and [close] call back into it), because the shell hangs things on each
/// one — its history hooks, its autosave — and a closed session may only
/// go once nothing on screen is still showing it.
class OpenProjects extends ChangeNotifier {
  OpenProjects({
    required Project first,
    required EditorSessionManager Function(Project project) openSession,
    required void Function(EditorSessionManager session) letGo,
    void Function(VoidCallback show)? landsFirst,
    Future<void>? languageDecided,
  }) : _openSession = openSession,
       _letGo = letGo,
       _landsFirst = landsFirst {
    _languageDecided = languageDecided?.whenComplete(
      () => _languageDecided = null,
    );
    final session = _openSession(first);
    _admit(session, untitled: session.projectFile.path == null);
    _shareTheAllowance();
  }

  final EditorSessionManager Function(Project project) _openSession;
  final void Function(EditorSessionManager session) _letGo;

  /// What lands before another tab shows, and then shows it: the canvas
  /// selection's open session, through 확정's door — the shell's
  /// (`CanvasSelectionCommands.landPendingMoveThen`). Null where nothing
  /// does.
  final void Function(VoidCallback show)? _landsFirst;

  /// What an untitled project is named again on while the program language
  /// is not decided yet ([EditorAppSettings.languageDecided]) — a first
  /// launch's first project is made before its settings window picks it.
  /// Null once it is: a project is named as it joins, and that is all.
  Future<void>? _languageDecided;
  final List<EditorSessionManager> _sessions = [];
  int _active = 0;

  /// Every open project, in tab order.
  List<EditorSessionManager> get sessions => List.unmodifiable(_sessions);

  /// The project on screen.
  EditorSessionManager get active => _sessions[_active];

  /// Opens [project] — a NEW one, with no file — in a tab of its own after
  /// the others, and shows it.
  EditorSessionManager open(Project project) {
    final session = prepare(project);
    adoptNew(session);
    return session;
  }

  /// Puts a [prepare]d NEW project — one no file names — in a tab of its own
  /// after the others, and shows it: [open]'s second half, for a project
  /// filled before it shows. A file brought in as a new project lands in
  /// its session first (I-156), so a file that does not come in leaves no
  /// tab behind ([discard]).
  void adoptNew(EditorSessionManager session) {
    _admit(session, untitled: true);
    unawaited(_show(session));
  }

  /// A session born for [project] that is NOT in a tab yet — what an opened
  /// file becomes before it shows: the file is read first, with no session,
  /// and the session is born with what it read (`ProjectFileDoor.settle`,
  /// `TvppImportDoor.bake`). [adopt] shows it; [discard] lets it go, for a
  /// conversion that failed on the way or a window that went away.
  EditorSessionManager prepare(Project project) => _openSession(project);

  /// Puts a [prepare]d session in a tab of its own after the others, and
  /// shows it — a project READ out of a file: the .anicel it is bound to,
  /// or the .tvpp or .clip it was converted from and is named after — and
  /// a cut split out into a project of its own, named after the cut
  /// (I-227-Q2, [fillANewProject]). Never an untitled one (유저 10-09:
  /// 「클튜 임포트하니까 프로젝트이름 제목없음 이런식인데 파일이름대로」).
  void adopt(EditorSessionManager session) {
    _admit(session, untitled: false);
    unawaited(_show(session));
  }

  /// A NEW project a session fills — cuts split out of it (I-227) — shown
  /// in a tab of its own where [fill] landed something, let go where it did
  /// not, as the import window fills one (I-156).
  ///
  /// 🗣️I-227-Q2 = b (유저 2026-12-16): 「새 탭 + 컷 이름」 — a [named]
  /// project keeps the name it was given, its tab's and its first save's
  /// (`promptSaveProjectAs`), as one read out of a file does ([adopt]); the
  /// rest are untitled tabs ([adoptNew]).
  Future<void> fillANewProject(
    Project project,
    Future<bool> Function(CutClipboard into) fill, {
    required bool named,
  }) async {
    final session = prepare(project);
    var filled = false;
    try {
      filled = await fill(session.cutClipboard);
    } finally {
      if (!filled) {
        discard(session);
      } else if (named) {
        adopt(session);
      } else {
        adoptNew(session);
      }
    }
  }

  /// Lets a [prepare]d session go without ever showing it.
  void discard(EditorSessionManager session) {
    assert(_indexOf(session) < 0, 'an open tab closes through close()');
    _letGo(session);
  }

  /// Shows [session]'s tab — done once it shows ([_show]). A no-op for a
  /// session that is not open, or already shown.
  Future<void> activate(EditorSessionManager session) {
    final index = _indexOf(session);
    if (index < 0 || index == _active) {
      return SynchronousFuture<void>(null);
    }
    return _show(session);
  }

  /// Closes [session]'s tab and lets the session go — the shell asked about
  /// unsaved work BEFORE this; nothing here asks anything. Closing the
  /// shown tab shows the one beside it ([itemBeside]): the one that takes
  /// its place, or the one before it at the end of the row.
  ///
  /// The LAST tab closing leaves an untitled project from [fresh] (유저
  /// 2026-09-26, board I-7-Q1: 「닫으면 이름 없는 새 프로젝트가 남는다」),
  /// so there is always a project on screen.
  void close(
    EditorSessionManager session, {
    required Project Function() fresh,
  }) {
    var index = _indexOf(session);
    if (index < 0) {
      return;
    }
    if (_sessions.length == 1) {
      // Beside it, not shown: what takes its place is shown below, by the
      // close itself — a tab going away waits for no landing ([_show]).
      _admit(prepare(fresh()), untitled: true);
      index = _indexOf(session);
    }
    final shown = active;
    if (identical(shown, session)) {
      _stopBehind(session);
    }
    // Never null: the last tab closing has just opened [fresh] beside it.
    final showing = identical(shown, session)
        ? itemBeside(_sessions, index)!
        : shown;
    _sessions.removeAt(index);
    _active = _indexOf(showing);
    _untitledNumbers.remove(session);
    _shareTheAllowance();
    notifyListeners();
    _letGo(session);
  }

  /// The number an untitled tab wears — 「Untitled 2」 — or null for a
  /// project that came from a file.
  ///
  /// Minted when the tab is added, one after the last this run, and kept:
  /// a tab's name does not change because another closed. Only a NEW
  /// project takes one, so the untitled ones count 1, 2, 3 however many
  /// files are open between them. ↩️「No file」 was the test, and a .tvpp or
  /// .clip — read out of a file, not saved yet — took a number too: its tab
  /// read 「제목 없음 2」 over the name it came with.
  int? untitledNumberOf(EditorSessionManager session) =>
      _untitledNumbers[session];

  final Map<EditorSessionManager, int> _untitledNumbers = {};
  int _untitledMinted = 0;

  /// A session joining the tabs — every project opened, the first, a new one
  /// and one read out of a file alike.
  ///
  /// Its output is opened ahead, off the UI thread, and its transport keeps
  /// it open from here (`AudioDeviceTransport.openAhead`). 🗣️유저 2026-10-16
  /// (play-press-first-frame-stall-Q2 a): 「모든 프로젝트를 열 때 미리
  /// 연다」 — with sound or without, so any project's first play starts on
  /// the device clock at the press. ↩️Only a project with sound did, as its
  /// sound was warmed (Q1).
  ///
  /// An untitled tab's project is called what its tab is, until a file
  /// names it (유저 10-09, project-name-is-its-file-name-Q1: 「안의 이름도
  /// 탭과 같게 — 「제목 없음 2」」) — so what is exported before the first
  /// save wears the tab's name. Not an edit, as the file's naming is not
  /// (`ProjectFile._nameAfter`): nothing to undo, nothing unsaved.
  void _admit(EditorSessionManager session, {required bool untitled}) {
    _sessions.add(session);
    session.playbackRig.audioDeviceTransport.openAhead();
    if (untitled) {
      final number = _untitledMinted += 1;
      _untitledNumbers[session] = number;
      _nameUntitled(session, number);
      if (_languageDecided case final decided?) {
        unawaited(decided.then((_) => _nameUntitledAgain(session, number)));
      }
    }
  }

  /// [session]'s project called what its tab is, the [number]th untitled
  /// one — in the program language as it is now. Whether it changed.
  bool _nameUntitled(EditorSessionManager session, int number) {
    final name = untitledProjectName(number);
    if (session.repository.requireProject().name == name) {
      return false;
    }
    session.repository.updateProject(
      (project) => project.copyWith(name: name),
    );
    return true;
  }

  /// [_nameUntitled] once the language is decided — its tab says the name
  /// in the language a first launch picked by then, and the project follows
  /// it, ANNOUNCED: the project is on screen by now, and the sheet prints
  /// its name.
  ///
  /// 🚨검증/메인PC 12-19 (1d35a0ec2, the Galaxy Tab): the name waited for
  /// the decision and was written with no word to anyone — the sheet
  /// panel's title stood in 「Untitled Project」 three ordinary launches in
  /// four, for good. ↩️An ordinary launch's language is decided before the
  /// app runs (`main` reads the saved one), so its name is written as the
  /// project joins and the decision changes nothing.
  void _nameUntitledAgain(EditorSessionManager session, int number) {
    if (_sessions.contains(session) && _nameUntitled(session, number)) {
      session.notifyChanged();
    }
  }

  /// The open project bound to the file at [path], or null — so a file
  /// already open is shown rather than opened a second time. Two sessions
  /// on one file would be two writers on one archive.
  EditorSessionManager? boundTo(String path) {
    for (final session in _sessions) {
      final bound = session.projectFile.path;
      if (bound != null && namesTheSameFile(bound, path)) {
        return session;
      }
    }
    return null;
  }

  /// Lets every session go — the window is closing.
  @override
  void dispose() {
    for (final session in _sessions) {
      _letGo(session);
    }
    _sessions.clear();
    _untitledNumbers.clear();
    super.dispose();
  }

  /// Shows [session] once the canvas has landed what its box holds
  /// ([_landsFirst]) — done when it shows: at once, with nothing to land.
  ///
  /// 🗣️F-615-Q2 (유저 2026-11-19, 「착지하고 나서 바꾼다」): with a range
  /// moved in the box and not confirmed, another tab lands it first —
  /// behind the wait window, as 확정 lands it — and shows once the window
  /// is down. ↩️The tab showed first, and the shell landed the range on
  /// the UI thread as it followed it (`confirmPendingMove`): no window, no
  /// share told.
  Future<void> _show(EditorSessionManager session) {
    final land = _landsFirst;
    if (land == null) {
      _showNow(_indexOf(session));
      return SynchronousFuture<void>(null);
    }
    final shown = Completer<void>();
    land(() {
      _showNow(_indexOf(session));
      shown.complete();
    });
    return shown.future;
  }

  void _showNow(int index) {
    if (index != _active && _active < _sessions.length) {
      _stopBehind(_sessions[_active]);
    }
    _active = index;
    _shareTheAllowance();
    notifyListeners();
  }

  /// A tab going behind stops playing — every transport it has, the canvas
  /// run and the viewers' alike: what plays is the project on screen.
  static void _stopBehind(EditorSessionManager session) =>
      session.playbackRig.transports.stopAll();

  /// The project on screen takes the whole allowance for its own caches;
  /// the ones behind it share a quarter between them, so opening tabs does
  /// not multiply what the app may hold ([EditorSessionManager.cacheShare]).
  void _shareTheAllowance() {
    final behind = _sessions.length - 1;
    for (final session in _sessions) {
      session.cacheShare = identical(session, active)
          ? 1
          : backgroundCacheShare / (behind < 1 ? 1 : behind);
    }
  }

  /// What the tabs behind the one on screen share, in allowances.
  static const double backgroundCacheShare = 0.25;

  int _indexOf(EditorSessionManager session) {
    for (var index = 0; index < _sessions.length; index += 1) {
      if (identical(_sessions[index], session)) {
        return index;
      }
    }
    return -1;
  }
}
