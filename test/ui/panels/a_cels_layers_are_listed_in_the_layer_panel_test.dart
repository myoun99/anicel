import 'dart:collection';

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/cel_layers.dart';
import 'package:anicel/src/models/cel_layers_edited.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_blend_mode.dart';
import 'package:anicel/src/models/layer_color.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/ui/dialogs/rename_frame_dialog.dart';
import 'package:anicel/src/ui/dialogs/rename_layer_dialog.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/panels/inner_layer_carry.dart';
import 'package:anicel/src/ui/panels/inner_layer_hands.dart';
import 'package:anicel/src/ui/panels/layer_cel_row.dart';
import 'package:anicel/src/ui/panels/layer_panel_lines.dart';
import 'package:anicel/src/ui/panels/layers_panel.dart';
import 'package:anicel/src/ui/panels/layers_panel_view.dart';
import 'package:anicel/src/ui/playback/canvas_playback_controller.dart'
    show PlaybackScope;
import 'package:anicel/src/ui/session/tab_rail_wiring.dart';
import 'package:anicel/src/ui/text/app_strings.dart' show AppText;
import 'package:anicel/src/ui/text/model_vocabulary.dart' show CelLayerNodeWords;
import 'package:anicel/src/ui/theme/app_theme.dart';
import 'package:anicel/src/ui/timeline/layer_color_window.dart'
    show LayerColorHand;
import 'package:anicel/src/ui/timeline/layer_name_commands.dart'
    show deleteRowSelectionWithDialog;
import 'package:anicel/src/ui/timeline/layer_rail_columns.dart'
    show LayerFoldTwirl;
import 'package:anicel/src/ui/timeline/toolbar_panel_context.dart';
import 'package:anicel/src/ui/widgets/drag_chip.dart';
import 'package:anicel/src/ui/widgets/panel_flyout.dart' show PanelFlyoutItem;

import '../../helpers/a_canvas_whose_frame_is_told.dart';
import '../../helpers/a_session_of_painted_rows.dart'
    show drawingRow, mirrorsOn;
import '../../helpers/named_finders.dart';
import '../../helpers/number_pad_keyboard.dart';
import '../../helpers/pill_row_clipboard.dart' show linkDuplicateActiveRow;
import '../../helpers/reference_to.dart';
import '../../helpers/text_finders.dart';
import '../../helpers/two_linked_cuts.dart';

