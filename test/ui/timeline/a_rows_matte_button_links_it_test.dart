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
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/theme/app_theme.dart';
import 'package:anicel/src/ui/timeline/collapsed_row_overlay.dart';
import 'package:anicel/src/ui/timeline/axis_turn.dart' show offsetAlong;
import 'package:anicel/src/ui/timeline/layer_matte_button.dart';
import 'package:anicel/src/ui/timeline/layer_rail_window.dart';
import 'package:anicel/src/ui/timeline/layer_row_drag.dart';
import 'package:anicel/src/ui/timeline/timeline_orientation.dart';
import 'package:anicel/src/ui/widgets/drag_chip.dart';
import 'package:anicel/src/ui/widgets/drag_link.dart';
import 'package:anicel/src/ui/widgets/drop_verdict.dart';
import 'package:anicel/src/ui/widgets/panel_flyout.dart';

import '../../helpers/named_finders.dart';
import '../../helpers/text_finders.dart';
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

  Project projectOf(List<Layer> layers) => Project(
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
  );

  Future<EditorSessionManager> open(
    WidgetTester tester,
    List<Layer> layers, {
    TimelineOrientation orientation = TimelineOrientation.horizontal,
  }) => pumpTimelineHost(
    tester,
    projectOf(layers),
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

  /// The line the drag shows.
  final line = find.byType(DragLink);
  ({List<Offset> from, Offset to, Color color}) lines(WidgetTester tester) =>
      tester.renderObject<RenderDragLink>(line).debugLines;

  /// That the drag's lines start in the middle of [ids]' buttons, as each
  /// stands now, and end at [at].
  void expectDrawnFrom(
    WidgetTester tester,
    List<String> ids,
    Offset at, {
    String surface = 'timeline',
    String? reason,
    double within = 0.01,
  }) {
    final drawn = lines(tester);
    expect(drawn.from, hasLength(ids.length), reason: reason);
    for (final id in ids) {
      final button = tester.getCenter(buttonOf(id, surface: surface));
      expect(
        drawn.from.any((start) => (start - button).distance < within),
        isTrue,
        reason: '$id at $button in ${drawn.from} ${reason ?? ''}',
      );
    }
    expect((drawn.to - at).distance, lessThan(0.01), reason: reason);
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

    // 🗣️F-734 (유저 2026-12-20): 「현재 레이어를 그랩카드ui로서 집는데,
    // 그게아니라 ae처럼 커서까지 그냥 직선으로 이어서 뭔가 이어진다는 느낌
    // 내도록」.
    testWidgets('🎯by a line from the middle of its button to the pointer, '
        'wherever that goes, and no card — gone as it is let go', (
      tester,
    ) async {
      await open(tester, [row('b'), row('a')]);
      final gesture = await drawnOut(tester, 'a', onRow(tester, 'b'));
      expect(find.byType(DragChip), findsNothing);
      for (final to in [
        onRow(tester, 'b'),
        const Offset(900, 690),
        const Offset(1390, 5),
      ]) {
        await gesture.moveTo(to);
        await tester.pump();
        expectDrawnFrom(tester, ['a'], to);
        // As a paint that stands it at [place] draws it.
        const place = Offset(7, 11);
        final drawn = TestRecordingCanvas();
        final link = tester.renderObject<RenderDragLink>(line)
          ..paint(TestRecordingPaintingContext(drawn), place);
        final call = drawn.invocations.single.invocation;
        expect(call.memberName, #drawLine);
        expect(call.positionalArguments.take(2), [
          place + link.globalToLocal(tester.getCenter(buttonOf('a'))),
          place,
        ]);
      }
      await gesture.up();
      await tester.pump();
      expect(line, findsNothing);
      await tester.pumpAndSettle();
    });

    testWidgets('the line\'s colour says whether the row under it can lend', (
      tester,
    ) async {
      await open(tester, [row('b'), row('a')]);
      final lent = Theme.of(tester.element(buttonOf('a'))).colorScheme.primary;
      final gesture = await drawnOut(tester, 'a', onRow(tester, 'b'));
      for (final (where, to, color) in [
        ('a row that can', onRow(tester, 'b'), lent),
        ('its own row', onRow(tester, 'a'), AppColors.danger),
        ('a row that can, again', onRow(tester, 'b'), lent),
        ('off the rows', const Offset(900, 690), AppColors.danger),
      ]) {
        await gesture.moveTo(to);
        await tester.pump();
        expect(lines(tester).color, color, reason: where);
      }
      // The answer alone, the pointer still.
      DropVerdictScope.maybeOf(tester.element(buttonOf('a')))!.value = true;
      expect(tester.renderObject(line).debugNeedsPaint, isTrue);
      expect(lines(tester).color, lent);
      await gesture.up();
      await tester.pumpAndSettle();
    });

    for (final (turned, surface) in const [
      (TimelineOrientation.horizontal, 'timeline'),
      (TimelineOrientation.vertical, 'xsheet'),
    ]) {
      testWidgets('🚨scrolled under a pointer that stands still, the line '
          'still starts at the button — and where it would be, once its row '
          'is not built ($surface)', (tester) async {
        await open(
          tester,
          [for (var index = 0; index < 60; index += 1) row('r$index')],
          orientation: turned,
        );
        // Drawn out of a row that stands in the middle of the view.
        final home = tester.getRect(find.byType(Scaffold));
        final id = [
          for (var index = 0; index < 60; index += 1) 'r$index',
        ].firstWhere((id) {
          final button = buttonOf(id, surface: surface);
          return button.evaluate().isNotEmpty &&
              button.hitTestable().evaluate().isNotEmpty &&
              (tester.getCenter(button) - home.center).distance < 500;
        });
        final out = home.bottomRight - const Offset(20, 10);
        final gesture = await drawnOut(tester, id, out, surface: surface);
        expectDrawnFrom(
          tester,
          [id],
          out + const Offset(1, 1),
          surface: surface,
        );

        final axis = turned == TimelineOrientation.horizontal
            ? Axis.vertical
            : Axis.horizontal;
        final rows = Scrollable.of(
          tester.element(buttonOf(id, surface: surface)),
          axis: axis,
        ).position;
        final stood = lines(tester).from.single;
        final from = rows.pixels;
        final render = tester.renderObject<RenderDragLink>(line);
        for (final to in [
          rows.maxScrollExtent,
          rows.minScrollExtent,
          rows.maxScrollExtent / 2,
        ]) {
          rows.jumpTo(to);
          expect(render.debugNeedsPaint, isTrue, reason: 'told of the scroll');
          await tester.pump();
          final gone = to - from;
          expect(
            (lines(tester).from.single -
                    (stood - offsetAlong(axis, along: gone, across: 0)))
                .distance,
            lessThan(0.01),
            reason: 'scrolled $gone',
          );
        }
        if (turned == TimelineOrientation.horizontal) {
          rows.jumpTo(
            from > rows.maxScrollExtent / 2 ? 0 : rows.maxScrollExtent,
          );
          await tester.pump();
          expect(
            buttonOf(id),
            findsNothing,
            reason: '⛔premise: so far out, its row is not built',
          );
          expect(lines(tester).from, hasLength(1));
        }
        await gesture.up();
        await tester.pumpAndSettle();
      });
    }

    for (final (turned, surface) in const [
      (TimelineOrientation.horizontal, 'timeline'),
      (TimelineOrientation.vertical, 'xsheet'),
    ]) {
      testWidgets('🚨pushed along in its rail\'s window by a notch under a '
          'pointer that stands still, the line still starts at the button '
          '($surface)', (tester) async {
        await open(tester, [row('a'), row('b')], orientation: turned);
        final window = tester.widget<LayerRailWindow>(
          find
              .ancestor(
                of: buttonOf('a', surface: surface),
                matching: find.byType(LayerRailWindow),
              )
              .first,
        );
        // Shorter than the rail, so that there is somewhere to push it.
        window.rail.value = window.naturalExtent - 40;
        await tester.pump();
        final over = tester.getCenter(buttonOf('b', surface: surface));
        final gesture = await drawnOut(tester, 'a', over, surface: surface);
        final at = over + const Offset(1, 1);
        expectDrawnFrom(tester, ['a'], at, surface: surface);
        final stood = lines(tester).from.single;
        final render = tester.renderObject<RenderDragLink>(line);
        expect(render.debugNeedsPaint, isFalse);

        final notch = offsetAlong(window.axis, along: 30, across: 0);
        await tester.sendEventToBinding(
          TestPointer(9, PointerDeviceKind.mouse).hover(at),
        );
        await tester.sendEventToBinding(
          PointerScrollEvent(position: at, scrollDelta: notch),
        );
        expect(window.rail.offset.value, 30, reason: '⛔premise: pushed');
        expect(render.debugNeedsPaint, isTrue, reason: 'told of the push');
        await tester.pump();
        expect(
          (lines(tester).from.single - (stood - notch)).distance,
          lessThan(0.01),
        );
        expectDrawnFrom(tester, ['a'], at, surface: surface);
        await gesture.up();
        await tester.pumpAndSettle();
      });
    }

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
      expect(line, findsNothing);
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

    testWidgets('a drag draws a line from the button of each, a big row\'s '
        'where it is, and links each', (tester) async {
      final session = await three(tester);
      session.railView.bigRowIds.value = {const LayerId('b')};
      await tester.pumpAndSettle();
      final to = onRow(tester, 'm');
      for (final pressed in const ['b', 'a']) {
        final gesture = await drawnOut(tester, pressed, to);
        expectDrawnFrom(
          tester,
          const ['a', 'b'],
          to + const Offset(1, 1),
          reason: 'pressed on $pressed',
          // A big row's first line is half a pixel off a row's own.
          within: 1,
        );
        await gesture.moveTo(const Offset(900, 690));
        await gesture.up();
        await tester.pumpAndSettle();
      }
      final gesture = await drawnOut(tester, 'b', to);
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

  // 🗣️F-734 (유저 2026-12-20): 「그리고 트랙매트 반전시 버튼 아이콘도
  // 반전(강조색부분이 왼쪽인데, 오른쪽으로 둔다던가? …)으로 바꼈으면좋겟음」.
  group('the glyph has its lit half on the other side', () {
    /// Whether the glyph under [button] is drawn mirrored.
    bool mirroredIn(WidgetTester tester, Finder button) {
      final glyph = tester.renderObject(
        find.descendant(
          of: find.descendant(
            of: button,
            matching: find.byType(Icon),
          ),
          matching: find.anyRichText(),
        ),
      );
      return glyph.getTransformTo(null).storage[0] < 0;
    }

    /// Whether [id]'s glyph is drawn mirrored.
    bool mirrored(WidgetTester tester, String id, String surface) =>
        mirroredIn(tester, buttonOf(id, surface: surface));

    for (final (turned, surface) in const [
      (TimelineOrientation.horizontal, 'timeline'),
      (TimelineOrientation.vertical, 'xsheet'),
    ]) {
      testWidgets('while the matte is inverted, as the list turns it '
          '($surface)', (tester) async {
        await open(
          tester,
          [
            row('b', visible: false),
            row('a', matte: const TrackMatte(row: LayerId('b'))),
          ],
          orientation: turned,
        );
        for (final turnedOver in const [true, false, true]) {
          await tester.tap(buttonOf('a', surface: surface));
          await tester.pumpAndSettle();
          await tester.tap(entry('inverted', surface: surface));
          await tester.pumpAndSettle();
          expect(mirrored(tester, 'a', surface), turnedOver);
          expect(mirrored(tester, 'b', surface), isFalse);
        }
        expect(
          find.descendant(
            of: buttonOf('b', surface: surface),
            matching: find.byIcon(layerMatteIcon),
          ),
          findsOneWidget,
          reason: 'a row with none wears the two halves\' edges',
        );
        expect(
          tester.getCenter(
            find.descendant(
              of: buttonOf('a', surface: surface),
              matching: find.byIcon(Icons.contrast),
            ),
          ),
          offsetMoreOrLessEquals(
            tester.getCenter(buttonOf('a', surface: surface)),
            epsilon: 0.01,
          ),
          reason: 'turned where it stands',
        );
      });
    }

    testWidgets('and on the folded panel\'s row, which is the rail\'s own', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1500, 1000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(
          home: HomePage(
            initialProject: projectOf([
              row('b', visible: false),
              row(
                'a',
                matte: const TrackMatte(row: LayerId('b'), inverted: true),
              ),
            ]),
          ),
        ),
      );
      await tester.pumpAndSettle();
      tester
          .widget<EditorWorkspace>(find.byType(EditorWorkspace))
          .session
          .selectLayer(const LayerId('a'));
      await tester.pumpAndSettle();
      await tester.drag(
        find.byKey(const ValueKey<String>('dock-resize-bottom')),
        const Offset(0, -420),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey<String>('floating-bottom-collapse')),
      );
      await tester.pumpAndSettle();
      final folded = find.byType(CollapsedRowOverlay);
      expect(folded, findsOneWidget, reason: 'CONTROL: the folded row is up');
      expect(mirroredIn(tester, folded), isTrue);
    });

    testWidgets('⛔not for a matte whose row is gone', (tester) async {
      await open(tester, [
        row(
          'a',
          matte: const TrackMatte(row: LayerId('gone'), inverted: true),
        ),
      ]);
      expect(mirrored(tester, 'a', 'timeline'), isFalse);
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
      expectDrawnFrom(
        tester,
        ['a'],
        tester.getCenter(buttonOf('b', surface: 'xsheet')) +
            const Offset(1, 1),
        surface: 'xsheet',
      );
      await gesture.up();
      await tester.pumpAndSettle();
      expect(matteOf(session, 'a')?.row, const LayerId('b'));
    });
  });
}
