import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/attached_placement.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_blend_mode.dart';
import 'package:anicel/src/models/layer_color.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/layer_mark.dart';
import 'package:anicel/src/models/layer_process.dart';
import 'package:anicel/src/models/se_sound.dart';
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/ui/timeline/layer_label_controls.dart'
    show LayerMarkChip;
import 'package:anicel/src/ui/timeline/timeline_layer_controls_row.dart';
import 'package:anicel/src/ui/timeline/timeline_orientation.dart';
import 'package:anicel/src/ui/timeline/timeline_panel.dart';
import 'package:anicel/src/ui/widgets/row_plate.dart';

import '../../helpers/app_icon_button_probe.dart';
import '../../helpers/reference_to.dart';
import '../../helpers/named_finders.dart';
import '../../helpers/timeline_host.dart';

/// The rail row memo's gate (frame-axis round): the row is ~200 Material
/// widgets and a timesheet edit changes nothing it renders, so the memo asks
/// what the row SHOWS instead of which Layer instance it came from.
///
/// The completeness contract lives on [ControlsRowFace];
/// this drives one mutation per compared field so an entry cannot be dropped
/// silently, and pins the two behaviors that matter at the widget level.
void main() {
  final base = Layer(
    id: const LayerId('rail-memo-layer'),
    name: 'A',
    frames: const [],
    kind: LayerKind.animation,
  );

  group('display token', () {
    final mutations = <String, Layer Function(Layer)>{
      'name': (layer) => layer.copyWith(name: 'B'),
      'kind': (layer) => layer.copyWith(kind: LayerKind.se),
      'opacity': (layer) => layer.copyWith(opacity: layer.opacity / 2),
      'muted': (layer) => layer.copyWith(muted: !layer.muted),
      // F-577: an S row's Total is the bar in its blend column.
      'seSound.totalVolume': (layer) => layer.copyWith(
        seSound: SeSound(totalVolume: layer.seSound.totalVolume / 2),
      ),
      'mark': (layer) => layer.copyWith(
        mark: layer.mark == LayerMark.none ? const LayerMark(process: LayerProcess.layout) : LayerMark.none,
      ),
      'onTimesheet': (layer) =>
          layer.copyWith(onTimesheet: !layer.onTimesheet),
      'blendMode': (layer) => layer.copyWith(
        blendMode: layer.blendMode == LayerBlendMode.normal
            ? LayerBlendMode.multiply
            : LayerBlendMode.normal,
      ),
      'collapsed': (layer) => layer.copyWith(collapsed: !layer.collapsed),
      // I-175: a base's fold, by its sides.
      'foldedAttaches': (layer) => layer.copyWith(
        foldedAttaches: layer.foldedAttaches.isEmpty
            ? {AttachedPlacement.below}
            : const {},
      ),
      'clipsToBelow': (layer) =>
          layer.copyWith(clipsToBelow: !layer.clipsToBelow),
      // a-row-shows-in-one-colour: the dot on its kind's glyph.
      'the colour it shows in': (layer) =>
          layer.copyWith(layerColor: const LayerColor(main: 0xFF3E8CEC)),
      'an attach': (layer) =>
          layer.copyWith(attachedToLayerId: const LayerId('other')),
      'attachedPlacement': (layer) => layer.copyWith(
        attachedPlacement: layer.attachedPlacement == AttachedPlacement.above
            ? AttachedPlacement.below
            : AttachedPlacement.above,
      ),
      // F-308: the reference button stands on a row that stands on a file.
      'mediaReference': (layer) => layer.copyWith(
        mediaReference: layer.mediaReference == null
            ? referenceTo('/clips/a.mp4')
            : null,
      ),
    };

    for (final entry in mutations.entries) {
      test('${entry.key} is a shown field — it must break the token', () {
        final mutated = entry.value(base);
        expect(
          ControlsRowFace(base) == ControlsRowFace(mutated),
          isFalse,
          reason:
              'the rail row renders ${entry.key}; a memo that survives its '
              'change shows stale state',
        );
      });
    }

    test('🚨the EYE is not in the token — it rides RailEyes past the memo '
        '(an-eye-rebuilds-its-whole-row)', () {
      expect(
        ControlsRowFace(base) ==
            ControlsRowFace(base.copyWith(isVisible: !base.isVisible)),
        isTrue,
        reason: 'a solo flips most rows\' eyes at once, and with the eye in '
            'the token every one of those rows rebuilt all twelve slots — '
            '3,051 elements in one frame',
      );
    });

    test('🚨WHICH layer the row stands for is not in the token — a cut '
        'switch hands a row of the same face back whole (I-57 ㉣)', () {
      expect(
        ControlsRowFace(base) ==
            ControlsRowFace(base.copyWith(id: const LayerId('next-cut'))),
        isTrue,
        reason: 'the rail\'s rows were 544 of a crossing\'s rebuilds on the '
            'user\'s project; the row asks its layer at the press',
      );
    });

    test('which layer an attach row is attached to is not shown — only '
        'that it is one', () {
      final attached = base.copyWith(
        attachedToLayerId: const LayerId('a-base'),
      );
      expect(
        ControlsRowFace(attached) ==
            ControlsRowFace(
              attached.copyWith(attachedToLayerId: const LayerId('b-base')),
            ),
        isTrue,
      );
    });

    test('which file a reference row stands on is not shown — moving its '
        'start keeps the row', () {
      final reference = base.copyWith(
        mediaReference: referenceTo('/clips/a.mp4'),
      );
      expect(
        ControlsRowFace(reference) ==
            ControlsRowFace(
              reference.copyWith(
                mediaReference: referenceTo(
                  '/clips/a.mp4',
                  frameOffset: 12,
                ),
              ),
            ),
        isTrue,
        reason: 'the button says only that there is a file; the popover '
            'reads which',
      );
    });

    test('the same instance always matches', () {
      expect(ControlsRowFace(base), ControlsRowFace(base));
    });

    test('a fresh instance with identical shown fields matches', () {
      expect(
        ControlsRowFace(base) == ControlsRowFace(base.copyWith()),
        isTrue,
        reason: 'copyWith hands back a NEW instance — that alone must not '
            'rebuild the row',
      );
    });
  });

  // 🔬I-22-rest (11-01): a click built the two rows it moved between, whole,
  // for one colour — and the panel around them.
  for (final (orientation, prefix) in const [
    (TimelineOrientation.horizontal, 'timeline'),
    (TimelineOrientation.vertical, 'xsheet'),
  ]) {
    testWidgets('a stand moves the wash and builds neither row: $prefix', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final session = await pumpTimelineHost(
        tester,
        createDefaultProject(),
        surface: const Size(1400, 1000),
        orientation: orientation,
        pixelsPerFrame: 24,
      );

      final stoodOn = session.activeLayerId!;
      final next = session.layers.firstWhere((row) => row.id != stoodOn).id;
      Color? ground(LayerId id) => tester
          .widget<RowPlate>(
            find.descendant(
              of: find.byWidgetPredicate(
                (widget) =>
                    widget is TimelineLayerControlsRow &&
                    widget.layer.id == id,
              ),
              matching: find.byType(RowPlate),
            ),
          )
          .decoration!
          .color;
      final washed = ground(stoodOn);
      final bare = ground(next);
      expect(washed, isNot(bare), reason: '⛔전제');

      final built = <Type>{};
      debugOnRebuildDirtyWidget = (element, _) =>
          built.add(element.widget.runtimeType);
      addTearDown(() => debugOnRebuildDirtyWidget = null);
      session.standOnRow(LayerRowAddress(next));
      await tester.pump();
      debugOnRebuildDirtyWidget = null;

      expect(
        built.map((type) => '$type'),
        contains('_StoodPlate'),
        reason: 'LIVENESS: a stand was seen',
      );
      expect(built, isNot(contains(TimelinePanel)));
      expect(built, isNot(contains(TimelineLayerControlsRow)));
      expect((ground(stoodOn), ground(next)), (bare, washed));
      expect(find.named('$prefix-selected-layer'), findsOneWidget);
    });
  }

  testWidgets('a timesheet edit does NOT rebuild the rail row, a rename does',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final session = await pumpTimelineHost(
      tester,
      createDefaultProject(),
      surface: const Size(1400, 1000),
      pixelsPerFrame: 24,
    );

    final activeId = session.activeLayerId;
    TimelineLayerControlsRow rowFor(LayerId id) => tester
        .widgetList<TimelineLayerControlsRow>(
          find.byType(TimelineLayerControlsRow),
        )
        .firstWhere((row) => row.layer.id == id);

    final before = rowFor(activeId!);

    // A drawing lands on the active layer: a full session notify, a new
    // Layer instance — and nothing the rail row renders.
    session.selectFrameIndex(0);
    session.createDrawingAtCurrentFrame();
    await tester.pump();
    expect(
      identical(rowFor(activeId), before),
      isTrue,
      reason: 'a timesheet edit changes no rail-visible field — the row must '
          'come back as the cached instance',
    );

    // A rename does change what it shows.
    session.layerVerbs.renameLayer(activeId, 'renamed');
    await tester.pump();
    expect(
      identical(rowFor(activeId), before),
      isFalse,
      reason: 'a rename must refresh the rail row',
    );
    expect(
      find.descendant(
        of: find.byWidget(rowFor(activeId)),
        matching: find.text('renamed'),
      ),
      findsOneWidget,
      reason: 'and SHOWS it: the name is drawn in the eye\'s own builder '
          '([RailEyeBuilder]), which hands back what it built while the eye '
          'stays the same — a row built again builds it again',
    );

    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
  });

  testWidgets('🚨an eye flip keeps the CACHED row, and the eye and the plate '
      'still show it (an-eye-rebuilds-its-whole-row)', (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final session = await pumpTimelineHost(
      tester,
      createDefaultProject(),
      surface: const Size(1400, 1000),
      pixelsPerFrame: 24,
    );

    final activeId = session.activeLayerId!;
    final rowFinder = find.byWidgetPredicate(
      (widget) =>
          widget is TimelineLayerControlsRow && widget.layer.id == activeId,
    );
    IconData? eyeGlyph() => tester
        .appIconButton(
          find.named('timeline-layer-visibility-$activeId'),
        )
        .icon;
    bool plateLit() => tester
        .widget<LayerMarkChip>(
          find.descendant(of: rowFinder, matching: find.byType(LayerMarkChip)),
        )
        .isVisible;

    final before = tester.widget<TimelineLayerControlsRow>(rowFinder.first);
    expect(eyeGlyph(), Icons.visibility, reason: '⛔전제: the row shows');
    expect(plateLit(), isTrue);

    session.layerSwitches.toggleLayerVisibility(activeId);
    await tester.pump();

    expect(
      identical(
        tester.widget<TimelineLayerControlsRow>(rowFinder.first),
        before,
      ),
      isTrue,
      reason: 'the eye is the one thing that changed — the rest of the row '
          'must come back as the cached instance',
    );
    expect(
      eyeGlyph(),
      Icons.visibility_off_outlined,
      reason: 'the eye shows the flip',
    );
    expect(
      plateLit(),
      isFalse,
      reason: 'and the plate dims with it (F-56) — a cached row that kept '
          'the old eye would show the layer as on',
    );
  });
}
