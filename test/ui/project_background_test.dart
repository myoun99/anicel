import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/app_workspace_colors.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_background.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';

/// R10-⑥: the project background — model round trip and the session's
/// one-undo setter.
void main() {
  const black = ProjectBackground.color(0xFF000000);

  test('json omits the default and round-trips colour, alpha and none', () {
    final project = createDefaultProject();
    expect(project.background, ProjectBackground.defaultBackground);
    expect(project.toJson().containsKey('background'), isFalse);

    ProjectBackground roundTrip(ProjectBackground background) =>
        ProjectBackground.fromJson(
          project.copyWith(background: background).toJson()['background']
              as Map<String, dynamic>,
        );

    expect(roundTrip(black), black);

    const absent = ProjectBackground.color(0x00FFFFFF, none: true);
    final restored = roundTrip(absent);
    expect(restored.none, isTrue);
    expect(
      restored.argb,
      0x00FFFFFF,
      reason: 'alpha 0 and none are two answers (F-114), and both survive',
    );
  });

  test('setProjectBackground is one undo step and no-ops when unchanged', () {
    final s = EditorSessionManager(initialProject: createDefaultProject());

    s.projectSettings.setProjectBackground(black);
    expect(s.projectSettings.projectBackground, black);
    expect(s.canUndo, isTrue);

    // Unchanged: no extra undo entry.
    s.projectSettings.setProjectBackground(black);
    s.undo();
    expect(
      s.projectSettings.projectBackground,
      ProjectBackground.defaultBackground,
    );
    expect(s.canUndo, isFalse);

    s.redo();
    expect(s.projectSettings.projectBackground, black);

    // The same colour made absent is a change of its own, and undoes alone.
    s.projectSettings.setProjectBackground(
      const ProjectBackground.color(0xFF000000, none: true),
    );
    expect(s.projectSettings.projectBackground.none, isTrue);
    s.undo();
    expect(s.projectSettings.projectBackground, black);
  });

  test('🚨the outer planes: none takes a plane away, and a pick — even of '
      'the kept colour — brings it back in the same undo step (F-114)', () {
    final s = EditorSessionManager(initialProject: createDefaultProject());
    Project project() => s.repository.requireProject();
    final keptBackdrop = project().backdropArgb;
    final keptPasteboard = project().pasteboardArgb;

    s.projectSettings.setProjectBackdrop((argb: keptBackdrop, none: true));
    s.projectSettings.setPasteboard((argb: keptPasteboard, none: true));
    expect(project().backdropNone, isTrue);
    expect(project().pasteboardNone, isTrue);
    expect(project().backdropArgb, keptBackdrop, reason: 'the colour stays');

    // The kept colour itself: nothing about the argb changes, and the plane
    // still has to come back.
    s.projectSettings.setProjectBackdrop((argb: keptBackdrop, none: false));
    s.projectSettings.setPasteboard((argb: keptPasteboard, none: false));
    expect(project().backdropNone, isFalse);
    expect(project().pasteboardNone, isFalse);

    s.undo();
    expect(project().pasteboardNone, isTrue, reason: 'one step, undone alone');
    expect(project().backdropNone, isFalse);
  });

  // 🐞the-pasteboard-and-backdrop-drop-the-colour-picked-before-none
  // (12-04): a window that showed a colour and then 「없음」 wrote the none
  // alone for the backdrop and the pasteboard — the colour it showed was
  // lost, the paper's kept.
  test('a colour shown and then left out in one window is written whole — '
      'the kept colour the one shown, on each of the three planes', () {
    const shownArgb = 0xFF336699;
    final s = EditorSessionManager(initialProject: createDefaultProject());
    Project project() => s.repository.requireProject();
    final settings = s.projectSettings;

    settings.showPaper(const ProjectBackground.color(shownArgb, none: true));
    settings.writeShownPlanes();
    settings.showBackdrop((argb: shownArgb, none: true));
    settings.writeShownPlanes();
    settings.showPasteboard((argb: shownArgb, none: true));
    settings.writeShownPlanes();

    expect(
      [
        (project().background.argb, project().background.none),
        (project().backdropArgb, project().backdropNone),
        (project().pasteboardArgb, project().pasteboardNone),
      ],
      List.filled(3, (shownArgb, true)),
    );
  });

  // The app remembers a pasteboard COLOUR picked as the next project's
  // default; the absence stays this project's (F-114) — a colour left out
  // is no pick.
  test('a pasteboard picked becomes the next project\'s default; one left '
      'out does not', () {
    final kept = AppWorkspaceColors.settings.value;
    addTearDown(() => AppWorkspaceColors.settings.value = kept);
    final s = EditorSessionManager(initialProject: createDefaultProject());

    s.projectSettings.setPasteboard((argb: 0xFF204060, none: false));
    expect(AppWorkspaceColors.settings.value.pasteboardArgb, 0xFF204060);

    s.projectSettings.setPasteboard((argb: 0xFF336699, none: true));
    expect(AppWorkspaceColors.settings.value.pasteboardArgb, 0xFF204060);
  });
}
