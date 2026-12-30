import 'dart:io';

import 'package:flutter/gestures.dart'
    show PointerDeviceKind, kSecondaryButton;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/property_track.dart';
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/models/transform_track.dart';
import 'package:anicel/src/services/motion_preset_library.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/text/app_strings.dart';
import 'package:anicel/src/ui/timeline/axis_turn.dart' show offsetAlong;
import 'package:anicel/src/ui/timeline/lane_motion_letter.dart';
import 'package:anicel/src/ui/timeline/number_lane.dart';
import 'package:anicel/src/ui/timeline/timeline_orientation.dart';
import 'package:anicel/src/ui/timeline/transform_lane_policy.dart'
    show transformGroupHeaderLane;
import 'package:anicel/src/ui/widgets/panel_flyout.dart' show PanelFlyoutItem;

import '../../helpers/a_hand_held.dart';
import '../../helpers/named_finders.dart';
import '../../helpers/project_scratch_folder.dart';
import '../../helpers/text_finders.dart';
import '../../helpers/timeline_host.dart';

/// 🗣️유저 2026-12-29 (the-fx-system-grows-with-its-users-Q2): 「A 전부.」 —
/// of the mock: 「마지막 키 옆의 글자가 그 줄의 움직임입니다. 숫자는 여는
/// 줄에서 만지고, 식은 누를 때만 보입니다」.
void main() {
  const a = LayerId('a');

  Project film([String? said]) => Project(
    id: const ProjectId('p'),
    name: 'p',
    createdAt: DateTime.utc(2026, 12, 30),
    tracks: [
      Track(
        id: const TrackId('t'),
        name: 't',
        cuts: [
          Cut(
            id: const CutId('cut'),
            name: 'cut',
            duration: 24,
            canvasSize: const CanvasSize(width: 200, height: 100),
            layers: [
              Layer(
                id: a,
                name: 'A',
                frames: const [],
                transformTrack: TransformTrack.empty().copyWith(
                  rotation: PropertyTrack<double>(
                    keys: const {0: PropertyKey(0), 4: PropertyKey(20)},
                    expression: said == null ? null : ValueExpression(said),
                  ),
                ),
              ),
              Layer(id: const LayerId('b'), name: 'B', frames: const []),
            ],
          ),
        ],
      ),
    ],
  );

  Future<void> tap(WidgetTester tester, Finder at) async {
    await tester.ensureVisible(at);
    await tester.pumpAndSettle();
    await tester.tap(at);
    await tester.pumpAndSettle();
  }

  Future<EditorSessionManager> open(
    WidgetTester tester, {
    String? said,
    TimelineOrientation orientation = TimelineOrientation.horizontal,
    EditorSessionManager? on,
    double pixelsPerFrame = 24,
    bool sharedPill = false,
  }) async {
    final session = on ?? EditorSessionManager(initialProject: film(said));
    if (on == null) {
      addTearDown(session.dispose);
    }
    await pumpTimelineHostOn(
      tester,
      session,
      surface: const Size(1300, 900),
      orientation: orientation,
      pixelsPerFrame: pixelsPerFrame,
      sharedPill: sharedPill,
    );
    final prefix = orientation == TimelineOrientation.vertical
        ? 'xsheet'
        : 'timeline';
    await tap(tester, find.named('$prefix-lane-toggle-a'));
    await tap(
      tester,
      find.named(
        '$prefix-lane-group-toggle-a-${transformGroupHeaderLane.laneId}',
      ),
    );
    return session;
  }

  Future<void> standElsewhere(
    WidgetTester tester,
    EditorSessionManager session,
  ) async {
    session
      ..clearTimelineSelections()
      ..standOnRow(const LayerRowAddress(LayerId('b')))
      ..selectFrameIndex(0);
    // Out of the press before's double-tap window.
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
  }

  ValueExpression? goesBy(EditorSessionManager session) =>
      session.laneVerbs.laneVerbLayerFor(a)!.transformTrack.rotation.expression;

  Finder letter(String laneId) => find.named('lane-motion-letter-a-$laneId');
  Finder item(String name) => find.byKey(ValueKey<String>('lane-motion-$name'));
  Finder words() =>
      find.named('timeline-lane-words-a-${expressionLaneId('rotation')}');
  Finder label(String laneId) =>
      find.byKey(ValueKey<String>('timeline-lane-label-a-$laneId'));

  String shown(WidgetTester tester, String laneId) => tester
      .widget<Text>(
        find.descendant(of: letter(laneId), matching: find.anyText()),
      )
      .data!;

  testWidgets('🎯it stands right after the last key — past the first frame '
      'where there is none — and not on a header', (tester) async {
    await open(tester);
    final last = tester.getCenter(
      find.byKey(const ValueKey<String>('timeline-lane-key-a-rotation-4')),
    );
    final row = tester.getRect(letter('rotation'));
    expect(row.left, moreOrLessEquals(last.dx + 12), reason: 'half a cell');
    expect(row.center.dy, moreOrLessEquals(last.dy));
    expect(
      tester.getRect(letter('opacity')).left,
      moreOrLessEquals(row.left - 4 * 24),
    );
    expect(shown(tester, 'rotation'), 'H');
    expect(letter(transformGroupHeaderLane.laneId), findsNothing);
  });

  testWidgets('🎯a pick is what the row goes by, and its numbers stand under '
      'it as rows', (tester) async {
    final session = await open(tester);
    await tap(tester, letter('rotation'));
    expect(item('hold'), findsOneWidget);
    await tap(tester, item('wiggle'));
    expect(goesBy(session)?.text, 'wiggle(8, 24)');
    expect(shown(tester, 'rotation'), 'S');
    expect(label(numberLaneId('rotation', 0)), findsOneWidget);
    expect(label(numberLaneId('rotation', 1)), findsOneWidget);
    expect(letter(numberLaneId('rotation', 0)), findsNothing);

    await tap(tester, letter('rotation'));
    await tap(tester, item('hold'));
    expect(goesBy(session), isNull);
    expect(label(numberLaneId('rotation', 0)), findsNothing);
  });

  // 관제 2026-12-30, of the letter over a cell no wider than it: 「글자는 칸
  // 위에 얹은 따로 선 버튼이 아니라 그 칸의 그림」 — every press there is the
  // cell's, and a tap let go on the letter opens its list as well.
  for (final orientation in TimelineOrientation.values) {
    final along = offsetAlong(orientation.axis, along: 1, across: 0);

    /// The film stood on another layer's first frame.
    Future<EditorSessionManager> stoodElsewhere(
      WidgetTester tester, {
      double pixelsPerFrame = 24,
      bool sharedPill = false,
    }) async {
      final session = await open(
        tester,
        orientation: orientation,
        pixelsPerFrame: pixelsPerFrame,
        sharedPill: sharedPill,
      );
      await standElsewhere(tester, session);
      return session;
    }

    group('${orientation.name}: ', () {
      for (final kind in [
        PointerDeviceKind.mouse,
        PointerDeviceKind.stylus,
        PointerDeviceKind.touch,
      ]) {
        testWidgets('🎯a ${kind.name} tap on it stands on its row, at its '
            'frame, its list up — the first a lane without a key has past '
            'its start too', (tester) async {
          final session = await stoodElsewhere(tester);
          for (final (laneId, frame) in [('opacity', 1), ('rotation', 5)]) {
            await tester.tapAt(tester.getCenter(letter(laneId)), kind: kind);
            await tester.pumpAndSettle();
            expect(session.standing.currentRow, LaneRowAddress(a, laneId));
            expect(session.editingFrameCursor.value, frame);
            expect(item('hold'), findsOneWidget);
            await tester.sendKeyEvent(LogicalKeyboardKey.escape);
            await tester.pumpAndSettle();
            expect(item('hold'), findsNothing);
            await standElsewhere(tester, session);
          }
        });
      }

      testWidgets('🎯a drag from it sweeps its row as from any cell, and '
          'opens nothing — come back to it too', (tester) async {
        final session = await stoodElsewhere(tester);
        final at = tester.getCenter(letter('opacity'));
        for (final (steps, end) in [
          ([1, 2, 3], 5),
          ([1, 2, 1, 0], 2),
        ]) {
          final hand = await tester.startGesture(
            at,
            kind: PointerDeviceKind.mouse,
          );
          await tester.pump();
          for (final step in steps) {
            await hand.moveTo(at + along * (24.0 * step));
            await tester.pump();
          }
          await hand.up();
          await tester.pumpAndSettle();
          final swept = session.laneRangeSelection.value;
          expect(swept?.spanLaneIds, ['opacity'], reason: '$steps');
          expect((swept!.startIndex, swept.endIndexExclusive), (1, end));
          expect(item('hold'), findsNothing, reason: '$steps');
          expect(
            session.standing.currentRow,
            const LaneRowAddress(a, 'opacity'),
          );
          session.clearTimelineSelections();
          await tester.pump(const Duration(milliseconds: 500));
        }
      });

      testWidgets('🎯a Shift press on it selects to it from where you stand, '
          'and opens nothing', (tester) async {
        final session = await stoodElsewhere(tester);
        final at = tester.getCenter(letter('opacity'));
        await tester.tapAt(at + along * 72, kind: PointerDeviceKind.mouse);
        await tester.pumpAndSettle();
        expect(session.editingFrameCursor.value, 4, reason: '⛔premise');

        await tester.pump(const Duration(milliseconds: 500));
        await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
        await tester.tapAt(at, kind: PointerDeviceKind.mouse);
        await tester.pumpAndSettle();
        await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);

        final picked = session.laneRangeSelection.value;
        expect(picked?.spanLaneIds, ['opacity']);
        expect((picked!.startIndex, picked.endIndexExclusive), (1, 5));
        expect(session.editingFrameCursor.value, 4);
        expect(item('hold'), findsNothing);
      });

      testWidgets('🎯a right press on it, and one held, open the menu they '
          'open on the cell beside it', (tester) async {
        final session = await stoodElsewhere(tester, sharedPill: true);
        final at = tester.getCenter(letter('opacity'));
        List<String> rows() => [
          for (final row in tester.widgetList<PopupMenuItem<PanelFlyoutItem>>(
            find.byType(PopupMenuItem<PanelFlyoutItem>),
          ))
            ?row.value?.keyValue,
        ];
        Future<List<String>> menuOf(Future<void> Function() press) async {
          await standElsewhere(tester, session);
          await press();
          await tester.pumpAndSettle();
          final up = rows();
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
          await tester.pumpAndSettle();
          expect(rows(), isEmpty, reason: '⛔premise: it closed');
          return up;
        }

        Future<void> right(Offset where) async {
          final hand = await tester.startGesture(
            where,
            kind: PointerDeviceKind.mouse,
            buttons: kSecondaryButton,
          );
          await tester.pump();
          await hand.up();
          await hand.removePointer();
        }

        Future<void> held(Offset where) async {
          final hand = await tester.startGesture(where);
          await holdPastTheLongPress(tester);
          await tester.pump();
          await hand.up();
        }

        for (final press in [right, held]) {
          final beside = await menuOf(() => press(at + along * 24));
          expect(beside, isNotEmpty, reason: '⛔premise: the cell has one');
          expect(await menuOf(() => press(at)), beside);
        }
      });

      testWidgets('🎯in a wider cell the rest of it opens nothing, nor does a '
          'press let go there', (tester) async {
        final session = await stoodElsewhere(tester, pixelsPerFrame: 72);
        final box = tester.getRect(letter('opacity'));
        final edge = box.center + along * (box.longestSide / 2 - 2);
        for (final (from, by) in [
          (box.center + along * 30, Offset.zero),
          (edge, along * 6),
        ]) {
          final hand = await tester.startGesture(
            from,
            kind: PointerDeviceKind.mouse,
          );
          await tester.pump();
          await hand.moveBy(by);
          await tester.pump();
          await hand.up();
          await tester.pumpAndSettle();
          expect(item('hold'), findsNothing);
          expect(
            session.standing.currentRow,
            const LaneRowAddress(a, 'opacity'),
          );
          expect(session.editingFrameCursor.value, 1);
          await standElsewhere(tester, session);
        }
      });
    });
  }

  testWidgets('🎯the row it follows is picked by its layer and its name, and '
      'read beside the letter', (tester) async {
    final session = await open(tester);
    await tap(tester, letter('rotation'));
    await tap(tester, item('follow'));
    await tap(tester, item('follow-b/rotation'));
    expect(goesBy(session)?.text, 'follow("b/rotation", 0)');
    expect(shown(tester, 'rotation'), 'F');
    expect(
      find.descendant(
        of: find.byType(LaneMotionLetter),
        matching: find.textContaining('B · '),
      ),
      findsOneWidget,
    );
  });

  testWidgets('a value is not set by hand while it is another row\'s', (
    tester,
  ) async {
    Future<Set<int>> keyedAfterADrag(String? said) async {
      final session = await open(tester, said: said);
      session.selectFrameIndex(2);
      await tester.pumpAndSettle();
      final value = find.byKey(
        const ValueKey<String>('timeline-lane-value-a-rotation'),
      );
      await tester.ensureVisible(value);
      await tester.pumpAndSettle();
      await tester.drag(value, const Offset(40, 0));
      await tester.pumpAndSettle();
      return session.laneVerbs
          .laneVerbLayerFor(a)!
          .transformTrack
          .rotation
          .keys
          .keys
          .toSet();
    }

    expect(await keyedAfterADrag(null), {0, 2, 4}, reason: 'CONTROL');
    expect(await keyedAfterADrag('follow("b/rotation", 0)'), {0, 4});
  });

  testWidgets('🚨a kept one that cannot be taken here says why, in the '
      'text\'s row', (tester) async {
    final room = Directory.systemTemp.createTempSync('anicel_letter_');
    deleteAfterSessionEnds(room);
    final kept = MotionPresetLibrary(
      filePath: '${room.path}/motion_presets.json',
    );
    addTearDown(kept.dispose);
    await tester.runAsync(() async {
      await kept.save('둥실', 'value + 3 * time');
      await kept.save('gone', 'follow("ghost")');
    });
    final session = EditorSessionManager(
      initialProject: film(),
      motionPresets: kept,
    );
    addTearDown(session.dispose);
    await open(tester, on: session);
    String keyOf(String name) =>
        'kept-${kept.presets.singleWhere((each) => each.name == name).id}';

    await tap(tester, letter('rotation'));
    await tap(tester, item(keyOf('둥실')));
    expect(goesBy(session)?.text, 'value + 3 * time');
    expect(
      find.descendant(
        of: find.byType(LaneMotionLetter),
        matching: find.text('둥실'),
      ),
      findsOneWidget,
    );
    expect(words(), findsNothing);

    await tap(tester, letter('rotation'));
    await tap(tester, item(keyOf('gone')));
    expect(goesBy(session)?.text, 'value + 3 * time');
    expect(words(), findsOneWidget);
    expect(
      find.text(AppText.strings.tlFaultUnknownRow('ghost')),
      findsOneWidget,
    );
  });

  testWidgets('🎯the text is typed under the numbers; one typed wrong stays, '
      'with why, and one typed right goes', (tester) async {
    final session = await open(tester, said: 'loopOut()');
    expect(words(), findsNothing);
    await tap(tester, letter('rotation'));
    await tap(tester, item('text'));
    expect(words(), findsOneWidget);

    Future<void> type(String text) async {
      await tap(tester, words());
      await tester.enterText(
        find.byKey(
          ValueKey<String>(
            'timeline-lane-words-a-${expressionLaneId('rotation')}-field',
          ),
        ),
        text,
      );
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
    }

    final row = tester.getSize(label(expressionLaneId('rotation')));
    await type('loopOt()');
    final fault = AppText.strings.tlFaultUnknownName('loopOt');
    expect(find.text(fault), findsOneWidget);
    expect(find.text('loopOt()'), findsOneWidget);
    expect(goesBy(session)?.text, 'loopOut()');
    expect(tester.getSize(label(expressionLaneId('rotation'))), row);

    await type('value * 2');
    expect(find.text(fault), findsNothing);
    expect(goesBy(session)?.text, 'value * 2');
    expect(shown(tester, 'rotation'), '=');
  });

  testWidgets("a loop's keys come round again, hollow, past the last",
      (tester) async {
    await open(tester, said: 'loopOut()');
    final again = find.byWidgetPredicate(
      (widget) =>
          widget is CustomPaint &&
          '${widget.painter.runtimeType}' == '_KeysAgainPainter',
    );
    expect(again, findsOneWidget);
    // Right of the last key, cell by cell: rings at 8, 12, 16 …
    expect(tester.renderObject(again), paints..path());
    await tap(tester, letter('rotation'));
    await tap(tester, item('goOn'));
    expect(again, findsNothing);
  });

  testWidgets('on the sheet the letters read down, and its text has its '
      'column', (tester) async {
    await open(
      tester,
      said: 'follow("b/rotation", 0)',
      orientation: TimelineOrientation.vertical,
    );
    final at = tester.getRect(letter('rotation'));
    final none = tester.getRect(letter('opacity'));
    expect(at.top - none.top, moreOrLessEquals(4 * 24));
    await tap(tester, letter('rotation'));
    await tap(tester, item('text'));
    expect(tester.takeException(), isNull);
  });
}