/// 🗣️유저 2026-12-29 (card a-cel-holds-layers-of-its-own): the layers a cel
/// holds stand under it in the layer panel, each with an eye, a strength and
/// a blend of its own, and the cel's own row wears them too.
void main() {
  const none = LayersPanelPictures.none;
  const now = LayersPanelView(pictures: none);
  const all = LayersPanelView(allCels: true, pictures: none);

  late EditorSessionManager session;
  late LayerId row;
  late List<FrameId> cels;

  setUp(() {
    session = EditorSessionManager(initialProject: createDefaultProject());
    row = drawingRow(session, const [4]);
    cels = [
      for (final shown in celsFirstShownIn(session.layerById(row)!)) shown.cel,
    ];
    session.selectFrameIndex(0);
  });
  tearDown(() => session.dispose());

  test('🚨a cel laid in one of two linked cuts only is no line of the other '
      'cut\'s, whichever cels are listed, and stands nowhere in it '
      '(F-765-Q13)', () {
    final t = TwoLinkedCuts();
    final s = t.s;
    List<FrameId> listed(CutId cut, LayersPanelView view) => [
      for (final shown in LayerPanelList(s, view).celsOf(t.rowOf(cut)))
        shown.cel,
    ];
    s.selectCut(TwoLinkedCuts.one);
    expect(listed(TwoLinkedCuts.one, all), [t.cel], reason: 'premise');
    s.deleteCelNodes([(row: t.row, cel: t.cel, at: const [])]);

    expect(
      t.rowOf(TwoLinkedCuts.one).frameById(t.cel),
      isNotNull,
      reason: 'premise: in the bank the two share',
    );
    for (var at = 0; at < s.requireActiveCut.duration; at += 1) {
      s
        ..selectFrameIndex(at)
        ..selectLayer(t.row);
      expect(listed(TwoLinkedCuts.one, all), isEmpty);
      expect(listed(TwoLinkedCuts.one, now), isEmpty);
      expect(LayerPanelList(s, all).standNow().cel, isNull);
    }
    s.selectCut(t.two);
    expect(listed(t.two, all), [t.cel]);
  });

  Frame cel(int index) => session.layerById(row)!.frameById(cels[index])!;

  Future<ValueNotifier<LayersPanelView>> pump(
    WidgetTester tester,
    LayersPanelView view,
  ) async {
    final shown = ValueNotifier(view);
    addTearDown(shown.dispose);
    await tester.binding.setSurfaceSize(const Size(800, 600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: Material(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Align(child: innerLayerPill(session)),
              Expanded(
                child: ListenableBuilder(
                  listenable: Listenable.merge([
                    session,
                    session.railView.drawn,
                    shown,
                  ]),
                  builder: (context, _) => LayersPanel(
                    session: session,
                    rail: TabRailWiring.of(session),
                    view: shown.value,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return shown;
  }

  Finder lineAt(int celIndex, [List<int> at = const []]) =>
      find.named(['layers-cel-row-$row-${cels[celIndex]}', ...at].join('-'));

  /// The names of the lines under the layer, top to bottom.
  /// The names of the cels' lines and of what is in them, top to bottom.
  List<String> lines(WidgetTester tester) => [
    for (final line in [
      for (final element in find.byType(LayerCelRow).evaluate())
        if ((element.widget as LayerCelRow).face case final face
            when face.cel != null)
          (
            top: tester.getTopLeft(find.byWidget(element.widget)).dy,
            name: face.nameOf(),
          ),
    ]..sort((a, b) => a.top.compareTo(b.top)))
      line.name,
  ];

  bool stoodAt(WidgetTester tester, Finder line) => tester
      .widget<LayerCelRow>(
        find.ancestor(of: line, matching: find.byType(LayerCelRow)),
      )
      .standOf()
      .stood;

  Future<void> press(WidgetTester tester, String name) async {
    await tester.tap(find.named(name));
    await tester.pumpAndSettle();
  }

  /// A press of the pill's own button — of its ＋, and then of [adds] in the
  /// list it opens.
  Future<void> pressPill(
    WidgetTester tester,
    String key, {
    String adds = 'layers-inner-add-layer',
  }) async {
    for (final button in [key, if (key == 'layers-inner-add') adds]) {
      await tester.tap(find.byKey(ValueKey<String>(button)));
      await tester.pumpAndSettle();
    }
  }

  /// What the cel `at` is called on its line: its row's name and its own.
  String celName(int at) =>
      '${session.layerById(row)!.name}'
      '${celNumberOrMark(cel(at), kind: session.layerById(row)!.kind)}';

  /// A drag of the mouse from [from] to [to], let go there.
  Future<void> drag(WidgetTester tester, Offset from, Offset to) async {
    final hand = await tester.startGesture(from, kind: PointerDeviceKind.mouse);
    await hand.moveTo(Offset.lerp(from, to, 0.5)!);
    await tester.pump();
    await hand.moveTo(to);
    await tester.pump();
    await hand.up();
    await tester.pumpAndSettle();
  }

  /// The names of the lines selected, top to bottom.
  List<String> selected(WidgetTester tester) => [
    for (final held in session.rowSelectionVerbs.selectedCelNodes)
      if (held.at.isEmpty)
        celName(cels.indexOf(held.cel))
      else
        cel(
          cels.indexOf(held.cel),
        ).layers.nodeAt(held.at)!.labelIn(AppText.strings),
  ];


  testWidgets('🚨on a synced attach row the ＋ goes into the row\'s own cel, '
      'whose layers are the ones listed — and none of its base\'s', (
    tester,
  ) async {
    session.celLayers.add(row, cels[0]);
    final base = cel(0).layers;
    final mirror = mirrorsOn(session, row, 1).single;
    session.selectFrameIndex(0);
    await pump(tester, now);
    final own = innerLayersStoodIn(session)!;
    expect(own.row, mirror);
    expect(session.layerById(mirror)!.frameById(own.cel.id), isNotNull);
    expect(
      find.named('layers-cel-row-$mirror-${own.cel.id}-0'),
      findsOneWidget,
    );

    await pressPill(tester, 'layers-inner-add');
    expect(
      session.layerById(mirror)!.frameById(own.cel.id)!.layers.layers,
      hasLength(2),
    );
    expect(cel(0).layers, base);
    final line = find.named('layers-cel-row-$mirror-${own.cel.id}-0');
    expect(line, findsOneWidget);
    await tester.tap(line);
    await tester.pumpAndSettle();
    expect(
      session.standingCelLayers.numberIn(
        row,
        innerLayersStoodIn(session)!.cel,
      ),
      1,
    );
    session.undo();
    await tester.pumpAndSettle();
    expect(innerLayersStoodIn(session)!.cel.layers.isPlain, isTrue);
  });

  testWidgets('＋ puts a layer over the one stood on and stands on it; × '
      'takes the one stood on out and stands on the one under it, never the '
      'last', (tester) async {
    await pump(tester, now);
    expect(
      lines(tester),
      [celName(0), 'Layer 1'],
      reason: 'F-763: the cel over what it holds, one layer or more (F-758)',
    );
    expect(stoodAt(tester, lineAt(0, [0])), isTrue);
    await pressPill(tester, 'layers-inner-delete');
    expect(cel(0).layers.layers, hasLength(1));

    await pressPill(tester, 'layers-inner-add');
    await pressPill(tester, 'layers-inner-add');
    expect(lines(tester), [celName(0), 'Layer 3', 'Layer 2', 'Layer 1']);
    expect(session.standingCelLayers.numberIn(row, cel(0)), 3);
    expect(stoodAt(tester, lineAt(0, [2])), isTrue);

    await tester.tap(lineAt(0, [0]));
    await tester.pumpAndSettle();
    expect(session.standingCelLayers.numberIn(row, cel(0)), 1);
    await pressPill(tester, 'layers-inner-add');
    expect(lines(tester), [celName(0), 'Layer 3', 'Layer 2', 'Layer 4', 'Layer 1']);

    await pressPill(tester, 'layers-inner-delete');
    expect(lines(tester), [celName(0), 'Layer 3', 'Layer 2', 'Layer 1']);
    expect(session.standingCelLayers.numberIn(row, cel(0)), 1);
  });

  testWidgets('beside the row\'s cel stand the layers of the cel the '
      'playhead is on, and each cel remembers the one picked in it', (
    tester,
  ) async {
    await pump(tester, now);
    await pressPill(tester, 'layers-inner-add');
    final twirl = find.byWidgetPredicate(
      (widget) =>
          widget is LayerFoldTwirl && widget.name.endsWith('toggle-$row'),
    );
    session.selectFrameIndex(4);
    await tester.pumpAndSettle();
    expect(lines(tester), [celName(1), 'Layer 1']);
    expect(twirl, findsOneWidget);
    session.selectFrameIndex(0);
    await tester.pumpAndSettle();
    expect(lines(tester), [celName(0), 'Layer 2', 'Layer 1']);
    expect(twirl, findsOneWidget);
    expect(session.standingCelLayers.numberIn(row, cel(0)), 2);
  });

  testWidgets('🚨a film played and stopped on another cel of the row lists '
      'that cel\'s, and lights the one stood on', (tester) async {
    await pump(tester, now);
    Finder line(int cel) => find.named('layers-cel-row-$row-${cels[cel]}-0');
    expect(line(0), findsOneWidget, reason: '⛔premise');

    // On a canvas, whose picture the playhead is drawn for: it is on the
    // frame the run is stopped at while the run is still on.
    final screen = aCanvasToldOf(session);
    void up() {
      final cursors = session.playheadCursors;
      screen
        ..standHanded = cursors.stand
        ..standUp = cursors.stand;
      cursors.canvas.moved();
    }

    final playback = session.playbackRig.playback
      ..play(scope: PlaybackScope.activeCut)
      ..seekToGlobalFrame(4);
    up();
    await tester.pump();
    expect(session.playheadCursors.cutFrame.value, 4, reason: '⛔premise');
    expect(line(0), findsOneWidget, reason: 'a run turns no list');

    final went = <int>[];
    session.playheadCursors.cutFrame.addListener(
      () => went.add(session.playheadCursors.cutFrame.value),
    );
    playback.stop();
    await tester.pump();
    up();
    await tester.pumpAndSettle();
    expect(went, isEmpty, reason: '⛔premise: drawn there all along');
    expect(session.currentFrameIndex, 4, reason: '⛔premise');
    expect(line(0), findsNothing);
    expect(
      tester.widget<LayerCelRow>(
        find.ancestor(of: line(1), matching: find.byType(LayerCelRow)),
      ).standOf().stood,
      isTrue,
    );
  });

  testWidgets('with every cel listed a cel\'s layers stand under it, and '
      'its twirl shuts them', (tester) async {
    session.celLayers.add(row, cels[0]);
    await pump(tester, all);
    final name = session.layerById(row)!.name;
    // The first cel lowest, its layers under it — one, or more.
    expect(lines(tester), [
      startsWith(name),
      'Layer 1',
      startsWith(name),
      'Layer 2',
      'Layer 1',
    ]);
    expect(stoodAt(tester, lineAt(0)), isFalse);
    expect(stoodAt(tester, lineAt(0, [1])), isTrue);

    await press(tester, 'layers-cel-twirl-$row-${cels[0]}');
    expect(lines(tester), [startsWith(name), 'Layer 1', startsWith(name)]);
    expect(stoodAt(tester, lineAt(0)), isTrue);
  });

  testWidgets('a press on a layer of another cel goes to that cel and stands '
      'on the layer', (tester) async {
    session.celLayers.add(row, cels[1]);
    await pump(tester, all);
    await tester.tap(lineAt(1, [0]));
    await tester.pumpAndSettle();
    expect(session.playheadCursors.cutFrame.value, 4);
    expect(session.standingCelLayers.numberIn(row, cel(1)), 1);
    expect(stoodAt(tester, lineAt(1, [0])), isTrue);
  });

  testWidgets('its eye, clip and blend are its own, and so are the cel\'s', (
    tester,
  ) async {
    session.celLayers.add(row, cels[0]);
    await pump(tester, all);
    final id = '$row-${cels[0]}';
    await press(tester, 'layers-cel-visibility-$id-1');
    await press(tester, 'layers-cel-clip-$id-1');
    await press(tester, 'layers-cel-blend-step-down-$id-1');
    final node = cel(0).layers.nodes.last;
    expect(node.laying.isVisible, isFalse);
    expect(node.laying.clipsToBelow, isTrue);
    expect(node.laying.blendMode, isNot(LayerBlendMode.normal));
    expect(cel(0).layers.nodes.first.laying, laidPlain);

    await press(tester, 'layers-cel-visibility-$id');
    expect(cel(0).layers.laying.isVisible, isFalse);
    expect(find.named('layers-cel-clip-$id'), findsNothing);
    session.undo();
    session.undo();
    session.undo();
    session.undo();
    expect(cel(0).layers.nodes.last.laying, laidPlain);
    expect(cel(0).layers.laying, laidPlain);
  });

  testWidgets('a strength shows while the hand is on its bar and lands as '
      'one step', (tester) async {
    session.celLayers.add(row, cels[0]);
    await pump(tester, now);
    final bar = find.named('layers-cel-opacity-$row-${cels[0]}-1');
    final hand = await tester.startGesture(
      tester.getCenter(bar) + const Offset(10, 0),
    );
    await hand.moveBy(const Offset(-20, 0));
    await tester.pump();
    expect(cel(0).layers.nodes.last.laying.opacity, 1);
    expect(session.dragPreview.value, isNotNull);
    await hand.up();
    await tester.pumpAndSettle();
    expect(session.dragPreview.value, isNull);
    expect(cel(0).layers.nodes.last.laying.opacity, lessThan(1));
    session.undo();
    expect(cel(0).layers.nodes.last.laying.opacity, 1);
  });

  // I-177's law of a layer's strength, on a layer inside a cel.
  testWidgets('its strength types its number on a double click', (
    tester,
  ) async {
    session.celLayers.add(row, cels[0]);
    await pump(tester, now);
    final bar = find.named('layers-cel-opacity-$row-${cels[0]}-1');
    for (var click = 0; click < 2; click += 1) {
      await tester.tap(bar);
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pump();
    expect(theNumberPadsNumber, findsOneWidget, reason: 'the pad opened');
    await openThePadsKeyboard(tester);
    await tester.enterText(
      find.byKey(const ValueKey<String>('field-slider-type-input')),
      '40',
    );
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(cel(0).layers.nodes.last.laying.opacity, closeTo(0.4, 1e-9));
  });

  testWidgets('a cel of several says it passes only while it does', (
    tester,
  ) async {
    session.celLayers.add(row, cels[0]);
    await pump(tester, all);
    String said() => tester
        .widget<Text>(
          find.descendant(
            of: find.named('layers-cel-blend-$row-${cels[0]}'),
            matching: find.anyText(),
          ),
        )
        .data!;
    expect(said(), 'Pass Through');
    void lay({double opacity = 1, LayerColor? colour}) => session.celLayers.lay(
      [(row: row, cel: cels[0], at: const [])],
      (now) => (
        opacity: opacity,
        blendMode: now.blendMode,
        isVisible: now.isVisible,
        clipsToBelow: now.clipsToBelow,
        layerColor: colour,
      ),
    );
    lay(opacity: 0.5);
    await tester.pumpAndSettle();
    expect(said(), 'Pass Through', reason: 'mixed with what lies below it');
    lay(colour: const LayerColor(main: 0xFFFF0000));
    await tester.pumpAndSettle();
    expect(said(), 'Normal', reason: 'one picture in its colour');
  });

  testWidgets('its layer\'s row says nothing of it: how the row itself is '
      'laid', (tester) async {
    session.celLayers.add(row, cels[0]);
    await pump(tester, now);
    expect(
      tester
          .widget<Text>(
            find.descendant(
              of: find.named('layers-layer-blend-$row'),
              matching: find.anyText(),
            ),
          )
          .data,
      'Normal',
    );
  });

  testWidgets('🚨a folder pressed does nothing: the hand stays on the layer '
      'it stood on, and the playhead where it was (F-765-Q2)', (tester) async {
    session.celLayers
      ..add(row, cels[0])
      ..add(row, cels[0])
      ..folder([(row: row, cel: cels[0], at: const [1])], laying: laidPlain);
    session.selectFrameIndex(4);
    await pump(tester, all);
    final stood = [
      for (final line in find.byType(LayerCelRow).evaluate())
        (line.widget as LayerCelRow).standOf().stood,
    ];

    await tester.tap(lineAt(0, [1]));
    await tester.pumpAndSettle();
    expect(session.playheadCursors.cutFrame.value, 4);
    expect([
      for (final line in find.byType(LayerCelRow).evaluate())
        (line.widget as LayerCelRow).standOf().stood,
    ], stood);
    expect(selected(tester), isEmpty);

    // Its menu opens all the same, and stands nowhere either.
    await tester.tap(lineAt(0, [1]), buttons: 2);
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('inner-folder-dissolve')),
      findsOneWidget,
    );
    expect(session.playheadCursors.cutFrame.value, 4);
  });

  testWidgets('🚨a drag begun on a line selects it and what it goes over, and '
      'the × takes those and not the layer stood on (F-759 · F-765)', (
    tester,
  ) async {
    session.celLayers
      ..add(row, cels[0])
      ..add(row, cels[0])
      ..folder([(row: row, cel: cels[0], at: const [1])], laying: laidPlain);
    await pump(tester, now);
    expect(lines(tester), [
      celName(0),
      'Layer 3',
      'Folder',
      'Layer 2',
      'Layer 1',
    ]);
    expect(stoodAt(tester, lineAt(0, [2])), isTrue, reason: 'premise');

    // One alone, by a drag that stays on it.
    final folder = tester.getCenter(find.text('Folder'));
    await drag(tester, folder, folder + const Offset(12, 2));
    expect(selected(tester), ['Folder']);
    expect(stoodAt(tester, lineAt(0, [2])), isTrue);

    await pressPill(tester, 'layers-inner-delete');
    expect(lines(tester), [celName(0), 'Layer 3', 'Layer 1']);
    expect(selected(tester), isEmpty);
    session.undo();
    await tester.pumpAndSettle();

    await drag(
      tester,
      tester.getCenter(find.text('Folder')),
      tester.getCenter(find.text('Layer 1')),
    );
    expect(selected(tester), ['Folder', 'Layer 2', 'Layer 1']);
    final steps = session.historyManager.undoCount;
    await pressPill(tester, 'layers-inner-delete');
    expect(lines(tester), [celName(0), 'Layer 3']);
    expect(session.historyManager.undoCount, steps + 1);
    session.undo();
    await tester.pumpAndSettle();
    expect(lines(tester), hasLength(5));

    // With nothing selected it is the one stood on that goes.
    await pressPill(tester, 'layers-inner-delete');
    expect(lines(tester), [celName(0), 'Folder', 'Layer 2', 'Layer 1']);
  });

  testWidgets('🚨the shared delete takes the lines selected and no block; and '
      'where a cel is selected, every block that shows it (F-765-Q1 · Q5 · '
      'Q10)', (tester) async {
    session.celLayers.add(row, cels[0]);
    await pump(tester, now);
    final panel = TimelineToolbarPanelContext(session);
    void delete() => panel.deletePress(
      onDeleteRowSelection: () => deleteRowSelectionWithDialog(
        tester.element(find.byType(LayersPanel)),
        session,
      ),
    )!();
    Iterable<FrameId?> shown() => session
        .layerById(row)!
        .timeline
        .values
        .where((it) => it.isDrawing && !it.ghost)
        .map((it) => it.frameId);

    final line = tester.getCenter(find.text('Layer 2'));
    await drag(tester, line, line + const Offset(12, 2));
    delete();
    await tester.pumpAndSettle();
    expect(lines(tester), [celName(0), 'Layer 1']);
    expect(shown(), cels);

    // The one layer left can go nowhere, and no block goes for it.
    final last = tester.getCenter(find.text('Layer 1'));
    await drag(tester, last, last + const Offset(12, 2));
    expect(panel.deletePress(onDeleteRowSelection: () {}), isNull);

    // The cel, shown twice over.
    session.selectFrameIndex(8);
    final layer = session.layerById(row)!;
    session.repository.replaceLayer(
      layer: layer.copyWith(
        timeline: SplayTreeMap.of({
          ...layer.timeline,
          8: layer.timeline[0]!,
        }),
      ),
    );
    session.selectFrameIndex(0);
    await tester.pumpAndSettle();
    expect(shown(), [cels[0], cels[1], cels[0]], reason: 'premise');
    final box = tester.getCenter(find.text(celName(0)));
    await drag(tester, box, box + const Offset(12, 2));
    expect(selected(tester), [celName(0)]);
    final steps = session.historyManager.undoCount;
    delete();
    await tester.pumpAndSettle();
    expect(shown(), [cels[1]]);
    expect(session.historyManager.undoCount, steps + 1);
    session.undo();
    expect(shown(), [cels[0], cels[1], cels[0]]);
  });

  testWidgets('🚨a cel\'s menu is of the cel: its name, its colour, a copy '
      'with every layer in it, and its delete, which takes every block of it '
      '(F-765-Q11)', (tester) async {
    session.celLayers
      ..add(row, cels[1])
      ..addFolder(row, cels[1], laying: laidPlain);
    await pump(tester, all);
    Future<void> open() async {
      await tester.tap(lineAt(1), buttons: 2);
      await tester.pumpAndSettle();
    }

    Finder entry(String key) => find.byKey(ValueKey<String>(key));
    Future<void> pick(String key) async {
      await tester.tap(entry(key));
      await tester.pumpAndSettle();
    }

    await open();
    expect(session.playheadCursors.cutFrame.value, 4);
    for (final key in const [
      'layers-cel-name',
      'layer-color-button',
      'layers-cel-copy',
      'layers-cel-delete',
    ]) {
      expect(entry(key), findsOneWidget, reason: key);
    }
    for (final key in const [
      'press-menu-commas',
      'shared-copy-button',
      'shared-delete-button',
    ]) {
      expect(entry(key), findsNothing, reason: '$key is of a block');
    }
    await pick('layer-color-button');
    expect(cel(1).layers.laying.layerColor?.isOn, isTrue);
    expect(
      find.named('layers-cel-layer-color-main-$row-${cels[1]}'),
      findsOneWidget,
    );

    await open();
    await pick('layers-cel-copy');
    final before = celsFirstShownIn(session.layerById(row)!).length;
    session.selectFrameIndex(8);
    session.pasteIndependentFrameAtCurrentFrame();
    await tester.pumpAndSettle();
    final after = celsFirstShownIn(session.layerById(row)!);
    expect(after, hasLength(before + 1));
    expect(
      session.layerById(row)!.frameById(after.last.cel)!.layers.nodes,
      cel(1).layers.nodes,
    );
    session.undo();
    await tester.pumpAndSettle();

    await open();
    await pick('layers-cel-name');
    expect(find.byType(RenameFrameDialog), findsOneWidget);
    await tester.tapAt(const Offset(2, 2));
    await tester.pumpAndSettle();

    await open();
    await pick('layers-cel-delete');
    expect(
      [for (final shown in celsFirstShownIn(session.layerById(row)!)) shown.cel],
      [cels[0]],
    );
  });

  testWidgets('🎯cels selected together are copied together by the menu of '
      'one of them, one comma each (F-765-Q15)', (tester) async {
    await pump(tester, all);
    await drag(
      tester,
      tester.getCenter(lineAt(1)),
      tester.getCenter(lineAt(0)),
    );
    expect(
      selected(tester),
      containsAll([celName(0), celName(1)]),
      reason: '⛔premise',
    );
    await tester.tap(lineAt(1), buttons: 2);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('layers-cel-copy')));
    await tester.pumpAndSettle();
    session
      ..selectLayer(row)
      ..selectFrameIndex(12)
      ..pasteLinkedFrameAtCurrentFrame();
    final blocks = session.layerById(row)!.timeline;
    expect(
      [for (final at in const [12, 13]) (blocks[at]?.frameId, blocks[at]?.length)],
      [(cels[0], 1), (cels[1], 1)],
    );
  });

  group('🚨a menu\'s delete takes what is selected and no more: a cel where '
      'the cel is selected, a layer in it where the layer is', () {
    /// The upper cel's lowest layer and the lower cel with all its lines,
    /// swept from the one to the other.
    Future<void> sweep(WidgetTester tester, {required Finder to}) async {
      session.celLayers
        ..add(row, cels[0])
        ..add(row, cels[1]);
      await pump(tester, all);
      expect(
        lines(tester),
        [celName(1), 'Layer 2', 'Layer 1', celName(0), 'Layer 2', 'Layer 1'],
        reason: 'premise',
      );
      await drag(
        tester,
        tester.getCenter(lineAt(1, [0])),
        tester.getCenter(to),
      );
    }

    Future<void> pickIn(WidgetTester tester, Finder line, String key) async {
      await tester.tap(line, buttons: 2);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.tap(find.byKey(ValueKey<String>(key)));
      await tester.pumpAndSettle();
    }

    List<FrameId> shown() => [
      for (final it in celsFirstShownIn(session.layerById(row)!)) it.cel,
    ];

    for (final (from, at, key) in [
      ('the cel\'s', const <int>[], 'layers-cel-delete'),
      ('a layer\'s', const [1], 'inner-layer-delete'),
    ]) {
      testWidgets('from $from menu', (tester) async {
        await sweep(tester, to: lineAt(0, [1]));
        expect(selected(tester), ['Layer 1', celName(0), 'Layer 2']);
        final steps = session.historyManager.undoCount;

        await pickIn(tester, lineAt(0, at), key);

        expect(shown(), [cels[1]], reason: 'the cel selected went');
        expect(
          [for (final layer in cel(1).layers.layers) layer.number],
          [2],
          reason: 'the other lost the one selected in it',
        );
        expect(session.historyManager.undoCount, steps + 1);
        session.undo();
        expect(shown(), cels);
        expect(cel(1).layers.layers, hasLength(2));
      });
    }

    testWidgets('and its other lines are of the layers alone', (tester) async {
      await sweep(tester, to: lineAt(0, [1]));
      await pickIn(tester, lineAt(0, [1]), 'inner-layer-duplicate');
      expect(shown(), cels);
      expect(cel(0).layers.layers, hasLength(3));
      expect(cel(1).layers.layers, hasLength(3));
      await pickIn(tester, lineAt(0, [1]), 'inner-layer-into-folder');
      expect(cel(0).layers.nodes.whereType<CelFolder>(), hasLength(1));
      expect(cel(1).layers.nodes.whereType<CelFolder>(), hasLength(1));
    });
  });

  testWidgets('🚨a folder selected and dissolved is let go: the delete after '
      'it takes nothing of the folder it was in', (tester) async {
    session.celLayers
      ..add(row, cels[0])
      ..folder([(row: row, cel: cels[0], at: const [0])], laying: laidPlain)
      ..folder([
        (row: row, cel: cels[0], at: const [0]),
        (row: row, cel: cels[0], at: const [1]),
      ], laying: laidPlain);
    await pump(tester, now);
    expect(
      lines(tester),
      [celName(0), 'Folder', 'Layer 2', 'Folder', 'Layer 1'],
      reason: 'premise',
    );
    final inner = tester.getCenter(lineAt(0, [0, 0]));
    await drag(tester, inner, inner + const Offset(12, 2));
    expect(session.rowSelectionVerbs.selectedCelNodes, hasLength(1));

    session.celLayers.unfolder((row: row, cel: cels[0], at: const [0, 0]));
    await tester.pumpAndSettle();
    expect(session.rowSelectionVerbs.selectedCelNodes, isEmpty);

    // Back it comes, and an undo of its making lets it go as well.
    session.undo();
    await tester.pumpAndSettle();
    await drag(tester, inner, inner + const Offset(12, 2));
    expect(session.rowSelectionVerbs.selectedCelNodes, hasLength(1));
    session.undo();
    session.undo();
    await tester.pumpAndSettle();
    expect(session.rowSelectionVerbs.selectedCelNodes, isEmpty);
  });

  testWidgets('🎯a sweep down the eyes is one undo, the cel\'s own and its '
      'layers\' — and the edit before it is not part of it', (tester) async {
    session.celLayers
      ..add(row, cels[0])
      ..add(row, cels[0]);
    await pump(tester, now);
    List<bool> eyes() => [
      cel(0).layers.laying.isVisible,
      for (final layer in cel(0).layers.layers) layer.laying.isVisible,
    ];
    final steps = session.historyManager.undoCount;
    final id = '$row-${cels[0]}';
    await drag(
      tester,
      tester.getCenter(find.named('layers-cel-visibility-$id')),
      tester.getCenter(find.named('layers-cel-visibility-$id-0')),
    );
    expect(eyes(), [false, false, false, false], reason: '⛔premise');

    session.undo();
    await tester.pumpAndSettle();
    expect(eyes(), [true, true, true, true]);
    expect(session.historyManager.undoCount, steps);
    expect(cel(0).layers.layers, hasLength(3));
  });

  testWidgets('a button of one selected turns them all, one of another turns '
      'itself (F-759)', (tester) async {
    session.celLayers
      ..add(row, cels[0])
      ..add(row, cels[0]);
    await pump(tester, now);
    await drag(
      tester,
      tester.getCenter(find.text('Layer 3')),
      tester.getCenter(find.text('Layer 2')),
    );
    List<bool> eyes() => [
      for (final layer in cel(0).layers.layers) layer.laying.isVisible,
    ];
    final steps = session.historyManager.undoCount;
    await press(tester, 'layers-cel-visibility-$row-${cels[0]}-1');
    expect(eyes(), [true, false, false]);
    expect(session.historyManager.undoCount, steps + 1);
    await press(tester, 'layers-cel-visibility-$row-${cels[0]}-0');
    expect(eyes(), [false, false, false]);
  });

  testWidgets('the ＋ makes an empty folder over the layer stood on, which '
      'stays so: one step, kept in the file (F-762)', (tester) async {
    await pump(tester, now);
    await pressPill(
      tester,
      'layers-inner-add',
      adds: 'layers-inner-add-folder',
    );
    expect(lines(tester), [celName(0), 'Folder', 'Layer 1']);
    expect(stoodAt(tester, lineAt(0, [0])), isTrue);
    expect(
      cel(0).layers.nodes.last.laying.blendMode,
      LayerBlendMode.passThrough,
    );
    expect(
      CelLayers.fromJson(cel(0).layers.toJson()),
      cel(0).layers,
      reason: 'one that holds nothing is written and read',
    );
    session.undo();
    await tester.pumpAndSettle();
    expect(lines(tester), [celName(0), 'Layer 1']);
  });

  testWidgets('its name pressed twice asks for another, and its menu opens '
      'with it stood on (F-765)', (tester) async {
    session.celLayers.add(row, cels[0]);
    await pump(tester, now);
    for (var press = 0; press < 2; press += 1) {
      await tester.tap(find.text('Layer 1'));
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pumpAndSettle();
    expect(find.byType(RenameLayerDialog), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'line');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(lines(tester), [celName(0), 'Layer 2', 'line']);

    await tester.tap(lineAt(0, [1]));
    await tester.pumpAndSettle();
    expect(stoodAt(tester, lineAt(0, [1])), isTrue, reason: 'premise');
    await tester.tap(lineAt(0, [0]), buttons: 2);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('inner-layer-rename')), findsOneWidget);
    expect(stoodAt(tester, lineAt(0, [0])), isTrue);
  });

  testWidgets('what is selected is carried where the line stands, all of it '
      'at once, and nowhere where it is let go off its cel', (tester) async {
    session.celLayers
      ..add(row, cels[0])
      ..add(row, cels[0]);
    await pump(tester, now);
    expect(lines(tester), [celName(0), 'Layer 3', 'Layer 2', 'Layer 1']);
    await drag(
      tester,
      tester.getCenter(find.text('Layer 3')),
      tester.getCenter(find.text('Layer 2')),
    );
    expect(selected(tester), ['Layer 3', 'Layer 2']);

    final steps = session.historyManager.undoCount;
    final hand = await tester.startGesture(
      tester.getCenter(find.text('Layer 3')),
      kind: PointerDeviceKind.mouse,
    );
    await hand.moveTo(tester.getCenter(lineAt(0, [1])));
    await tester.pump();
    await hand.moveTo(
      tester.getBottomLeft(lineAt(0, [0])) + const Offset(200, -4),
    );
    await tester.pump();
    expect(find.byType(InnerLayerDropLine), findsOneWidget);
    final chip = tester.widget<DragChip>(find.byType(DragChip));
    expect(
      [for (final item in chip.items) item.label],
      ['Layer 3', 'Layer 2'],
    );
    await hand.up();
    await tester.pumpAndSettle();
    expect(find.byType(InnerLayerDropLine), findsNothing);
    expect(lines(tester), [celName(0), 'Layer 1', 'Layer 3', 'Layer 2']);
    expect(session.historyManager.undoCount, steps + 1);
    expect(selected(tester), ['Layer 3', 'Layer 2'], reason: 'still in hand');

    await drag(
      tester,
      tester.getCenter(find.text('Layer 3')),
      const Offset(280, 590),
    );
    expect(lines(tester), [celName(0), 'Layer 1', 'Layer 3', 'Layer 2']);
    session.undo();
    await tester.pumpAndSettle();
    expect(lines(tester), [celName(0), 'Layer 3', 'Layer 2', 'Layer 1']);
    expect(selected(tester), ['Layer 3', 'Layer 2']);
  });

  for (final (name, change) in <(String, void Function())>[
    (
      'taken out under the hand',
      () => session.deleteCelNodes(session.rowSelectionVerbs.selectedCelNodes),
    ),
    (
      'still there, one taken out from under it',
      () => session.celLayers.delete([
        (row: row, cel: cels[0], at: const [0]),
      ]),
    ),
  ]) {
    for (final movesOn in [true, false]) {
      testWidgets('🚨a layer carried and $name carries nothing off: none '
          'moves that was not taken${movesOn ? ', wherever the hand goes' : ''}', (
        tester,
      ) async {
        session.celLayers
          ..add(row, cels[0])
          ..add(row, cels[0])
          ..add(row, cels[0]);
        await pump(tester, now);
        final line = tester.getCenter(find.text('Layer 3'));
        await drag(tester, line, line + const Offset(12, 2));
        expect(selected(tester), ['Layer 3']);

        final hand = await tester.startGesture(
          line,
          kind: PointerDeviceKind.mouse,
        );
        await hand.moveTo(tester.getCenter(lineAt(0, [1])));
        await tester.pump();
        // Under all of them: what stands at the place it was taken from, once
        // it is gone, is the topmost — and would show as moved.
        Offset under() =>
            tester.getBottomLeft(lineAt(0, [0])) + const Offset(200, -4);
        await hand.moveTo(under());
        await tester.pump();
        expect(find.byType(InnerLayerDropLine), findsOneWidget);
        change();
        final left = [
          for (final it in cel(0).layers.layers) it.number,
        ];
        final steps = session.historyManager.undoCount;
        if (movesOn) {
          await tester.pump();
          await hand.moveTo(tester.getCenter(lineAt(0, [1])));
          await tester.pump();
          expect(find.byType(InnerLayerDropLine), findsNothing);
          await hand.moveTo(under());
          await tester.pump();
          expect(find.byType(InnerLayerDropLine), findsNothing);
        }
        await hand.up();
        await tester.pumpAndSettle();
        expect([for (final it in cel(0).layers.layers) it.number], left);
        expect(session.historyManager.undoCount, steps);

        // And the hand takes one again as ever.
        final last = tester.getCenter(lineAt(0, [1]));
        await drag(tester, last, last + const Offset(12, 2));
        final again = await tester.startGesture(
          last,
          kind: PointerDeviceKind.mouse,
        );
        await again.moveTo(tester.getCenter(lineAt(0, [0])));
        await tester.pump();
        await again.moveTo(
          tester.getBottomLeft(lineAt(0, [0])) + const Offset(200, -4),
        );
        await tester.pump();
        await again.up();
        await tester.pumpAndSettle();
        expect(
          [for (final it in cel(0).layers.layers) it.number],
          isNot(left),
        );
        expect(session.historyManager.undoCount, steps + 1);
      });
    }
  }

  testWidgets('🚨a layer\'s clip pressed with its cel in the same hand leaves '
      'the cel laid as it was: it has no clip to see', (tester) async {
    session.celLayers.add(row, cels[0]);
    await pump(tester, now);
    await drag(
      tester,
      tester.getCenter(find.text(celName(0))),
      tester.getCenter(find.text('Layer 2')),
    );
    expect(selected(tester), [celName(0), 'Layer 2'], reason: '⛔premise');
    final id = '$row-${cels[0]}';
    await press(tester, 'layers-cel-clip-$id-1');
    expect(cel(0).layers.nodeAt(const [1])!.laying.clipsToBelow, isTrue);
    expect(cel(0).layers.laying, laidPlain);
  });

  testWidgets('🎯a line is carried into another cel: between two of its '
      'layers, or on its own line to the top of it (F-766)', (tester) async {
    session.celLayers
      ..add(row, cels[0])
      ..add(row, cels[1]);
    session.celLayers.rename([
      (row: row, cel: cels[1], at: const [1]),
    ], 'mine');
    await pump(tester, all);
    expect(
      lines(tester),
      [celName(1), 'mine', 'Layer 1', celName(0), 'Layer 2', 'Layer 1'],
      reason: 'premise',
    );
    final mine = find.text('mine');
    Future<void> carryTo(Offset to) async {
      // Selected first, by a drag that stays on it.
      await drag(
        tester,
        tester.getCenter(mine),
        tester.getCenter(mine) + const Offset(12, 2),
      );
      expect(selected(tester), ['mine'], reason: 'premise');
      await drag(tester, tester.getCenter(mine), to);
    }

    final steps = session.historyManager.undoCount;
    await carryTo(
      tester.getTopLeft(lineAt(0, [0])) + const Offset(200, 3),
    );
    expect(
      lines(tester),
      [celName(1), 'Layer 1', celName(0), 'Layer 2', 'mine', 'Layer 1'],
    );
    expect(session.historyManager.undoCount, steps + 1);
    expect(selected(tester), ['mine']);
    expect(
      session.currentFrameIndex,
      celsFirstShownIn(session.layerById(row)!)
          .singleWhere((it) => it.cel == cels[0])
          .at,
      reason: 'the playhead goes with it, to where that cel first shows',
    );
    session.undo();
    await tester.pumpAndSettle();

    await carryTo(tester.getCenter(lineAt(0)));
    expect(
      lines(tester),
      [celName(1), 'Layer 1', celName(0), 'mine', 'Layer 2', 'Layer 1'],
    );
    session.undo();
    await tester.pumpAndSettle();

    // A row's own line is in no cel, and nothing is let go into it.
    await carryTo(
      tester.getCenter(find.named('layers-layer-row-$row').first),
    );
    expect(session.historyManager.undoCount, steps);
    expect(
      lines(tester),
      [celName(1), 'mine', 'Layer 1', celName(0), 'Layer 2', 'Layer 1'],
    );
  });

  // 검증/메인PC 2027-01-02: two carried out of B's cel into D's left the hand
  // on B's, where nothing was drawn, and nothing selected.
  testWidgets('🎯what is carried into a cel of another row is stood on there, '
      'all of it selected, as a block carried there is — and one undo takes '
      'it back (F-766)', (tester) async {
    final other = drawingRow(session, const [4]);
    final into = session.layerById(other)!.timeline[0]!.frameId!;
    session.celLayers.add(row, cels[0]);
    session
      ..selectLayer(row)
      ..selectFrameIndex(0);
    await pump(tester, all);
    final steps = session.historyManager.undoCount;
    final was = session.standingCelLayers.numberIn(row, cel(0));
    final top = tester.getCenter(lineAt(0, [1]));
    await drag(tester, top, tester.getCenter(lineAt(0, [0])));
    expect(session.rowSelectionVerbs.selectedCelNodes, hasLength(2));
    await drag(
      tester,
      top,
      tester.getCenter(find.named('layers-cel-row-$other-$into')),
    );

    final there = session.layerById(other)!.frameById(into)!;
    expect(there.layers.layers, hasLength(3), reason: '⛔premise');
    expect(
      session.rowSelection.value,
      unorderedEquals([
        for (final place in [1, 2])
          CelNodeRowAddress((row: other, cel: into, at: [place])),
      ]),
    );
    expect(session.activeLayerId, other);
    expect(
      session.standingCelLayers.numberIn(other, there),
      there.layers.layers.last.number,
    );

    session.undo();
    await tester.pumpAndSettle();
    expect(session.historyManager.undoCount, steps);
    expect(cel(0).layers.layers, hasLength(2));
    expect(session.standingCelLayers.numberIn(row, cel(0)), was);
    final back = session.layerById(other)!.frameById(into)!;
    expect(
      session.standingCelLayers.numberIn(other, back),
      back.layers.layers.single.number,
    );
    expect(session.rowSelectionVerbs.selectedCelNodes, isEmpty);
    // The row stood on is the timeline's own answer too: a block carried to
    // another row and taken back leaves the hand on that row.
    expect(session.activeLayerId, other);
    session.redo();
    await tester.pumpAndSettle();
    expect(session.historyManager.undoCount, steps + 1, reason: 'one press');
    expect(session.activeLayerId, other);
  });

  testWidgets('a layer no hand named is called in another cel what it was '
      'called in its own, and so once more after an undo', (tester) async {
    session.celLayers
      ..add(row, cels[0])
      ..add(row, cels[1]);
    await pump(tester, all);
    for (var time = 0; time < 2; time += 1) {
      final carried = tester.getCenter(lineAt(1, [1]));
      await drag(tester, carried, carried + const Offset(12, 2));
      await drag(tester, carried, tester.getCenter(lineAt(0)));
      expect(lines(tester), [
        celName(1),
        'Layer 1',
        celName(0),
        'Layer 2',
        'Layer 2',
        'Layer 1',
      ]);
      session.undo();
      await tester.pumpAndSettle();
    }
  });

  for (final (said, changed, left) in [
    ('a layer held over a cel that changes under it is put in no place '
        'counted among what was there', 0, (1, 3)),
    ('a layer whose own cel changed since it was taken is carried to no '
        'other: what moved up into its place is not it', 1, (2, 2)),
  ]) {
    testWidgets('🚨$said', (tester) async {
      session.celLayers
        ..add(row, cels[0])
        ..add(row, cels[1])
        ..add(row, cels[1]);
      await pump(tester, all);
      final held = tester.getCenter(lineAt(1, [1]));
      await drag(tester, held, held + const Offset(12, 2));
      final hand = await tester.startGesture(
        held,
        kind: PointerDeviceKind.mouse,
      );
      await hand.moveTo(tester.getCenter(lineAt(0, [1])));
      await tester.pump();
      final onto = tester.getTopLeft(lineAt(0, [0])) + const Offset(200, 3);
      await hand.moveTo(onto);
      await tester.pump();
      expect(find.byType(InnerLayerDropLine), findsOneWidget);
      session.celLayers.delete([(row: row, cel: cels[changed], at: const [0])]);
      final steps = session.historyManager.undoCount;
      await hand.up();
      await tester.pumpAndSettle();
      expect(session.historyManager.undoCount, steps);
      expect((cel(0).layers.layers.length, cel(1).layers.layers.length), left);
    });
  }

  /// The first cel's second layer carried into [into] of [other], through a
  /// window for each of [doors].
  Future<void> carryPastTheWindows(
    WidgetTester tester, {
    required LayerId other,
    required FrameId into,
    required List<String> doors,
  }) async {
    final carried = tester.getCenter(lineAt(0, [1]));
    for (final to in [
      carried + const Offset(12, 2),
      tester.getCenter(find.named('layers-cel-row-$other-$into')),
    ]) {
      await drag(tester, carried, to);
    }
    for (final door in doors) {
      await tester.tap(
        find.byKey(ValueKey<String>('reference-stroke-rasterize-$door')),
      );
      await tester.pumpAndSettle();
    }
    expect(
      find.byKey(const ValueKey<String>('reference-stroke-rasterize-ask')),
      findsNothing,
    );
  }

  void showAFile(LayerId of) => session.repository.updateLayer(
    layerId: of,
    update: (row) => row.copyWith(mediaReference: referenceTo('a.png')),
  );

  testWidgets('🚨between two rows that show files both are asked of before '
      'either is rasterized: a no to the second leaves the first', (
    tester,
  ) async {
    session.celLayers.add(row, cels[0]);
    final other = drawingRow(session, const [4]);
    final into = session.layerById(other)!.timeline[0]!.frameId!;
    showAFile(row);
    showAFile(other);
    session
      ..selectLayer(row)
      ..selectFrameIndex(0);
    await pump(tester, now);
    final steps = session.historyManager.undoCount;

    await carryPastTheWindows(
      tester,
      other: other,
      into: into,
      doors: const ['yes', 'no'],
    );
    expect(session.layerById(row)!.mediaReference, isNotNull);
    expect(session.layerById(other)!.mediaReference, isNotNull);
    expect(session.historyManager.undoCount, steps);

    await carryPastTheWindows(
      tester,
      other: other,
      into: into,
      doors: const ['yes', 'yes'],
    );
    expect(session.layerById(row)!.mediaReference, isNull);
    final drawn = session.layerById(other)!;
    expect(drawn.mediaReference, isNull);
    expect(
      drawn.frameById(drawn.timeline[0]!.frameId!)!.layers.layers,
      hasLength(2),
    );
    expect(session.historyManager.undoCount, steps + 2);
  });

  testWidgets('and two rows linked, which let go of it together, once', (
    tester,
  ) async {
    session.celLayers.add(row, cels[0]);
    session.selectLayer(row);
    final before = {for (final it in session.layers) it.id};
    linkDuplicateActiveRow(session);
    final linked = session.layers
        .singleWhere((it) => !before.contains(it.id))
        .id;
    showAFile(row);
    showAFile(linked);
    session
      ..selectLayer(row)
      ..selectFrameIndex(0);
    await pump(tester, all);
    await carryPastTheWindows(
      tester,
      other: linked,
      into: cels[1],
      doors: const ['yes'],
    );
    expect(session.layerById(row)!.mediaReference, isNull);
    expect(session.layerById(linked)!.mediaReference, isNull);
  });

  testWidgets('🎯let go in a cel that shows a file it asks as the ＋ does: a '
      'no leaves both cels, a yes rasterizes the row and puts it on '
      '(F-766)', (tester) async {
    final other = drawingRow(session, const [4]);
    final into = session.layerById(other)!.timeline[0]!.frameId!;
    session.repository.updateLayer(
      layerId: other,
      update: (row) => row.copyWith(mediaReference: referenceTo('a.png')),
    );
    session
      ..selectLayer(row)
      ..selectFrameIndex(0);
    session.celLayers.add(row, cels[0]);
    await pump(tester, now);
    final carried = lineAt(0, [1]);

    Future<void> answer(String door) async {
      for (final to in [
        tester.getCenter(carried) + const Offset(12, 2),
        tester.getCenter(find.named('layers-cel-row-$other-$into')),
      ]) {
        await drag(tester, tester.getCenter(carried), to);
      }
      await tester.tap(find.byKey(ValueKey<String>(door)));
      await tester.pumpAndSettle();
    }

    await answer('reference-stroke-rasterize-no');
    expect(session.layerById(other)!.mediaReference, isNotNull);
    expect(cel(0).layers.layers, hasLength(2));
    await answer('reference-stroke-rasterize-yes');
    final drawn = session.layerById(other)!;
    expect(drawn.mediaReference, isNull);
    expect(cel(0).layers.layers, hasLength(1));
    expect(
      drawn.frameById(drawn.timeline[0]!.frameId!)!.layers.layers,
      hasLength(2),
    );
  });

  testWidgets('a line that shows no more is in no hand: another cel\'s frame, '
      'and a fold, which takes it into what was shut', (tester) async {
    session.celLayers.add(row, cels[0]);
    await pump(tester, now);
    Future<void> pickTheTop() async {
      final line = tester.getCenter(find.text('Layer 2'));
      await drag(tester, line, line + const Offset(12, 2));
      expect(selected(tester), ['Layer 2']);
    }

    await pickTheTop();
    session.selectFrameIndex(4);
    await tester.pumpAndSettle();
    expect(selected(tester), isEmpty);

    session.selectFrameIndex(0);
    await tester.pumpAndSettle();
    await pickTheTop();
    await press(tester, 'layers-cel-twirl-$row-${cels[0]}');
    expect(selected(tester), [celName(0)]);
  });

  // A row whose link was cut keeps the ids its cels had (F-759, 검증
  // 2027-01-01).
  testWidgets('a cel folded folds none of another row whose link was cut, and '
      'takes nothing selected there', (tester) async {
    session.selectLayer(row);
    final before = {for (final it in session.requireActiveCut.layers) it.id};
    linkDuplicateActiveRow(session);
    final parted = session.requireActiveCut.layers
        .singleWhere((it) => !before.contains(it.id))
        .id;
    session.layerVerbs.unlinkLayers([parted]);
    await pump(tester, now);
    final there = (row: parted, cel: cels[0], at: const [0]);
    final line = find.named('layers-cel-row-$parted-${cels[0]}-0');
    expect(line, findsOneWidget, reason: '⛔premise: one id, two rows');
    session.rowSelection.value = [CelNodeRowAddress(there)];
    await tester.pumpAndSettle();

    await press(tester, 'layers-cel-twirl-$row-${cels[0]}');

    expect(lineAt(0, [0]), findsNothing, reason: '⛔premise: folded');
    expect(line, findsOneWidget);
    expect(session.rowSelection.value, [CelNodeRowAddress(there)]);
  });

  testWidgets('held, it opens a menu of its own: into a folder, out of it, '
      'merged, copied, named and gone', (tester) async {
    session.celLayers.add(row, cels[0]);
    await pump(tester, now);
    Future<void> pick(Finder line, String entry) async {
      await tester.tap(line, buttons: 2);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey<String>(entry)));
      await tester.pumpAndSettle();
    }

    await pick(lineAt(0, [1]), 'inner-layer-into-folder');
    expect(lines(tester), [celName(0), 'Folder', 'Layer 2', 'Layer 1']);
    await press(tester, 'layers-cel-twirl-$row-${cels[0]}-1');
    expect(lines(tester), [celName(0), 'Folder', 'Layer 1']);
    expect(stoodAt(tester, lineAt(0, [1])), isTrue);
    await pick(lineAt(0, [1]), 'inner-folder-dissolve');
    expect(lines(tester), [celName(0), 'Layer 2', 'Layer 1']);
    await pick(lineAt(0, [1]), 'inner-layer-duplicate');
    expect(lines(tester), [celName(0), 'Layer 3', 'Layer 2', 'Layer 1']);
    await pick(lineAt(0, [2]), 'inner-layer-delete');
    expect(lines(tester), [celName(0), 'Layer 2', 'Layer 1']);
  });

  testWidgets('its merge down is lit where it stands on another, in the cel '
      'or in the folder it is in, and the lighting gives no number out', (
    tester,
  ) async {
    session.celLayers.add(row, cels[0]);
    await pump(tester, now);
    bool merges(List<int> at) => [
      for (final entry in innerLayerEntries(
        tester.element(find.byType(LayersPanel)),
        session,
        (
          pressed: (row: row, cel: cels[0], at: at),
          held: [(row: row, cel: cels[0], at: at)],
          node: cel(0).layers.nodeAt(at)!,
        ),
      ))
        if (entry case PanelFlyoutItem(
          keyValue: 'inner-layer-merge-down',
          :final enabled,
        ))
          enabled,
    ].single;

    expect((merges([1]), merges([0])), (true, false));
    session.celLayers.folder(
      [(row: row, cel: cels[0], at: const [1])],
      laying: laidPlain,
    );
    expect((merges([1]), merges([1, 0])), (true, false));
    session.celLayers.add(row, cels[0]);
    expect(cel(0).layers.layers.map((layer) => layer.number), [1, 2, 3]);
  });

  testWidgets('🚨a step stands on the layer listed over the one stood on, or '
      'under it: past a folder\'s own line, not into a shut one, and none '
      'past the cel (F-761)', (tester) async {
    session.celLayers
      ..add(row, cels[0])
      ..add(row, cels[0])
      ..folder([(row: row, cel: cels[0], at: const [1])], laying: laidPlain);
    await pump(tester, now);
    List<int> stood() => cel(
      0,
    ).layers.placeOf(session.standingCelLayers.numberIn(row, cel(0)))!;
    Future<List<int>> step({required bool up}) async {
      stepInnerLayer(session, up: up);
      await tester.pumpAndSettle();
      return stood();
    }

    expect(stood(), [2], reason: 'premise');
    session.rowSelectionVerbs.rowSelection.value = [
      CelNodeRowAddress((row: row, cel: cels[0], at: const [2])),
    ];
    expect(await step(up: false), [1, 0]);
    expect(selected(tester), isEmpty, reason: 'a walk lets it go');
    expect(await step(up: false), [0]);
    expect(await step(up: false), [0]);
    expect(await step(up: true), [1, 0]);
    expect(await step(up: true), [2]);
    expect(await step(up: true), [2]);
    expect(session.activeLayerId, row);
    expect(session.playheadCursors.cutFrame.value, 0);

    session.celLayers.turn(
      (row: row, cel: cels[0], at: const [1]),
      collapsed: true,
    );
    await tester.pumpAndSettle();
    expect(await step(up: false), [0]);
    expect(await step(up: true), [2]);
  });

  testWidgets('🎯the flip window stacks the lines the panel lists in the cel '
      'stood on, and stands where a step goes (F-769)', (tester) async {
    session.celLayers
      ..add(row, cels[0])
      ..add(row, cels[0])
      ..folder([(row: row, cel: cels[0], at: const [1])], laying: laidPlain);
    await pump(tester, now);
    // Lists in a record are told apart by which they are, not by their names.
    (String, String) stacked() {
      final (:rows, :rowIndex) = flipHudLayersInside(session, frameIndex: 0)!;
      return (rows.map((row) => row.name).join('/'), rows[rowIndex].name);
    }

    String inTheCel() => lines(tester).skip(1).join('/');
    final listed = inTheCel();
    expect(
      '/'.allMatches(listed),
      hasLength(3),
      reason: '⛔premise: three and a folder',
    );
    expect(stacked(), (listed, 'Layer 3'));
    stepInnerLayer(session, up: false);
    expect(stacked(), (listed, 'Layer 2'));
    stepInnerLayer(session, up: false);
    expect(stacked(), (listed, 'Layer 1'));

    stepInnerLayer(session, up: true);
    session.celLayers.turn(
      (row: row, cel: cels[0], at: const [1]),
      collapsed: true,
    );
    await tester.pumpAndSettle();
    expect(stacked(), (inTheCel(), 'Folder'));

    session.selectFrameIndex(500);
    expect(flipHudLayersInside(session, frameIndex: 500), isNull);
  });

  testWidgets('🚨a layer in a cel shows in one colour as a row does: its menu '
      'turns it on for all selected, its dots stand on the line and open the '
      'colour (F-765-Q6)', (tester) async {
    session.celLayers.add(row, cels[0]);
    await pump(tester, now);
    List<bool> inColour() => [
      for (final layer in cel(0).layers.layers)
        layer.laying.layerColor?.isOn ?? false,
    ];
    Finder dot(int at, String which) =>
        find.named('layers-cel-layer-color-$which-$row-${cels[0]}-$at');
    LayerColorHand hand() => innerLayerColorHand(
      session.celLayers,
      laying: cel(0).layers.nodeAt(const [1])!.laying,
      held: [
        for (final at in const [[1], [0]]) (row: row, cel: cels[0], at: at),
      ],
    );

    expect(dot(1, 'main'), findsNothing);
    await tester.tap(lineAt(0, [1]), buttons: 2);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('layer-color-button')));
    await tester.pumpAndSettle();
    expect(inColour(), [false, true]);
    expect(dot(1, 'main'), findsOneWidget);
    expect(dot(1, 'sub'), findsOneWidget);
    expect(dot(0, 'main'), findsNothing);

    // Over several, and one step.
    final steps = session.historyManager.undoCount;
    hand().pick(main: 0xFF3366CC);
    await tester.pumpAndSettle();
    expect(
      [for (final layer in cel(0).layers.layers) layer.laying.layerColor?.main],
      [0xFF3366CC, 0xFF3366CC],
    );
    expect(session.historyManager.undoCount, steps + 1);
    hand().toggle();
    await tester.pumpAndSettle();
    expect(inColour(), [false, false]);
    expect(dot(1, 'main'), findsNothing);
    session.undo();
    await tester.pumpAndSettle();
    expect(inColour(), [true, true]);

    await tester.tap(dot(1, 'main'));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey<String>('color-picker-status')),
      findsOneWidget,
    );
  });

  group('where a carried layer lands', () {
    final layers = CelLayers(
      nodes: [
        CelLayer.first,
        CelFolder(
          nodes: const [CelLayer(number: 2), CelLayer(number: 3)],
        ),
        const CelLayer(number: 4),
      ],
    );
    const layer = LayerId('row');
    const frame = FrameId('cel');
    const linked = LayerId('a row linked with it');
    InnerLayerDrop? drop(List<int> from, InnerLayerAim aim) =>
        innerLayerDropAt(
          layers,
          [(row: layer, cel: frame, at: from)],
          aim,
          celOf: (held) => (
            held.row == linked ? layer : held.row,
            held.cel,
          ),
        );
    List<int>? landing(List<int> from, List<int> over, double down) => drop(
      from,
      (line: 0, down: down, held: (row: layer, cel: frame, at: over)),
    )?.to.at;

    test('over it or under it, by the half the hand is on', () {
      expect(landing([0], [2], 0.2), [2]);
      expect(landing([0], [2], 0.8), [1]);
      expect(landing([2], [0], 0.8), [0]);
    });
    test('the lower half of a folder is the top of what it holds', () {
      expect(landing([2], [1], 0.8), [1, 2]);
      expect(landing([0], [1], 0.8), [0, 2]);
      expect(landing([1, 0], [1], 0.8), [1, 1]);
    });
    test('nowhere in itself, and nowhere it already is', () {
      expect(landing([1], [1, 0], 0.2), isNull);
      expect(landing([1], [1], 0.8), isNull);
      expect(landing([0], [1], 0.2), [1]);
      expect(landing([2], [1], 0.2), isNull);
    });
    test('a row that lists cels is one drawn on, and takes a layer', () {
      for (final kind in LayerKind.values) {
        if (kind.isDrawingCel) {
          expect(kind.acceptsBrushInput, isTrue, reason: kind.name);
        }
      }
    });
    test('on its cel\'s own line, at the top of all of it, drawn under that '
        'line wherever on it the hand is', () {
      for (final down in const [0.2, 0.8]) {
        expect(
          drop(const [0], (
            line: 4,
            down: down,
            held: (row: layer, cel: frame, at: const []),
          ))?.line,
          5,
        );
      }
      expect(landing([0], [], 0.2), [2]);
      expect(landing([0], [], 0.8), [2]);
      expect(landing([2], [], 0.8), isNull);
    });
    test('in another cel, whose places nothing carried is taken out of', () {
      expect(
        drop(const [0], (
          line: 0,
          down: 0.2,
          held: (row: layer, cel: const FrameId('other'), at: const [2]),
        ))?.to.at,
        [3],
      );
      expect(
        drop(const [1], (
          line: 5,
          down: 0.8,
          held: (row: layer, cel: const FrameId('other'), at: const [1]),
        )),
        isA<InnerLayerDrop>()
            .having((it) => it.to.cel, 'cel', const FrameId('other'))
            .having((it) => it.to.at, 'gap', [1, 2])
            .having((it) => it.line, 'line', 6),
      );
    });
    // F-759, 검증 2027-01-01: the id alone says neither.
    test('on a row linked with its own it is in its own cel, and on one whose '
        'link was cut in another, though of one id', () {
      List<int>? on(LayerId row) => drop(const [0], (
        line: 0,
        down: 0.2,
        held: (row: row, cel: frame, at: const [2]),
      ))?.to.at;
      expect(on(linked), [2]);
      expect(on(const LayerId('a row whose link was cut')), [3]);
    });
  });
}
