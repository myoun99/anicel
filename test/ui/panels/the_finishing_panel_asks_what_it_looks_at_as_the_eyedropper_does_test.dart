import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/project_background.dart';
import 'package:anicel/src/services/canvas_read_source.dart';
import 'package:anicel/src/services/playback/frame_demand.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/shiage/shiage_view.dart';
import 'package:anicel/src/ui/text/app_strings.dart';
import 'package:anicel/src/ui/theme/app_theme.dart';
import 'package:anicel/src/ui/widgets/pill_strip.dart';

import '../../helpers/a_canvas_standing_on_a_frame.dart'
    show theFramesPicture;
import '../../helpers/rail_group_button.dart';

/// 🗣️I-213 (유저 2026-12-10, 「시아게 기능용 패널」): a panel of its own in
/// the dock, whose views are the session's — shown, never saved — and
/// which asks what its checks look at in the eyedropper's own row:
/// -Q2 「기본값은 지금 레이어. 이름도 스포이트같은거랑 통일해서 표시 / 레이어
/// 이렇게」.
void main() {
  Finder key(String keyValue) => find.byKey(ValueKey<String>(keyValue));

  Future<void> pressFound(WidgetTester tester, Finder found) async {
    final target = found.first;
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  Future<EditorSessionManager> pumpTheApp(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(1600, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(theme: buildAppTheme(), home: const HomePage()),
    );
    await tester.pumpAndSettle();
    return tester.widget<EditorWorkspace>(find.byType(EditorWorkspace)).session;
  }

  Future<void> openThePanel(WidgetTester tester) async {
    await tester.tap(railGroupButton('rail-R4'));
    await tester.pumpAndSettle();
    await pressFound(tester, key('panel-tab-${EditorWorkspace.shiageTabId}'));
  }

  bool lit(WidgetTester tester, CanvasReadSource offer) =>
      tester.widget<Pill>(key('shiage-source-${offer.name}')).selected;

  testWidgets('it asks 「참조: 표시 | 레이어」, the layer stood on first, and '
      'names what that reads', (tester) async {
    final session = await pumpTheApp(tester);
    await openThePanel(tester);

    expect(
      (
        lit(tester, CanvasReadSource.display),
        lit(tester, CanvasReadSource.layer),
      ),
      (false, true),
    );
    expect(
      tester.widget<Text>(key('shiage-reads')).data,
      session.activeLayer!.name,
    );

    await pressFound(
      tester,
      find.descendant(
        of: key('shiage-source-segments'),
        matching: find.text(AppText.strings.brDisplay),
      ),
    );

    expect(session.shiageView.value.source, CanvasReadSource.display);
    expect(
      tester.widget<Text>(key('shiage-reads')).data,
      AppText.strings.toolReadsEveryVisibleLayer,
    );
  });

  testWidgets('its switches are the session\'s views, the project '
      'untouched', (tester) async {
    final session = await pumpTheApp(tester);
    await openThePanel(tester);
    final project = session.repository.currentProject;

    await pressFound(tester, key('shiage-one-colour-ring'));
    await pressFound(tester, key('shiage-paper-ring'));

    expect(
      session.shiageView.value,
      const ShiageView(oneColour: true, paper: true),
    );
    expect(identical(session.repository.currentProject, project), isTrue);
    final page = session.playbackRig.framePictures.pageOf((
      cut: session.requireActiveCut,
      frameIndex: 0,
      paintPaper: true,
      ghosts: FrameGhosts.none,
    ));
    expect(
      page.paperBackground,
      const ProjectBackground.color(ShiageView.defaultPaper),
    );
    expect(page.look, isNotNull);

    await pressFound(tester, key('shiage-one-colour-ring'));

    expect(session.shiageView.value, const ShiageView(paper: true));
  });

  testWidgets("its checks are the session's too", (tester) async {
    final session = await pumpTheApp(tester);
    await openThePanel(tester);

    await pressFound(tester, key('shiage-semi-transparent-ring'));
    await pressFound(tester, key('shiage-trace-colours-ring'));

    expect(
      session.shiageView.value,
      const ShiageView(semiTransparent: true, traceColours: true),
    );
  });

  testWidgets('the canvas asks its frame again as a view switches', (
    tester,
  ) async {
    await pumpTheApp(tester);
    await openThePanel(tester);
    final before = tester.widget(theFramesPicture());

    await pressFound(tester, key('shiage-paper-ring'));

    expect(identical(tester.widget(theFramesPicture()), before), isFalse);
  });
}
