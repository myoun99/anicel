import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/cel_layers.dart';
import 'package:anicel/src/models/cel_layers_edited.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_blend_mode.dart';
import 'package:anicel/src/models/layer_color.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/panels/inner_layer_carry.dart';
import 'package:anicel/src/ui/panels/inner_layer_hands.dart';
import 'package:anicel/src/ui/panels/layer_cel_row.dart';
import 'package:anicel/src/ui/panels/layers_panel.dart';
import 'package:anicel/src/ui/panels/layers_panel_view.dart';
import 'package:anicel/src/ui/session/tab_rail_wiring.dart';
import 'package:anicel/src/ui/theme/app_theme.dart';
import 'package:anicel/src/ui/timeline/layer_rail_columns.dart'
    show LayerFoldTwirl;
import 'package:anicel/src/ui/widgets/drag_chip.dart';
import 'package:anicel/src/ui/widgets/panel_flyout.dart' show PanelFlyoutItem;

import '../../helpers/a_session_of_painted_rows.dart'
    show drawingRow, mirrorsOn;
import '../../helpers/named_finders.dart';
import '../../helpers/number_pad_keyboard.dart';
import '../../helpers/text_finders.dart';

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
  List<String> lines(WidgetTester tester) => [
    for (final line in [
      for (final element in find.byType(LayerCelRow).evaluate())
        (
          top: tester.getTopLeft(find.byWidget(element.widget)).dy,
          name: (element.widget as LayerCelRow).face.nameOf(),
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

  /// A press of the pill's own button.
  Future<void> pressPill(WidgetTester tester, String key) async {
    await tester.tap(find.byKey(ValueKey<String>(key)));
    await tester.pumpAndSettle();
  }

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
    expect(find.named('layers-cel-row-$mirror-${own.cel.id}-0'), findsNothing);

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
      session.standingCelLayers.numberIn(innerLayersStoodIn(session)!.cel),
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
    expect(lines(tester), ['Layer 1'], reason: 'F-758: one is shown too');
    expect(stoodAt(tester, lineAt(0, [0])), isTrue);
    await pressPill(tester, 'layers-inner-delete');
    expect(cel(0).layers.layers, hasLength(1));

    await pressPill(tester, 'layers-inner-add');
    await pressPill(tester, 'layers-inner-add');
    expect(lines(tester), ['Layer 3', 'Layer 2', 'Layer 1']);
    expect(session.standingCelLayers.numberIn(cel(0)), 3);
    expect(stoodAt(tester, lineAt(0, [2])), isTrue);

    await tester.tap(lineAt(0, [0]));
    await tester.pumpAndSettle();
    expect(session.standingCelLayers.numberIn(cel(0)), 1);
    await pressPill(tester, 'layers-inner-add');
    expect(lines(tester), ['Layer 3', 'Layer 2', 'Layer 4', 'Layer 1']);

    await pressPill(tester, 'layers-inner-delete');
    expect(lines(tester), ['Layer 3', 'Layer 2', 'Layer 1']);
    expect(session.standingCelLayers.numberIn(cel(0)), 1);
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
    expect(lines(tester), ['Layer 1']);
    expect(twirl, findsOneWidget);
    session.selectFrameIndex(0);
    await tester.pumpAndSettle();
    expect(lines(tester), ['Layer 2', 'Layer 1']);
    expect(twirl, findsOneWidget);
    expect(session.standingCelLayers.numberIn(cel(0)), 2);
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
    expect(session.standingCelLayers.numberIn(cel(1)), 1);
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
      (row: row, cel: cels[0], at: const []),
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

  testWidgets('and so does its layer\'s row, where that is the row of the '
      'cel', (tester) async {
    await pump(tester, now);
    String said() => tester
        .widget<Text>(
          find.descendant(
            of: find.named('layers-layer-blend-$row'),
            matching: find.anyText(),
          ),
        )
        .data!;
    expect(said(), 'Normal', reason: 'a cel of one plain layer is laid');
    session.celLayers.add(row, cels[0]);
    await tester.pumpAndSettle();
    expect(said(), 'Pass Through');
    session.celLayers.lay(
      (row: row, cel: cels[0], at: const []),
      (now) => now.withOpacity(0.5),
    );
    session.opacityVerbs.setLayerOpacity(layerId: row, opacity: 0.5);
    await tester.pumpAndSettle();
    expect(said(), 'Pass Through', reason: 'at any strength');
    session.celLayers.lay(
      (row: row, cel: cels[0], at: const []),
      (now) => (
        opacity: now.opacity,
        blendMode: now.blendMode,
        isVisible: now.isVisible,
        clipsToBelow: now.clipsToBelow,
        layerColor: const LayerColor(main: 0xFFFF0000),
      ),
    );
    await tester.pumpAndSettle();
    expect(said(), 'Normal');
  });

  testWidgets('a layer carried by its name lands where the line stands, and '
      'nowhere where it is let go off its cel', (tester) async {
    session.celLayers
      ..add(row, cels[0])
      ..add(row, cels[0]);
    await pump(tester, now);
    expect(lines(tester), ['Layer 3', 'Layer 2', 'Layer 1']);
    final hand = await tester.startGesture(
      tester.getCenter(find.text('Layer 3')),
    );
    await hand.moveTo(tester.getCenter(lineAt(0, [1])));
    await tester.pump();
    await hand.moveTo(
      tester.getBottomLeft(lineAt(0, [0])) + const Offset(200, -4),
    );
    await tester.pump();
    expect(find.byType(InnerLayerDropLine), findsOneWidget);
    final chip = tester.widget<DragChip>(find.byType(DragChip));
    expect([for (final item in chip.items) item.label], ['Layer 3']);
    await hand.up();
    await tester.pumpAndSettle();
    expect(find.byType(InnerLayerDropLine), findsNothing);
    expect(lines(tester), ['Layer 2', 'Layer 1', 'Layer 3']);

    final off = await tester.startGesture(
      tester.getCenter(find.text('Layer 3')),
    );
    await off.moveBy(const Offset(0, 60));
    await tester.pump();
    await off.moveTo(const Offset(280, 590));
    await tester.pump();
    await off.up();
    await tester.pumpAndSettle();
    expect(lines(tester), ['Layer 2', 'Layer 1', 'Layer 3']);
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
    expect(lines(tester), ['Folder', 'Layer 2', 'Layer 1']);
    await press(tester, 'layers-cel-twirl-$row-${cels[0]}-1');
    expect(lines(tester), ['Folder', 'Layer 1']);
    expect(stoodAt(tester, lineAt(0, [1])), isTrue);
    await pick(lineAt(0, [1]), 'inner-folder-dissolve');
    expect(lines(tester), ['Layer 2', 'Layer 1']);
    await pick(lineAt(0, [1]), 'inner-layer-duplicate');
    expect(lines(tester), ['Layer 3', 'Layer 2', 'Layer 1']);
    await pick(lineAt(0, [2]), 'inner-layer-delete');
    expect(lines(tester), ['Layer 2', 'Layer 1']);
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
        (row: row, cel: cels[0], at: at),
        cel(0).layers.nodeAt(at)!,
      ))
        if (entry case PanelFlyoutItem(
          keyValue: 'inner-layer-merge-down',
          :final enabled,
        ))
          enabled,
    ].single;

    expect((merges([1]), merges([0])), (true, false));
    session.celLayers.folder(
      (row: row, cel: cels[0], at: const [1]),
      laying: laidPlain,
    );
    expect((merges([1]), merges([1, 0])), (true, false));
    session.celLayers.add(row, cels[0]);
    expect(cel(0).layers.layers.map((layer) => layer.number), [1, 2, 3]);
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
    List<int>? landing(List<int> from, List<int> over, double down) =>
        innerLayerDropAt(
          layers,
          (row: layer, cel: frame, at: from),
          (line: 0, down: down, held: (row: layer, cel: frame, at: over)),
        )?.to;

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
    test('nowhere in another cel', () {
      expect(
        innerLayerDropAt(
          layers,
          (row: layer, cel: frame, at: const [0]),
          (
            line: 0,
            down: 0.2,
            held: (row: layer, cel: const FrameId('other'), at: const [2]),
          ),
        ),
        isNull,
      );
    });
  });
}
