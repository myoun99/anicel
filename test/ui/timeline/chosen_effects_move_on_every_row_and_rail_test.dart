import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/timeline/effect_lane_policy.dart'
    show effectGroupLaneId;
import 'package:anicel/src/ui/timeline/timeline_orientation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/a_row_by_its_name.dart';
import '../../helpers/timeline_host.dart';

/// 🗣️유저 2026-12-29: 「지금 여러개 선택하고 이동하면 선택된것들이아니라 한
/// fx만 움직여지네? 이게 버그였던거같고」.
///
/// EVERY ROW THAT WEARS EFFECTS, on the rail and on the sheet: a chosen one
/// goes where it is dropped, and two chosen go there together. The conte's
/// rows are `every_conte_row_orders_its_fx_test`'s, and the effects panel's
/// `the_effects_panel_shows_the_timelines_own_fx_rows_test`'s.
void main() {
  EffectId effect(LayerKind kind, int at) => EffectId('${kind.name}-$at');
  final kinds = [
    for (final kind in LayerKind.values)
      if (kind.hasLayerEffects) kind,
  ];
  Layer row(LayerKind kind) => Layer(
    id: LayerId(kind.name),
    name: kind.name,
    kind: kind,
    frames: const [],
    lanesExpanded: true,
    effects: [
      for (var at = 0; at < 3; at += 1)
        LayerEffect.defaults(id: effect(kind, at), kind: EffectKind.blur),
    ],
  );

  Project film(LayerKind kind) => Project(
    id: const ProjectId('p'),
    name: 'P',
    createdAt: DateTime.utc(2026, 12, 30),
    tracks: [
      Track(
        id: const TrackId('t'),
        name: 'T',
        seLayers: [if (kind.isTrackOwned) row(kind)],
        cuts: [
          Cut(
            id: const CutId('c'),
            name: '1',
            duration: 24,
            canvasSize: const CanvasSize(width: 64, height: 36),
            layers: [
              Layer(id: const LayerId('cel'), name: 'A', frames: const []),
              if (!kind.isTrackOwned) row(kind),
            ],
          ),
        ],
      ),
    ],
  );

  for (final orientation in TimelineOrientation.values) {
    for (final kind in kinds) {
      testWidgets('🎯on a ${kind.name} row, one and two chosen — '
          '${orientation.name}', (tester) async {
        final session = await pumpTimelineHost(
          tester,
          film(kind),
          surface: const Size(1400, 1000),
          orientation: orientation,
        );
        final layer = LayerId(kind.name);
        String lane(int at) => effectGroupLaneId(effect(kind, at));
        Finder header(int at) => find.byWidgetPredicate(
          (widget) => switch (widget.key) {
            ValueKey<String>(:final value) => value.endsWith(
              '-lane-label-$layer-${lane(at)}',
            ),
            _ => false,
          },
        );
        List<EffectId> chain(EditorSessionManager session) => [
          for (final each in session.effectsAndFx.effectChainOf(layer)!)
            each.id,
        ];

        for (final (chosen, landed) in [
          ([0], [1, 2, 0]),
          ([0, 1], [2, 0, 1]),
        ]) {
          session.rowSelectionVerbs.rowSelection.value = [
            for (final at in chosen) LaneRowAddress(layer, lane(at)),
          ];
          await tester.pumpAndSettle();
          await tester.drag(
            theNameOf(header(0)),
            tester.getCenter(header(2)) - tester.getCenter(header(0)),
          );
          await tester.pumpAndSettle();
          expect(
            chain(session),
            [for (final at in landed) effect(kind, at)],
            reason: '$chosen chosen',
          );
          session.undo();
          await tester.pumpAndSettle();
        }
        await tester.pump(const Duration(seconds: 1));
        await tester.pumpAndSettle();
      });
    }
  }
}
