import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/models/track_matte.dart';
import 'package:anicel/src/services/editing/default_cut_helpers.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/timeline/layer_row_drag.dart';
import 'package:anicel/src/ui/timeline/timeline_orientation.dart';
import 'package:anicel/src/ui/widgets/answered_drag_chip.dart';
import 'package:anicel/src/ui/widgets/drag_chip.dart';
import 'package:anicel/src/ui/widgets/panel_flyout.dart';

import '../../helpers/named_finders.dart';
import '../../helpers/timeline_host.dart';

/// 🗣️fx-masks-and-mattes-Q4 (유저 2026-12-19): 「ae는 버튼 드래그해서 다른
/// 행에 두는식으로 마스크 연결 가능하잖아. 그거도 두고싶음. 즉 드래그랑 일반
/// 클릭(버튼 안에서 손 떼면?) 이렇게 두가지로」 — a row's matte button opens
/// its list when let go of inside, and drawn out of onto another row it is
/// shown through that one.
void main() {
  Layer row(String id, {TrackMatte? matte, bool visible = true}) => Layer(
    id: LayerId(id),
    name: id,
    frames: [Frame(id: FrameId('$id-1'), duration: 1)],
    timeline: {0: TimelineExposure.drawing(FrameId('$id-1'), length: 8)},
    matte: matte,
    isVisible: visible,
  );

  Future<EditorSessionManager> open(
    WidgetTester tester,
    List<Layer> layers, {
    TimelineOrientation orientation = TimelineOrientation.horizontal,
  }) => pumpTimelineHost(
    tester,
    Project(
      id: const ProjectId('p'),
      name: 'p',
      createdAt: DateTime.utc(2026, 12, 19),
      tracks: [
        Track(
          id: const TrackId('t'),
          name: 'V',
          cuts: [
            Cut(
              id: const CutId('c'),
              name: 'c',
              duration: 8,
              canvasSize: const CanvasSize(width: 640, height: 360),
              layers: [...layers, createCameraLayer(cutId: const CutId('c'))],
            ),
          ],
        ),
      ],
    ),
    orientation: orientation,
  );

  Layer layerOf(EditorSessionManager session, String id) =>
      session.requireActiveCut.layers.firstWhere(
        (layer) => layer.id == LayerId(id),
      );

  TrackMatte? matteOf(EditorSessionManager session, String id) =>
      layerOf(session, id).matte;

  Finder buttonOf(String id, {String surface = 'timeline'}) =>
      find.named('$surface-layer-matte-$id');

  Finder entry(String name, {String surface = 'timeline'}) =>
      find.byKey(ValueKey<String>('$surface-layer-matte-$name'));

  PanelFlyoutItem itemOf(WidgetTester tester, String name) =>
      tester.widget<PopupMenuItem<PanelFlyoutItem>>(entry(name)).value!;

  Future<void> openList(WidgetTester tester, String id) async {
    await tester.tap(buttonOf(id));
    await tester.pumpAndSettle();
  }

  Future<void> shut(WidgetTester tester) async {
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
  }

  /// The middle of row [id]'s name — where a hand lets go on a row.
  Offset onRow(WidgetTester tester, String id) =>
      tester.getCenter(find.named('timeline-rail-row-$id-row'));

  /// Picks [id]'s button up and takes it over [to], still held.
  Future<TestGesture> drawnOut(
    WidgetTester tester,
    String id,
    Offset to, {
    String surface = 'timeline',
  }) async {
    final gesture = await tester.startGesture(
      tester.getCenter(buttonOf(id, surface: surface)),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump(const Duration(milliseconds: 50));
    await gesture.moveTo(to);
    await tester.pump();
    await gesture.moveTo(to + const Offset(1, 1));
    await tester.pump();
    return gesture;
  }

  group('let go of inside, it opens its list', () {
    testWidgets('on the lift, not on the press — none first, then the rows '
        'with a picture as the stack has them, the one it is on lit', (
      tester,
    ) async {
      await open(tester, [row('c'), row('b'), row('a')]);
      final gesture = await tester.startGesture(tester.getCenter(buttonOf('b')));
      await tester.pumpAndSettle();
      expect(entry('none'), findsNothing, reason: 'the press opens nothing');
      await gesture.up();
      await tester.pumpAndSettle();

      expect(itemOf(tester, 'none').selected, isTrue);
      for (final other in const ['c', 'a']) {
        expect(itemOf(tester, 'row-$other').selected, isFalse, reason: other);
      }
      expect(entry('row-b'), findsNothing, reason: 'never through itself');
      expect(
        find.byWidgetPredicate(
          (widget) =>
              widget is PopupMenuItem<PanelFlyoutItem> &&
              (widget.value?.keyValue.startsWith('timeline-layer-matte-row-') ??
                  false),
        ),
        findsNWidgets(2),
        reason: 'the camera draws no picture to lend',
      );
      expect(
        tester.getTopLeft(entry('row-c')).dy,
        lessThan(tester.getTopLeft(entry('row-a')).dy),
        reason: 'the stack\'s order',
      );
    });

    testWidgets('a row picked is what it is shown through, that row\'s eye '
        'off in the same step; none lets go of it, the eye as it is', (
      tester,
    ) async {
      final session = await open(tester, [row('b'), row('a')]);
      final steps = session.historyManager.undoCount;

      await openList(tester, 'a');
      await tester.tap(entry('row-b'));
      await tester.pumpAndSettle();
      expect(matteOf(session, 'a'), const TrackMatte(row: LayerId('b')));
      expect(layerOf(session, 'b').isVisible, isFalse);
      expect(session.historyManager.undoCount, steps + 1);

      session.undo();
      await tester.pumpAndSettle();
      expect(matteOf(session, 'a'), isNull);
      expect(layerOf(session, 'b').isVisible, isTrue);

      session.redo();
      await tester.pumpAndSettle();
      await openList(tester, 'a');
      expect(itemOf(tester, 'row-b').selected, isTrue);
      expect(itemOf(tester, 'none').selected, isFalse);
      await tester.tap(entry('none'));
      await tester.pumpAndSettle();
      expect(matteOf(session, 'a'), isNull);
      expect(layerOf(session, 'b').isVisible, isFalse);
    });

    testWidgets('luminance and inverted are out on a row with no matte, and '
        'turn it on one that has', (tester) async {
      final session = await open(tester, [
        row('b', visible: false),
        row('a', matte: const TrackMatte(row: LayerId('b'))),
      ]);
      await openList(tester, 'b');
      expect(itemOf(tester, 'luminance').enabled, isFalse);
      expect(itemOf(tester, 'inverted').enabled, isFalse);
      await shut(tester);

      await openList(tester, 'a');
      await tester.tap(entry('luminance'));
      await tester.pumpAndSettle();
      expect(
        matteOf(session, 'a'),
        const TrackMatte(row: LayerId('b'), byLuminance: true),
      );
      await openList(tester, 'a');
      expect(itemOf(tester, 'inverted').checked, isFalse);
      await tester.tap(entry('inverted'));
      await tester.pumpAndSettle();
      expect(
        matteOf(session, 'a'),
        const TrackMatte(row: LayerId('b'), byLuminance: true, inverted: true),
      );
      await openList(tester, 'a');
      expect(itemOf(tester, 'inverted').checked, isTrue);
      await tester.tap(entry('luminance'));
      await tester.pumpAndSettle();
      expect(
        matteOf(session, 'a'),
        const TrackMatte(row: LayerId('b'), inverted: true),
      );
    });

    testWidgets('the row picked keeps how the last one was read', (
      tester,
    ) async {
      final session = await open(tester, [
        row('c'),
        row('b', visible: false),
        row(
          'a',
          matte: const TrackMatte(
            row: LayerId('b'),
            byLuminance: true,
            inverted: true,
          ),
        ),
      ]);
      await openList(tester, 'a');
      await tester.tap(entry('row-c'));
      await tester.pumpAndSettle();
      expect(
        matteOf(session, 'a'),
        const TrackMatte(row: LayerId('c'), byLuminance: true, inverted: true),
      );
    });

    testWidgets('it is lit on a row shown through another that is there', (
      tester,
    ) async {
      final session = await open(tester, [
        row('c', matte: const TrackMatte(row: LayerId('gone'))),
        row('b', visible: false),
        row('a', matte: const TrackMatte(row: LayerId('b'))),
      ]);
      Color? colourOf(String id) => tester
          .widget<Icon>(
            find.descendant(of: buttonOf(id), matching: find.byType(Icon)),
          )
          .color;
      final lit = Theme.of(tester.element(buttonOf('a'))).colorScheme.primary;
      expect(colourOf('a'), lit);
      expect(colourOf('b'), isNot(lit));
      expect(colourOf('c'), isNot(lit), reason: 'a row deleted is no matte');

      session.layerSwitches.setLayerMatteRow(const LayerId('a'), null);
      await tester.pump();
      expect(colourOf('a'), isNot(lit));
    });

    testWidgets('a row with no picture has none', (tester) async {
      final session = await open(tester, [row('a')]);
      final camera = session.requireActiveCut.layers.last;
      expect(buttonOf(camera.id.value), findsNothing);
      expect(buttonOf('a'), findsOneWidget);
    });
  });

  group('drawn out of, it links the row', () {
    testWidgets('to the row it is let go on, which lights while it is over '
        'it — one step, and no list', (tester) async {
      final session = await open(tester, [row('c'), row('b'), row('a')]);
      final steps = session.historyManager.undoCount;
      final inFlight = session.layerRowDragVerbs.inFlight;

      final gesture = await drawnOut(tester, 'a', onRow(tester, 'c'));
      expect(inFlight.value?.subject, const MatteLinkSubject());
      expect(inFlight.value?.onRowTarget, const LayerId('c'));
      await gesture.moveTo(onRow(tester, 'b'));
      await tester.pump();
      expect(inFlight.value?.onRowTarget, const LayerId('b'));
      expect(matteOf(session, 'a'), isNull, reason: 'nothing until let go');

      await gesture.up();
      await tester.pumpAndSettle();
      expect(matteOf(session, 'a'), const TrackMatte(row: LayerId('b')));
      expect(layerOf(session, 'b').isVisible, isFalse);
      expect(session.historyManager.undoCount, steps + 1);
      expect(inFlight.value, isNull);
      expect(entry('none'), findsNothing);
    });

    testWidgets('its own row, the camera\'s and anywhere off the rows take '
        'nothing and light nothing', (tester) async {
      final session = await open(tester, [row('b'), row('a')]);
      final camera = session.requireActiveCut.layers.last.id.value;
      final inFlight = session.layerRowDragVerbs.inFlight;
      for (final (where, to) in [
        ('its own row', onRow(tester, 'a')),
        ('the camera\'s', onRow(tester, camera)),
        ('off the rows', const Offset(900, 690)),
      ]) {
        final gesture = await drawnOut(tester, 'a', to);
        expect(inFlight.value, isNull, reason: where);
        await gesture.up();
        await tester.pumpAndSettle();
        expect(matteOf(session, 'a'), isNull, reason: where);
        expect(entry('none'), findsNothing, reason: where);
      }
    });

    testWidgets('the chip it carries says whether the row under it can lend',
        (tester) async {
      await open(tester, [row('b'), row('a')]);
      bool refused() => tester
          .widget<DragChip>(
            find.descendant(
              of: find.byType(AnsweredDragChip),
              matching: find.byType(DragChip),
            ),
          )
          .refused;
      final gesture = await drawnOut(tester, 'a', onRow(tester, 'b'));
      expect(refused(), isFalse);
      await gesture.moveTo(onRow(tester, 'a'));
      await tester.pump();
      expect(refused(), isTrue, reason: 'its own row');
      await gesture.moveTo(onRow(tester, 'b'));
      await tester.pump();
      expect(refused(), isFalse);
      await gesture.moveTo(const Offset(900, 690));
      await tester.pump();
      expect(refused(), isTrue, reason: 'off the rows');
      await gesture.up();
      await tester.pumpAndSettle();
    });

    testWidgets('brought back and let go of on the button it is neither: no '
        'link, no list — and the next press opens it', (tester) async {
      final session = await open(tester, [row('b'), row('a')]);
      final gesture = await drawnOut(tester, 'a', onRow(tester, 'b'));
      await gesture.moveTo(tester.getCenter(buttonOf('a')));
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();
      expect(matteOf(session, 'a'), isNull);
      expect(entry('none'), findsNothing);
      expect(layerOf(session, 'b').isVisible, isTrue);

      await openList(tester, 'a');
      expect(entry('none'), findsOneWidget);
    });

    testWidgets('a press that stays on the button is its press, however it '
        'trembles', (tester) async {
      await open(tester, [row('b'), row('a')]);
      final at = tester.getCenter(buttonOf('a'));
      final gesture = await tester.startGesture(
        at,
        kind: PointerDeviceKind.mouse,
      );
      await gesture.moveTo(at + const Offset(4, 3));
      await tester.pump();
      expect(find.byType(AnsweredDragChip), findsNothing);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(entry('none'), findsOneWidget);
    });
  });

  group('pressed among the selected rows it acts on them all', () {
    Future<EditorSessionManager> three(WidgetTester tester) async {
      final session = await open(tester, [
        row('m'),
        row('c'),
        row('b'),
        row('a'),
      ]);
      session.rowSelection.value = const [
        LayerRowAddress(LayerId('a')),
        LayerRowAddress(LayerId('b')),
      ];
      await tester.pump();
      return session;
    }

    testWidgets('a pick links each in one step', (tester) async {
      final session = await three(tester);
      final steps = session.historyManager.undoCount;
      await openList(tester, 'a');
      await tester.tap(entry('row-m'));
      await tester.pumpAndSettle();
      for (final id in const ['a', 'b']) {
        expect(
          matteOf(session, id),
          const TrackMatte(row: LayerId('m')),
          reason: id,
        );
      }
      expect(matteOf(session, 'c'), isNull);
      expect(session.historyManager.undoCount, steps + 1);
      session.undo();
      await tester.pumpAndSettle();
      expect([matteOf(session, 'a'), matteOf(session, 'b')], [null, null]);
      expect(layerOf(session, 'm').isVisible, isTrue);
    });

    testWidgets('a drag carries each, says each at the pointer, and links '
        'each', (tester) async {
      final session = await three(tester);
      final gesture = await drawnOut(tester, 'b', onRow(tester, 'm'));
      final chip = find.byType(AnsweredDragChip);
      for (final id in const ['a', 'b']) {
        expect(
          find.descendant(of: chip, matching: find.text(id)),
          findsOneWidget,
          reason: id,
        );
      }
      await gesture.up();
      await tester.pumpAndSettle();
      for (final id in const ['a', 'b']) {
        expect(matteOf(session, id)?.row, const LayerId('m'), reason: id);
      }
    });

    testWidgets('linked to one of themselves, that one is left out of it', (
      tester,
    ) async {
      final session = await three(tester);
      await openList(tester, 'a');
      await tester.tap(entry('row-b'));
      await tester.pumpAndSettle();
      expect(matteOf(session, 'a')?.row, const LayerId('b'));
      expect(matteOf(session, 'b'), isNull);
    });
  });

  group('the x-sheet\'s column head', () {
    testWidgets('opens the same list and picks the same way', (tester) async {
      final session = await open(
        tester,
        [row('b'), row('a')],
        orientation: TimelineOrientation.vertical,
      );
      await tester.tap(buttonOf('a', surface: 'xsheet'));
      await tester.pumpAndSettle();
      await tester.tap(entry('row-b', surface: 'xsheet'));
      await tester.pumpAndSettle();
      expect(matteOf(session, 'a')?.row, const LayerId('b'));
    });

    testWidgets('and is drawn out of onto another column', (tester) async {
      final session = await open(
        tester,
        [row('b'), row('a')],
        orientation: TimelineOrientation.vertical,
      );
      final gesture = await drawnOut(
        tester,
        'a',
        tester.getCenter(buttonOf('b', surface: 'xsheet')),
        surface: 'xsheet',
      );
      expect(
        session.layerRowDragVerbs.inFlight.value?.onRowTarget,
        const LayerId('b'),
      );
      await gesture.up();
      await tester.pumpAndSettle();
      expect(matteOf(session, 'a')?.row, const LayerId('b'));
    });
  });
}
