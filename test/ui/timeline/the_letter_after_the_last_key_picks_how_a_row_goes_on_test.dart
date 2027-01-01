import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/gestures.dart' show PointerDeviceKind;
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
import 'package:anicel/src/ui/theme/text_on_ground.dart' show textOnColor;
import 'package:anicel/src/ui/timeline/axis_turn.dart'
    show extentAlong, offsetAlong, partAlong;
import 'package:anicel/src/ui/timeline/lane_motion_letter.dart';
import 'package:anicel/src/ui/timeline/number_lane.dart';
import 'package:anicel/src/ui/timeline/timeline_orientation.dart';
import 'package:anicel/src/ui/timeline/timeline_run_end_handles.dart'
    show
        RunLetterPainter,
        TimelineRunLetterButton,
        timelineRunClusterMainExtent;
import 'package:anicel/src/ui/timeline/transform_lane_policy.dart'
    show transformGroupHeaderLane;

import '../../helpers/named_finders.dart';
import '../../helpers/project_scratch_folder.dart';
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
      .widget<TimelineRunLetterButton>(
        find.descendant(
          of: letter(laneId),
          matching: find.byType(TimelineRunLetterButton),
          matchRoot: true,
        ),
      )
      .letter;

  testWidgets('🎯it stands right after the last key — at the first frame '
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
      moreOrLessEquals(row.left - 5 * 24),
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

  // 🗣️F-773 (유저 2027-01-01): 「성질변경은 그거자체로 하나의 버튼이라
  // 누른다고 거기로 인덱스 이동 되는것도아니고 … 그쪽으로 통일」 — the letter
  // is a button, and the rest of its cell is the cell's.
  for (final orientation in TimelineOrientation.values) {
    final along = offsetAlong(orientation.axis, along: 1, across: 0);
    double from(Rect box) => partAlong(orientation.axis, box.topLeft);
    double length(Rect box) => extentAlong(orientation.axis, box.size);

    /// The film stood on another layer's first frame.
    Future<EditorSessionManager> stoodElsewhere(
      WidgetTester tester, {
      double pixelsPerFrame = 24,
    }) async {
      final session = await open(
        tester,
        orientation: orientation,
        pixelsPerFrame: pixelsPerFrame,
      );
      await standElsewhere(tester, session);
      return session;
    }

    void expectNothingStirred(EditorSessionManager session) {
      expect(session.standing.currentRow, const LayerRowAddress(LayerId('b')));
      expect(session.editingFrameCursor.value, 0);
      expect(session.laneRangeSelection.value, isNull);
    }

    group('${orientation.name}: ', () {
      for (final kind in [
        PointerDeviceKind.mouse,
        PointerDeviceKind.stylus,
        PointerDeviceKind.touch,
      ]) {
        testWidgets('🎯a ${kind.name} press on it opens its list and that is '
            'all: neither the row nor the frame stood on is another', (
          tester,
        ) async {
          final session = await stoodElsewhere(tester);
          for (final laneId in ['opacity', 'rotation']) {
            await tester.tapAt(tester.getCenter(letter(laneId)), kind: kind);
            await tester.pumpAndSettle();
            expect(item('hold'), findsOneWidget);
            expectNothingStirred(session);
            await tester.sendKeyEvent(LogicalKeyboardKey.escape);
            await tester.pumpAndSettle();
            expect(item('hold'), findsNothing);
          }
        });

        testWidgets('🎯a ${kind.name} press on it let go elsewhere does '
            'nothing at all', (tester) async {
          final session = await stoodElsewhere(tester);
          final at = tester.getCenter(letter('opacity'));
          // Back along the row is where the frames would scroll from here.
          for (final way in [along, -along]) {
            final hand = await tester.startGesture(at, kind: kind);
            await tester.pump();
            for (final step in [1, 2, 3]) {
              await hand.moveTo(at + way * (24.0 * step));
              await tester.pump();
            }
            await hand.up();
            await tester.pumpAndSettle();
            expect(item('hold'), findsNothing);
            expectNothingStirred(session);
            expect(
              tester.getCenter(letter('opacity')),
              at,
              reason: 'no scroll, $way',
            );
          }
        });
      }

      testWidgets('🎯the rest of its cell is the cell: a press stands on it, '
          'two key it, and a drag from it sweeps', (tester) async {
        final session = await stoodElsewhere(tester);
        for (final (laneId, frame) in [('opacity', 0), ('rotation', 5)]) {
          final beside =
              tester.getCenter(letter(laneId)) + along * 12;
          Set<int>? keys() => laneId == 'opacity'
              ? session.laneVerbs
                    .laneVerbLayerFor(a)
                    ?.transformTrack
                    .opacity
                    .keys
                    .keys
                    .toSet()
              : session.laneVerbs
                    .laneVerbLayerFor(a)
                    ?.transformTrack
                    .rotation
                    .keys
                    .keys
                    .toSet();
          final keyed = keys()!;
          expect(keyed, isNot(contains(frame)), reason: '⛔premise');

          final hand = await tester.startGesture(
            beside,
            kind: PointerDeviceKind.mouse,
          );
          await tester.pump();
          for (final step in [1, 2, 3]) {
            await hand.moveTo(beside + along * (24.0 * step));
            await tester.pump();
          }
          await hand.up();
          await tester.pumpAndSettle();
          final swept = session.laneRangeSelection.value;
          expect(swept?.spanLaneIds, [laneId]);
          expect((swept!.startIndex, swept.endIndexExclusive), (
            frame,
            frame + 4,
          ));
          await standElsewhere(tester, session);

          await tester.tapAt(beside, kind: PointerDeviceKind.mouse);
          await tester.pump(const Duration(milliseconds: 60));
          expect(session.standing.currentRow, LaneRowAddress(a, laneId));
          expect(session.editingFrameCursor.value, frame);
          await tester.tapAt(beside, kind: PointerDeviceKind.mouse);
          await tester.pumpAndSettle();
          expect(keys(), {...keyed, frame});
          expect(item('hold'), findsNothing);
          await standElsewhere(tester, session);
        }
      });

      testWidgets("🎯it is a run's tag for size at every zoom, and leaves a "
          'lane without a key half of its first cell', (tester) async {
        for (final zoom in [4.0, 7.0, 14.0, 24.0, 72.0]) {
          final session = await open(
            tester,
            orientation: orientation,
            pixelsPerFrame: zoom,
          );
          final after = tester.getRect(letter('rotation'));
          final first = tester.getRect(letter('opacity'));
          expect(
            length(after),
            moreOrLessEquals(timelineRunClusterMainExtent(zoom)),
            reason: '$zoom',
          );
          expect(
            length(first),
            moreOrLessEquals(
              math.min(timelineRunClusterMainExtent(zoom), zoom / 2),
            ),
            reason: '$zoom',
          );
          expect(
            from(after) - from(first),
            moreOrLessEquals(zoom * 5, epsilon: 1),
          );
          expect(tester.takeException(), isNull);
          await standElsewhere(tester, session);
          await tester.tapAt(
            first.center + along * (length(first) / 2 + zoom / 4),
            kind: PointerDeviceKind.mouse,
          );
          await tester.pumpAndSettle();
          expect(item('hold'), findsNothing, reason: '$zoom');
          expect(session.editingFrameCursor.value, 0, reason: '$zoom');
          expect(
            session.standing.currentRow,
            const LaneRowAddress(a, 'opacity'),
            reason: '$zoom',
          );
          await tester.pumpWidget(const SizedBox());
        }
      });
    });
  }

  testWidgets("🎯it wears a run's tag's inks: dim, whole under the pointer, "
      'the accent while its list is up', (tester) async {
    await open(tester);
    final scheme = Theme.of(tester.element(letter('rotation'))).colorScheme;
    Color ink() => (tester
                .widget<CustomPaint>(
                  find.descendant(
                    of: letter('rotation'),
                    matching: find.byType(CustomPaint),
                  ),
                )
                .painter!
            as RunLetterPainter)
        .type
        .color!;
    expect(ink(), scheme.onSurfaceVariant.withValues(alpha: 0.65));
    final hand = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await hand.addPointer(location: tester.getCenter(letter('rotation')));
    addTearDown(hand.removePointer);
    await tester.pump();
    expect(ink(), textOnColor(scheme.surface));
    await hand.down(tester.getCenter(letter('rotation')));
    await hand.up();
    await tester.pumpAndSettle();
    expect(item('hold'), findsOneWidget);
    expect(ink(), scheme.primary);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(ink(), isNot(scheme.primary));
  });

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
    expect(at.top - none.top, moreOrLessEquals(5 * 24));
    await tap(tester, letter('rotation'));
    await tap(tester, item('text'));
    expect(tester.takeException(), isNull);
  });
}
