import '../../controllers/default_project_helpers.dart'
    show newProjectToSplitInto;
import '../../models/project.dart';
import 'cut_clipboard.dart';
import 'cut_verbs.dart';
import 'session_roles.dart';

/// What a session asks of the tabs it is open among for a NEW project of
/// its own filling: [project] born in a session no tab shows yet, [fill]
/// run on that session's cut board, and the session shown in a tab of its
/// own where [fill] landed something, let go where it did not — the
/// shell's `OpenProjects.prepare` · `adoptNew` · `discard`, as the import
/// window's 「새 프로젝트」 fills one (I-156) — under the name [project] was
/// given where it is [named], else as an untitled tab
/// (`OpenProjects.fillANewProject`).
typedef FillANewProject =
    Future<void> Function(
      Project project,
      Future<bool> Function(CutClipboard into) fill, {
      required bool named,
    });

/// 🗣️I-227 (유저 2026-12-16): 「대상 컷을 새 프로젝트로 분리함. 구체적으로는
/// 버튼 두개있고, 하나는 대상 컷(선택없으면 단일, 복수선택이면 복수)을 새
/// 프로젝트에 넣음. 두번째는 대상 컷을 하나씩 새 프로젝트로 분리해서 넣음」.
///
/// The cuts are THE CUTS IN HAND ([CutVerbs.cutsInHand]) — the selected
/// ones, else the cut you stand in — and each new project is filled the
/// way a paste from another tab fills a project
/// ([CutClipboard.putDownInANewProject]), run as this one runs
/// ([newProjectToSplitInto]). This project is left as it was — 🗣️I-227-Q1
/// = b (유저 2026-12-16: 「복사 — 원래는 그대로」).
///
/// 🗣️I-227-Q2 = b (유저 2026-12-16: 「새 탭 + 컷 이름」): a cut split out
/// on its own is a project CALLED the cut — its tab, its first save's file
/// name; cuts split out together are an untitled tab, 「제목 없음 N」.
///
/// The track's own rows — SE, transitions, effects — go with them, cut to
/// the frames the cuts are played over (`TrackSeWindow.trackCutOut`; the
/// window 타임라인/콘티's, card I-227). ↩️They were left behind until then.
/// Its conte's structure comes as a paste's does: laid from the contes the
/// cuts bring (`trackWithItsConteLaid`) — the same rows, order, heads and
/// folders, under keys of the new project (저장 2026-12-16, measured).
class CutsIntoNewProjects {
  CutsIntoNewProjects({
    required ProjectAccess project,
    required CutVerbs cutVerbs,
    required CutClipboard clipboard,
    required FillANewProject? fill,
  }) : _project = project,
       _cutVerbs = cutVerbs,
       _clipboard = clipboard,
       _fill = fill;

  final ProjectAccess _project;
  final CutVerbs _cutVerbs;
  final CutClipboard _clipboard;

  /// Null where the session stands in no tabs — a test's, or a tool's.
  final FillANewProject? _fill;

  /// Whether there are cuts in hand to split, and tabs to split them into.
  bool get canSplit => _fill != null && _clipboard.canCopy;

  /// Whether a cut in hand holds a row of a kind this build has no word
  /// for — a split takes none of them, as a copy takes none
  /// ([CutClipboard.handHoldsUnreadRows]).
  bool get handHoldsUnreadRows => _clipboard.handHoldsUnreadRows;

  /// The cuts in hand, each into a new project of its own where [oneEach],
  /// else all into one — their pictures thawed first, [report]ing how far,
  /// and every one read before a project is made
  /// ([CutClipboard.readTheHand]).
  Future<void> split({
    required bool oneEach,
    void Function(double done)? report,
  }) async {
    final fill = _fill;
    final cuts = _cutVerbs.cutsInHand;
    if (fill == null || cuts.isEmpty || handHoldsUnreadRows) {
      return;
    }
    await _clipboard.takeAhead(report ?? (_) {});
    _clipboard.readTheHand();
    final source = _project.repository.requireProject();
    if (!oneEach) {
      await fill(
        newProjectToSplitInto(source),
        (into) => into.putDownInANewProject(_clipboard, cuts),
        named: false,
      );
      return;
    }
    for (final cutId in cuts) {
      final cut = _project.cutById(cutId);
      if (cut == null) {
        continue;
      }
      await fill(
        newProjectToSplitInto(source).copyWith(name: cut.name),
        (into) => into.putDownInANewProject(_clipboard, [cutId]),
        named: true,
      );
    }
  }
}
