import 'package:anicel/src/models/app_language.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/fx_basis.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_blend_mode.dart';
import 'package:anicel/src/models/layer_color.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_link_registry.dart';
import 'package:anicel/src/models/layer_mark.dart';
import 'package:anicel/src/models/layer_process.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/row_settings.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/models/track_matte.dart';
import 'package:anicel/src/models/transform_pose.dart';
import 'package:anicel/src/services/brush_frame_store.dart';
import 'package:anicel/src/services/commands/convert_to_linked_cut_command.dart';
import 'package:anicel/src/services/commands/convert_to_linked_cut_plan.dart';
import 'package:anicel/src/services/project_repository.dart';
import 'package:anicel/src/ui/text/model_vocabulary.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/reference_to.dart';

/// 🗣️검증/서피스 2026-12-23: a 겸용 변경 of two cuts whose direction rows
/// were 27% and 100% said only which rows it links, and the 27% was 100%.
///
/// What a linked row is set to is the origin's (원본 승리), and the 안내문
/// says each setting that was not — one list for what is written and what is
/// told ([RowSetting]).
void main() {
  const originCut = CutId('one');
  const targetCut = CutId('two');

  LayerEffect effect(
    String id, {
    EffectKind kind = EffectKind.blur,
    bool enabled = true,
  }) => LayerEffect.defaults(
    id: EffectId(id),
    kind: kind,
  ).copyWith(enabled: enabled);

  Layer row(String id, String name) => Layer(
    id: LayerId(id),
    name: name,
    frames: const [],
    timeline: const {},
  );

  Cut cut(CutId id, List<Layer> layers) => Cut(
    id: id,
    name: id.value,
    layers: layers,
    duration: 24,
    canvasSize: const CanvasSize(width: 8, height: 8),
  );

  /// What a 겸용 변경 of [target]'s cut says of its first row's settings, and
  /// that row as it leaves it, beside the origin's.
  ({List<RowSetting> told, Layer row, Layer origin}) converted(
    List<Layer> origin,
    List<Layer> target,
  ) {
    final repository = ProjectRepository(
      initialProject: Project(
        id: const ProjectId('p'),
        name: 'P',
        createdAt: DateTime.utc(2026, 12, 23),
        tracks: [
          Track(
            id: const TrackId('v'),
            name: 'V',
            cuts: [cut(originCut, origin), cut(targetCut, target)],
          ),
        ],
        linkRegistry: LayerLinkRegistry(),
      ),
    );
    Cut cutNow(CutId id) => repository
        .requireProject()
        .tracks
        .single
        .cuts
        .firstWhere((each) => each.id == id);
    final plan = planConvertToLinkedCut(
      project: repository.requireProject(),
      originCut: cutNow(originCut),
      targetCut: cutNow(targetCut),
    );
    ConvertToLinkedCutCommand(
      repository: repository,
      brushFrameStore: BrushFrameStore(),
      originCutId: originCut,
      targetCutId: targetCut,
      unionLayerIdMap: {
        for (final id in plan.originOnlyLayerIds)
          (originCut, id): LayerId('${id.value}-there'),
        for (final id in plan.targetOnlyLayerIds)
          (targetCut, id): LayerId('${id.value}-here'),
      },
      newGroupIdBySource: {
        for (final each in [...origin, ...target])
          each.id: 'link-${each.id.value}',
      },
      coveringFrameIdBySource: const {},
    ).execute();
    return (
      told: plan.replacedSettings[target.first.id] ?? const [],
      row: cutNow(targetCut).layers.byId(target.first.id)!,
      origin: cutNow(originCut).layers.byId(origin.first.id)!,
    );
  }

  /// [row] with [setting] at something no row starts with.
  Layer other(RowSetting setting, Layer row) => switch (setting) {
    RowSetting.mark => row.copyWith(
      mark: const LayerMark.paper(LayerProcess.layout),
    ),
    RowSetting.timesheet => row.copyWith(onTimesheet: false),
    RowSetting.clip => row.copyWith(clipsToBelow: true),
    RowSetting.blendMode => row.copyWith(blendMode: LayerBlendMode.screen),
    RowSetting.matte => row.copyWith(
      matte: const TrackMatte(row: LayerId('lent-2')),
    ),
    RowSetting.opacity => row.copyWith(opacity: 0.27),
    RowSetting.layerColor => row.copyWith(
      layerColor: const LayerColor(main: 0xFFFF0000, sub: 0xFFFFFFFF),
    ),
    RowSetting.file => row.copyWith(mediaReference: referenceTo('b.png')),
    RowSetting.transformSwitch => row.copyWith(transformEnabled: false),
    RowSetting.transformBasis => row.copyWith(transformBasis: FxBasis.block),
    RowSetting.effects => row.copyWith(
      effects: [effect('blur', enabled: false)],
    ),
  };

  for (final setting in RowSetting.values) {
    test('🎯${setting.name}: the row linked is set as its origin, and the '
        '안내문 says so', () {
      final blurred = [effect('blur')];
      final result = converted(
        [row('a-1', 'A').copyWith(effects: blurred)],
        [other(setting, row('a-2', 'A').copyWith(effects: blurred))],
      );

      expect(result.told, [setting]);
      expect(rowSettingsApart(result.row, result.origin), isEmpty);
    });
  }

  test('rows set alike change in nothing, and nothing is said', () {
    final result = converted(
      [row('a-1', 'A').copyWith(opacity: 0.5)],
      [row('a-2', 'A').copyWith(opacity: 0.5)],
    );

    expect(result.told, isEmpty);
    expect(result.row.opacity, 0.5);
  });

  group('a matte', () {
    const lent = TrackMatte(row: LayerId('lent-1'));

    test('by the same row of each cut is the same one', () {
      final result = converted(
        [row('a-1', 'A').copyWith(matte: lent), row('lent-1', 'B')],
        [
          row(
            'a-2',
            'A',
          ).copyWith(matte: const TrackMatte(row: LayerId('lent-2'))),
          row('lent-2', 'B'),
        ],
      );

      expect(result.told, isEmpty);
      expect(result.row.matte, const TrackMatte(row: LayerId('lent-2')));
    });

    test('by a row the other cut has not is told: it gains the row, and is '
        'cut by that one', () {
      final result = converted(
        [row('a-1', 'A').copyWith(matte: lent), row('lent-1', 'B')],
        [row('a-2', 'A')],
      );

      expect(result.told, [RowSetting.matte]);
      expect(
        result.row.matte,
        const TrackMatte(row: LayerId('lent-1-there')),
      );
    });

    test('by a row that links to none leaves the other cut\'s as it was', () {
      final result = converted(
        [row('a-1', 'A').copyWith(matte: lent)],
        [other(RowSetting.matte, row('a-2', 'A'))],
      );

      expect(result.told, isEmpty);
      expect(result.row.matte, const TrackMatte(row: LayerId('lent-2')));
    });
  });

  /// 🗣️F-374-Q10 (유저 2026-10-17): 「같은 셀을 보는 쓰임을 전부 같이」.
  group('the file its cels are of', () {
    TransformPose at(double x) =>
        TransformPose(center: CanvasPoint(x: x, y: 0));

    test('is the origin\'s, laid where the origin\'s cels have it, and '
        'stands where the row\'s own stood', () {
      final result = converted(
        [
          row('a-1', 'A').copyWith(
            mediaReference: referenceTo('a.png').copyWith(
              pose: at(10),
              laid: at(3),
            ),
          ),
        ],
        [
          row('a-2', 'A').copyWith(
            mediaReference: referenceTo('b.png').copyWith(pose: at(20)),
          ),
        ],
      );

      expect(result.told, [RowSetting.file]);
      expect(
        result.row.mediaReference,
        referenceTo('a.png').copyWith(pose: at(20), laid: at(3)),
      );
    });

    test('is the origin\'s as it stands, for a row of none', () {
      final shown = referenceTo('a.mp4', frameOffset: 7);
      final result = converted(
        [row('a-1', 'A').copyWith(mediaReference: shown)],
        [row('a-2', 'A')],
      );

      expect(result.told, [RowSetting.file]);
      expect(result.row.mediaReference, shown);
    });

    /// The marks the linked bank has, of a cel each row names its own way —
    /// the first of the file the origin shows, and the fifth of [target]'s.
    Map<FrameId, int?> marks({required String target}) {
      Layer showing(String file, {required int picture}) {
        final cel = '${picture + 1}';
        return row('a-$cel', 'A').copyWith(
          mediaReference: referenceTo(file),
          frames: [
            Frame(
              id: FrameId(cel),
              duration: 1,
              name: cel,
              filePicture: picture,
            ),
          ],
        );
      }

      final result = converted(
        [showing('a.gif', picture: 0)],
        [showing(target, picture: 4)],
      );
      return {for (final cel in result.row.frames) cel.id: cel.filePicture};
    }

    test('is not that of a cel which joins it from a row of another: laid '
        'again, it would be some other picture', () {
      expect(marks(target: 'b.gif'), {
        const FrameId('1'): 0,
        const FrameId('5'): null,
      });
      expect(marks(target: 'a.gif'), {
        const FrameId('1'): 0,
        const FrameId('5'): 4,
      });
    });
  });

  group('of its effects', () {
    test('those that go are told by name, and no setting beside them', () {
      final result = converted(
        [row('a-1', 'A')],
        [
          row('a-2', 'A').copyWith(effects: [effect('blur')]),
        ],
      );

      expect(result.told, isEmpty);
      expect(result.row.effects, isEmpty);
    });

    test('one it gains is told', () {
      final result = converted(
        [
          row('a-1', 'A').copyWith(
            effects: [effect('lit', kind: EffectKind.brightnessContrast)],
          ),
        ],
        [
          row('a-2', 'A').copyWith(effects: [effect('blur')]),
        ],
      );

      expect(result.told, [RowSetting.effects]);
      expect(result.row.effects.single.id, const EffectId('lit'));
    });
  });

  test('each setting is called one thing of its own, in every language', () {
    for (final language in AppLanguage.values) {
      expect(
        {for (final each in RowSetting.values) each.labelFor(language)},
        hasLength(RowSetting.values.length),
        reason: language.name,
      );
    }
  });
}
