import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/services/commands/link_mirror.dart'
    show linkMirrorRows;
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/session/effects_and_fx.dart'
    show ActiveRowChain, TrackChain;
import 'package:flutter_test/flutter_test.dart';

/// 🗣️F-574 (유저 2026-11-08): 「이런 로직은 모두 복수선택이면 복수선택에
/// 적용이 기본임. 물론 선택한 레이어중 가능한레이어만」 — an add of an
/// effect, a paste of effects and a preset go on every row selected that can
/// take them, in one undo step, and on the row stood on where none is.
/// ↩️The row stood on alone took them, whatever was selected.
void main() {
  late EditorSessionManager s;
  late List<LayerId> rows;

  LayerId added(LayerKind kind) {
    s.layerStack.addLayerOfKind(kind);
    return s.activeLayerId!;
  }

  setUp(() {
    s = EditorSessionManager(initialProject: createDefaultProject());
    rows = [for (var i = 0; i < 3; i += 1) added(LayerKind.animation)];
  });
  tearDown(() => s.dispose());

  void select(Iterable<LayerId> picked) =>
      s.rowSelection.value = [for (final id in picked) LayerRowAddress(id)];

  List<EffectKind> kindsOf(LayerId row) => [
    for (final effect in s.commitLayerById(row)!.effects) effect.kind,
  ];

  test('🚨an add goes on every row selected, each its own effect — one step '
      'takes them all back', () {
    select([rows[0], rows[1]]);
    final steps = s.historyManager.undoCount;

    s.effectsAndFx.addEffect(const ActiveRowChain(), EffectKind.blur);

    expect(kindsOf(rows[0]), [EffectKind.blur]);
    expect(kindsOf(rows[1]), [EffectKind.blur]);
    expect(kindsOf(rows[2]), isEmpty, reason: 'stood on, and not selected');
    expect(
      s.commitLayerById(rows[0])!.effects.single.id,
      isNot(s.commitLayerById(rows[1])!.effects.single.id),
    );
    expect(s.historyManager.undoCount, steps + 1);
    s.undo();
    expect([for (final row in rows) ...kindsOf(row)], isEmpty);
  });

  test('a row that takes none is passed by, and the rest take it', () {
    final sound = s.layers
        .firstWhere((layer) => layer.kind == LayerKind.se)
        .id;
    final camera = s.layers
        .firstWhere((layer) => layer.kind == LayerKind.camera)
        .id;
    select([sound, rows[0], camera, rows[1]]);

    s.effectsAndFx.addEffect(const ActiveRowChain(), EffectKind.blur);
    expect(kindsOf(rows[0]), [EffectKind.blur]);
    expect(kindsOf(rows[1]), [EffectKind.blur]);
    expect(kindsOf(sound), isEmpty);

    s.effectsAndFx.addEffect(const ActiveRowChain(), EffectKind.equalizer);
    expect(kindsOf(sound), [EffectKind.equalizer]);
    expect(kindsOf(rows[0]), [EffectKind.blur]);
  });

  test('with no row selected that can take it, the row stood on does', () {
    final sound = s.layers
        .firstWhere((layer) => layer.kind == LayerKind.se)
        .id;
    expect(s.activeLayerId, rows[2], reason: '⛔premise');
    s.effectsAndFx.addEffect(const ActiveRowChain(), EffectKind.blur);
    expect(kindsOf(rows[2]), [EffectKind.blur], reason: 'nothing selected');

    select([sound]);
    s.effectsAndFx.addEffect(const ActiveRowChain(), EffectKind.blur);
    expect(kindsOf(rows[2]), [EffectKind.blur, EffectKind.blur]);
    expect(kindsOf(sound), isEmpty);
  });

  test('🚨copies — a paste\'s and a preset\'s — go on every row selected, '
      'each row those it takes', () {
    final sound = s.layers
        .firstWhere((layer) => layer.kind == LayerKind.se)
        .id;
    final copies = [
      LayerEffect.defaults(id: const EffectId('a'), kind: EffectKind.blur),
      LayerEffect.defaults(
        id: const EffectId('b'),
        kind: EffectKind.equalizer,
      ),
    ];
    select([rows[0], rows[1], sound]);
    expect(
      s.effectsAndFx.canAddEffectCopies(const ActiveRowChain(), copies),
      isTrue,
    );
    final steps = s.historyManager.undoCount;

    s.effectsAndFx.addEffectCopies(const ActiveRowChain(), copies);

    expect(kindsOf(rows[0]), [EffectKind.blur]);
    expect(kindsOf(rows[1]), [EffectKind.blur]);
    expect(kindsOf(sound), [EffectKind.equalizer]);
    expect(s.historyManager.undoCount, steps + 1);

    s.effectsAndFx.addEffectCopies(
      const ActiveRowChain(),
      [copies.first],
      description: 'Add preset',
      inFolderNamed: 'Soft',
    );
    for (final row in [rows[0], rows[1]]) {
      expect(
        kindsOf(row),
        [EffectKind.blur, EffectKind.folder, EffectKind.blur],
      );
    }
  });

  test('🚨a row and its linked copy in one cut wear one chain: selected '
      'together, they take the effect once', () {
    select([rows[0]]);
    s.layerClipboard.copySelectedRows();
    s.layerClipboard.pasteRowsLinked();
    final twin = s.activeLayerId!;
    expect(twin, isNot(rows[0]), reason: '⛔premise');
    expect(
      linkMirrorRows(
        s.repository.requireProject(),
        cutId: s.activeCutId!,
        layerId: rows[0],
      ),
      contains(twin),
      reason: '⛔premise: linked',
    );

    select([rows[0], twin, rows[1]]);
    s.effectsAndFx.addEffect(const ActiveRowChain(), EffectKind.blur);

    expect(kindsOf(rows[0]), [EffectKind.blur]);
    expect(kindsOf(twin), [EffectKind.blur]);
    expect(kindsOf(rows[1]), [EffectKind.blur]);
  });

  test('a V row selected with rows of the cut takes it with them', () {
    final track = s.repository.requireProject().tracks.first.id;
    s.rowSelection.value = [TrackRowAddress(track), LayerRowAddress(rows[0])];

    s.effectsAndFx.addEffect(TrackChain(track), EffectKind.blur);

    expect(
      s.repository.requireProject().tracks.first.effects.single.kind,
      EffectKind.blur,
    );
    expect(kindsOf(rows[0]), [EffectKind.blur]);
    s.undo();
    expect(s.repository.requireProject().tracks.first.effects, isEmpty);
    expect(kindsOf(rows[0]), isEmpty);
  });
}
