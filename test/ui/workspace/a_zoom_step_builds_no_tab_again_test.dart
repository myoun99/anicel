import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/storyboard_panel.dart';
import 'package:anicel/src/ui/storyboard_tab_host.dart';
import 'package:anicel/src/ui/timeline/timeline_panel.dart';
import 'package:anicel/src/ui/timeline_tab_host.dart';

import '../../helpers/a_canvas_standing_on_a_frame.dart';
import '../../helpers/storyboard_host.dart' show conteZoomShown;
import '../../helpers/timeline_zoom.dart' show timelineZoomShown;
import '../../helpers/until_the_panel_pictures_land.dart';

/// A zoom step reaches its panel and builds its tab no more — in the
/// workspace as it is wired (UI-R6 #4): the zoom is handed to each tab host
/// as a listenable, never merged into what builds the tab.
///
/// 🗣️F-658 (유저 2026-12-08): 「콘티패널 줌 조작할때 … 느리고」 — ↩️the
/// storyboard's zoom sat in its tab's merge, so every step built the whole
/// tab again. The timeline's left it at UI-R6 #4, pinned only on its host.
void main() {
  opensTheEnginesScreens();

  Future<void> pumpHomeOn(WidgetTester tester, String tab) async {
    await tester.binding.setSurfaceSize(const Size(1500, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(home: HomePage(initialProject: createDefaultProject())),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(ValueKey<String>(tab)));
    await tester.pumpAndSettle();
  }

  testWidgets('the conte panel', (tester) async {
    await pumpHomeOn(tester, 'timeline-mode-storyboard-button');
    final host = tester.widget(find.byType(StoryboardTabHost));
    final panel = tester.widget<StoryboardPanel>(find.byType(StoryboardPanel));
    final zoom = conteZoomShown(tester) / 2;

    panel.onPixelsPerFrameChanged!(zoom);
    await tester.pump();

    expect(conteZoomShown(tester), zoom, reason: 'the step reached it');
    expect(
      tester.widget(find.byType(StoryboardTabHost)),
      same(host),
      reason: 'and built its tab no more',
    );
    expect(
      tester.widget(find.byType(StoryboardPanel)),
      same(panel),
      reason: 'nor the panel: it hears its place\'s zoom itself',
    );
    await untilThePanelPicturesLand(
      tester,
      tester
          .widget<StoryboardTabHost>(find.byType(StoryboardTabHost))
          .thumbnails!,
    );
  });

  testWidgets('the timeline', (tester) async {
    await pumpHomeOn(tester, 'timeline-mode-timeline-button');
    final host = tester.widget(find.byType(TimelineTabHost));
    TimelinePanel panel() =>
        tester.widget<TimelinePanel>(find.byType(TimelinePanel));
    final zoom = timelineZoomShown(tester) / 2;

    panel().onPixelsPerFrameChanged!(zoom);
    await tester.pump();

    expect(timelineZoomShown(tester), zoom, reason: 'the step reached it');
    expect(
      tester.widget(find.byType(TimelineTabHost)),
      same(host),
      reason: 'and built its tab no more',
    );
  });
}
