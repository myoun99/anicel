import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/layer_sections.dart';
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/models/working_panel.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/session/tab_rail_wiring.dart';
import 'package:anicel/src/ui/timeline/timeline_row_freeze.dart'
    show RowFreezeScope;
import 'package:anicel/src/ui/timeline/timeline_lane_rows.dart'
    show TimelineLaneControlsRow;
import 'package:anicel/src/ui/timeline/timeline_frame_hover.dart';

import '../../helpers/conte_track_fixture.dart';
import '../../helpers/named_finders.dart';
import '../../helpers/storyboard_host.dart';

/// 🗣️F-689-Q5 (유저 12-10): 「콘티패널은 왜 타임라인처럼 고정이 안된다는지
/// 이해가안가는데 그냥 고정하면되는거아닌가?」 — the conte's rail freezes its
/// pinned sections as the timeline's does, on its one track: 「콘티 패널 고정은
/// 트랙 하나 기준으로 지금 만들어라」 (관제 전달).
///
/// [conteTrackProject]'s one track `t`, top down: its camera row, its
/// transition row (the camera section), S1 (the SE's), its V row and its
/// conte row — in a view short enough that they scroll.
void main() {
  late EditorSessionManager session;
  late LayerRowAddress transitionRow;
  const sRow = LayerRowAddress(conteSeId);

  /// [conteTrackProject] — with S1's lanes open where [lanes] says.
  Future<void> pump(WidgetTester tester, {bool lanes = false}) async {
    final project = conteTrackProject();
    final track = project.tracks.single;
    session = EditorSessionManager(
      initialProject: !lanes
          ? project
          : project.copyWith(
              tracks: [
                track.copyWith(
                  seLayers: [
                    for (final se in track.seLayers)
                      se.copyWith(lanesExpanded: true),
                  ],
                ),
              ],
            ),
    );
    addTearDown(session.dispose);
    transitionRow = LayerRowAddress(
      session.repository.requireProject().tracks.single.transitionLayer.id,
    );
    await pumpStoryboardHostOn(tester, session, surface: const Size(1500, 200));
  }

  final viewport = find.byKey(
    const ValueKey<String>('storyboard-vertical-viewport'),
  );
  Finder key(String value) => find.byKey(ValueKey<String>(value));
  final transitionLabel = key('storyboard-transition-label-t');
  final transitionStrip = key('storyboard-transition-row-t');
  final sLabel = key('storyboard-se-label-t-1');

  ScrollPosition rows(WidgetTester tester) => tester
      .state<ScrollableState>(
        find.descendant(of: viewport, matching: find.byType(Scrollable)).first,
      )
      .position;

  Future<void> pin(WidgetTester tester, TimelineSection section) async {
    TabRailWiring.of(session).togglePin(section);
    await tester.pumpAndSettle();
  }

  /// The rows scrolled as far as they go: S1 under the camera section's
  /// band once it is pinned.
  Future<void> scrollToTheEnd(WidgetTester tester) async {
    final position = rows(tester);
    expect(position.maxScrollExtent, greaterThan(40), reason: '⛔전제: scrolls');
    position.jumpTo(position.maxScrollExtent);
    await tester.pumpAndSettle();
  }

  double topOf(WidgetTester tester, Finder finder) =>
      tester.getTopLeft(finder).dy;

  testWidgets('pinned, the camera section stands at the top of the rows '
      'however far they scroll — its labels and its strips; let go, it '
      'scrolls with them', (tester) async {
    await pump(tester);
    final labelAt = topOf(tester, transitionLabel);
    final stripAt = topOf(tester, transitionStrip);

    await pin(tester, TimelineSection.camera);
    await scrollToTheEnd(tester);
    expect(topOf(tester, transitionLabel), labelAt, reason: 'held');
    expect(topOf(tester, transitionStrip), stripAt, reason: 'held');
    expect(
      transitionStrip,
      findsOneWidget,
      reason: 'the band\'s alone — the rows under it build none',
    );
    expect(transitionLabel, findsOneWidget);

    await pin(tester, TimelineSection.camera);
    expect(
      transitionLabel.evaluate().isEmpty ||
          topOf(tester, transitionLabel) < labelAt - 1,
      isTrue,
      reason: 'scrolled away with the rows',
    );
  });

  testWidgets('the SE pinned holds the camera section over it with it — one '
      'line (F-689-Q4)', (tester) async {
    await pump(tester);
    final transitionAt = topOf(tester, transitionLabel);
    final sAt = topOf(tester, sLabel);

    await pin(tester, TimelineSection.se);
    await scrollToTheEnd(tester);
    expect(topOf(tester, transitionLabel), transitionAt);
    expect(topOf(tester, sLabel), sAt);
  });

  testWidgets('a press on the band stands on the frozen row it shows — not '
      'the row scrolled under it', (tester) async {
    await pump(tester);
    await pin(tester, TimelineSection.camera);
    await scrollToTheEnd(tester);
    session.standOnRow(sRow, panel: WorkingPanel.storyboard);
    await tester.pumpAndSettle();
    expect(session.storyboardStandingRow, sRow, reason: '⛔전제');

    await tester.tapAt(tester.getCenter(transitionLabel));
    await tester.pumpAndSettle();
    expect(session.storyboardStandingRow, transitionRow);
  });

  testWidgets('a drag along the band\'s strip selects frames on the frozen '
      'row', (tester) async {
    await pump(tester);
    await pin(tester, TimelineSection.camera);
    await scrollToTheEnd(tester);
    final strip = tester.getRect(transitionStrip);
    final from = Offset(strip.left + 30, strip.center.dy);
    final to = Offset(strip.left + 160, strip.center.dy);

    final hand = await tester.startGesture(from, kind: PointerDeviceKind.mouse);
    await tester.pump();
    for (var step = 1; step <= 8; step += 1) {
      await hand.moveTo(Offset.lerp(from, to, step / 8)!);
      await tester.pump();
    }
    await hand.up();
    await tester.pumpAndSettle();

    expect(session.trackFrameRangeSelection.value?.spanRows, [transitionRow]);
  });

  testWidgets('standing on a frozen row, the rows do not scroll to it; on a '
      'row the band covers, they bring it out below the band', (tester) async {
    await pump(tester);
    await pin(tester, TimelineSection.camera);
    await scrollToTheEnd(tester);
    final end = rows(tester).pixels;

    session.standOnRow(transitionRow, panel: WorkingPanel.storyboard);
    session.revealSelection();
    await tester.pumpAndSettle();
    expect(rows(tester).pixels, end, reason: 'always in view');

    final band = tester.getBottomLeft(transitionStrip).dy;
    expect(topOf(tester, sLabel), lessThan(band), reason: '⛔전제: covered');
    session.standOnRow(sRow, panel: WorkingPanel.storyboard);
    session.revealSelection();
    await tester.pumpAndSettle();
    expect(topOf(tester, sLabel), greaterThanOrEqualTo(band - 0.5));
  });

  testWidgets('a sweep of eyes pressed on the band paints the frozen row and '
      'none the band covers', (tester) async {
    await pump(tester);
    await pin(tester, TimelineSection.camera);
    await scrollToTheEnd(tester);
    final transitionId = transitionRow.layerId.value;
    Finder eye(String id) => find.named('storyboard-layer-visibility-$id');
    bool transitionShows() =>
        session.activeTrack.transitionLayer.isVisible;
    bool sShows() => session.activeTrack.seLayers.single.isVisible;
    final from = tester.getCenter(eye(transitionId));
    final to = Offset(
      from.dx,
      tester.getCenter(key('storyboard-track-row-t')).dy,
    );

    final finger = await tester.startGesture(
      from,
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump(const Duration(milliseconds: 16));
    for (var step = 1; step <= 8; step += 1) {
      await finger.moveTo(Offset.lerp(from, to, step / 8)!);
      await tester.pump(const Duration(milliseconds: 16));
    }
    await finger.up();
    await tester.pumpAndSettle();

    expect(transitionShows(), isFalse, reason: 'the frozen row pressed');
    expect(sShows(), isTrue, reason: 'the band covers it: no sweep reaches it');
  });

  testWidgets('a sweep of eyes carried up into the band paints the frozen '
      'row it reaches there — none the band covers', (tester) async {
    await pump(tester);
    await pin(tester, TimelineSection.camera);
    await scrollToTheEnd(tester);
    const conteId = 'cut-1-conte';
    Finder eye(String id) => find.named('storyboard-layer-visibility-$id');
    expect(eye(conteId), findsOneWidget, reason: "⛔전제: the conte row's eye");
    bool conteShows() => session.activeTrack.cuts.first.layers
        .firstWhere((layer) => layer.id.value == conteId)
        .isVisible;
    final from = tester.getCenter(eye(conteId));
    final to = tester.getCenter(eye(transitionRow.layerId.value));

    final finger = await tester.startGesture(
      from,
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump(const Duration(milliseconds: 16));
    for (var step = 1; step <= 8; step += 1) {
      await finger.moveTo(Offset.lerp(from, to, step / 8)!);
      await tester.pump(const Duration(milliseconds: 16));
    }
    await finger.up();
    await tester.pumpAndSettle();

    expect(conteShows(), isFalse, reason: '⛔전제: the press hid it');
    expect(
      session.activeTrack.transitionLayer.isVisible,
      isFalse,
      reason: 'the frozen row the sweep reached in the band',
    );
    expect(
      session.activeTrack.seLayers.single.isVisible,
      isTrue,
      reason: 'the band covers it: no sweep reaches it',
    );
  });

  testWidgets('a row a pointer holds is built once wherever the rows scroll '
      '— by the band if it is frozen, by the body if not', (tester) async {
    await pump(tester);
    await pin(tester, TimelineSection.camera);
    await scrollToTheEnd(tester);
    final end = rows(tester).pixels;

    final frozen = await tester.startGesture(
      tester.getCenter(transitionLabel),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    rows(tester).jumpTo(end / 2);
    await tester.pump();
    rows(tester).jumpTo(end);
    await tester.pump();
    expect(transitionLabel, findsOneWidget, reason: "the band's alone");
    await frozen.up();
    await tester.pumpAndSettle();

    final vLabel = key('storyboard-track-label-t');
    expect(vLabel, findsOneWidget, reason: "⛔전제: the V row's label");
    final carried = await tester.startGesture(
      tester.getCenter(vLabel),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    rows(tester).jumpTo(0);
    await tester.pump();
    expect(vLabel, findsOneWidget, reason: "the body's alone");
    await carried.up();
    await tester.pumpAndSettle();
  });

  testWidgets("an S row's open lanes are held with it in the SE's band — "
      "a lane stands in its row's section", (tester) async {
    await pump(tester, lanes: true);
    Finder sLanes() => find.byWidgetPredicate(
      (widget) =>
          widget is TimelineLaneControlsRow && widget.layer.id == conteSeId,
    );
    expect(sLanes(), findsWidgets, reason: "⛔전제: S1's lanes are open");
    final laneAt = tester.getTopLeft(sLanes().last).dy;

    await pin(tester, TimelineSection.se);
    await scrollToTheEnd(tester);
    expect(tester.getTopLeft(sLanes().last).dy, laneAt, reason: 'held');
    // The band reaches past them, and shows them: one built in the S row's
    // unit and cut off by a band that ends with the row would show none.
    final reach = tester
        .widget<RowFreezeScope>(find.byType(RowFreezeScope).first)
        .freeze
        .lead;
    expect(
      tester.getBottomLeft(sLanes().last).dy - tester.getTopLeft(viewport).dy,
      lessThanOrEqualTo(reach + 0.5),
      reason: 'the band holds the lanes',
    );
  });

  testWidgets('the hover over the band stands on the frozen row it shows',
      (tester) async {
    await pump(tester);
    await pin(tester, TimelineSection.camera);
    await scrollToTheEnd(tester);
    final strip = tester.getRect(transitionStrip);
    final at = Offset(strip.left + 60, strip.center.dy);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: at - const Offset(4, 0));
    addTearDown(mouse.removePointer);
    await mouse.moveTo(at);
    await tester.pump();

    final hover = tester
        .widget<TimelineHoverWash>(find.byType(TimelineHoverWash).first)
        .hover
        .value;
    expect(hover?.row, transitionRow);
  });
}
