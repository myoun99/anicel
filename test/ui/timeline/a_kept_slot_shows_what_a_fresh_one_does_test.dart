import 'dart:convert';

import 'package:anicel/src/models/attached_mode.dart';
import 'package:anicel/src/models/attached_placement.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_blend_mode.dart';
import 'package:anicel/src/models/layer_color.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/layer_mark.dart';
import 'package:anicel/src/models/layer_process.dart';
import 'package:anicel/src/models/se_sound.dart';
import 'package:anicel/src/models/unread_json.dart';
import 'package:anicel/src/ui/timeline/berth_row.dart';
import 'package:anicel/src/ui/timeline/layer_color_dots.dart';
import 'package:anicel/src/ui/timeline/layer_rail_columns.dart'
    show LayerTypeButton;
import 'package:anicel/src/ui/timeline/layer_matte_link.dart'
    show idleLayerMatteHands;
import 'package:anicel/src/ui/timeline/timeline_grid_metrics.dart';
import 'package:anicel/src/ui/timeline/timeline_layer_controls_row.dart';
import 'package:anicel/src/ui/widgets/rail_glyph_button.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/app_faces.dart';
import '../../helpers/named_finders.dart';
import '../../helpers/reference_to.dart';

/// 🚨★★★A ROW THAT SHOWS SOMETHING ELSE BUILDS THE SLOTS THAT SHOW IT, AND NO
/// OTHER ([KeptSlots], card a-frames-build-takes-a-fifth-of-a-second-under-
/// the-hand) — and shows, slot by slot, what a row built afresh shows.
///
/// Each fact of a slot is turned here alone, on a row that stands in a berth
/// ([BerthRow]): what the row then shows is held against a fresh row's, so a
/// fact a slot forgets is a word or a glyph left as it was.
void main() {
  setUpAll(loadIcons);
  final unread = UnreadJson(const {'kind': 'later'}, kind: 'later');
  Layer aLayer(LayerKind kind) => Layer(
    id: const LayerId('row'),
    name: 'A',
    kind: kind,
    unread: kind == LayerKind.unread ? unread : null,
    frames: const [],
  );

  final dragged = ValueNotifier<({Set<LayerId> layerIds, double opacity})?>(
    (layerIds: {const LayerId('row')}, opacity: 0.25),
  );
  tearDownAll(dragged.dispose);

  TimelineLayerControlsRow row(
    Layer layer, {
    Axis axis = Axis.horizontal,
    bool lanesExpanded = false,
    bool big = false,
    bool onion = false,
    bool pastAllowance = false,
    bool graphOpen = false,
    LayerFxState fx = LayerFxState.on,
    AttachedPlacement? arrow,
    GroupFoldFace fold = (folder: false, above: null, below: null),
    ({bool inverted})? matte,
    bool drags = false,
    void Function(String verb)? heard,
    String? without,
  }) {
    void hear(String verb) => heard?.call(verb);
    T? unless<T>(String verb, T hand) => verb == without ? null : hand;
    return TimelineLayerControlsRow(
      axis: axis,
      keyPrefix: axis == Axis.horizontal ? 'timeline' : 'xsheet',
      mainExtent: axis == Axis.horizontal ? null : 700,
      layer: layer,
      metrics: TimelineGridMetrics.defaults,
      onSelectLayer: (_) => hear('select'),
      onToggleLayerVisibility: (_) => hear('eye'),
      onLayerOpacityChanged: (_, _) => hear('opacity'),
      onLayerOpacityChangeEnd: (_, _) => hear('opacity end'),
      onToggleLayerTimesheet: (_) => hear('sheet'),
      onLayerMarkSelected: (_, _) => hear('mark'),
      kindMenu: unless(
        'kind',
        (takes: (_, _) => true, pick: (_, _) => hear('kind')),
      ),
      onOpenLayerColor: unless('colour', (_, _, _) => hear('colour')),
      onToggleAttachSynced: unless('sync', (_) => hear('sync')),
      onToggleLayerClip: (_) => hear('clip'),
      matteFace: matte,
      matte: idleLayerMatteHands,
      onToggleLayerMute: unless('mute', (_) => hear('mute')),
      onLayerTotalVolumeChangeEnd: unless('total', (_, _) => hear('total')),
      onOpenCameraPath: unless('path', (_) async => hear('path')),
      isMoviePastAllowance: pastAllowance,
      hasLanes: true,
      lanesExpanded: lanesExpanded,
      onToggleLanes: (_) => hear('lanes'),
      big: big,
      onToggleBigRow: (_) => hear('big'),
      groupFold: fold,
      onToggleGroupFold: (_, _) => hear('fold'),
      attachArrowPlacement: arrow,
      fxState: fx,
      onToggleLayerFx: (_) => hear('fx'),
      onionSkinEnabled: onion,
      onToggleLayerOnionSkin: (_) => hear('onion'),
      opacityDragPreview: drags ? dragged : null,
      onLayerBlendModeSelected: (_, _) => hear('blend'),
      headsGraph: true,
      graphOpen: graphOpen,
      laneGraphVerbs: unless('graph', (
        toggle: (_) => hear('graph'),
        togglePin: (_) {},
        plot: (_, _) {},
        resize: (_, _) {},
        enlarge: (_) {},
        pen: (_) {},
        transformBox: (_) {},
        snap: (_) {},
      )),
    );
  }

  final onPaper = GlobalKey();
  Widget inABerth(
    TimelineLayerControlsRow row, {
    ThemeData? theme,
  }) => MaterialApp(
    theme: theme,
    themeAnimationDuration: Duration.zero,
    home: Material(
      child: Align(
        alignment: Alignment.topLeft,
        child: RepaintBoundary(
          key: onPaper,
          child: BerthRow(layer: row.layer, child: row),
        ),
      ),
    ),
  );

  /// What the row shows and says: each of its widgets with what it says of
  /// itself, but for what only tells two objects of one look apart, whether
  /// a button that wears no other look has a press — and its pixels, for a
  /// face that draws itself says nothing.
  Future<List<String>> shownBy(WidgetTester tester) async {
    final shown = <String>[];
    void tell(Element element) {
      final widget = element.widget;
      shown.add(
        [
          widget.runtimeType,
          for (final told in widget.toDiagnosticsNode().getProperties())
            if (told.value is! Function && told.value is! Listenable)
              '${told.name}: ${told.toDescription()}',
          ...switch (widget) {
            RichText(:final text) => [text.toPlainText()],
            RailGlyphButton(:final tooltip) => [tooltip],
            LayerTypeButton(:final kindChoices) => [kindChoices == null],
            LayerColorDots(:final onOpen) => [onOpen == null],
            _ => const [],
          },
        ].join(' · ').replaceAll(RegExp('#[0-9a-f]{5}'), ''),
      );
      element.visitChildren(tell);
    }

    tester.element(find.byType(TimelineLayerControlsRow)).visitChildren(tell);
    final paper =
        onPaper.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final pixels = await tester.runAsync(() async {
      final image = await paper.toImage();
      final bytes = await image.toByteData();
      image.dispose();
      return bytes!.buffer.asUint8List();
    });
    return shown..add(base64Encode(pixels!));
  }

  final cel = aLayer(LayerKind.animation);
  final changes = <String, (Widget Function(), Widget Function())>{};
  void turned(
    String said,
    TimelineLayerControlsRow from,
    TimelineLayerControlsRow to,
  ) => changes[said] = (() => inABerth(from), () => inABerth(to));

  turned('the name', row(cel), row(cel.copyWith(name: 'Another')));
  turned(
    'the label',
    row(cel),
    row(cel.copyWith(mark: const LayerMark(process: LayerProcess.layout))),
  );
  turned(
    'the sheet\'s mark',
    row(cel),
    row(cel.copyWith(onTimesheet: !cel.onTimesheet)),
  );
  turned('the opacity', row(cel), row(cel.copyWith(opacity: 0.5)));
  turned('the opacity a drag previews', row(cel), row(cel, drags: true));
  turned(
    'the blend',
    row(cel),
    row(cel.copyWith(blendMode: LayerBlendMode.multiply)),
  );
  turned('the clip', row(cel), row(cel.copyWith(clipsToBelow: true)));
  turned(
    'the colour it shows in',
    row(cel),
    row(cel.copyWith(layerColor: const LayerColor(main: 0xFF3E8CEC))),
  );
  for (final kind in LayerKind.values) {
    turned('the kind: ${kind.name}', row(cel), row(aLayer(kind)));
    turned('the kind from: ${kind.name}', row(aLayer(kind)), row(cel));
  }
  final folder = aLayer(LayerKind.folder);
  turned(
    'a cell not read',
    row(cel),
    row(
      Layer(
        id: cel.id,
        name: cel.name,
        frames: const [],
        unreadEntries: [(index: 0, length: 1, exposure: unread)],
      ),
    ),
  );
  final movie = cel.copyWith(mediaReference: referenceTo('/clips/a.mp4'));
  turned('a movie', row(cel), row(movie));
  turned(
    'a movie past the allowance',
    row(movie),
    row(movie, pastAllowance: true),
  );
  turned('a folder shut', row(folder), row(folder.copyWith(collapsed: true)));
  final sound = aLayer(LayerKind.se);
  turned('the sound off', row(sound), row(sound.copyWith(muted: true)));
  turned(
    'the total',
    row(sound),
    row(sound.copyWith(seSound: const SeSound(totalVolume: 0.5))),
  );
  turned('the lanes', row(cel), row(cel, lanesExpanded: true));
  turned('the big row', row(cel), row(cel, big: true));
  turned('the onion', row(cel), row(cel, onion: true));
  turned('the fx', row(cel), row(cel, fx: LayerFxState.off));
  turned('the matte', row(cel), row(cel, matte: (inverted: false)));
  turned(
    'the matte turned',
    row(cel, matte: (inverted: false)),
    row(cel, matte: (inverted: true)),
  );
  turned(
    'the fold',
    row(cel),
    row(cel, fold: (folder: null, above: true, below: false)),
  );
  final riding = cel.copyWith(
    attachedToLayerId: const LayerId('base'),
    attachedMode: AttachedMode.synced,
  );
  turned(
    'the arrow',
    row(riding, arrow: AttachedPlacement.above),
    row(riding, arrow: AttachedPlacement.below),
  );
  turned(
    'the arrow\'s way',
    row(riding, arrow: AttachedPlacement.above),
    row(
      riding.copyWith(attachedMode: AttachedMode.free),
      arrow: AttachedPlacement.above,
    ),
  );
  turned(
    'the arrow of a row that rides none',
    row(
      riding.copyWith(attachedMode: AttachedMode.free),
      arrow: AttachedPlacement.above,
    ),
    row(cel, arrow: AttachedPlacement.above),
  );
  // One press at a time: two of one slot told together, either would do.
  final coloured = cel.copyWith(
    layerColor: const LayerColor(main: 0xFF3E8CEC),
  );
  final camera = aLayer(LayerKind.camera);
  turned('its graph opened', row(camera), row(camera, graphOpen: true));
  for (final (verb, layer) in [
    ('kind', coloured),
    ('colour', coloured),
    ('mute', sound),
    ('total', sound),
    // The camera's two stand side by side: one gone leaves the other.
    ('path', camera),
    ('graph', camera),
  ]) {
    turned('the press of the $verb', row(layer), row(layer, without: verb));
  }
  turned(
    'the arrow\'s press',
    row(riding, arrow: AttachedPlacement.above),
    row(riding, arrow: AttachedPlacement.above, without: 'sync'),
  );
  turned('the side it lies on', row(cel), row(cel, axis: Axis.vertical));
  changes['the colours of the app'] = (
    () => inABerth(row(cel)),
    () => inABerth(row(cel), theme: ThemeData.dark()),
  );

  for (final MapEntry(key: said, value: (from, to)) in changes.entries) {
    testWidgets('$said turned: each slot as a fresh one', (tester) async {
      await tester.pumpWidget(from());
      await tester.pumpAndSettle();
      final before = await shownBy(tester);
      await tester.pumpWidget(to());
      await tester.pumpAndSettle();
      final kept = await shownBy(tester);

      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(to());
      await tester.pumpAndSettle();
      final fresh = await shownBy(tester);
      expect(kept.length, fresh.length);
      for (final (index, said) in fresh.indexed) {
        expect(kept[index] == said, isTrue, reason: _short(said));
      }
      if (said != 'the kind: ${cel.kind.name}' &&
          said != 'the kind from: ${cel.kind.name}') {
        expect(
          listEquals(kept, before),
          isFalse,
          reason: '⛔premise: it shows',
        );
      }
    });
  }

  /// What was built again of the row between two builds of it.
  Future<Set<Type>> builtAgain(WidgetTester tester, Widget next) async {
    final built = <Type>{};
    debugOnRebuildDirtyWidget = (element, _) =>
        built.add(element.widget.runtimeType);
    addTearDown(() => debugOnRebuildDirtyWidget = null);
    await tester.pumpWidget(next);
    debugOnRebuildDirtyWidget = null;
    return built;
  }

  testWidgets('🎯a name turned builds the name, and no button beside it', (
    tester,
  ) async {
    await tester.pumpWidget(inABerth(row(cel)));
    await tester.pumpAndSettle();
    final built = {
      for (final type in await builtAgain(
        tester,
        inABerth(row(cel.copyWith(name: 'Another'))),
      ))
        '$type',
    };
    expect(built, contains('TimelineLayerControlsRow'), reason: '⛔premise');
    expect(find.text('Another'), findsOneWidget);
    for (final button in [
      'LayerMarkChip',
      'LayerTimesheetToggleButton',
      'LayerTypeButton',
      'ClipButton',
      'LayerMatteButton',
      'FxToggleButton',
      'LayerVisibilityToggleButton',
      'FieldSlider',
      'LayerBlendSteps',
      'LayerBlendModeChip',
      'LayerFoldTwirl',
      'AppIconButton',
      'RailGlyphButton',
    ]) {
      expect(built, isNot(contains(button)), reason: button);
    }
  });

  testWidgets('a row in no berth is built whole: its host\'s own verbs are '
      'the ones pressed', (tester) async {
    final heard = <String>[];
    Widget app(String by) => MaterialApp(
      home: Material(
        child: Align(
          alignment: Alignment.topLeft,
          child: row(cel, heard: (verb) => heard.add('$by $verb')),
        ),
      ),
    );
    await tester.pumpWidget(app('the first'));
    await tester.pumpWidget(app('the next'));
    await tester.tap(find.named('timeline-layer-visibility-row'));
    await tester.pumpAndSettle();
    expect(heard, ['the next eye']);
  });
}

/// [said], where a row's whole pixels are not worth a page.
String _short(String said) =>
    said.length > 300 ? 'the pixels' : said;
