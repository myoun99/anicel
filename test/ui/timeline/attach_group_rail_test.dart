import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/attached_layer_resolve.dart';
import 'package:anicel/src/models/attached_mode.dart';
import 'package:anicel/src/models/attached_placement.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_folder.dart' show createFolderLayer;
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/timeline/layer_timeline_grid.dart';
import 'package:anicel/src/ui/timeline/timeline_cell_exposure_state.dart';
import 'package:anicel/src/ui/timeline/timeline_drag_preview.dart';
import 'package:anicel/src/ui/timeline/timeline_orientation.dart';
import 'package:anicel/src/ui/timeline/timeline_panel.dart';
import 'package:anicel/src/ui/timeline/timeline_grid_hooks.dart';
import 'package:anicel/src/ui/text/app_strings.dart';
import 'package:anicel/src/ui/timeline/layer_label_controls.dart'
    show layerKindIcon;
import 'package:anicel/src/ui/widgets/rail_glyph_button.dart';

import '../../helpers/app_icon_button_probe.dart';
import '../../helpers/named_finders.dart';
import '../../helpers/room_for_the_pills.dart';

const _arrow = Icons.subdirectory_arrow_right;

/// UI-R20 P6 (#8–#11): the attach-layer rail — placement arrows instead
/// of kind icons, the group fold twirl, and the + flyout entrance.
void main() {
  Layer layer(
    String id, {
    LayerId? attachedTo,
    AttachedPlacement placement = AttachedPlacement.above,
  }) {
    return Layer(
      id: LayerId(id),
      name: id,
      frames: [Frame(id: FrameId('$id-cel'), duration: 1)],
      timeline: const {},
      attachedToLayerId: attachedTo,
      attachedPlacement: placement,
    );
  }

  Widget grid({
    required List<Layer> layers,
    LayerId activeLayerId = const LayerId('base'),
    Set<LayerId> attachFoldedRowIds = const {},
    void Function(LayerId layerId, AttachedPlacement? side)? onToggleGroupFold,
    ValueChanged<LayerId>? onToggleAttachSynced,
  }) {
    return MaterialApp(
      home: Scaffold(
        body: SizedBox(
          width: 900,
          height: 260,
          child: LayerTimelineGrid(
hooks: TimelineGridHooks(activeLayer: ValueNotifier(activeLayerId),
frameCursor: ValueNotifier<int>(0),
playbackFrameCount: 12,
exposureStateForLayer: (_, _) =>
                TimelineCellExposureState.uncovered,
onSelectLayer: (_) {},
onSelectFrame: (_) {},
onToggleLayerVisibility: (_) {},
onLayerOpacityChanged: (_, _) {},
onToggleLayerTimesheet: (_) {},
onLayerMarkSelected: (_, _) {},
attachFoldedRowIds: attachFoldedRowIds,
onToggleGroupFold: onToggleGroupFold,
onToggleAttachSynced: onToggleAttachSynced,
attachGroups: attachGroupRowsBySide(layers),
attachArrowPlacementOf: (layerId) => attachArrowPlacement(
              layers.firstWhere((layer) => layer.id == layerId),
              layers,
            ),),
layers: layers,
),
        ),
      ),
    );
  }

  final baseWithGroup = [
    layer('base'),
    layer('up1', attachedTo: const LayerId('base')),
    layer(
      'down1',
      attachedTo: const LayerId('base'),
      placement: AttachedPlacement.below,
    ),
    layer('plain'),
  ];

  /// What folding both halves of the base takes off the rail.
  final groupRows = {const LayerId('up1'), const LayerId('down1')};

  testWidgets('attach rows carry the placement arrow in the SHEET slot — '
      'up-attach bends up-right (flipped), down-attach down-right — and '
      'the type cell keeps the KIND (R10 R3)', (tester) async {
    await tester.pumpWidget(grid(layers: baseWithGroup));

    // The NEAREST Transform ancestor is the Transform.flip wrapper
    // (find.ancestor walks inside-out, so .first is the closest).
    Transform flipOf(String id) => tester.widget<Transform>(
      find
          .ancestor(
            of: find.named('timeline-layer-attach-arrow-$id'),
            matching: find.byType(Transform),
          )
          .first,
    );
    // Transform.flip(flipY: true) mirrors vertically: scaleY < 0.
    expect(flipOf('up1').transform.storage[5], lessThan(0));
    expect(flipOf('down1').transform.storage[5], greaterThan(0));

    // The arrow moved OUT of the type cell (R10 R3): an attach row was
    // the one row that could not say what kind of row it was, and the
    // sheet slot beside it was reserved-and-empty on exactly those rows.
    IconData? typeGlyph(String id) => tester
        .appIconButton(
          find.named('timeline-layer-type-button-$id'),
        )
        .icon;
    expect(
      typeGlyph('up1'),
      layerKindIcon(layer('up1').kind),
      reason: 'the type cell is ALWAYS the kind now',
    );
    expect(
      typeGlyph('base'),
      layerKindIcon(layer('base').kind),
      reason: 'regular rows keep their kind icon',
    );
    // …and the sheet toggle stays off attach rows: one slot, one mark.
    expect(
      find.named('timeline-layer-timesheet-up1'),
      findsNothing,
    );
  });

  testWidgets('🎯the arrow of an attach row is a button, pressed as the press '
      'lands: it names its row, and its tip the way it rides — drawn as the '
      'picture is, up for a row above', (tester) async {
    final pressed = <String>[];
    await tester.pumpWidget(
      grid(
        layers: [
          layer('base'),
          layer('up1', attachedTo: const LayerId('base')),
          layer(
            'down1',
            attachedTo: const LayerId('base'),
            placement: AttachedPlacement.below,
          ).copyWith(attachedMode: AttachedMode.free),
        ],
        onToggleAttachSynced: (id) => pressed.add(id.value),
      ),
    );
    RailGlyphButton arrow(String id) => tester.widget<RailGlyphButton>(
      find.named('timeline-layer-attach-arrow-$id'),
    );

    expect(arrow('up1').tooltip, AppText.strings.tlAttachSynced);
    expect(arrow('down1').tooltip, AppText.strings.tlAttachFree);
    expect(
      [for (final id in ['up1', 'down1']) (arrow(id).glyph as RailIconGlyph)],
      [
        for (final flipped in [true, false])
          isA<RailIconGlyph>()
              .having((glyph) => glyph.icon, 'icon', _arrow)
              .having((glyph) => glyph.flipped, 'flipped', flipped),
      ],
    );

    // The row's one glyph is drawn over, about the middle of its button.
    final up = tester.renderObject<RenderBox>(
      find.named('timeline-layer-attach-arrow-up1'),
    );
    expect(
      up,
      paints
        ..translate(x: 0, y: up.size.height)
        ..scale(x: 1, y: -1)
        ..paragraph(),
    );
    expect(
      tester.renderObject(find.named('timeline-layer-attach-arrow-down1')),
      isNot(paints..scale()),
    );

    for (final id in ['up1', 'down1']) {
      final press = await tester.startGesture(
        tester.getCenter(find.named('timeline-layer-attach-arrow-$id')),
      );
      await tester.pump();
      expect(pressed, [id]);
      await press.up();
      await tester.pump();
      pressed.clear();
    }
  });

  testWidgets('a row turned from synced to free is built again: its arrow\'s '
      'tip says so', (tester) async {
    Widget turned(AttachedMode mode) => grid(
      layers: [
        layer('base'),
        layer(
          'up1',
          attachedTo: const LayerId('base'),
        ).copyWith(attachedMode: mode),
      ],
      onToggleAttachSynced: (_) {},
    );
    String tip() => tester
        .widget<RailGlyphButton>(
          find.named('timeline-layer-attach-arrow-up1'),
        )
        .tooltip;

    await tester.pumpWidget(turned(AttachedMode.synced));
    expect(tip(), AppText.strings.tlAttachSynced);
    await tester.pumpWidget(turned(AttachedMode.free));
    expect(tip(), AppText.strings.tlAttachFree);
  });

  testWidgets('a folder\'s arrow over a group is a picture: it rides '
      'nothing itself', (tester) async {
    final folder = createFolderLayer(id: const LayerId('f'), name: 'BOOK');
    await tester.pumpWidget(
      grid(
        layers: [
          layer('base'),
          layer('m', attachedTo: const LayerId('base')).copyWith(
            folderId: const LayerId('f'),
          ),
          folder,
        ],
        onToggleAttachSynced: (_) {},
      ),
    );
    expect(find.named('timeline-layer-attach-arrow-f'), findsOneWidget);
    expect(
      tester.widget(find.named('timeline-layer-attach-arrow-f')),
      isNot(isA<RailGlyphButton>()),
    );
  });

  testWidgets('🎯nor is one a button on a folder that rides the base itself', (
    tester,
  ) async {
    await tester.pumpWidget(
      grid(
        layers: [
          layer('base'),
          createFolderLayer(
            id: const LayerId('f'),
            name: 'BOOK',
          ).copyWith(attachedToLayerId: const LayerId('base')),
        ],
        onToggleAttachSynced: (_) {},
      ),
    );
    expect(find.named('timeline-layer-attach-arrow-f'), findsOneWidget);
    expect(
      tester.widget(find.named('timeline-layer-attach-arrow-f')),
      isNot(isA<RailGlyphButton>()),
    );
  });

  testWidgets('an ORGANIZER folder points the SAME way in both orientations '
      '— its direction is stack order, and the horizontal rail is handed a '
      'REVERSED list (R10 R3)', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1200, 700));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    // Model order, bottom → top: the base, its attach member, then the
    // 공정 organizer folder holding that member directly above it. The
    // group therefore stacks ABOVE the base ⇒ up-arrow on every surface.
    final folder = createFolderLayer(id: const LayerId('f'), name: 'BOOK');
    final member = layer('m', attachedTo: const LayerId('base')).copyWith(
      folderId: const LayerId('f'),
    );
    final model = [layer('base'), member, folder];
    expect(
      attachArrowPlacement(folder, model),
      AttachedPlacement.above,
      reason: 'the fixture really is an above-stacked organizer',
    );

    double flipSignOf(String id) => tester
        .widget<Transform>(
          find
              .ancestor(
                of: find.named('$id-layer-attach-arrow-f'),
                matching: find.byType(Transform),
              )
              .first,
        )
        .transform
        .storage[5];

    for (final orientation in TimelineOrientation.values) {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TimelinePanel(
              layers: model,
              activeLayer: ValueNotifier(const LayerId('base')),
              frameCursor: ValueNotifier<int>(0),
              playbackFrameCount: 12,
              exposureStateForLayer: (_, _) =>
                  TimelineCellExposureState.uncovered,
              onSelectLayer: (_) {},
              onSelectFrame: (_) {},
              onAddLayer: () {},
              onToggleLayerVisibility: (_) {},
              onLayerOpacityChanged: (_, _) {},
              onToggleLayerTimesheet: (_) {},
              onLayerMarkSelected: (_, _) {},
              orientation: orientation,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final prefix = orientation == TimelineOrientation.horizontal
          ? 'timeline'
          : 'xsheet';
      expect(
        flipSignOf(prefix),
        lessThan(0),
        reason:
            'the $prefix rail must draw the UP arrow — the horizontal one '
            'renders sectionedLayerOrder(...).reversed, so resolving the '
            'arrow from the list it holds inverts it on that surface alone',
      );
    }
  });

  testWidgets('the fold twirl shows ONLY on bases that carry attach rows; '
      'tapping a half reports the base id and its side (UI-R20 #9, '
      'I-175)', (tester) async {
    final toggled = <String>[];
    await tester.pumpWidget(
      grid(
        layers: baseWithGroup,
        onToggleGroupFold: (id, side) =>
            toggled.add('${id.value} ${side?.name}'),
      ),
    );

    for (final side in const ['above', 'below']) {
      expect(
        find.named('timeline-attach-twirl-$side-base'),
        findsOneWidget,
      );
      expect(
        find.named('timeline-attach-twirl-$side-plain'),
        findsNothing,
        reason: 'no group, no twirl',
      );
    }

    await tester.tap(find.named('timeline-attach-twirl-above-base'));
    await tester.tap(find.named('timeline-attach-twirl-below-base'));
    expect(toggled, ['base above', 'base below']);
  });

  testWidgets('a folded group renders no attach rows — the active one '
      'included (UI-R20 #9, ↩️F-169)', (tester) async {
    await tester.pumpWidget(
      grid(
        layers: baseWithGroup,
        attachFoldedRowIds: groupRows,
        onToggleGroupFold: (_, _) {},
      ),
    );
    expect(
      find.named('timeline-layer-row-up1'),
      findsNothing,
    );
    expect(
      find.named('timeline-layer-row-down1'),
      findsNothing,
    );
    expect(
      find.named('timeline-layer-row-base'),
      findsOneWidget,
    );

    // ↩️The ACTIVE attach row used to survive its group's fold (the
    // row-filter exemption rule). F-169 (유저 2026-09-24) took the exemption
    // out — it is what showed a handed-off row inside a shut group — and
    // nothing stands inside a fold any more (you_stand_only_on_a_shown_row).
    await tester.pumpWidget(
      grid(
        layers: baseWithGroup,
        activeLayerId: const LayerId('up1'),
        attachFoldedRowIds: groupRows,
        onToggleGroupFold: (_, _) {},
      ),
    );
    expect(
      find.named('timeline-layer-row-up1'),
      findsNothing,
    );
    expect(
      find.named('timeline-layer-row-down1'),
      findsNothing,
    );
  });

  testWidgets('while a drag previews the BASE, the attach row\'s gate '
      're-derives the mirror live from the previewed base (UI-R20 #8)', (
    tester,
  ) async {
    final base = Layer(
      id: const LayerId('base'),
      name: 'base',
      frames: [Frame(id: const FrameId('b1'), duration: 1)],
      timeline: const {0: TimelineExposure.drawing(FrameId('b1'), length: 2)},
    );
    final attach = Layer(
      id: const LayerId('up1'),
      name: '+1',
      frames: [Frame(id: const FrameId('a1'), duration: 1)],
      timeline: const {},
      attachedToLayerId: const LayerId('base'),
      baseFrameLinks: {const FrameId('b1'): const FrameId('a1')},
    );
    final display = attachedDisplayLayer(attached: attach, base: base);
    final preview = ValueNotifier<TimelineDragPreview?>(null);
    Layer? built;

    await tester.pumpWidget(
      MaterialApp(
        home: TimelineDragPreviewRowGate(
          dragPreview: preview,
          layer: display,
          rowBuilder: (context, layer) {
            built = layer;
            return const SizedBox();
          },
        ),
      ),
    );
    expect(built!.timeline[0]!.length, 2);

    // A comma drag stretches the BASE block to 5: the attach mirror
    // follows the preview live.
    preview.value = ExposureEdgeDragPreview(
      previewLayer: base.copyWith(
        timeline: const {0: TimelineExposure.drawing(FrameId('b1'), length: 5)},
      ),
    );
    await tester.pump();
    expect(built!.timeline[0]!.length, 5);
    expect(
      built!.timeline[0]!.ghost,
      isFalse,
      reason: 'the mirror re-derives as a real block (synced-block UI)',
    );
    expect(built!.timeline[0]!.frameId, const FrameId('a1'));

    // Clearing the preview returns the repository mirror.
    preview.value = null;
    await tester.pump();
    expect(built!.timeline[0]!.length, 2);
  });

  testWidgets('a FREE attach row never re-derives from a base preview '
      '(UI-R21 #3): its own timeline stays put through the drag', (
    tester,
  ) async {
    final freeAttach = Layer(
      id: const LayerId('free1'),
      name: '+1',
      frames: [Frame(id: const FrameId('a1'), duration: 1)],
      timeline: const {3: TimelineExposure.drawing(FrameId('a1'), length: 2)},
      attachedToLayerId: const LayerId('base'),
      attachedMode: AttachedMode.free,
    );
    final preview = ValueNotifier<TimelineDragPreview?>(null);
    Layer? built;

    await tester.pumpWidget(
      MaterialApp(
        home: TimelineDragPreviewRowGate(
          dragPreview: preview,
          layer: freeAttach,
          rowBuilder: (context, layer) {
            built = layer;
            return const SizedBox();
          },
        ),
      ),
    );
    expect(identical(built, freeAttach), isTrue);

    preview.value = ExposureEdgeDragPreview(
      previewLayer: Layer(
        id: const LayerId('base'),
        name: 'base',
        frames: const [],
        timeline: const {0: TimelineExposure.drawing(FrameId('b1'), length: 9)},
      ),
    );
    await tester.pump();
    expect(
      identical(built, freeAttach),
      isTrue,
      reason: 'a base drag must never overwrite a free row\'s own timeline',
    );
  });

  testWidgets('the timeline + flyout adds attach layers riding the active '
      'layer, named by side (+1 above, -1 below) and shown as attach-arrow '
      'rows (UI-R20 #8 #11)', (tester) async {
    await tester.binding.setSurfaceSize(appWindowWithRoomForItsPills);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(const MaterialApp(home: HomePage()));
    await tester.pumpAndSettle();

    // R26 #29: attach names hang off the BASE's name (B+1, B-1), so the
    // rail assertions match the SUFFIX.
    Finder attachNamed(String suffix) => find.byWidgetPredicate(
      (widget) => widget is Text && (widget.data?.endsWith(suffix) ?? false),
    );

    Future<void> addViaFlyout(String itemKey) async {
      await tester.tap(
        find.byKey(const ValueKey<String>('timeline-toolbar-add-layer-button')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey<String>(itemKey)));
      await tester.pumpAndSettle();
    }

    final session = tester
        .widget<EditorWorkspace>(find.byType(EditorWorkspace))
        .session;
    final base = session.activeLayerId!;
    await addViaFlyout('add-layer-attach-above');
    expect(attachNamed('+1'), findsWidgets);

    // Stood on the base again, below rides it on its other side. ↩️From the
    // fresh attach row it did too — I-159 stands it beside the row stood on
    // (`an_attach_row_is_added_beside_the_row_stood_on_test`).
    session.selectLayer(base);
    await tester.pumpAndSettle();
    await addViaFlyout('add-layer-attach-below');
    expect(attachNamed('-1'), findsWidgets);

    // Both rows render with the placement arrow (no kind icon), and the
    // base row grew the fold twirl.
    final arrows = find.namedWhere(
      (name) => name.startsWith('timeline-layer-attach-arrow-'),
    );
    expect(arrows, findsNWidgets(2));
    final twirls = find.namedWhere(
      (name) => name.startsWith('timeline-attach-twirl-'),
    );
    expect(twirls, findsNWidgets(2), reason: 'a half each side (I-175)');

    // Folding while an attach row is ACTIVE hands the selection to the
    // BASE (UI-R24 #4), so the whole group actually disappears — no
    // "active row stays and blocks the fold" limbo.
    await tester.tap(find.namedWhere((name) => name.contains('-below-')));
    await tester.pumpAndSettle();
    expect(attachNamed('-1'), findsNothing);
    expect(attachNamed('+1'), findsWidgets, reason: 'the upper half\'s');
    await tester.tap(find.namedWhere((name) => name.contains('-above-')));
    await tester.pumpAndSettle();
    expect(attachNamed('+1'), findsNothing);
    expect(attachNamed('-1'), findsNothing);
    expect(
      find.named('timeline-selected-layer'),
      findsOneWidget,
    );
  });
}
