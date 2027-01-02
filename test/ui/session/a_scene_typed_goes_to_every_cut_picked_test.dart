import 'dart:async' show unawaited;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/services/editing/default_cut_helpers.dart';
import 'package:anicel/src/services/editing/default_layer_helpers.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/timeline/layer_name_commands.dart';

/// F-574 (유저 2026-11-13): 「이런 로직은 모두 복수선택이면 복수선택에
/// 적용이 기본임」 — the cut rename window's scene (F-291) goes to every cut
/// picked; the name stays the one's, for cuts are numbered apart.
void main() {
  testWidgets('🎯with several cuts picked a scene typed is every one\'s and '
      'the name the one\'s, as ONE undo step — a scene nobody typed is given '
      'to none, and a cut outside the pick is asked of alone', (tester) async {
    final ids = [for (var n = 1; n <= 4; n += 1) CutId('cut-$n')];
    final s = EditorSessionManager(
      initialProject: Project(
        id: const ProjectId('scenes'),
        name: 'Scenes',
        createdAt: DateTime.utc(2027),
        tracks: [
          Track(
            id: const TrackId('track'),
            name: 'V',
            cuts: [
              for (final (at, id) in ids.indexed)
                createDefaultCut(
                  cutId: id,
                  name: '${at + 1}',
                  layerId: defaultLayerIdForSequence(at + 1),
                ),
            ],
          ),
        ],
      ),
    );
    addTearDown(s.dispose);
    late BuildContext context;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (built) {
              context = built;
              return const SizedBox();
            },
          ),
        ),
      ),
    );
    List<String> read(String Function(Cut cut) of) => [
      for (final id in ids) of(s.cutById(id)!),
    ];
    List<String> scenes() => read((cut) => cut.metadata.scene);
    List<String> names() => read((cut) => cut.name);

    /// The range over the first three cuts.
    void pickThree() {
      final axis = s.trackFrameAxis();
      s.updateStoryboardCutSelectionByFrame(
        anchorGlobalFrame: axis.entryFor(ids.first)!.startFrame,
        headGlobalFrame: axis.entryFor(ids[2])!.startFrame,
      );
      expect(s.cutVerbs.addressedCutIds, ids.take(3), reason: '⛔premise');
    }

    Future<void> ask(CutId cut, {String? scene, String? name}) async {
      unawaited(renameCutWithDialog(context, s, s.cutById(cut)));
      await tester.pumpAndSettle();
      for (final (field, typed) in [('scene', scene), ('text', name)]) {
        if (typed != null) {
          await tester.enterText(
            find.byKey(ValueKey<String>('rename-cut-$field-field')),
            typed,
          );
        }
      }
      await tester.tap(
        find.byKey(const ValueKey<String>('rename-cut-confirm-button')),
      );
      await tester.pumpAndSettle();
    }

    pickThree();
    await ask(ids[1], scene: 'S7', name: 'B');
    expect(scenes(), ['S7', 'S7', 'S7', '']);
    expect(names(), ['1', 'B', '3', '4']);

    s.undo();
    expect(scenes(), ['', '', '', ''], reason: 'ONE step');
    expect(names(), ['1', '2', '3', '4']);

    s.cutVerbs.setCutScene(ids[2], 'S1');
    pickThree();
    await ask(ids[1], name: 'B');
    expect(scenes(), ['', '', 'S1', ''], reason: 'no scene was typed');

    pickThree();
    await ask(ids[3], scene: 'S9');
    expect(scenes(), ['', '', 'S1', 'S9']);
  });
}
