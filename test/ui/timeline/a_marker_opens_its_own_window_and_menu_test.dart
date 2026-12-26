import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/block_marker.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/ruler_marker.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/text/app_strings.dart';
import 'package:anicel/src/ui/timeline/timeline_block_markers.dart'
    show BlockMarkerRibbonPainter;
import 'package:anicel/src/ui/widgets/panel_flyout.dart' show PanelFlyoutItem;

import '../../helpers/a_hand_held.dart';
import '../../helpers/timeline_host.dart';

/// 🗣️I-202 (유저 2026-12-08): 「마커에 대한 조작 그냥 따로 변경. 우선 블록의
/// 마커를 더블클릭하면 블록 이름편집말고 마커 편집창 열리게. 마커 이름이랑
/// 색만 있도록. 그리고 블록쪽만 더블클릭된거면 마커편집창 없애고 예전처럼
/// 이름편집만. 블록에 서있을때 편집버튼도 … 동일하게 블록 이름편집창. 통일.
/// 추가로 우클릭 범위 확장해서 마커에도 우클릭 가능하게. 누르면 편집/삭제
/// 버튼. 이는 룰러마커에도 동일 … 그래서 이제 마커 이름변경 입구는
/// 우클릭/마커에 대한 더블클릭 만 남김」.
///
/// Driven through the timeline tab as the workspace hosts it, by real
/// presses.
void main() {
  const row = LayerId('A');
  const pink = BlockMarker(text: 'ここ', color: RulerMarkerColor.pink);
  const ok = ValueKey<String>('instance-edit-ok-button');
  const blockText = ValueKey<String>('block-marker-text-field');
  const edit = ValueKey<String>('press-menu-marker-edit');
  const delete = ValueKey<String>('press-menu-marker-delete');

  /// A cut whose drawing row holds one block over 2..5, a marker on its
  /// second cell — the cut's 3 — and whose ruler holds one marker on 8.
  Project project() => Project(
    id: const ProjectId('markers'),
    name: 'Markers',
    createdAt: DateTime.utc(2026, 12, 8),
    tracks: [
      Track(
        id: const TrackId('track'),
        name: 'Video',
        cuts: [
          Cut(
            id: const CutId('cut'),
            name: 'a',
            duration: 24,
            canvasSize: const CanvasSize(width: 640, height: 360),
            layers: [
              Layer(
                id: row,
                name: 'A',
                frames: [Frame(id: const FrameId('a1'), duration: 1)],
                timeline: {
                  2: const TimelineExposure.drawing(
                    FrameId('a1'),
                    length: 4,
                    markers: {1: pink},
                  ),
                },
              ),
            ],
          ),
        ],
      ),
    ],
  );

  final ruler = RulerMarkers.settled(const [RulerMarker(start: 8, text: 'r')]);

  RulerMarkerHolder cutOf(EditorSessionManager session) =>
      RulerMarkerHolder.cut(session.activeCutId!);

  Future<EditorSessionManager> pumped(WidgetTester tester) async {
    final session = await pumpTimelineHost(tester, project(), sharedPill: true);
    session.rulerMarkers.setMarkers(cutOf(session), ruler);
    await tester.pump();
    return session;
  }

  // The ribbon itself: its span is the whole cell, and the ribbon hangs in
  // the top of it.
  final blockRibbon = find.descendant(
    of: find.byKey(const ValueKey<String>('timeline-block-marker-A-#0')),
    matching: find.byWidgetPredicate(
      (widget) =>
          widget is CustomPaint && widget.painter is BlockMarkerRibbonPainter,
    ),
  );
  final rulerRibbon = find.descendant(
    of: find.byKey(const ValueKey<String>('timeline-ruler-markers')),
    matching: find.byKey(const ValueKey<String>('ruler-marker-0')),
  );

  BlockMarker? held(EditorSessionManager session) =>
      session.layerMarks.timelinePanel.markerAt(row, 3);
  RulerMarkers onTheRuler(EditorSessionManager session) =>
      session.rulerMarkers.markersOn(cutOf(session));

  Future<void> doubleClick(WidgetTester tester, Offset at) async {
    await tester.tapAt(at);
    await tester.pump(const Duration(milliseconds: 60));
    await tester.tapAt(at);
    await tester.pumpAndSettle();
  }

  testWidgets('a double click on a block\'s marker opens the marker\'s own '
      'window — its words and its colour, no length — and OK writes them '
      'as one step', (tester) async {
    final session = await pumped(tester);

    await doubleClick(tester, tester.getCenter(blockRibbon));
    expect(find.text(AppText.strings.rulerMarkerEditTitle), findsOneWidget);
    expect(
      tester.widget<TextField>(find.byKey(blockText)).controller!.text,
      'ここ',
    );
    expect(find.text(AppText.strings.rulerMarkerLengthLabel), findsNothing);
    expect(
      find.byKey(const ValueKey<String>('rename-frame-dialog')),
      findsNothing,
      reason: '「블록 이름편집말고 마커 편집창」',
    );

    await tester.enterText(find.byKey(blockText), 'あそこ');
    await tester.tap(
      find.byKey(const ValueKey<String>('block-marker-color-sky')),
    );
    await tester.pump();
    await tester.tap(find.byKey(ok));
    await tester.pumpAndSettle();
    expect(
      held(session),
      const BlockMarker(text: 'あそこ', color: RulerMarkerColor.sky),
    );
    session.undo();
    expect(held(session), pink, reason: 'one step');
  });

  testWidgets('the window\'s Delete takes a block\'s marker off as one '
      'step', (tester) async {
    final session = await pumped(tester);

    await doubleClick(tester, tester.getCenter(blockRibbon));
    await tester.tap(
      find.byKey(const ValueKey<String>('instance-edit-delete-button')),
    );
    await tester.pumpAndSettle();
    expect(held(session), isNull);
    session.undo();
    expect(held(session), pink, reason: 'one step');
  });

  testWidgets('standing on the marked cell, the shared Edit opens the '
      'block\'s name window and nothing of its marker', (tester) async {
    final session = await pumped(tester);
    session.selectLayer(row);
    session.selectFrameIndex(3);
    await tester.pump();

    await tester.tap(find.byKey(const ValueKey<String>('shared-edit-button')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey<String>('rename-frame-dialog')),
      findsOneWidget,
      reason: '⛔premise: the block\'s window stands',
    );
    expect(find.byKey(blockText), findsNothing);
    await tester.tap(
      find.byKey(const ValueKey<String>('rename-frame-cancel-button')),
    );
    await tester.pumpAndSettle();
    expect(held(session), pink);
  });

  for (final (door, press) in <(String, _Press)>[
    ('right-clicked', _rightClick),
    ('held', _hold),
  ]) {
    group(door, () {
      testWidgets('a block\'s marker opens its menu — Edit and Delete and '
          'nothing else; Edit opens its window', (tester) async {
        final session = await pumped(tester);

        await press(tester, tester.getCenter(blockRibbon));
        expect(
          [
            for (final item
                in tester.widgetList<PopupMenuItem<PanelFlyoutItem>>(
                  find.byType(PopupMenuItem<PanelFlyoutItem>),
                ))
              ?item.value?.keyValue,
          ],
          [edit.value, delete.value],
          reason: 'the shared pill\'s rows act on a selection; a press on '
              'a marker selects nothing',
        );

        await tester.tap(find.byKey(edit));
        await tester.pumpAndSettle();
        expect(
          tester.widget<TextField>(find.byKey(blockText)).controller!.text,
          'ここ',
        );
        await tester.tap(find.byKey(ok));
        await tester.pumpAndSettle();
        expect(held(session), pink);
      });

      testWidgets('a block\'s marker\'s Delete takes it off as one step', (
        tester,
      ) async {
        final session = await pumped(tester);

        await press(tester, tester.getCenter(blockRibbon));
        await tester.tap(find.byKey(delete));
        await tester.pumpAndSettle();
        expect(held(session), isNull);
        expect(blockRibbon, findsNothing);
        session.undo();
        expect(held(session), pink, reason: 'one step');
      });

      testWidgets('a ruler\'s marker opens the same menu: Edit opens its '
          'window, Delete takes it off as one step', (tester) async {
        final session = await pumped(tester);

        await press(tester, tester.getCenter(rulerRibbon));
        expect(
          find.text('r'),
          findsNothing,
          reason: 'a press on a marker is its menu\'s, not its words\' — the '
              'hover alone shows those',
        );
        await tester.tap(find.byKey(edit));
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<TextField>(
                find.byKey(const ValueKey<String>('ruler-marker-text-field')),
              )
              .controller!
              .text,
          'r',
        );
        await tester.tap(find.byKey(ok));
        await tester.pumpAndSettle();
        expect(onTheRuler(session), ruler);

        await press(tester, tester.getCenter(rulerRibbon));
        await tester.tap(find.byKey(delete));
        await tester.pumpAndSettle();
        expect(onTheRuler(session).inOrder, isEmpty);
        session.undo();
        expect(onTheRuler(session), ruler, reason: 'one step');
      });
    });
  }
}

/// A press at a point of the screen, as a hand makes it.
typedef _Press = Future<void> Function(WidgetTester tester, Offset at);

/// ⚠️The mouse taken away after: a test has one mouse, and a hover after
/// the click would be a second one.
Future<void> _rightClick(WidgetTester tester, Offset at) async {
  final hand = await tester.startGesture(
    at,
    kind: PointerDeviceKind.mouse,
    buttons: kSecondaryMouseButton,
  );
  await tester.pump();
  await hand.up();
  await hand.removePointer();
  await tester.pumpAndSettle();
}

/// A finger held still for the long-press time, then let go where it went
/// down — beside the list, which stands clear of the hand.
Future<void> _hold(WidgetTester tester, Offset at) async {
  final hand = await tester.startGesture(at, kind: PointerDeviceKind.touch);
  await holdPastTheLongPress(tester);
  await tester.pump();
  await hand.up();
  await tester.pumpAndSettle();
}
