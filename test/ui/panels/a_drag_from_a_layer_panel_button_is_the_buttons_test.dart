import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/app_input_settings.dart';
import 'package:anicel/src/models/cel_layers.dart';
import 'package:anicel/src/models/cel_layers_edited.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart' show celsFirstShownIn;
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/input/value_control_pointers.dart';
import 'package:anicel/src/ui/panels/layers_panel.dart';
import 'package:anicel/src/ui/panels/layers_panel_view.dart';
import 'package:anicel/src/ui/session/tab_rail_wiring.dart';
import 'package:anicel/src/ui/theme/app_theme.dart';
import 'package:anicel/src/ui/timeline/layer_label_controls.dart'
    show
        LayerVisibilityToggleButton,
        layerLabelSlotWidth,
        layerLaneToggleSlotWidth,
        layerSectionLabelSlotWidth,
        layerTimesheetSlotWidth;
import 'package:anicel/src/ui/timeline/row_control_surface.dart';

import '../../helpers/a_session_of_painted_rows.dart' show drawingRow;
import '../../helpers/named_finders.dart';
import '../../helpers/text_finders.dart';

/// 🚨F-760 (유저 2027-01-01): 「분명 버튼에서 시작된 조작은 그 버튼것이라고,
/// 그거로 스크롤 발생하지않게하라고 강한클레임걸라고 하지않았나? 레이어패널
/// 전혀 그거 안지켜져있는데. 왜 타임라인거 그대로 안쓰는건지 도대체.」
///
/// Every kind of line the layer panel has, every filled slot on it — whatever
/// a slot holds ([RowControlSurface], the one builder's mark) —, every device
/// and every way a hand can pull: the list stands still under it, and what is
/// pressed hears the press, as on the timeline's rail.
void main() {
  tearDown(debugClearValueControlPointers);
  setUp(() {
    AppInput.settings.value = AppInputSettings.testCorpusBaseline.copyWith(
      touchDragOneFinger: CanvasTouchDragAction.navigate,
    );
  });
  tearDown(() {
    AppInput.settings.value = AppInputSettings.testCorpusBaseline;
  });

  late EditorSessionManager session;
  late LayerId row;
  late FrameId cel;

  Frame held() => session.layerById(row)!.frameById(cel)!;

  /// The panel with the cels listed or not, a list of rows too long for it,
  /// [row] near its top: its cel holds a folder, over the layer in it and
  /// the one under it. Scrolled a little, so it can go either way.
  Future<ScrollPosition> pump(
    WidgetTester tester, {
    required bool allCels,
    LayersPanelPictures pictures = LayersPanelPictures.none,
  }) async {
    session = EditorSessionManager(initialProject: createDefaultProject());
    addTearDown(session.dispose);
    for (var at = 0; at < 20; at += 1) {
      drawingRow(session, const []);
    }
    row = drawingRow(session, const [4]);
    session.selectFrameIndex(0);
    cel = celsFirstShownIn(session.layerById(row)!).first.cel;
    session.celLayers.add(row, cel);
    session.celLayers.folder(
      [(row: row, cel: cel, at: const [1])],
      laying: laidPlain,
    );
    for (var at = 0; at < 3; at += 1) {
      drawingRow(session, const []);
    }
    await tester.binding.setSurfaceSize(const Size(620, 420));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: Material(
          child: ListenableBuilder(
            listenable: Listenable.merge([
              session,
              session.railView.drawn,
              session.panelViews.shutInnerLayers,
              session.panelViews.shutCels,
            ]),
            builder: (context, _) => LayersPanel(
              session: session,
              rail: TabRailWiring.of(session),
              view: LayersPanelView(
                allCels: allCels,
                pictures: pictures,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final list = tester
        .state<ScrollableState>(find.byType(Scrollable).first)
        .position;
    expect(list.maxScrollExtent, greaterThan(200), reason: 'premise');
    list.jumpTo(50);
    await tester.pumpAndSettle();
    return list;
  }

  /// Brings the line [name] into the middle of [list], where a hand reaches
  /// it and the list can go either way.
  Future<void> bring(
    WidgetTester tester,
    ScrollPosition list,
    String name,
  ) async {
    // Built only near where the list stands.
    for (
      var at = 0.0;
      find.named(name).evaluate().isEmpty && at < list.maxScrollExtent;
      at += 150
    ) {
      list.jumpTo(at);
      await tester.pumpAndSettle();
    }
    await Scrollable.ensureVisible(
      tester.element(find.named(name)),
      alignment: 0.5,
    );
    await tester.pumpAndSettle();
    expect(find.named(name).hitTestable(), findsOneWidget, reason: 'premise');
    expect(list.pixels, greaterThan(30), reason: 'premise: up');
    expect(list.extentAfter, greaterThan(30), reason: 'premise: down');
  }

  /// The kinds of line, by the name of one, and how many slots of it hold
  /// something: the layer's row and a cel's stand a plate or a label first.
  final lines = <String, ({bool allCels, String Function() name})>{
    'a layer\'s row': (
      allCels: false,
      name: () => 'layers-layer-row-$row',
    ),
    'a cel\'s line': (allCels: true, name: () => 'layers-cel-row-$row-$cel'),
    'a folder\'s line': (
      allCels: false,
      name: () => 'layers-cel-row-$row-$cel-1',
    ),
    'a layer\'s line, in a folder': (
      allCels: false,
      name: () => 'layers-cel-row-$row-$cel-1-0',
    ),
  };

  /// The names of what the slots of [line] hold, each of its own kind.
  List<String> controlsOn(WidgetTester tester, Finder line) => [
    for (final slot in find
        .descendant(of: line, matching: find.bySubtype<RowControlSurface>())
        .evaluate())
      ..._namesIn(slot),
  ];

  Future<void> pull(
    WidgetTester tester,
    Offset from,
    PointerDeviceKind kind,
    Offset step,
  ) async {
    final hand = await tester.startGesture(from, kind: kind);
    await tester.pump(const Duration(milliseconds: 16));
    for (var at = 0; at < 4; at += 1) {
      await hand.moveBy(step);
      await tester.pump(const Duration(milliseconds: 16));
    }
    await hand.up();
    await tester.pumpAndSettle();
    // A chip's menu, where the press opened one.
    tester
        .state<NavigatorState>(find.byType(Navigator).first)
        .popUntil((route) => route.isFirst);
    await tester.pumpAndSettle();
  }

  const ways = {
    'up': Offset(0, -12),
    'down': Offset(0, 12),
    'left': Offset(-12, 0),
    'right': Offset(12, 0),
  };

  for (final MapEntry(key: kind, value: line) in lines.entries) {
    for (final device in const [
      PointerDeviceKind.mouse,
      PointerDeviceKind.stylus,
      PointerDeviceKind.touch,
    ]) {
      testWidgets('🚨$kind, ${device.name}: a pull from anything it holds '
          'scrolls nothing', (tester) async {
        final list = await pump(tester, allCels: line.allCels);
        await bring(tester, list, line.name());
        final stood = list.pixels;
        final controls = controlsOn(tester, find.named(line.name()));
        expect(
          controls,
          containsAll([
            for (final has in const [
              'visibility',
              'opacity',
              'blend-step-up',
              'blend',
            ])
              contains(has),
          ]),
          reason: 'premise: its controls are found',
        );
        final moved = <String>[];
        for (final control in controls) {
          for (final MapEntry(key: way, value: step) in ways.entries) {
            final at = find.named(control);
            expect(at, findsOneWidget, reason: 'premise: $control');
            await pull(tester, tester.getCenter(at), device, step);
            if (list.pixels != stood) moved.add('$control $way');
            // A twirl's column swept shuts what the hand passed.
            session.panelViews
              ..shutInnerLayers.value = const {}
              ..shutCels.value = const {};
            list.jumpTo(stood);
            await tester.pumpAndSettle();
          }
        }
        expect(moved, isEmpty);
      });
    }

    testWidgets('🚨$kind: its eye hears the press, before the hand is up', (
      tester,
    ) async {
      final list = await pump(tester, allCels: line.allCels);
      await bring(tester, list, line.name());
      List<bool> eyes() => [
        session.layerById(row)!.isVisible,
        held().layers.laying.isVisible,
        held().layers.nodeAt(const [1])!.laying.isVisible,
        held().layers.nodeAt(const [1, 0])!.laying.isVisible,
      ];
      final before = eyes();
      final eye = controlsOn(
        tester,
        find.named(line.name()),
      ).firstWhere((name) => name.contains('visibility'));
      final hand = await tester.startGesture(tester.getCenter(find.named(eye)));
      await tester.pump();
      final pressed = eyes();
      await hand.up();
      await tester.pumpAndSettle();
      expect(pressed, isNot(before));
      expect(eyes(), pressed, reason: 'and the lift nothing more');
    });
  }

  // Asked by 검증/메인PC (2027-01-01): a list let go of runs on, and what
  // comes under the finger that stops it was not pressed.
  testWidgets('a finger that stops the flung list turns no eye, on a layer\'s '
      'row and on a line under one alike', (tester) async {
    for (final kind in ['layers-layer-', 'layers-cel-']) {
      final list = await pump(tester, allCels: true);
      final eyes = [
        for (final layer in session.layers) layer.isVisible,
        held().layers.laying.isVisible,
      ];
      await tester.fling(
        find.byType(LayersPanel),
        const Offset(0, -120),
        1200,
      );
      await tester.pump(const Duration(milliseconds: 40));
      final ran = list.pixels;
      await tester.pump(const Duration(milliseconds: 40));
      expect(list.pixels, greaterThan(ran), reason: 'premise: it runs on');
      final eye = find.byWidgetPredicate(
        (it) =>
            it is LayerVisibilityToggleButton &&
            it.name.startsWith('${kind}visibility'),
      );
      final shown = tester.getRect(find.byType(LayersPanel));
      final under = [
        for (final element in eye.evaluate())
          tester.getCenter(find.byWidget(element.widget)),
      ].firstWhere(shown.deflate(30).contains);
      final hand = await tester.startGesture(under);
      await tester.pump(const Duration(milliseconds: 16));
      final stopped = list.pixels;
      await tester.pump(const Duration(milliseconds: 80));
      expect(list.pixels, stopped);
      await hand.up();
      await tester.pumpAndSettle();
      expect([
        for (final layer in session.layers) layer.isVisible,
        held().layers.laying.isVisible,
      ], eyes);
      await tester.pumpWidget(const SizedBox.shrink());
    }
  });

  // 🗣️F-760 (유저 2027-01-01): 「어떤때는 레이어 드래그시작하고, 일반적으로는
  // 패널 스크롤되고 이러니까」 — a drag begun on a line's name has one answer
  // to a device, however fast the hand goes and whichever way first: the
  // pen's and the mouse's is the line's, a finger's the list's.
  for (final pictures in LayersPanelPictures.values) {
    for (final device in const [
      PointerDeviceKind.mouse,
      PointerDeviceKind.stylus,
      PointerDeviceKind.touch,
    ]) {
      testWidgets('🚨a drag begun on a name, ${device.name}, ${pictures.name} '
          'pictures: one answer on every kind of line, slow or quick, every '
          'way', (tester) async {
        final heard = <String, String>{};
        for (final MapEntry(key: kind, value: line) in lines.entries) {
          final list = await pump(
            tester,
            allCels: line.allCels,
            pictures: pictures,
          );
          await bring(tester, list, line.name());
          final stood = list.pixels;
          for (final MapEntry(key: way, value: step) in ways.entries) {
            for (final (speed, px) in const [('slow', 0.25), ('quick', 2.0)]) {
              list.jumpTo(stood);
              await tester.pumpAndSettle();
              final name = find
                  .descendant(
                    of: find.named(line.name()),
                    matching: find.anyText(),
                  )
                  .first;
              final hand = await tester.startGesture(
                tester.getCenter(name),
                kind: device,
              );
              await tester.pump(const Duration(milliseconds: 16));
              for (var at = 0; at < 4 / px; at += 1) {
                await hand.moveBy(step * px);
                await tester.pump(const Duration(milliseconds: 16));
              }
              final scrolled = list.pixels != stood;
              final taken =
                  session.rowSelectionVerbs.rowSelection.value.isNotEmpty;
              await hand.up();
              await tester.pumpAndSettle();
              session.clearTimelineSelections();
              await tester.pumpAndSettle();
              heard['$kind $way $speed'] = switch ((scrolled, taken)) {
                (true, false) => 'the list',
                (false, true) => 'the line',
                (false, false) => 'nothing',
                (true, true) => 'both',
              };
            }
          }
          await tester.pumpWidget(const SizedBox.shrink());
        }
        for (final MapEntry(:key, :value) in heard.entries) {
          final sideways = key.contains('left') || key.contains('right');
          expect(
            value,
            device == PointerDeviceKind.touch
                ? (sideways ? 'nothing' : 'the list')
                : 'the line',
            reason: '$key of $heard',
          );
        }
      });
    }
  }

  testWidgets('⛔CONTROL — a finger pulled off the buttons scrolls the list, '
      'from a layer\'s row and from a line under it', (tester) async {
    final list = await pump(tester, allCels: false);
    for (final (line, name, off) in [
      ('layers-layer-row-$row', 'layers-layer-name-$row', Offset.zero),
      // Its sheet's slot, which stands empty on a line under a layer.
      (
        'layers-cel-row-$row-$cel-0',
        'layers-cel-row-$row-$cel-0',
        const Offset(
          layerSectionLabelSlotWidth +
              layerLabelSlotWidth +
              layerLaneToggleSlotWidth +
              layerTimesheetSlotWidth / 2,
          0,
        ),
      ),
    ]) {
      await bring(tester, list, line);
      final at = tester.getRect(find.named(name));
      final from = off == Offset.zero ? at.center : at.centerLeft + off;
      final stood = list.pixels;
      await pull(
        tester,
        from,
        PointerDeviceKind.touch,
        const Offset(0, -12),
      );
      expect(list.pixels, greaterThan(stood));
      list.jumpTo(stood);
      await tester.pumpAndSettle();
    }
  });
}

/// The names inside [slot] — what the controls in it are called.
List<String> _namesIn(Element slot) {
  final names = <String>{};
  void visit(Element element) {
    if (nameOf(element) case final name?) names.add(name);
    element.visitChildren(visit);
  }

  slot.visitChildren(visit);
  return [...names];
}
