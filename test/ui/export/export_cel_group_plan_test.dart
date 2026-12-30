import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/core/display_filter.dart' show PictureLanding;
import 'package:anicel/src/services/editing/default_cut_helpers.dart';
import 'package:anicel/src/models/attached_mode.dart';
import 'package:anicel/src/models/camera_instruction.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/drawing_guide.dart';
import 'package:anicel/src/models/export_format_selection.dart';
import 'package:anicel/src/models/export_overrides.dart';
import 'package:anicel/src/models/export_spec.dart';
import 'package:anicel/src/models/exposure_instruction.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/export_cel_naming.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/layer_link_registry.dart';
import 'package:anicel/src/models/layer_mark.dart';
import 'package:anicel/src/models/layer_process.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/revise_letters.dart';
import 'package:anicel/src/models/timeline_coverage.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/timeline_run_behavior.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/models/xdts_sheet_half.dart';
import 'package:anicel/src/ui/export/export_cel_group_plan.dart';
import 'package:anicel/src/ui/timeline/layer_label_controls.dart'
    show layerStepAbbrev;

import '../../helpers/every_frame_drawn.dart';
import '../../helpers/export_cels_alone.dart';

void main() {
  const key = LayerMark(process: LayerProcess.key);
  const layout = LayerMark(process: LayerProcess.layout);
  const art = LayerMark(process: LayerProcess.art);
  const paper = LayerMark.paper(LayerProcess.key);
  const withDirection = {
    ExportCelKind.cel,
    ExportCelKind.art,
    ExportCelKind.direction,
  };
  // 디렉션 alone: the drawing filters off, the direction kind written.
  const direction = CelsExportSpec(
    base: false,
    attach: false,
    kinds: withDirection,
  );
  // 부속 alone: the base filter off — the base still numbers the cels.
  const attach = CelsExportSpec(base: false);

  // A cel carries its number as the frame name; an unnamed frame is the
  // in-between mark and exports nothing. The fixture ids' digits double as
  // the cel number ('f1' → '1') unless a test names the frame itself, and
  // `unnamed: true` builds the mark on purpose.
  Frame frame(String id, {String? name, bool unnamed = false}) => Frame(
    id: FrameId(id),
    duration: 1,
    name: unnamed ? null : (name ?? id.replaceAll(RegExp('[^0-9]'), '')),
  );

  /// Each frame exposed once, in order, from frame 0.
  Map<int, TimelineExposure> exposed(List<Frame> frames) => {
    for (var i = 0; i < frames.length; i += 1)
      i: TimelineExposure.drawing(frames[i].id, length: 1),
  };

  /// A base row whose [frames] are each shown once, in order — or, with
  /// [shown] false, a row that shows none of them (a cel no cut shows is no
  /// cel of an export: F-289 ⑥).
  Layer base(
    String id,
    String name,
    List<Frame> frames, {
    LayerMark mark = key,
    bool shown = true,
  }) => Layer(
    id: LayerId(id),
    name: name,
    frames: frames,
    mark: mark,
    timeline: shown ? exposed(frames) : const {},
  );

  /// An IMAGE row holding [cel], wearing 원화 上がり — the label the
  /// default spec exports, and a cel of the export as every row not
  /// labelled 美術 is (H103-Q3); with [mark] a 美術 label, an art row.
  Layer image(String id, String name, Frame cel, {LayerMark mark = key}) =>
      Layer(
        id: LayerId(id),
        name: name,
        kind: LayerKind.image,
        frames: [cel],
        mark: mark,
        timeline: exposed([cel]),
      );

  Project projectWith(List<Layer> layers, {CameraInstructionSet? defs}) =>
      Project(
        id: const ProjectId('project'),
        name: 'Project',
        cameraInstructions: defs,
        tracks: [
          Track(
            id: const TrackId('track'),
            name: 'Track',
            cuts: [
              Cut(
                id: const CutId('cut'),
                name: 'CUT1',
                duration: 4,
                canvasSize: const CanvasSize(width: 8, height: 8),
                layers: [
                  ...layers,
                  createCameraLayer(cutId: const CutId('cut')),
                ],
              ),
            ],
          ),
        ],
        createdAt: DateTime.utc(2026),
      );

  ExportCelGroupPlan plan(
    List<Layer> layers, {
    CelsExportSpec spec = celsAlone,
    ExportProjectOverrides? overrides,
    StrengthWords? strengthWords,
  }) => buildExportCelGroupPlan(
    project: projectWith(layers),
    activeCutId: const CutId('cut'),
    drawn: everyFrameDrawn,
    spec: spec,
    overrides: overrides,
    strengthWords: strengthWords,
  );

  List<String> names(Iterable<Layer> layers) => [
    for (final layer in layers) layer.name,
  ];

  List<String> files(ExportCelGroupPlan plan) => [
    for (final task in plan.cels) task.fileName,
  ];

  /// A direction row with ONE block, saying [says] — its span laid down as
  /// the block it is, with a drawing of its own under it.
  Layer instructionRow({
    String id = 'inst',
    String name = 'Camera',
    InstructionEvent says = const InstructionEvent(
      instructionId: 'pan',
      length: 12,
      text: 'PAN',
    ),
  }) => Layer(
    id: LayerId(id),
    name: name,
    frames: const [],
    kind: LayerKind.instruction,
    instructions: {0: says},
  );

  test('a bundle composites its synced riders through the cell links', () {
    final sync = Layer(
      id: const LayerId('a-color'),
      name: 'A색',
      frames: [frame('c1'), frame('c2')],
      mark: key,
      attachedToLayerId: const LayerId('a'),
      attachedMode: AttachedMode.synced,
      baseFrameLinks: {
        const FrameId('f1'): const FrameId('c1'),
        const FrameId('f2'): const FrameId('c2'),
      },
    );
    final built = plan([base('a', 'A', [frame('f1'), frame('f2')]), sync]);

    expect(built.cels, hasLength(2));
    final first = built.cels.first;
    expect(names(first.members), ['A', 'A색']);
    expect(first.memberFrames.map((frame) => frame?.id.value), ['f1', 'c1']);
    expect(first.fileName, 'A1.png');
    expect(built.cels.last.memberFrames.last?.id.value, 'c2');
    expect({for (final task in built.cels) task.bundleAxis.name}, {'A'});
  });

  test('a rider wearing another label is not in the bundle; the delta puts '
      'it back', () {
    final sync = Layer(
      id: const LayerId('a-color'),
      name: 'A색',
      frames: [frame('c1')],
      mark: layout,
      attachedToLayerId: const LayerId('a'),
      attachedMode: AttachedMode.synced,
      baseFrameLinks: {const FrameId('f1'): const FrameId('c1')},
    );
    final layers = [base('a', 'A', [frame('f1')]), sync];

    expect(names(plan(layers).cels.single.members), ['A']);
    final restored = plan(
      layers,
      overrides: ExportProjectOverrides().withCelsDelta(
        const CutId('cut'),
        ExportCelsCutDelta().withLayerOverride(const LayerId('a-color'), true),
      ),
    );
    expect(names(restored.cels.single.members), ['A', 'A색']);
  });

  test('a FREE rider maps through what it exposes at the axis cel', () {
    final baseA = Layer(
      id: const LayerId('a'),
      name: 'A',
      frames: [frame('f1'), frame('f2')],
      mark: key,
      timeline: {
        0: const TimelineExposure.drawing(FrameId('f1'), length: 2),
        2: const TimelineExposure.drawing(FrameId('f2'), length: 2),
      },
    );
    final free = Layer(
      id: const LayerId('shadow'),
      name: 'Ashadow',
      frames: [frame('s1'), frame('s2')],
      mark: key,
      attachedToLayerId: const LayerId('a'),
      attachedMode: AttachedMode.free,
      timeline: {
        0: const TimelineExposure.drawing(FrameId('s1'), length: 3),
        3: const TimelineExposure.drawing(FrameId('s2'), length: 1),
      },
    );
    final built = plan([baseA, free]);
    // Base cel f1 first shows at 0 → the free row exposes s1 there; f2
    // first shows at 2 → still s1 (its own block runs to 3).
    expect(built.cels[0].memberFrames.last?.id.value, 's1');
    expect(built.cels[1].memberFrames.last?.id.value, 's1');
  });

  test('부속: the base off and a rider on still numbers by the BASE — and '
      'only the cels the rider has a picture for are planned', () {
    // 유저 2026-09-09: 「기준레이어 출력off라면 … 기준레이어의 프레임을 기준으로
    // 생각하되, 그림이 존재하는 영역만 출력」.
    final baseA = base('a', 'A', [frame('f1'), frame('f2'), frame('f3')]);
    final sync = Layer(
      id: const LayerId('a-color'),
      name: 'A색',
      frames: [frame('c1'), frame('c3')],
      mark: key,
      attachedToLayerId: const LayerId('a'),
      attachedMode: AttachedMode.synced,
      baseFrameLinks: {
        const FrameId('f1'): const FrameId('c1'),
        const FrameId('f3'): const FrameId('c3'),
      },
    );
    final built = plan([baseA, sync], spec: attach);

    expect(built.cels.map((task) => task.celName), ['1', '3']);
    expect(built.cels.first.baseLayer.name, 'A');
    expect(names(built.cels.first.members), ['A색']);
    expect(files(built), ['A1.png', 'A3.png']);
  });

  test('a FREE rider alone in its bundle is its own axis: its frames — '
      'filed under its base\'s name', () {
    // 유저 2026-09-09: 「여러개 선택되면 기준레이어 따라가고 프리부속 단독이면
    // 단독 기준」. 🗣️H88 (유저 2026-11-26): 「기준레이어 이름 따라가도록. 즉
    // A3」 — Q1 「기준 이름 + 셀 이름」.
    final baseA = base('a', 'A', [frame('f1'), frame('f2')]);
    final free = Layer(
      id: const LayerId('shadow'),
      name: 'Ashadow',
      frames: [frame('s1'), frame('s2')],
      mark: key,
      attachedToLayerId: const LayerId('a'),
      attachedMode: AttachedMode.free,
      timeline: {
        0: const TimelineExposure.drawing(FrameId('s1'), length: 2),
        2: const TimelineExposure.drawing(FrameId('s2'), length: 2),
      },
    );

    final alone = plan([baseA, free], spec: attach);
    expect(alone.cels.map((task) => task.baseLayer.name).toSet(), {'Ashadow'});
    expect(files(alone), ['A1.png', 'A2.png']);
    expect(names(alone.cels.first.members), ['Ashadow']);

    // With the base on too, the base is the axis again.
    final together = plan([baseA, free]);
    expect(together.cels.map((task) => task.baseLayer.name).toSet(), {'A'});
    expect(files(together), ['A1.png', 'A2.png']);
  });

  // 🗣️H89 (유저 2026-11-26): 「어태치 프리 두개 설정되있는데 타이밍기준이
  // 기준레이어인채로 정해져있는데 프리로 기준 바뀌도록」 · 「기준레이어
  // 바꿀수있게」 — Q1 「눌러 고르기 + 기본값도 고침」.
  group('the row that numbers a stack\'s cels', () {
    Layer free(String id, String name, List<Frame> frames) => Layer(
      id: LayerId(id),
      name: name,
      frames: frames,
      mark: key,
      attachedToLayerId: const LayerId('a'),
      attachedMode: AttachedMode.free,
      timeline: exposed(frames),
    );
    // Bottom-up, as a cut holds its rows: `s` stands over `r`.
    List<Layer> stack() => [
      base('a', 'A', [frame('f1'), frame('f2')]),
      free('r', 'A+1', [frame('r7'), frame('r8')]),
      free('s', 'A+2', [frame('s5')]),
    ];
    ExportProjectOverrides picked(String axis) =>
        ExportProjectOverrides().withCelsDelta(
          const CutId('cut'),
          ExportCelsCutDelta().withAxisPick(
            const LayerId('a'),
            LayerId(axis),
          ),
        );

    test('the base while it is in the files; with it off, the TOPMOST free '
        'row the files hold — two of them no more the base\'s', () {
      expect(files(plan(stack())), ['A1.png', 'A2.png']);
      final baseOff = plan(stack(), spec: attach);
      expect(baseOff.cels.map((task) => task.baseLayer.id.value).toSet(), {
        's',
      });
      expect(files(baseOff), ['A5.png'], reason: 'filed under its base (H88)');
    });

    test('a row picked numbers them — the base\'s cels or a lower free '
        'row\'s — while the files hold it', () {
      expect(
        files(plan(stack(), spec: attach, overrides: picked('r'))),
        ['A7.png', 'A8.png'],
      );
      expect(
        files(plan(stack(), overrides: picked('s'))),
        ['A5.png'],
      );
      expect(
        files(
          plan(
            stack(),
            overrides: ExportProjectOverrides().withCelsDelta(
              const CutId('cut'),
              ExportCelsCutDelta()
                  .withAxisPick(const LayerId('a'), const LayerId('r'))
                  .withLayerOverride(const LayerId('r'), false),
            ),
          ),
        ),
        ['A1.png', 'A2.png'],
        reason: 'a row the files do not hold numbers nothing',
      );
    });

    test('a synced row is never the one: its cels are its base\'s', () {
      final synced = Layer(
        id: const LayerId('c'),
        name: 'A색',
        frames: [frame('c1'), frame('c2')],
        mark: key,
        attachedToLayerId: const LayerId('a'),
        attachedMode: AttachedMode.synced,
        baseFrameLinks: {
          const FrameId('f1'): const FrameId('c1'),
          const FrameId('f2'): const FrameId('c2'),
        },
      );
      final layers = [base('a', 'A', [frame('f1'), frame('f2')]), synced];
      expect(exportCelsCanNumber(synced), isFalse);
      expect(
        plan(layers, overrides: picked('c')).cels
            .map((task) => task.baseLayer.id.value)
            .toSet(),
        {'a'},
      );
    });
  });

  test('paper rides every cel and is never a bundle of its own', () {
    final paperRow = Layer(
      id: const LayerId('p'),
      name: 'Paper',
      frames: [frame('p1')],
      mark: paper,
      timeline: {0: const TimelineExposure.drawing(FrameId('p1'), length: 4)},
    );
    final baseA = Layer(
      id: const LayerId('a'),
      name: 'A',
      frames: [frame('f1'), frame('f2')],
      mark: key,
      timeline: {
        0: const TimelineExposure.drawing(FrameId('f1'), length: 2),
        2: const TimelineExposure.drawing(FrameId('f2'), length: 2),
      },
    );

    final applied = plan([paperRow, baseA]);
    expect({for (final task in applied.cels) task.bundleAxis.name}, {'A'});
    expect(applied.cels, hasLength(2));
    for (final task in applied.cels) {
      expect(names(task.members), ['Paper', 'A']);
      expect(task.memberFrames.first?.id.value, 'p1');
    }

    final raw = plan([paperRow, baseA], spec: const CelsExportSpec(applyPaper: false));
    expect(names(raw.cels.first.members), ['A']);
  });

  test('🚨paper alone does not keep a cel alive — 「그림이 존재하는 영역만」 '
      'counts PICTURES', () {
    // 감사 2026-09-09: the rule was written and nothing measured it. With the
    // picture check dropped, every axis frame the paper covers became a cel
    // — a delivery folder full of blank paper — and the suite stayed green.
    //
    // ⚠️The base is EXPOSED: an applied paper row has no cell link, so it
    // resolves through the timeline, and without exposure it would come back
    // null too — the fixture would then pass whatever the code did.
    final baseA = base('a', 'A', [
      frame('f1'),
      frame('f2'),
      frame('f3'),
    ]);
    final sync = Layer(
      id: const LayerId('a-color'),
      name: 'A색',
      frames: [frame('c1'), frame('c3')],
      mark: key,
      attachedToLayerId: const LayerId('a'),
      attachedMode: AttachedMode.synced,
      baseFrameLinks: {
        const FrameId('f1'): const FrameId('c1'),
        const FrameId('f3'): const FrameId('c3'),
      },
    );
    final paperRow = Layer(
      id: const LayerId('p'),
      name: 'Paper',
      frames: [frame('p1')],
      mark: paper,
      timeline: {0: const TimelineExposure.drawing(FrameId('p1'), length: 4)},
    );

    final built = plan([paperRow, baseA, sync], spec: attach);
    expect(
      built.cels.map((task) => task.celName),
      ['1', '3'],
      reason: 'cel 2 has paper under it and no picture — it is not a cel',
    );
    for (final task in built.cels) {
      expect(names(task.members), ['Paper', 'A색']);
    }
  });

  test('a drawing turned off stays planned and listed, and is not '
      'written', () {
    // 유저 2026-10-06: 「셀의 프레임버튼 누르면 내보내기 적용/미적용」.
    final built = plan(
      [
        base('a', 'A', [frame('f1'), frame('f2')]),
        base('b', 'B', [frame('g1')]),
      ],
      overrides: ExportProjectOverrides().withCelsDelta(
        const CutId('cut'),
        ExportCelsCutDelta().withCelSkipped((
          row: const LayerId('a'),
          cel: const FrameId('f1'),
        ), true),
      ),
    );
    expect(
      {for (final task in built.cels) task.fileName: task.skipped},
      {'A1.png': true, 'A2.png': false, 'B1.png': false},
      reason: 'one drawing, not its row',
    );
    expect(
      [for (final task in built.writtenCels) task.fileName],
      ['A2.png', 'B1.png'],
    );
    expect(built.length, 2);
    final off = built.sheets.firstWhere(
      (sheet) => sheet.look.fileName == 'A1.png',
    );
    expect((off.planned, off.skipped, off.written), (true, true, false));
  });

  test('🗣️I-178: a conte row\'s unnamed drawings are filed from 1, from the '
      'front of the row, past every number its drawings wear', () {
    final drawings = [
      frame('u1', unnamed: true),
      frame('n2', name: '2'),
      frame('u2', unnamed: true),
      frame('u3', unnamed: true),
    ];
    final built = plan([
      Layer(
        id: const LayerId('sb'),
        name: 'SB',
        kind: LayerKind.storyboard,
        frames: drawings,
        timeline: exposed(drawings),
      ),
    ], spec: const CelsExportSpec(kinds: {ExportCelKind.conte}));
    expect(
      [for (final task in built.cels) (task.baseFrame.id.value, task.celName)],
      [('u1', '1'), ('n2', '2'), ('u2', '3'), ('u3', '4')],
    );
    // The number is the file's alone: the drawing keeps no name.
    expect(drawings.first.celNumber, isNull);
    expect(built.unnamedOf(const CutId('cut')), isEmpty, reason: 'all files');
  });

  test('the cel number IS the frame name; an unnamed frame is the '
      'in-between mark and has no file', () {
    // 유저 2026-09-09: 「프레임 이름을 그대로 셀 번호로 출력시키고, 이름 없으면
    // 출력 안 하도록 — 이름 없으면 중간나누기 마크인 거니까」.
    final built = plan(
      [
        base('a', 'A', [
          frame('f1', name: '3'),
          frame('f2', unnamed: true),
          frame('f3', name: '  '),
        ]),
      ],
      spec: const CelsExportSpec(
        naming: ExportCelNaming(includeCutName: true, frameDigits: 3),
      ),
    );
    expect(files(built), ['CUT1_A003.png']);
    expect(built.cels.single.baseFrame.id.value, 'f1');
  });

  test('🗣️an IMAGE row\'s unnamed cel files under the layer\'s name alone '
      '— an animation row\'s still files nothing', () {
    // 유저 2026-09-25: 「이름없어도 출력은 이 규칙은 이미지레이어에만 적용.
    // 애니메이션레이어는 이름없으면 출력안함」 · 「이름없이 BOOK 그대로 출력」.
    final layers = [
      base('a', 'A', [frame('f1', unnamed: true)]),
      image('bg', 'BG', frame('b1', unnamed: true)),
      image('book', 'BOOK', frame('k1', name: 'BOOK1')),
    ];
    final built = plan(layers, spec: const CelsExportSpec());
    expect(
      files(built),
      ['BG.png', 'BOOKBOOK1.png'],
      reason: 'a named image cel is layer + frame name, as every cel is',
    );
    expect(built.cels.first.celName, isEmpty);
    expect(
      files(
        plan(
          layers,
          spec: const CelsExportSpec(
            naming: ExportCelNaming(includeLayerName: false),
          ),
        ),
      ),
      ['BG.png', 'BOOK1.png'],
      reason:
          'with the label switched off, the layer\'s name is still the '
          'unnamed cel\'s only name — a file must have one',
    );
  });

  test('🗣️rows stacked under ONE name file their unnamed cel ONCE — the '
      'first the walk meets, not a BOOK_2 nobody named', () {
    // 유저 2026-09-25: 「같은 이름 레이어가 존재하고 똑같이 이름없는게
    // 존재하면 거기서 순서상 첫 블록만. 하나만 출력되면되」.
    final built = plan([
      image('k1', 'BOOK', frame('p1', unnamed: true)),
      image('k2', 'BOOK', frame('p2', unnamed: true)),
      image('k3', 'BOOK', frame('p3', name: '2')),
    ], spec: const CelsExportSpec());
    expect(files(built), ['BOOK.png', 'BOOK2.png']);
    expect(built.cels.first.baseLayer.id.value, 'k1');
  });

  test('a lone free attach row\'s unnamed cel is filed once under its '
      'BASE\'s name — the name it goes out as (H88)', () {
    // 🗣️H88 Q1 「기준 이름 + 셀 이름」: the free attach row of the second
    // BOOK goes out as BOOK, so its unnamed cel is the first BOOK\'s again.
    final rider = Layer(
      id: const LayerId('k2-r'),
      name: 'BOOK+1',
      kind: LayerKind.image,
      frames: [frame('r1', unnamed: true)],
      mark: key,
      attachedToLayerId: const LayerId('k2'),
      attachedMode: AttachedMode.free,
      timeline: exposed([frame('r1', unnamed: true)]),
    );
    final built = plan(
      [
        image('k1', 'BOOK', frame('p1', unnamed: true)),
        image('k2', 'BOOK', frame('p2', name: '2')),
        rider,
      ],
      spec: const CelsExportSpec(),
      overrides: ExportProjectOverrides().withCelsDelta(
        const CutId('cut'),
        ExportCelsCutDelta().withLayerOverride(const LayerId('k2'), false),
      ),
    );
    expect(files(built), ['BOOK.png']);
    expect(built.cels.single.baseLayer.id.value, 'k1');
  });

  test('…and ONCE per CUT: another cut\'s unnamed BG is another picture', () {
    final project = Project(
      id: const ProjectId('project'),
      name: 'Project',
      tracks: [
        Track(
          id: const TrackId('track'),
          name: 'Track',
          cuts: [
            for (final id in ['c1', 'c2'])
              Cut(
                id: CutId(id),
                name: id.toUpperCase(),
                duration: 2,
                canvasSize: const CanvasSize(width: 8, height: 8),
                layers: [
                  image('$id-bg', 'BG', frame('$id-b', unnamed: true)),
                  createCameraLayer(cutId: CutId(id)),
                ],
              ),
          ],
        ),
      ],
      createdAt: DateTime.utc(2026),
    );
    final built = buildExportCelGroupPlan(
      project: project,
      activeCutId: const CutId('c1'),
      drawn: everyFrameDrawn,
      spec: const CelsExportSpec(
        scope: ExportScopeKind.project,
        naming: ExportCelNaming(includeCutName: true),
      ),
    );
    // Each in its cut's folder: the project scope holds it (I-153).
    expect(files(built), ['C1/C1_BG.png', 'C2/C2_BG.png']);
  });

  test('⛔the unnamed cel that IS the layer is the one the row SHOWS — a 겸용 '
      'cut\'s unnamed picture in the same bank is no cel of this cut', () {
    // 유저 2026-09-12 (F-98): 「이름 안정해지면 별개것임」. The bank is the
    // link group's: each 겸용 cut's row is born with a picture of its own,
    // and every member's bank holds all of them.
    final mine = frame('mine', unnamed: true);
    final theirs = frame('theirs', unnamed: true);
    final built = plan([
      Layer(
        id: const LayerId('bg'),
        name: 'BG',
        kind: LayerKind.image,
        frames: [theirs, mine],
        mark: key,
        timeline: exposed([mine]),
      ),
    ], spec: const CelsExportSpec());
    expect(files(built), ['BG.png']);
    expect(built.cels.single.baseFrame.id.value, 'mine');
    expect(built.unnamedOf(const CutId('cut')), isEmpty, reason: 'no one\'s');
  });

  test('🚨a 겸용 cut\'s own unnamed BG is no file of the group, which is '
      'walked once — and the row says it wants a name (I-153-Q5)', () {
    final pictures = {
      for (final id in ['c1', 'c2']) id: frame('$id-bg', unnamed: true),
    };
    final built = buildExportCelGroupPlan(
      project: Project(
        id: const ProjectId('project'),
        name: 'Project',
        tracks: [
          Track(
            id: const TrackId('track'),
            name: 'Track',
            cuts: [
              for (final MapEntry(key: id, value: shown) in pictures.entries)
                Cut(
                  id: CutId(id),
                  name: id.toUpperCase(),
                  duration: 2,
                  canvasSize: const CanvasSize(width: 8, height: 8),
                  layers: [
                    Layer(
                      id: LayerId('$id-row'),
                      name: 'BG',
                      kind: LayerKind.image,
                      mark: key,
                      frames: [...pictures.values],
                      timeline: exposed([shown]),
                    ),
                    createCameraLayer(cutId: CutId(id)),
                  ],
                ),
            ],
          ),
        ],
        linkRegistry: LayerLinkRegistry(
          groups: [
            LayerLinkGroup(
              id: 'group-1',
              members: [
                for (final id in pictures.keys)
                  LayerLinkMember(
                    trackId: const TrackId('track'),
                    cutId: CutId(id),
                    layerId: LayerId('$id-row'),
                  ),
              ],
            ),
          ],
        ),
        createdAt: DateTime.utc(2026),
      ),
      activeCutId: const CutId('c1'),
      drawn: everyFrameDrawn,
      spec: const CelsExportSpec(scope: ExportScopeKind.project),
    );
    expect(
      [for (final cel in built.cels) cel.baseFrame.id.value],
      ['c1-bg'],
      reason: '⛔premise: the other\'s goes nowhere',
    );
    expect(built.unnamedOf(const CutId('c1')), {const LayerId('c1-row'): 1});
  });

  test('🗣️a kind\'s files start with its prefix — 미술 with `_` until the '
      'naming says otherwise, a cel with none; a folder never wears it', () {
    // 유저 2026-10-06: 「접두사는 각각 _로하거나 커스텀으로 텍스트 지정가능 …
    // 기본값은 셀:없음, 미술:_, 디렉션:_, 시트:_, 컷봉투:_」.
    // The LO filter: 미술LO goes out with LO's work (H103-Q6).
    final layers = [
      base('a', 'A', [frame('f1')], mark: layout),
      image('bg', 'BG', frame('b1'), mark: art),
    ];
    List<String> filesWith(ExportCelNaming naming) => files(
      plan(layers, spec: CelsExportSpec(label: layout, naming: naming)),
    );

    expect(filesWith(const ExportCelNaming()), ['A1.png', '_BG1.png']);
    expect(
      filesWith(const ExportCelNaming().withPrefix(ExportCelKind.art, '')),
      ['A1.png', 'BG1.png'],
    );
    expect(
      filesWith(
        const ExportCelNaming()
            .withPrefix(ExportCelKind.cel, 'x-')
            .withPrefix(ExportCelKind.art, 'bg_'),
      ),
      ['x-A1.png', 'bg_BG1.png'],
    );
    expect(
      filesWith(const ExportCelNaming(includeCutName: true, layerFolder: true)),
      ['A/CUT1_A1.png', 'BG/_CUT1_BG1.png'],
      reason: 'the prefix leads the FILE\'s name; the folder is the row\'s',
    );
  });

  test('the sheet and the export agree on which drawing is a cel', () {
    // One getter answers both — a blank name is the mark on either side.
    expect(frame('f1', name: '12').celNumber, '12');
    expect(frame('f1', name: ' 12 ').celNumber, '12');
    expect(frame('f1', unnamed: true).celNumber, isNull);
    expect(frame('f1', name: '').celNumber, isNull);
    expect(frame('f1', name: '\t').celNumber, isNull);
  });

  group('디렉션: a direction row\'s DRAWINGS are cels (F-289)', () {
    // 유저 2026-10-05: 「디렉션레이어 출력시, 그림이 디렉션레이어의 지시인데,
    // 그게아니라 그림 그릴수있는 레이어니 거기 있는 그림 출력하도록」.
    test('each block\'s drawing is a cel of the row\'s own bundle — the '
        'picture that was drawn, composited as every cel is; off, the kind '
        'writes nothing, and on it takes nothing from the drawings', () {
      final row = instructionRow();
      final layers = [base('a', 'A', [frame('f1')]), row];

      final built = plan(layers, spec: direction);
      expect(built.cels, hasLength(1), reason: 'the drawing filters are off');
      final cel = built.cels.single;
      expect(cel.baseLayer.id.value, 'inst');
      expect(
        cel.baseFrame.id,
        row.frames.single.id,
        reason: 'the drawing under the block — not a picture of its writing',
      );
      expect(names(cel.members), ['Camera']);
      expect(cel.memberFrames, [cel.baseFrame]);
      expect(built.length, 1);

      expect(files(plan(layers)), ['A1.png'], reason: 'the kind is off');
      expect(
        files(plan(layers, spec: const CelsExportSpec(kinds: withDirection))),
        ['A1.png', '_Camera_PAN.png'],
      );
    });

    test('the file is the row\'s name, what the block says, and the ends it '
        'runs between — `Camera_T.U_A-B` — behind the kind\'s prefix', () {
      // 유저 2026-10-06: 「첫이름이 A고 끝이름이 B고 지시이름이 T.U면,
      // T.U_A-B … 디렉션레이어는 프레임이름이랑 레이어이름사이에 _ 넣고,
      // 지시랑 첫/끝이름 사이에 _ 넣는거지. 거기서 유저가 추가로 접두사 _」.
      String fileOf(InstructionEvent says, {ExportCelNaming? naming}) => files(
        plan(
          [instructionRow(says: says)],
          spec: CelsExportSpec(
            kinds: withDirection,
            naming: naming ?? const ExportCelNaming(),
          ),
        ),
      ).single;
      const tu = InstructionEvent(
        instructionId: 'tu',
        length: 12,
        text: 'T.U',
        valueA: 'A',
        valueB: 'B',
      );
      expect(fileOf(tu), '_Camera_T.U_A-B.png');
      expect(
        fileOf(tu, naming: const ExportCelNaming().withPrefix(
          ExportCelKind.direction,
          '',
        )),
        'Camera_T.U_A-B.png',
      );
      expect(
        fileOf(tu.copyWith(valueB: () => null)),
        '_Camera_T.U_A.png',
        reason: 'an end that is not written is left out',
      );
      expect(
        fileOf(tu.copyWith(valueA: () => ' ', valueB: () => 'B')),
        '_Camera_T.U_B.png',
      );
      expect(
        fileOf(tu.copyWith(valueA: () => null, valueB: () => null)),
        '_Camera_T.U.png',
      );
      expect(
        fileOf(tu, naming: const ExportCelNaming(includeLayerName: false)),
        '_T.U_A-B.png',
        reason: 'with the row\'s name off the name stands alone',
      );
      expect(
        fileOf(tu, naming: const ExportCelNaming(frameDigits: 4)),
        '_Camera_T.U_A-B.png',
        reason: 'a name is not a number: nothing in it is padded',
      );
    });

    // 🗣️I-225-Q5 (유저 2026-12-16): 「세기까지 같아야 같은 링크」 — DF(強)
    // and DF(弱) between the same ends are two drawings, so two files.
    test('🎯a strength is in the file as the block writes it — '
        '`Camera_DF(強)_A-B`', () {
      String sheets(InstructionStrength strength) => switch (strength) {
        InstructionStrength.weak => '弱',
        InstructionStrength.medium => '中',
        InstructionStrength.strong => '強',
      };
      String fileOf(InstructionStrength? strength) => files(
        plan(
          [
            instructionRow(
              says: InstructionEvent(
                instructionId: 'df',
                length: 12,
                text: 'DF',
                valueA: 'A',
                valueB: 'B',
                strength: strength,
              ),
            ),
          ],
          spec: const CelsExportSpec(kinds: withDirection),
          strengthWords: sheets,
        ),
      ).single;
      expect(fileOf(InstructionStrength.strong), '_Camera_DF(強)_A-B.png');
      expect(fileOf(InstructionStrength.weak), '_Camera_DF(弱)_A-B.png');
      expect(fileOf(null), '_Camera_DF_A-B.png', reason: 'none, none written');
    });

    test('a block that says nothing is the row\'s name alone, and two of '
        'them are two files', () {
      final a = frame('d1', unnamed: true);
      final b = frame('d2', unnamed: true);
      final row = Layer(
        id: const LayerId('inst'),
        name: 'Camera',
        kind: LayerKind.instruction,
        frames: [a, b],
        timeline: {
          0: TimelineExposure.drawing(a.id, length: 2),
          2: TimelineExposure.drawing(b.id, length: 2),
          4: TimelineExposure.drawing(a.id, length: 2),
        },
      );
      final built = plan([
        row,
      ], spec: const CelsExportSpec(kinds: withDirection));
      expect(
        files(built),
        ['_Camera.png', '_Camera_2.png'],
        reason: 'one cel a DRAWING — the block that shows the first again '
            'adds none',
      );
      expect(
        built.unnamedOf(const CutId('cut')),
        isEmpty,
        reason: 'a direction\'s drawing wants no name to be a file',
      );
    });

    test('a block\'s ghost is not the block: the drawing is called by what '
        'ITS block says, though the ghost stands before it', () {
      final drawn = frame('d1', unnamed: true);
      final row = Layer(
        id: const LayerId('inst'),
        name: 'Camera',
        kind: LayerKind.instruction,
        frames: [drawn],
        timeline: {
          0: TimelineExposure.drawing(
            drawn.id,
            length: 2,
            ghostOf: const TimelineRunEdgeGhost(
              side: TimelineRunEdgeSide.start,
              mode: TimelineRunEdgeMode.hold,
            ),
          ),
          2: TimelineExposure.drawing(
            drawn.id,
            length: 2,
            instruction: const ExposureInstruction(
              instructionId: 'tu',
              text: 'T.U',
            ),
          ),
        },
      );
      expect(
        files(plan([row], spec: const CelsExportSpec(kinds: withDirection))),
        ['_Camera_T.U.png'],
        reason: 'the ghost says nothing — walked first, it named the file '
            '`_Camera`',
      );
    });
  });

  group('🗣️the suffix by the label (유저 2026-12-20: 「LO면 A1.png이고 '
      'Lo연출이면 A1e.png … 동화도 시아게도 뒤에 안붙임. 동화검사는 '
      '붙이는식」)', () {
    const byLabel = ExportCelNaming(suffixFrom: ExportCelSuffix.label);

    /// The files of a run about [label], of a row A wearing it: the row
    /// itself where the label is a material's, and where it is a
    /// correction's one riding the material it corrects.
    List<String> filesAbout(
      LayerMark label, {
      ExportCelNaming naming = byLabel,
    }) {
      final material = base(
        'a',
        'A',
        [frame('f1'), frame('f2')],
        mark: LayerMark(process: label.process),
      );
      return files(
        plan([
          material,
          if (label.revise != null)
            Layer(
              id: const LayerId('a-c'),
              name: 'A+1',
              frames: [frame('d1'), frame('d2')],
              mark: label,
              attachedToLayerId: material.id,
              attachedMode: AttachedMode.synced,
              baseFrameLinks: {
                const FrameId('f1'): const FrameId('d1'),
                const FrameId('f2'): const FrameId('d2'),
              },
            ),
        ], spec: celsAlone.copyWith(label: label, naming: naming)),
      );
    }

    test('🎯a correction\'s cels wear its letters, and a material\'s none — '
        'of LO, 原画, 動画 and 仕上げ alike', () {
      for (final process in [
        LayerProcess.layout,
        LayerProcess.key,
        LayerProcess.inbetween,
        LayerProcess.finish,
      ]) {
        expect(
          filesAbout(LayerMark(process: process)),
          ['A1.png', 'A2.png'],
          reason: process.jsonValue,
        );
        for (final revise in revisesFor(process)) {
          final letters = ReviseLetters.standard.of(revise);
          expect(
            filesAbout(LayerMark(process: process, revise: revise)),
            ['A1$letters.png', 'A2$letters.png'],
            reason: '${process.jsonValue} ${revise.jsonValue}',
          );
        }
      }
      expect(
        filesAbout(
          const LayerMark(
            process: LayerProcess.layout,
            revise: LayerRevise.direction,
          ),
        ),
        ['A1e.png', 'A2e.png'],
      );
    });

    test('what was typed waits while the labels say it, and the label says '
        'nothing while what was typed does', () {
      const check = LayerMark(
        process: LayerProcess.inbetween,
        revise: LayerRevise.inbetweenCheck,
      );
      const typed = ExportCelNaming(suffix: '_v2');
      expect(filesAbout(check, naming: typed), ['A1_v2.png', 'A2_v2.png']);
      expect(
        filesAbout(
          check,
          naming: typed.copyWith(suffixFrom: ExportCelSuffix.label),
        ),
        ['A1dk.png', 'A2dk.png'],
      );
    });

    /// [by]'s correction of LO, riding the row A.
    Layer correctionOfA(LayerRevise by) => Layer(
      id: LayerId('a-${by.jsonValue}'),
      name: 'A+${by.jsonValue}',
      frames: [frame('${by.jsonValue}1', name: '1')],
      mark: LayerMark(process: LayerProcess.layout, revise: by),
      attachedToLayerId: const LayerId('a'),
      attachedMode: AttachedMode.synced,
      baseFrameLinks: {const FrameId('f1'): FrameId('${by.jsonValue}1')},
    );

    /// The files of [rows] with the rows of [picked] ticked by hand.
    List<String> filesPicking(
      Map<LayerId, bool> picked,
      List<Layer> rows, {
      LayerMark label = layout,
    }) => files(
      plan(
        rows,
        spec: celsAlone.copyWith(label: label, naming: byLabel),
        overrides: ExportProjectOverrides(
          celsCutDeltas: {
            const CutId('cut'): ExportCelsCutDelta(layerOverrides: picked),
          },
        ),
      ),
    );

    test('one file of a material and its corrections is the topmost\'s', () {
      final a = base('a', 'A', [frame('f1')], mark: layout);
      final direction = correctionOfA(LayerRevise.direction);
      final director = correctionOfA(LayerRevise.animationDirector);
      final both = {direction.id: true, director.id: true};
      expect(filesPicking(both, [a, direction]), ['A1e.png']);
      expect(filesPicking(both, [a, direction, director]), ['A1s.png']);
      expect(filesPicking(both, [a, director, direction]), ['A1e.png']);
    });

    test('🚨a correction\'s paper under a material makes no correction of '
        'it', () {
      const corrected = LayerMark(
        process: LayerProcess.layout,
        revise: LayerRevise.direction,
      );
      final a = base('a', 'A', [frame('f1')], mark: layout);
      final paperRow = base(
        'p',
        '용지',
        [frame('p1')],
        mark: const LayerMark.paper(LayerRevise.direction),
      );
      final made = plan(
        [paperRow, a],
        spec: celsAlone.copyWith(label: corrected, naming: byLabel),
        overrides: ExportProjectOverrides(
          celsCutDeltas: {
            const CutId('cut'): ExportCelsCutDelta(
              layerOverrides: {a.id: true},
            ),
          },
        ),
      );
      expect(
        names(made.cels.single.members),
        ['용지', 'A'],
        reason: 'the fixture: the paper lies under it',
      );
      expect(files(made), ['A1.png']);
    });
  });

  test('🚨the preview key is the picture, not the file name — two labels '
      'naming their cel A1.png get two keys', () {
    // 유저 2026-09-09: 「작감수정 고른상태서 LO로 고르고 나니까 미리보기화면이
    // 갱신안되서 여전히 작감수정그림있던데」 — the cache keyed on the name.
    const keyAd = LayerMark(
      process: LayerProcess.key,
      revise: LayerRevise.animationDirector,
    );
    final rider = Layer(
      id: const LayerId('a-ad'),
      name: 'A-ad',
      frames: [frame('d1')],
      mark: keyAd,
      attachedToLayerId: const LayerId('a'),
      attachedMode: AttachedMode.synced,
      baseFrameLinks: {const FrameId('f1'): const FrameId('d1')},
    );
    final layers = [base('a', 'A', [frame('f1')]), rider];
    final plain = plan(layers).cels.single;
    final corrected = plan(
      layers,
      spec: const CelsExportSpec(label: keyAd),
    ).cels.single;
    expect(plain.fileName, corrected.fileName, reason: 'same axis, same cel');
    expect(names(plain.members), ['A']);
    expect(names(corrected.members), ['A-ad']);

    String keyOf(
      ExportCelGroupTask task, {
      ExportLayerFx fx = ExportLayerFx.on,
      PictureLanding look = cameraLookUnsaid,
    }) => celGroupPreviewKey(
      task,
      CelsExportSpec(layerFx: fx, cameraLook: look),
      backgroundKey: -1,
    );
    expect(keyOf(plain), isNot(keyOf(corrected)));
    // 🗣️F-652-Q3: the tab's 카메라 품질 is what the renderer reads too.
    expect(keyOf(plain), isNot(keyOf(plain, look: PictureLanding.fitted)));
    expect(keyOf(plain), isNot(keyOf(plain, fx: ExportLayerFx.basic)));
    expect(keyOf(plain), isNot(keyOf(plain, fx: ExportLayerFx.off)));
    expect(
      keyOf(plain, fx: ExportLayerFx.basic),
      isNot(keyOf(plain, fx: ExportLayerFx.off)),
    );
    expect(keyOf(plain), keyOf(plan(layers).cels.single));
  });

  test('미술: a row labelled 美術 makes a bundle of its own, of the 미술 '
      'kind whatever its layer kind — and an image row wearing another '
      'label a cel\'s (H103)', () {
    final layers = [
      base('a', 'A', [frame('f1')], mark: layout),
      image('bg', 'BG', frame('b1'), mark: art),
      base('book', 'BOOK', [frame('k1')], mark: art),
      image('still', 'STILL', frame('s1'), mark: layout),
    ];
    expect(
      files(plan(layers, spec: const CelsExportSpec(label: layout))),
      ['A1.png', '_BG1.png', '_BOOK1.png', 'STILL1.png'],
    );
    expect(
      files(
        plan(
          layers,
          spec: const CelsExportSpec(
            kinds: {ExportCelKind.cel},
            label: layout,
          ),
        ),
      ),
      ['A1.png', 'STILL1.png'],
    );
    expect(
      files(plan(layers)),
      isEmpty,
      reason: 'the 原画 filter is about no 美術 label (H103-Q6)',
    );
  });

  test('project scope honors the cut checks', () {
    final project = Project(
      id: const ProjectId('project'),
      name: 'Project',
      tracks: [
        Track(
          id: const TrackId('track'),
          name: 'Track',
          cuts: [
            for (final id in ['c1', 'c2'])
              Cut(
                id: CutId(id),
                name: id.toUpperCase(),
                duration: 2,
                canvasSize: const CanvasSize(width: 8, height: 8),
                layers: [
                  base('$id-a', 'A', [frame('$id-f1', name: '1')]),
                  createCameraLayer(cutId: CutId(id)),
                ],
              ),
          ],
        ),
      ],
      createdAt: DateTime.utc(2026),
    );
    final built = buildExportCelGroupPlan(
      project: project,
      activeCutId: const CutId('c1'),
      drawn: everyFrameDrawn,
      spec: const CelsExportSpec(scope: ExportScopeKind.project),
      overrides: ExportProjectOverrides().withCutIncluded(
        const CutId('c2'),
        false,
      ),
    );
    expect(built.cels.map((task) => task.cut.id.value).toSet(), {'c1'});
  });

  test('🗣️I-153: project scope puts every cut in a folder of its own, its '
      'pill left off or not', () {
    // 유저 2026-11-04: 「범위에서 프로젝트 고르면 이름규칙 폴더생성에서 컷
    // 체크 고정되도록」.
    final project = Project(
      id: const ProjectId('project'),
      name: 'Project',
      tracks: [
        Track(
          id: const TrackId('track'),
          name: 'Track',
          cuts: [
            for (final id in ['c1', 'c2'])
              Cut(
                id: CutId(id),
                name: id.toUpperCase(),
                duration: 2,
                canvasSize: const CanvasSize(width: 8, height: 8),
                layers: [
                  base('$id-a', 'A', [frame('$id-f1', name: '1')]),
                  createCameraLayer(cutId: CutId(id)),
                ],
              ),
          ],
        ),
      ],
      createdAt: DateTime.utc(2026),
    );
    List<String> filesOf(CelsExportSpec spec) => [
      for (final task in buildExportCelGroupPlan(
        project: project,
        activeCutId: const CutId('c1'),
        drawn: everyFrameDrawn,
        spec: spec.copyWith(kinds: {ExportCelKind.cel}),
      ).cels)
        task.fileName,
    ];
    const lo = ExportCelNaming(
      cutFolderName: ExportNameAffix(prefix: 'csm_14_', suffix: '_lo'),
    );
    expect(
      filesOf(const CelsExportSpec(scope: ExportScopeKind.project)),
      ['C1/A1.png', 'C2/A1.png'],
    );
    expect(
      filesOf(const CelsExportSpec(scope: ExportScopeKind.project, naming: lo)),
      ['csm_14_C1_lo/A1.png', 'csm_14_C2_lo/A1.png'],
      reason: 'the held folder wears its name as a picked one does',
    );
    expect(filesOf(const CelsExportSpec(naming: lo)), ['A1.png']);
  });

  test('겸용: a link group is ONE cut — exported once, from its owner, under '
      'the joined name', () {
    // 유저 2026-09-09: 「겸용컷은 하나라는 느낌이야 … 겸용컷 비포함이란게
    // 불가능하도록」.
    final project = Project(
      id: const ProjectId('project'),
      name: 'Project',
      tracks: [
        Track(
          id: const TrackId('track'),
          name: 'Track',
          cuts: [
            for (final id in ['c1', 'c2', 'c3'])
              Cut(
                id: CutId(id),
                name: id.toUpperCase(),
                duration: 2,
                canvasSize: const CanvasSize(width: 8, height: 8),
                layers: [
                  base('$id-a', 'A', [frame('$id-f1', name: '1')]),
                  createCameraLayer(cutId: CutId(id)),
                ],
              ),
          ],
        ),
      ],
      linkRegistry: LayerLinkRegistry(
        groups: [
          LayerLinkGroup(
            id: 'group-1',
            members: const [
              LayerLinkMember(
                trackId: TrackId('track'),
                cutId: CutId('c1'),
                layerId: LayerId('c1-a'),
              ),
              LayerLinkMember(
                trackId: TrackId('track'),
                cutId: CutId('c2'),
                layerId: LayerId('c2-a'),
              ),
            ],
          ),
        ],
      ),
      createdAt: DateTime.utc(2026),
    );
    final built = buildExportCelGroupPlan(
      project: project,
      activeCutId: const CutId('c2'),
      drawn: everyFrameDrawn,
      spec: const CelsExportSpec(
        scope: ExportScopeKind.project,
        naming: ExportCelNaming(includeCutName: true),
      ),
    );

    expect(built.cels.map((task) => task.cut.id.value), ['c1', 'c3']);
    // Each in its cut's folder: the project scope holds it (I-153).
    expect(files(built), ['C1-C2/C1-C2_A1.png', 'C3/C3_A1.png']);
    // The cut scope, opened on the sibling, still names the whole group.
    final fromSibling = buildExportCelGroupPlan(
      project: project,
      activeCutId: const CutId('c2'),
      drawn: everyFrameDrawn,
      spec: const CelsExportSpec(naming: ExportCelNaming(includeCutName: true)),
    );
    expect(files(fromSibling), ['C1-C2_A1.png']);
  });

  group('🚨F-300 (유저 2026-10-05): a 겸용 group\'s cel is composited where it '
      'is SHOWN — 「현재 컷에 BG1이면 용지 적용되고 현재컷이아닌 BG2쪽은 용지가 '
      '빠짐 … 렌더에 현재컷 관련 로직 있는건 이상하니 근본/구조적으로 해결」 · '
      '「애니메이션레이어도 현재컷이 아니면 용지가 빠짐」', () {
    // Two 겸용 cuts sharing three rows. Each row's BANK is the link
    // group's — both cuts hold every cel — and each cut's own timeline
    // shows one of them: C1 shows BG 1 and A 1, C2 shows BG 2 and A 2. The
    // paper lies under the whole of either cut.
    Layer rowOf(String cut, String row) => switch (row) {
      'paper' => Layer(
        id: LayerId('$cut-paper'),
        name: 'Paper',
        frames: [frame('p1')],
        mark: paper,
        timeline: {
          0: const TimelineExposure.drawing(FrameId('p1'), length: 4),
        },
      ),
      'bg' => Layer(
        id: LayerId('$cut-bg'),
        name: 'BG',
        kind: LayerKind.image,
        frames: [frame('bg1'), frame('bg2')],
        mark: key,
        timeline: {
          0: TimelineExposure.drawing(
            FrameId(cut == 'c1' ? 'bg1' : 'bg2'),
            length: 1,
          ),
        },
      ),
      _ => Layer(
        id: LayerId('$cut-a'),
        name: 'A',
        frames: [frame('a1'), frame('a2')],
        mark: key,
        // On C2 the cel first shows on the cut's THIRD frame.
        timeline: cut == 'c1'
            ? {0: const TimelineExposure.drawing(FrameId('a1'), length: 4)}
            : {2: const TimelineExposure.drawing(FrameId('a2'), length: 2)},
      ),
    };

    /// C1 and C2 as a 겸용 pair: each holds [rowsOf] its own id, and the
    /// rows named `<cut>-<row>` for each of [rows] are linked across them.
    Project pairOf(List<Layer> Function(String cut) rowsOf, List<String> rows) =>
        Project(
          id: const ProjectId('project'),
          name: 'Project',
          tracks: [
            Track(
              id: const TrackId('track'),
              name: 'Track',
              cuts: [
                for (final cut in ['c1', 'c2'])
                  Cut(
                    id: CutId(cut),
                    name: cut.toUpperCase(),
                    duration: 4,
                    canvasSize: const CanvasSize(width: 8, height: 8),
                    layers: [
                      ...rowsOf(cut),
                      createCameraLayer(cutId: CutId(cut)),
                    ],
                  ),
              ],
            ),
          ],
          linkRegistry: LayerLinkRegistry(
            groups: [
              for (final row in rows)
                LayerLinkGroup(
                  id: 'group-$row',
                  members: [
                    for (final cut in ['c1', 'c2'])
                      LayerLinkMember(
                        trackId: const TrackId('track'),
                        cutId: CutId(cut),
                        layerId: LayerId('$cut-$row'),
                      ),
                  ],
                ),
            ],
          ),
          createdAt: DateTime.utc(2026),
        );

    final linked = pairOf(
      (cut) => [rowOf(cut, 'paper'), rowOf(cut, 'bg'), rowOf(cut, 'a')],
      ['paper', 'bg', 'a'],
    );

    ExportCelGroupPlan planFrom(
      String activeCut, {
      ExportScopeKind scope = ExportScopeKind.cut,
    }) => buildExportCelGroupPlan(
      project: linked,
      activeCutId: CutId(activeCut),
      drawn: everyFrameDrawn,
      spec: CelsExportSpec(scope: scope),
    );

    /// Each cel as `file: the cut it is composited in / the paper under it`.
    Map<String, String> stacks(ExportCelGroupPlan plan) => {
      for (final task in plan.cels)
        task.fileName:
            '${task.cut.id.value} / '
            '${[
              for (var i = 0; i < task.members.length; i += 1)
                if (task.members[i].name == 'Paper')
                  task.memberFrames[i]?.id.value ?? 'NO PAPER',
            ].join()}',
    };

    const everyCel = {
      'BG1.png': 'c1 / p1',
      'BG2.png': 'c2 / p1',
      'A1.png': 'c1 / p1',
      'A2.png': 'c2 / p1',
    };

    test('every cel of the group wears the paper of the cut that shows it '
        '— whichever sibling the export window stands on', () {
      expect(stacks(planFrom('c1')), everyCel);
      expect(stacks(planFrom('c2')), everyCel);
    });

    test('…and under the project scope, where the group is walked once from '
        'its owner', () {
      // In the group's folder: the project scope holds it (I-153).
      expect(stacks(planFrom('c2', scope: ExportScopeKind.project)), {
        for (final MapEntry(:key, :value) in everyCel.entries)
          'C1-C2/$key': value,
      });
    });

    test('a cel is its showing cut\'s stack: that cut\'s rows, and the '
        'frame it first shows on there', () {
      final a2 = planFrom(
        'c1',
      ).cels.singleWhere((task) => task.fileName == 'A2.png');

      expect(a2.cut.id.value, 'c2');
      expect(a2.baseLayer.id.value, 'c2-a');
      expect([for (final member in a2.members) member.id.value], [
        'c2-paper',
        'c2-a',
      ]);
      expect(a2.baseFrame.id.value, 'a2');
      expect(
        identical(a2.baseFrame, a2.baseLayer.frameById(const FrameId('a2'))),
        isTrue,
        reason: 'the cel is the showing cut\'s own row\'s — not the copy the '
            'window\'s cut holds of it',
      );
      expect(celGroupFirstExposure(a2), 2);
    });

    test('a cel BOTH cuts show is composited in the first of them in track '
        'order — one picture, whichever sibling is open', () {
      // The same rows with BG 1 shown by C2 as well, ahead of its BG 2.
      final both = linked.copyWith(
        tracks: [
          linked.tracks.single.copyWith(
            cuts: [
              for (final cut in linked.tracks.single.cuts)
                cut.copyWith(
                  layers: [
                    for (final layer in cut.layers)
                      if (layer.name == 'BG' && cut.id.value == 'c2')
                        layer.copyWith(
                          timeline: {
                            0: const TimelineExposure.drawing(
                              FrameId('bg1'),
                              length: 1,
                            ),
                            1: const TimelineExposure.drawing(
                              FrameId('bg2'),
                              length: 1,
                            ),
                          },
                        )
                      else
                        layer,
                  ],
                ),
            ],
          ),
        ],
      );

      for (final standingOn in ['c1', 'c2']) {
        final built = buildExportCelGroupPlan(
          project: both,
          activeCutId: CutId(standingOn),
          drawn: everyFrameDrawn,
          spec: const CelsExportSpec(),
        );
        expect(
          stacks(built)['BG1.png'],
          'c1 / p1',
          reason: 'standing on $standingOn',
        );
      }
    });

    test('the rows riding a cel ride it in the cut that shows it: a SYNCED '
        'row by its cell link, a FREE row by what that cut exposes there', () {
      // A holds cels 1 and 2 — C1 shows 1, C2 shows 2 — with a synced row
      // and a free row riding it. The free row's bank is the group's too,
      // and each cut shows its own cel of it.
      List<Layer> rowsOf(String cut) {
        final shown = cut == 'c1' ? '1' : '2';
        return [
          Layer(
            id: LayerId('$cut-a'),
            name: 'A',
            frames: [frame('a1'), frame('a2')],
            mark: key,
            timeline: {
              0: TimelineExposure.drawing(FrameId('a$shown'), length: 4),
            },
          ),
          Layer(
            id: LayerId('$cut-color'),
            name: 'A색',
            frames: [frame('s1'), frame('s2')],
            mark: key,
            attachedToLayerId: LayerId('$cut-a'),
            attachedMode: AttachedMode.synced,
            baseFrameLinks: {
              const FrameId('a1'): const FrameId('s1'),
              const FrameId('a2'): const FrameId('s2'),
            },
          ),
          Layer(
            id: LayerId('$cut-shadow'),
            name: 'Ashadow',
            frames: [frame('h1'), frame('h2')],
            mark: key,
            attachedToLayerId: LayerId('$cut-a'),
            attachedMode: AttachedMode.free,
            timeline: {
              0: TimelineExposure.drawing(FrameId('h$shown'), length: 4),
            },
          ),
        ];
      }

      final riders = pairOf(rowsOf, ['a', 'color', 'shadow']);

      for (final standingOn in ['c1', 'c2']) {
        final built = buildExportCelGroupPlan(
          project: riders,
          activeCutId: CutId(standingOn),
          drawn: everyFrameDrawn,
          spec: const CelsExportSpec(),
        );
        expect(
          {
            for (final task in built.cels)
              task.fileName: [
                for (var i = 0; i < task.members.length; i += 1)
                  '${task.members[i].id.value}='
                      '${task.memberFrames[i]?.id.value}',
              ],
          },
          {
            'A1.png': ['c1-a=a1', 'c1-color=s1', 'c1-shadow=h1'],
            'A2.png': ['c2-a=a2', 'c2-color=s2', 'c2-shadow=h2'],
          },
          reason: 'standing on $standingOn',
        );
      }
    });

    test('with 용지 적용 off no cel of the group wears a paper — a '
        'sibling\'s cels included', () {
      final bare = buildExportCelGroupPlan(
        project: linked,
        activeCutId: const CutId('c1'),
        drawn: everyFrameDrawn,
        spec: const CelsExportSpec(applyPaper: false),
      );

      expect(stacks(bare), {
        'BG1.png': 'c1 / ',
        'BG2.png': 'c2 / ',
        'A1.png': 'c1 / ',
        'A2.png': 'c2 / ',
      });
    });

    test('the list still shows the cels of both cuts on the rows of the '
        'cut the window stands on', () {
      final built = planFrom('c2');

      expect(
        {for (final sheet in built.sheets) sheet.row.id.value}.toList(),
        ['c2-bg', 'c2-a'],
      );
      expect({for (final sheet in built.sheets) sheet.cut.id.value}, {'c2'});
      // Every cel is listed in the cut the window stands on, whichever cut
      // it is composited in.
      expect({for (final task in built.cels) task.listedCut.id.value}, {'c2'});
      expect({for (final task in built.cels) task.cut.id.value}, {'c1', 'c2'});
      expect(
        {
          for (final row in ['c2-bg', 'c2-a'])
            row: [
              for (final sheet in built.sheets)
                if (sheet.row.id.value == row) sheet.look.fileName,
            ],
        },
        {
          'c2-bg': ['BG1.png', 'BG2.png'],
          'c2-a': ['A1.png', 'A2.png'],
        },
      );
    });

    test('a drawing turned off on the window\'s cut is off wherever it is '
        'composited — the one a sibling shows as much as its own', () {
      // The window lists A 1 — the cel C1 shows — on C2's row, and the
      // switch answers for the row it stands on.
      final listed = planFrom('c2').sheets.firstWhere(
        (sheet) => sheet.look.fileName == 'A1.png',
      );
      expect(listed.look.cut.id.value, 'c1');
      final built = buildExportCelGroupPlan(
        project: linked,
        activeCutId: const CutId('c2'),
        drawn: everyFrameDrawn,
        spec: const CelsExportSpec(),
        overrides: ExportProjectOverrides().withCelsDelta(
          const CutId('c2'),
          ExportCelsCutDelta().withCelSkipped(listed.ref, true),
        ),
      );

      expect(
        {for (final task in built.cels) task.fileName: task.skipped},
        {
          'BG1.png': false,
          'BG2.png': false,
          'A1.png': true,
          'A2.png': false,
        },
      );
    });

    test('🗣️a cel no cut of the group shows is no cel of the export (F-289 '
        '⑥, 유저 2026-10-06: 「애초에 타임라인에 안놓은 셀은 출력에 '
        '포함하지않음」)', () {
      // The same rows with A 2 shown nowhere.
      final unshown = linked.copyWith(
        tracks: [
          linked.tracks.single.copyWith(
            cuts: [
              for (final cut in linked.tracks.single.cuts)
                cut.copyWith(
                  layers: [
                    for (final layer in cut.layers)
                      if (layer.name == 'A' && cut.id.value == 'c2')
                        layer.copyWith(timeline: const {})
                      else
                        layer,
                  ],
                ),
            ],
          ),
        ],
      );
      final built = buildExportCelGroupPlan(
        project: unshown,
        activeCutId: const CutId('c2'),
        drawn: everyFrameDrawn,
        spec: const CelsExportSpec(),
      );

      expect(
        stacks(built).keys,
        isNot(contains('A2.png')),
        reason: '↩️it went out from the window\'s cut, with no paper under it',
      );
      expect(stacks(built)['A1.png'], 'c1 / p1');
    });
  });

  test('a cel its row never shows is not planned; the ones it shows are', () {
    final one = frame('f1');
    final two = frame('f2');
    final a = Layer(
      id: const LayerId('a'),
      name: 'A',
      frames: [one, two],
      mark: key,
      timeline: exposed([two]),
    );
    expect(files(plan([a])), ['A2.png']);
    expect(
      files(plan([base('b', 'B', [frame('g1')], shown: false)])),
      isEmpty,
    );
  });

  /// 🚨A FILE NAME THAT REPEATS IS A FILE THAT DISAPPEARS.
  ///
  /// Two bundles can each hold a cel called `1`, and a naming that leaves
  /// the label out puts both in one folder under one name. The bump
  /// (`_2`, `_3`, …) is what the user sees instead of one of the two
  /// cels simply not being written. Nothing checked it until
  /// 2026-09-05: the whole uniqueness loop could be deleted and the
  /// suite stayed green.
  test('🚨two bundles holding a cel of the same name get two FILES', () {
    final built = plan(
      [base('a', 'A', [frame('f1')]), base('b', 'B', [frame('g1')])],
      spec: const CelsExportSpec(
        naming: ExportCelNaming(includeLayerName: false),
      ),
    );

    final written = files(built);
    expect(written, hasLength(2));
    expect(
      written.toSet(),
      hasLength(2),
      reason: 'the second write would have replaced the first: $written',
    );
    expect(written.last, contains('_2'));
  });

  test('🚨the folders are folders, not prefixes, and nest project → cut → '
      'label', () {
    final layers = [base('a', 'A', [frame('f1')])];
    expect(
      plan(
        layers,
        spec: const CelsExportSpec(naming: ExportCelNaming(layerFolder: true)),
      ).cels.single.fileName,
      'A/A1.png',
    );
    expect(
      plan(
        layers,
        spec: const CelsExportSpec(
          naming: ExportCelNaming(
            projectFolder: true,
            cutFolder: true,
            layerFolder: true,
          ),
        ),
      ).cels.single.fileName,
      'Project/CUT1/A/A1.png',
    );
  });

  test('🗣️I-153: the project\'s and the cut\'s folders wear their prefix '
      'and suffix — the folders only, and only the ones made', () {
    // 유저 2026-11-04: 「csm_14_컷이름_lo 이런식으로 출력하고 … 폴더생성에서
    // 컷이나 프로젝트 누르면 아래에 접두 접미사 텍스트 지정할수있도록」.
    final layers = [base('a', 'A', [frame('f1')])];
    String fileOf(ExportCelNaming naming) =>
        plan(layers, spec: CelsExportSpec(naming: naming)).cels.single.fileName;
    const worn = ExportCelNaming(
      projectFolderName: ExportNameAffix(prefix: 'csm', suffix: '_all'),
      cutFolderName: ExportNameAffix(prefix: 'csm_14_', suffix: '_lo'),
    );
    expect(
      fileOf(worn.copyWith(projectFolder: true, cutFolder: true)),
      'csmProject_all/csm_14_CUT1_lo/A1.png',
    );
    expect(fileOf(worn.copyWith(cutFolder: true)), 'csm_14_CUT1_lo/A1.png');
    expect(fileOf(worn), 'A1.png', reason: 'no folder, nothing to wear');
    expect(
      fileOf(worn.copyWith(cutFolder: true, includeCutName: true)),
      'csm_14_CUT1_lo/CUT1_A1.png',
      reason: 'the file\'s own cut name is the cut\'s name',
    );
    expect(
      fileOf(
        const ExportCelNaming(
          cutFolder: true,
          cutFolderName: ExportNameAffix(prefix: 'ep/14 ', suffix: ' .'),
        ),
      ),
      'ep_14 CUT1/A1.png',
      reason: 'what is worn is a name, not a path: no folder of its own',
    );
  });

  test('🚨an instruction file shares the run\'s names — a camera event and '
      'a cel cannot collide either', () {
    final built = plan(
      [base('a', 'A', [frame('f1')]), instructionRow(id: 'i', name: 'A')],
      spec: const CelsExportSpec(
        kinds: withDirection,
        naming: ExportCelNaming(includeLayerName: false),
      ),
    );

    final written = files(built);
    expect(written, hasLength(2));
    expect(written.toSet(), hasLength(written.length), reason: '$written');
  });

  /// 🚨F-177 (유저 2026-09-22): 「A1,2,2a,3 이렇게 됬으면하는게
  /// A1,2,3,4,5,6,7,8,9,2a 이렇게 됨. 즉 정렬을 윈도우 기준? 으로
  /// 해줬으면함」 — the cels are listed, previewed and written in the order a
  /// file browser lists their names, not the order they were drawn in.
  group('the cels come in file-browser order', () {
    List<String> celNames(ExportCelGroupPlan built) => [
      for (final task in built.cels) task.celName,
    ];

    test('an insertion drawn last sits after its number — 1, 2, 2a, 3', () {
      final a = base('a', 'A', [
        for (var n = 1; n <= 9; n += 1) frame('f$n'),
        frame('f2a', name: '2a'),
      ]);

      expect(celNames(plan([a])), [
        '1', '2', '2a', '3', '4', '5', '6', '7', '8', '9', //
      ]);
    });

    test('numbers by value, whatever order they were drawn in — C2, 3, 1 '
        'reads 1, 2, 3, and 10 comes after 9', () {
      final c = base('c', 'C', [
        frame('f2'),
        frame('f3'),
        frame('f1'),
        frame('f10'),
        frame('f9'),
      ]);

      expect(celNames(plan([c])), ['1', '2', '3', '9', '10']);
    });

    test('⚠️two drawings with ONE name keep the order they were made in — '
        'the namer\'s _2 does not move', () {
      final a = base('a', 'A', [
        frame('x', name: '1'),
        frame('f2'),
        frame('y', name: '1'),
      ]);

      expect(
        [
          for (final task in plan([a]).cels)
            (task.baseFrame.id.value, task.fileName),
        ],
        [('x', 'A1.png'), ('y', 'A1_2.png'), ('f2', 'A2.png')],
      );
    });
  });

  /// 🚨THE PLAN ANSWERS FOR EVERY DRAWING of every listed row (F-289): the
  /// cel it writes, or why it writes none. The window's list is these, a
  /// block each — it works nothing out for itself.
  group('a sheet a drawing', () {
    Layer rider(
      String id,
      String name,
      List<Frame> frames, {
      required String on,
      bool free = true,
      Map<FrameId, FrameId> links = const {},
    }) => Layer(
      id: LayerId(id),
      name: name,
      frames: frames,
      mark: key,
      attachedToLayerId: LayerId(on),
      attachedMode: free ? AttachedMode.free : AttachedMode.synced,
      baseFrameLinks: links,
    );

    /// Each sheet as `row cel: written | off | <why it is refused>`.
    Map<String, String> answers(ExportCelGroupPlan built) => {
      for (final sheet in built.sheets)
        '${sheet.row.name} ${sheet.celName}': sheet.written
            ? 'written'
            : sheet.planned
            ? 'off'
            : sheet.refused!.name,
    };

    ExportProjectOverrides hand(ExportCelsCutDelta delta) =>
        ExportProjectOverrides().withCelsDelta(const CutId('cut'), delta);

    test('written, turned off — and a row that is off, answered for not at '
        'all (export-four-tabs ②)', () {
      final built = plan(
        [
          base('a', 'A', [frame('f1'), frame('f2')]),
          base('b', 'B', [frame('g1')], mark: layout),
        ],
        overrides: hand(
          ExportCelsCutDelta().withCelSkipped((
            row: const LayerId('a'),
            cel: const FrameId('f2'),
          ), true),
        ),
      );
      expect(answers(built), {'A 1': 'written', 'A 2': 'off'});
      expect(files(built), ['A1.png', 'A2.png'], reason: 'planned alone');
      expect(
        built.sheets.last.look.fileName,
        'A2.png',
        reason: 'a file turned off keeps its name for when it is back on',
      );
    });

    test('a drawing no cut places, and one its cel has no picture for', () {
      final placed = frame('f1');
      final unplaced = frame('f2');
      final half = Layer(
        id: const LayerId('a'),
        name: 'A',
        frames: [placed, unplaced],
        mark: key,
        timeline: exposed([placed]),
      );
      expect(answers(plan([half])), {'A 1': 'written', 'A 2': 'notPlaced'});

      // 부속 alone: the base numbers the cels, and only the ones the rider
      // has a picture for are cels.
      final baseB = base('b', 'B', [frame('g1'), frame('g2')]);
      final synced = rider(
        'b-color',
        'B색',
        [frame('c1')],
        on: 'b',
        free: false,
        links: {const FrameId('g1'): const FrameId('c1')},
      );
      expect(answers(plan([baseB, synced], spec: attach)), {
        'B 1': 'written',
        'B 2': 'noPicture',
      });
    });

    test('🐞a cel the timeline greys is no cel either — asked of the row in '
        'the cut that shows it, as the block asks', () {
      final asked = <(String, String, String)>[];
      final built = buildExportCelGroupPlan(
        project: projectWith([
          base('a', 'A', [frame('f1'), frame('f2')]),
        ]),
        activeCutId: const CutId('cut'),
        drawn: (cut, row, cel) {
          asked.add((cut.id.value, row.value, cel.spelling));
          return cel != const FrameId('f2');
        },
        spec: celsAlone,
      );
      expect(answers(built), {'A 1': 'written', 'A 2': 'noPicture'});
      expect(asked, containsAll([('cut', 'a', 'f1'), ('cut', 'a', 'f2')]));
    });

    test('rows stacked under one name: the unnamed picture after the first '
        'says a row of the same name files it', () {
      final built = plan([
        image('k1', 'BOOK', frame('p1', unnamed: true)),
        image('k2', 'BOOK', frame('p2', unnamed: true)),
      ]);
      expect(
        [
          for (final sheet in built.sheets)
            (sheet.row.id.value, sheet.refused?.name),
        ],
        [('k1', null), ('k2', 'sameName')],
      );
    });

    test('what its BLOCK reads: its number, 🎯NOTHING where it has none '
        '(F-395) — and of a direction\'s drawing what its block says alone, '
        'the whole name kept for where there is the room', () {
      final built = plan([
        base('a', 'A', [frame('f1')]),
        image('k', 'BOOK', frame('p', unnamed: true)),
        instructionRow(
          says: const InstructionEvent(
            instructionId: 'tu',
            length: 2,
            text: 'T.U',
            valueA: 'A',
            valueB: 'B',
          ),
        ),
        // A direction row's drawing whose block says nothing.
        Layer(
          id: const LayerId('mute'),
          name: 'Notes',
          kind: LayerKind.instruction,
          frames: [frame('n1', unnamed: true)],
          timeline: const {
            0: TimelineExposure.drawing(FrameId('n1'), length: 2),
          },
        ),
      ], spec: const CelsExportSpec(kinds: withDirection));
      expect(
        {
          for (final sheet in built.sheets)
            sheet.row.name: (sheet.word, sheet.celName, sheet.fullName),
        },
        {
          'A': ('1', '1', '1'),
          'BOOK': ('', '', 'BOOK'),
          'Camera': ('T.U', 'T.U_A-B', 'T.U_A-B'),
          'Notes': ('', '', 'Notes'),
        },
      );
    });

    // export-four-tabs ② (유저 2026-10-09): the list is the FILES, so only a
    // bundle's axis has sheets. ↩️The free row riding its base answered
    // 「ridesBase」, and the base of a lone free row 「rowOff」, a sheet a
    // drawing.
    test('a FREE attach row holds drawings of its own: beside its base they '
        'ride the base\'s cels, alone they are the cels — and the files are '
        'the axis\'s alone', () {
      final baseA = base('a', 'A', [frame('f1'), frame('f2')]);
      final free = rider('a-r', 'A_r', [frame('r1'), frame('r2')], on: 'a');

      expect(answers(plan([baseA, free])), {
        'A 1': 'written',
        'A 2': 'written',
      });
      expect(answers(plan([baseA, free], spec: attach)), {
        'A_r 1': 'written',
        'A_r 2': 'written',
      });
      expect(
        answers(
          plan(
            [baseA, free],
            overrides: hand(
              ExportCelsCutDelta().withLayerOverride(
                const LayerId('a-r'),
                false,
              ),
            ),
          ),
        ),
        {'A 1': 'written', 'A 2': 'written'},
      );
    });

    test('a SYNCED attach row has no sheet of its own — its drawings follow '
        'its base\'s', () {
      final built = plan([
        base('a', 'A', [frame('f1')]),
        rider(
          'a-color',
          'A색',
          [frame('c1')],
          on: 'a',
          free: false,
          links: {const FrameId('f1'): const FrameId('c1')},
        ),
      ]);
      expect(answers(built), {'A 1': 'written'});
    });

    test('a row of a kind that is off has no sheet at all', () {
      final layers = [
        base('a', 'A', [frame('f1')], mark: layout),
        image('bg', 'BG', frame('b1'), mark: art),
      ];
      expect(
        answers(
          plan(
            layers,
            spec: const CelsExportSpec(
              kinds: {ExportCelKind.cel},
              label: layout,
            ),
          ),
        ),
        {'A 1': 'written'},
      );
      expect(
        answers(plan(layers, spec: const CelsExportSpec(label: layout))),
        {'A 1': 'written', 'BG 1': 'written'},
      );
    });

    // export-four-tabs ② (유저 2026-10-09): the list is FILE rows, so the
    // plan answers for the drawings of a bundle's axis and no others. ↩️A row
    // that was off, and a free attach row its base's cels carry, had a
    // refused sheet a drawing.
    test('a stack that holds no picture has no sheet — nor does a free '
        'attach row its base\'s cels carry', () {
      final off = base('b', 'B', [frame('g1')], mark: layout);
      expect(plan([off]).sheets, isEmpty);

      final carried = plan([
        base('a', 'A', [frame('f1')]),
        rider('a-x', 'AX', [frame('x1')], on: 'a', free: true),
      ]);
      expect(answers(carried), {'A 1': 'written'});
    });

    test('a drawing a cut never places is refused bare: the drawing by '
        'itself, over no paper', () {
      final paperRow = base('p', 'Paper', [frame('p1')], mark: paper);
      final nowhere = base('c', 'C', [frame('h1')], shown: false);
      final bare = plan([paperRow, nowhere]).sheets.single;
      expect(bare.refused, ExportCelRefusal.notPlaced);
      expect(names(bare.look.members), ['C']);
      expect(bare.look.memberFrames.single?.id.value, 'h1');
    });

    test('a drawing turned off is remembered while its stack holds no '
        'picture: the base back in lights the ones that were left on', () {
      final rows = [base('b', 'B', [frame('g1'), frame('g2')], mark: layout)];
      final off = ExportCelsCutDelta().withCelSkipped((
        row: const LayerId('b'),
        cel: const FrameId('g1'),
      ), true);
      expect(plan(rows, overrides: hand(off)).sheets, isEmpty);
      final on = plan(
        rows,
        overrides: hand(off.withLayerOverride(const LayerId('b'), true)),
      );
      expect(answers(on), {'B 1': 'off', 'B 2': 'written'});
    });
  });

  group('🗣️a direction laid over a drawing (유저 2026-10-06: 「BG의 1번 '
      '그림에 디렉션레이어의 1번을 얹고싶다거나」)', () {
    const tu = InstructionEvent(
      instructionId: 'tu',
      length: 2,
      text: 'T.U',
      valueA: 'A',
      valueB: 'B',
    );
    Layer directionRow() => Layer(
      id: const LayerId('dir'),
      name: 'Direction',
      frames: const [],
      kind: LayerKind.instruction,
      instructions: {
        0: tu,
        2: const InstructionEvent(instructionId: 'pan', length: 2, text: 'PAN'),
      },
    );
    ExportCelRef drawingAt(Layer row, int index) =>
        (row: row.id, cel: drawingBlocks(row.timeline)[index].frameId);

    test('the drawings a cut offers: every direction row\'s, each by what '
        'its block says — and by its whole name', () {
      final row = directionRow();
      final offered = exportDirectionDrawingsOf(
        projectWith([base('a', 'A', [frame('f1')]), row])
            .tracks
            .single
            .cuts
            .single,
        projectWith(const []).cameraInstructions,
      );
      expect(
        [for (final one in offered) (one.name, one.fullName)],
        [('T.U', 'T.U_A-B'), ('PAN', 'PAN')],
      );
      expect(offered.first.ref, drawingAt(row, 0));
    });

    test('a drawing whose block says nothing is offered by its row\'s name '
        '— its BLOCK reads nothing, the button names what it lays (F-395)', () {
      final mute = Layer(
        id: const LayerId('mute'),
        name: 'Notes',
        kind: LayerKind.instruction,
        frames: [frame('n1', unnamed: true)],
        timeline: const {
          0: TimelineExposure.drawing(FrameId('n1'), length: 2),
        },
      );
      final offered = exportDirectionDrawingsOf(
        projectWith([mute]).tracks.single.cuts.single,
        projectWith(const []).cameraInstructions,
      );
      expect(
        [for (final one in offered) (one.name, one.fullName)],
        [('Notes', 'Notes')],
      );
      expect(
        plan([mute], spec: const CelsExportSpec(kinds: withDirection))
            .sheets
            .single
            .word,
        '',
      );
    });

    test('it is in that drawing\'s cel, over every member — one drawing, '
        'not its row — whether or not the direction kind is written', () {
      final row = directionRow();
      final layers = [base('a', 'A', [frame('f1'), frame('f2')]), row];
      final built = plan(
        layers,
        overrides: ExportProjectOverrides().withCelsDelta(
          const CutId('cut'),
          ExportCelsCutDelta()
              .withDirectionOver(
                (row: const LayerId('a'), cel: const FrameId('f1')),
                drawingAt(row, 1),
                true,
              )
              .withDirectionOver(
                (row: const LayerId('a'), cel: const FrameId('f1')),
                drawingAt(row, 0),
                true,
              ),
        ),
      );
      expect(files(built), ['A1.png', 'A2.png'], reason: 'the kind is off');
      final laid = built.cels.first;
      expect(
        [for (final over in laid.overlays) over.frame.id],
        [drawingAt(row, 0).cel, drawingAt(row, 1).cel],
        reason: 'in the order the row holds them, whatever order they were '
            'laid in',
      );
      expect({for (final over in laid.overlays) over.layer.id.value}, {'dir'});
      expect(built.cels.last.overlays, isEmpty);
      String keyOf(ExportCelGroupTask task) => celGroupPreviewKey(
        task,
        const CelsExportSpec(),
        backgroundKey: -1,
      );
      expect(
        keyOf(laid),
        isNot(keyOf(plan(layers).cels.first)),
        reason: 'the preview must not show the picture from before it was '
            'laid',
      );
    });

    test('a direction that is no longer in the cut is not laid, and nothing '
        'is laid over a direction row\'s own drawing', () {
      final row = directionRow();
      final layers = [base('a', 'A', [frame('f1')]), row];
      final delta = ExportCelsCutDelta()
          .withDirectionOver(
            (row: const LayerId('a'), cel: const FrameId('f1')),
            (row: const LayerId('dir'), cel: const FrameId('gone')),
            true,
          )
          .withDirectionOver(drawingAt(row, 0), drawingAt(row, 1), true);
      final built = plan(
        layers,
        spec: const CelsExportSpec(kinds: withDirection),
        overrides: ExportProjectOverrides().withCelsDelta(
          const CutId('cut'),
          delta,
        ),
      );
      expect(built.cels, hasLength(3));
      expect([for (final task in built.cels) task.overlays], [[], [], []]);
    });
  });

  test('the camera\'s work laid over a drawing (CAM, I-89-Q18) is in that '
      'drawing\'s cel alone — and the preview tells it from the cel before '
      'it was laid', () {
    final layers = [
      base('a', 'A', [frame('f1'), frame('f2')]),
    ];
    final built = plan(
      layers,
      overrides: ExportProjectOverrides().withCelsDelta(
        const CutId('cut'),
        ExportCelsCutDelta().withCameraOver((
          row: const LayerId('a'),
          cel: const FrameId('f1'),
        ), true),
      ),
    );
    expect([for (final task in built.cels) task.cameraLaid], [true, false]);
    String keyOf(ExportCelGroupTask task) => celGroupPreviewKey(
      task,
      const CelsExportSpec(),
      backgroundKey: -1,
    );
    expect(keyOf(built.cels.first), isNot(keyOf(plan(layers).cels.first)));
  });

  test('the cut\'s guides laid over a drawing (I-105) are in that drawing\'s '
      'cel alone — and the preview tells them from the cel before they were '
      'laid, and from the camera\'s work laid there', () {
    final layers = [
      base('a', 'A', [frame('f1'), frame('f2')]),
    ];
    const f1 = (row: LayerId('a'), cel: FrameId('f1'));
    List<ExportCelGroupTask> laid(ExportCelsCutDelta delta) => plan(
      layers,
      overrides: ExportProjectOverrides().withCelsDelta(
        const CutId('cut'),
        delta,
      ),
    ).cels;
    final guides = laid(ExportCelsCutDelta().withGuidesOver(f1, true));
    expect([for (final task in guides) task.guidesLaid], [true, false]);
    expect([for (final task in guides) task.cameraLaid], [false, false]);
    String keyOf(ExportCelGroupTask task) => celGroupPreviewKey(
      task,
      const CelsExportSpec(),
      backgroundKey: -1,
    );
    expect(keyOf(guides.first), isNot(keyOf(plan(layers).cels.first)));
    expect(
      keyOf(guides.first),
      isNot(keyOf(laid(ExportCelsCutDelta().withCameraOver(f1, true)).first)),
      reason: 'the guides and the camera\'s work are two pictures',
    );
  });

  test('the guides laid over a drawing are the perspective guides the '
      'canvas shows, in the cut\'s order — 「다만 대칭 가이드는 무시. '
      '퍼스가이드만 그림에 얹음」 (I-105-Q1)', () {
    DrawingGuide guide(String id, GuideShape shape, {bool visible = true}) =>
        DrawingGuide(id: GuideId(id), name: id, shape: shape, visible: visible);
    PerspectiveShape perspective() => PerspectiveShape(
      vanishingPoints: [VanishingPointAt(CanvasPoint(x: 6, y: 2))],
      eyeLevel: GuideAxis(origin: CanvasPoint(x: 0, y: 2), angleDegrees: 0),
    );
    final cut = Cut(
      id: const CutId('cut'),
      name: 'CUT1',
      duration: 4,
      canvasSize: const CanvasSize(width: 8, height: 8),
      layers: const [],
      guides: CutGuides(
        guides: [
          guide('p1', perspective()),
          guide(
            'sym',
            SymmetryShape(
              axis: GuideAxis(
                origin: CanvasPoint(x: 4, y: 4),
                angleDegrees: 90,
              ),
            ),
          ),
          guide('hidden', perspective(), visible: false),
          guide('p2', perspective()),
        ],
      ),
    );
    expect(
      [for (final guide in exportLaidGuidesOf(cut)) guide.id.value],
      ['p1', 'p2'],
    );
  });

  group('the cut\'s documents are written beside its cels (F-289, 유저 '
      '2026-10-05: 「타임시트 탭을 그냥 셀 탭의 내부로 편입. 컷봉투탭도 셀 '
      '내부로 편입 … 기존의 범위는 셀의 범위 규칙 따라가고」)', () {
    const documents = CelsExportSpec(
      kinds: {ExportCelKind.timesheet, ExportCelKind.envelope},
    );
    final one = [
      base('a', 'A', [frame('f1')]),
    ];

    /// The fixture's one cut, its timesheet [pages] pages long.
    ExportCelGroupPlan paged(
      int pages, {
      CelsExportSpec spec = documents,
      ExportProjectOverrides? overrides,
    }) => buildExportCelGroupPlan(
      project: projectWith(one),
      activeCutId: const CutId('cut'),
      drawn: everyFrameDrawn,
      spec: spec,
      overrides: overrides,
      sheetPagesOf: (cut) => pages,
    );

    List<String> documentFiles(ExportCelGroupPlan built) => [
      for (final sheet in built.documents) sheet.fileName,
    ];

    test('a kind that is off lists no document — and by default the '
        'timesheet is written and the envelope is not', () {
      expect(
        plan(one, spec: const CelsExportSpec(kinds: {ExportCelKind.cel}))
            .documents,
        isEmpty,
      );
      final byDefault = plan(one, spec: const CelsExportSpec());
      expect(documentFiles(byDefault), ['_TSCUT1.png']);
      expect(byDefault.writtenFileNames, ['A1.png', '_TSCUT1.png']);
      expect(byDefault.length, 2);
    });

    test('🗣️a timesheet is `TS` and its cut — and its page, from 1, once it '
        'has more than one (유저: 「TS+컷번호 이런식. 페이지가 2개이상 '
        '있다면 TS301_1 , TS301_2 이런식」) — or ONE digital sheet whatever '
        'its pages; an envelope keeps its name', () {
      expect(documentFiles(paged(1)), [
        '_TSCUT1.png',
        '_CUTCUT1_envelope.png',
      ]);
      expect(documentFiles(paged(3)), [
        '_TSCUT1_1.png',
        '_TSCUT1_2.png',
        '_TSCUT1_3.png',
        '_CUTCUT1_envelope.png',
      ]);
      final digital = paged(
        3,
        spec: documents.copyWith(sheetFormat: ExportTimesheetFormat.xdts),
      );
      // 🗣️I-162-Q6: its blocks' two files, whatever its pages.
      expect(documentFiles(digital), [
        '_TSCUT1_genga_ts.xdts',
        '_TSCUT1_douga_ts.xdts',
        '_CUTCUT1_envelope.png',
      ]);
    });

    test('what its block reads: a page its number — and a document that is '
        'one file, its cut; its whole name is its file\'s, less the prefix',
        () {
      expect(
        [for (final sheet in paged(2).documents) (sheet.word, sheet.fullName)],
        [
          ('1', 'TSCUT1_1'),
          ('2', 'TSCUT1_2'),
          ('CUT1', 'CUTCUT1_envelope'),
        ],
      );
      expect(paged(1).documents.first.word, 'CUT1');
      // The digital sheet's two files say their blocks' stages, as a row's
      // label does (I-162-Q6).
      final digital = paged(
        3,
        spec: documents.copyWith(sheetFormat: ExportTimesheetFormat.xdts),
      );
      expect(
        [
          for (final sheet in digital.documents)
            if (sheet.kind == ExportCelKind.timesheet)
              (sheet.word, sheet.fullName),
        ],
        [
          (layerStepAbbrev(LayerProcess.key), 'TSCUT1_genga_ts'),
          (layerStepAbbrev(LayerProcess.inbetween), 'TSCUT1_douga_ts'),
        ],
      );
      // No two blocks of the list answer to one id.
      final ids = [for (final sheet in paged(3).documents) sheet.idValue];
      expect(ids.toSet(), hasLength(ids.length));
    });

    test('🗣️F-618 ③: the digital sheet writes the halves picked, each its '
        'own block — the other is no file; neither picked writes no sheet',
        () {
      List<String> sheets(Set<XdtsSheetHalf> halves) => [
        for (final sheet in paged(
          3,
          spec: documents.copyWith(
            sheetFormat: ExportTimesheetFormat.xdts,
            xdtsHalves: halves,
          ),
        ).documents)
          if (sheet.kind == ExportCelKind.timesheet) sheet.fileName,
      ];
      expect(sheets({XdtsSheetHalf.douga}), ['_TSCUT1_douga_ts.xdts']);
      expect(sheets({XdtsSheetHalf.genga}), ['_TSCUT1_genga_ts.xdts']);
      expect(sheets({}), isEmpty);
      // A picture of the sheet is one whatever the halves say.
      expect(
        documentFiles(
          paged(2, spec: documents.copyWith(xdtsHalves: const {})),
        ),
        ['_TSCUT1_1.png', '_TSCUT1_2.png', '_CUTCUT1_envelope.png'],
      );
    });

    test('🗣️I-161-Q12: a TDTS is ONE file of the cut\'s sheet — both its '
        'blocks — whatever its pages and whatever halves the XDTS picks', () {
      for (final halves in [
        CelsExportSpec.allXdtsHalves,
        <XdtsSheetHalf>{},
      ]) {
        expect(
          documentFiles(
            paged(
              3,
              spec: documents.copyWith(
                sheetFormat: ExportTimesheetFormat.tdts,
                xdtsHalves: halves,
              ),
            ),
          ),
          ['_TSCUT1.tdts', '_CUTCUT1_envelope.png'],
        );
      }
    });

    /// The pages the window shows of each timesheet of [built], the cuts'
    /// sheets as long as [pages] says.
    List<String> pagesShown(
      ExportCelGroupPlan built,
      Map<String, int> pages,
    ) => [
      for (final sheet in built.documents)
        if (sheet.kind == ExportCelKind.timesheet)
          [
            for (final (:of, :page) in sheet.pagesShown(
              (cut) => pages[cut.name]!,
            ))
              '${of.name}-$page',
          ].join(' '),
    ];

    // 🗣️F-730 (유저 2026-12-20): 「미리보기창 밑에 남는줄에 페이지 넘길수있게
    // 한다던가? pdf랑 같은규칙이기도하니까」. ↩️The sheet's first page stood
    // for the file (F-618 ④).
    test('🎯a digital sheet file shows every page of the sheets it holds, '
        'whichever half it is — a picture\'s block its own page alone', () {
      const pages = {'CUT1': 3};
      expect(
        pagesShown(
          paged(
            3,
            spec: documents.copyWith(sheetFormat: ExportTimesheetFormat.xdts),
          ),
          pages,
        ),
        ['CUT1-0 CUT1-1 CUT1-2', 'CUT1-0 CUT1-1 CUT1-2'],
      );
      expect(
        pagesShown(
          paged(
            3,
            spec: documents.copyWith(sheetFormat: ExportTimesheetFormat.tdts),
          ),
          pages,
        ),
        ['CUT1-0 CUT1-1 CUT1-2'],
      );
      expect(pagesShown(paged(3), pages), ['CUT1-0', 'CUT1-1', 'CUT1-2']);
    });

    test('each document is written in its OWN format, behind its own prefix '
        'and the folders the naming rule makes for its cut — a document is '
        'no layer\'s', () {
      final jpg = paperDocumentFormat.copyWith(
        stillFormat: ExportStillFormat.jpg,
      );
      final built = plan(
        one,
        spec: CelsExportSpec(
          kinds: const {
            ExportCelKind.cel,
            ExportCelKind.timesheet,
            ExportCelKind.envelope,
          },
          sheetImage: jpg,
          naming: const ExportCelNaming(
            projectFolder: true,
            cutFolder: true,
            layerFolder: true,
          )
              .withPrefix(ExportCelKind.timesheet, 'x-')
              .withPrefix(ExportCelKind.envelope, ''),
        ),
      );
      expect(built.writtenFileNames, [
        'Project/CUT1/A/A1.png',
        'Project/CUT1/x-TSCUT1.jpg',
        'Project/CUT1/CUTCUT1_envelope.png',
      ]);
      final envelopeJpg = paged(
        1,
        spec: documents.copyWith(envelopeImage: jpg),
      );
      expect(documentFiles(envelopeJpg), [
        '_TSCUT1.png',
        '_CUTCUT1_envelope.jpg',
      ]);
    });

    // export-four-tabs ③ (유저 2026-10-09): a document's row switched off is
    // its files turned off — ↩️its row had an off of its own, which refused
    // every page and took their names.
    test('a document\'s files turned off — every page, as its row\'s switch '
        'turns them — stay planned under their names and are not written', () {
      const sheet1 = (document: ExportCelKind.timesheet, page: 0, half: null);
      const sheet2 = (document: ExportCelKind.timesheet, page: 1, half: null);
      const envelope = (document: ExportCelKind.envelope, page: 0, half: null);
      final hand = ExportProjectOverrides().withCelsDelta(
        const CutId('cut'),
        ExportCelsCutDelta()
            .withPageSkipped(sheet1, true)
            .withPageSkipped(sheet2, true)
            .withPageSkipped(envelope, true),
      );
      final built = paged(2, overrides: hand);
      expect(
        [
          for (final sheet in built.documents)
            (sheet.kind, sheet.refused, sheet.skipped, sheet.fileName),
        ],
        [
          (ExportCelKind.timesheet, null, true, '_TSCUT1_1.png'),
          (ExportCelKind.timesheet, null, true, '_TSCUT1_2.png'),
          (ExportCelKind.envelope, null, true, '_CUTCUT1_envelope.png'),
        ],
      );
      expect(built.writtenDocuments, isEmpty);
      expect(built.length, 0);

      // One page of two turned off: the other is written, under the name
      // it had.
      final onePage = paged(
        2,
        overrides: ExportProjectOverrides().withCelsDelta(
          const CutId('cut'),
          ExportCelsCutDelta().withPageSkipped(
            (document: ExportCelKind.timesheet, page: 0, half: null),
            true,
          ),
        ),
      );
      expect(
        [for (final sheet in onePage.writtenDocuments) sheet.fileName],
        ['_TSCUT1_2.png', '_CUTCUT1_envelope.png'],
      );
    });

    test('a document\'s file never takes a name a cel of the run has', () {
      final built = plan(
        [
          base('ts', '_TSCUT', [frame('f1')]),
        ],
        spec: const CelsExportSpec(
          kinds: {ExportCelKind.cel, ExportCelKind.timesheet},
        ),
      );
      expect(built.writtenFileNames, ['_TSCUT1.png', '_TSCUT1_2.png']);
    });

    test('겸용: under the project scope a group is ONE entry — a timesheet '
        'for EACH of its cuts, and one envelope, its owner\'s; 🎯and under '
        'the cut scope the same, listed in the cut stood on (F-415)', () {
      final project = Project(
        id: const ProjectId('project'),
        name: 'Project',
        tracks: [
          Track(
            id: const TrackId('track'),
            name: 'Track',
            cuts: [
              for (final id in ['c1', 'c2', 'c3'])
                Cut(
                  id: CutId(id),
                  name: id.toUpperCase(),
                  duration: 2,
                  canvasSize: const CanvasSize(width: 8, height: 8),
                  layers: [
                    base('$id-a', 'A', [frame('$id-f1', name: '1')]),
                    createCameraLayer(cutId: CutId(id)),
                  ],
                ),
            ],
          ),
        ],
        linkRegistry: LayerLinkRegistry(
          groups: [
            LayerLinkGroup(
              id: 'group-1',
              members: const [
                LayerLinkMember(
                  trackId: TrackId('track'),
                  cutId: CutId('c1'),
                  layerId: LayerId('c1-a'),
                ),
                LayerLinkMember(
                  trackId: TrackId('track'),
                  cutId: CutId('c2'),
                  layerId: LayerId('c2-a'),
                ),
              ],
            ),
          ],
        ),
        createdAt: DateTime.utc(2026),
      );
      ExportCelGroupPlan built(ExportScopeKind scope, String standingOn) =>
          buildExportCelGroupPlan(
            project: project,
            activeCutId: CutId(standingOn),
            drawn: everyFrameDrawn,
            spec: documents.copyWith(scope: scope),
          );

      final whole = built(ExportScopeKind.project, 'c2');
      expect(
        [
          for (final sheet in whole.documents)
            (sheet.listedIn.id.value, sheet.of.id.value, sheet.fileName),
        ],
        // The project scope folders every cut (I-153): a group's documents
        // stand in ONE folder — the entry's — whichever of its cuts each is
        // of.
        [
          ('c1', 'c1', 'C1-C2/_TSC1.png'),
          ('c1', 'c2', 'C1-C2/_TSC2.png'),
          ('c1', 'c1', 'C1-C2/_CUTC1_envelope.png'),
          ('c3', 'c3', 'C3/_TSC3.png'),
          ('c3', 'c3', 'C3/_CUTC3_envelope.png'),
        ],
      );
      // Each answers to the delta of the cut it is OF.
      expect(
        {for (final sheet in whole.documents) sheet.deltaCut.value},
        {'c1', 'c2', 'c3'},
      );

      final fromSibling = built(ExportScopeKind.cut, 'c2');
      expect(
        [
          for (final sheet in fromSibling.documents)
            (sheet.listedIn.id.value, sheet.of.id.value, sheet.fileName),
        ],
        [
          ('c2', 'c1', '_TSC1.png'),
          ('c2', 'c2', '_TSC2.png'),
          ('c2', 'c1', '_CUTC1_envelope.png'),
        ],
      );
      expect(
        [
          for (final sheet in built(ExportScopeKind.cut, 'c3').documents)
            sheet.fileName,
        ],
        ['_TSC3.png', '_CUTC3_envelope.png'],
        reason: 'a cut alone is its own group',
      );

      // The plan READS the delta of the cut a document is of: C2's sheet
      // turned off is C2's alone, though the group is C1's entry.
      final c2Off = buildExportCelGroupPlan(
        project: project,
        activeCutId: const CutId('c2'),
        drawn: everyFrameDrawn,
        spec: documents.copyWith(scope: ExportScopeKind.project),
        overrides: ExportProjectOverrides().withCelsDelta(
          const CutId('c2'),
          ExportCelsCutDelta().withPageSkipped((
            document: ExportCelKind.timesheet,
            page: 0,
            half: null,
          ), true),
        ),
      );
      expect(c2Off.writtenFileNames, [
        'C1-C2/_TSC1.png',
        'C1-C2/_CUTC1_envelope.png',
        'C3/_TSC3.png',
        'C3/_CUTC3_envelope.png',
      ]);

      // 🗣️a-timesheet-exports-as-tdts-Q1 (유저 2026-12-18): 「겸용컷도
      // 있으니까 참고될거임」 — a TDTS holds a sheet each of the group's
      // cuts: ONE file, of its owner as the envelope is, called by the
      // group's name, as the samples' `12-57.tdts`; under the cut scope too.
      List<(String, String, String)> tdtsOf(ExportCelGroupPlan plan) => [
        for (final sheet in plan.documents)
          if (sheet.kind == ExportCelKind.timesheet)
            (sheet.listedIn.id.value, sheet.of.id.value, sheet.fileName),
      ];
      final tdts = documents.copyWith(
        sheetFormat: ExportTimesheetFormat.tdts,
      );
      expect(
        tdtsOf(
          buildExportCelGroupPlan(
            project: project,
            activeCutId: const CutId('c2'),
            drawn: everyFrameDrawn,
            spec: tdts.copyWith(scope: ExportScopeKind.project),
          ),
        ),
        [('c1', 'c1', 'C1-C2/_TSC1-C2.tdts'), ('c3', 'c3', 'C3/_TSC3.tdts')],
      );
      expect(
        tdtsOf(
          buildExportCelGroupPlan(
            project: project,
            activeCutId: const CutId('c2'),
            drawn: everyFrameDrawn,
            spec: tdts.copyWith(scope: ExportScopeKind.cut),
          ),
        ),
        [('c2', 'c1', '_TSC1-C2.tdts')],
      );
    });
  });
}
