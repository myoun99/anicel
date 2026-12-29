import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/attached_mode.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/export_overrides.dart';
import 'package:anicel/src/models/export_spec.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_folder.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/layer_mark.dart';
import 'package:anicel/src/models/layer_process.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/services/editing/default_cut_helpers.dart';
import 'package:anicel/src/ui/export/export_cel_group_plan.dart';
import 'package:anicel/src/ui/export/export_cels_board.dart';
import 'package:anicel/src/ui/export/export_cels_selection.dart';

import '../../helpers/every_frame_drawn.dart';
import '../../helpers/export_cels_alone.dart';
import 'package:anicel/src/ui/export/export_cels_standing.dart';
import 'package:anicel/src/ui/widgets/boolean_dot.dart';

/// The Cels list (F-289): which rows it shows, and where it stands.
///
/// 🗣️유저 2026-10-06: 「서있는걸 일단 레이어별로 서있도록 하고싶어 …
/// 미리보기창엔 서있는 레이어를 보여주는거지 … 서있는 행의 그림들만
/// 보여주도록」 · 「미리보기 창의 프레임 인덱스 기억하기로하자」.
void main() {
  const cutId = CutId('cut');
  const key = LayerMark(process: LayerProcess.key);
  const layout = LayerMark(process: LayerProcess.layout);

  Frame frame(String id, String name) =>
      Frame(id: FrameId(id), duration: 1, name: name);

  Layer row(
    String id,
    String name,
    List<String> cels, {
    LayerMark mark = key,
    String? folder,
    String? attachedTo,
    AttachedMode mode = AttachedMode.free,
  }) => Layer(
    id: LayerId(id),
    name: name,
    frames: [for (final cel in cels) frame('$id-$cel', cel)],
    mark: mark,
    folderId: folder == null ? null : LayerId(folder),
    attachedToLayerId: attachedTo == null ? null : LayerId(attachedTo),
    attachedMode: mode,
  );

  /// Top of the timeline first: folder F holding C (one cel) and B (three),
  /// then A (four) with a FREE attach row A_r of its own two — and a LO
  /// row L of [lo] the 원화 label leaves off.
  Cut film({List<String> lo = const ['1', '2']}) => Cut(
    id: cutId,
    name: '301',
    duration: 8,
    canvasSize: const CanvasSize(width: 8, height: 8),
    layers: [
      row('l', 'L', lo, mark: layout),
      row('a', 'A', ['1', '2', '3', '4']),
      row('ar', 'A_r', ['1', '2'], attachedTo: 'a'),
      row('b', 'B', ['1', '2', '3'], folder: 'f'),
      row('c', 'C', ['1'], folder: 'f'),
      createFolderLayer(id: const LayerId('f'), name: 'F'),
      createCameraLayer(cutId: cutId),
    ],
  );

  ({List<ExportCelsBoardRow> rows, ExportCelGroupPlan plan}) board(
    Cut cut, {
    CelsExportSpec spec = celsAlone,
    ExportCelsCutDelta? delta,
    CelDrawn drawn = everyFrameDrawn,
  }) {
    final overrides = delta == null
        ? ExportProjectOverrides()
        : ExportProjectOverrides().withCelsDelta(cutId, delta);
    final plan = buildExportCelGroupPlan(
      project: Project(
        id: const ProjectId('project'),
        name: 'Project',
        exportOverrides: overrides,
        tracks: [
          Track(id: const TrackId('track'), name: 'Track', cuts: [cut]),
        ],
        createdAt: DateTime.utc(2026),
      ),
      activeCutId: cutId,
      drawn: drawn,
      spec: spec,
      overrides: overrides,
    );
    return (plan: plan, rows: ExportCelsListing(cut, spec).rows(plan));
  }

  /// The attach column of [row]: what the filters of [spec] admit.
  List<String> stack(
    Cut cut,
    ExportCelsBoardRow row, {
    CelsExportSpec spec = celsAlone,
  }) => [
    for (final layer in ExportCelsListing(
      cut,
      spec,
    ).stackOf(row, resolveExportCelsSelection(cut: cut, spec: spec)))
      layer.id.value,
  ];

  List<String> ids(List<ExportCelsBoardRow> rows) => [
    for (final row in rows) row.idValue,
  ];

  ExportCelsBoardRow of(List<ExportCelsBoardRow> rows, String id) =>
      rows.singleWhere((row) => row.idValue == id);

  List<String> names(Iterable<ExportListSheet> sheets) => [
    for (final sheet in sheets) sheet.word,
  ];

  ExportCelRef ref(String row, String cel) =>
      (row: LayerId(row), cel: FrameId('$row-$cel'));

  // export-four-tabs (유저 2026-10-09): 「결국 나가는건 파일 하나니까
  // 파일기준 행이니까 접기 펼치기 없이 한 행만 보이면되」 · 「블록 없어도 그냥
  // 행 보이게」 · 「필터전부」.
  group('the rows', () {
    test('are the cut\'s STACKS as the timeline draws them, each with the '
        'files its bundle writes — no folder row, no attach row', () {
      final rows = board(film()).rows;
      expect(ids(rows), ['c', 'b', 'a', 'l']);
      expect(names(of(rows, 'a').sheets), ['1', '2', '3', '4']);
    });

    // 🗣️F-751 (유저 2026-12-25): 「행이 off인상태로 셀출력탭 켜면, 블록들이
    // 비어있어서 그 행 한번 on해야 등장하는데, 등장해있게」.
    test('🚨a stack the files hold no picture of is a row all the same — off, '
        'its blocks the ones it has switched on, and none of them a file', () {
      final (:rows, :plan) = board(film());
      final lo = of(rows, 'l');
      expect(lo.state, BooleanMix.off, reason: 'LO, under the 원화 label');
      expect(names(lo.sheets), ['1', '2']);
      expect([for (final sheet in lo.sheets) sheet.written], [false, false]);
      expect(plan.cels, hasLength(8), reason: 'A 4 · B 3 · C 1');
      expect(plan.sheets.where((sheet) => sheet.row.id.value == 'l'), isEmpty);

      final put = exportRowSwitched(
        ExportProjectOverrides().withCelsDelta(
          cutId,
          exportRowPutIn(
            ExportCelsCutDelta(),
            lo,
            rules: resolveExportCelsSelection(cut: film(), spec: celsAlone),
            off: false,
          ),
        ),
        lo.sheets,
        on: true,
      );
      expect(put.deltaFor(cutId)?.layerOverrides, {const LayerId('l'): true});
      expect(put.deltaFor(cutId)?.offRows, isEmpty);
      final on = of(board(film(), delta: put.deltaFor(cutId)).rows, 'l');
      expect(on.state, BooleanMix.on);
      expect(names(on.sheets), names(lo.sheets), reason: 'the same blocks');
      expect(
        [for (final sheet in on.sheets) sheet.fileName],
        [for (final sheet in lo.sheets) sheet.fileName],
      );
    });

    test('🚨a file is named as if a row left out had none: its name is no '
        'one\'s till the row is on', () {
      Cut two({required LayerMark under}) => Cut(
        id: cutId,
        name: '301',
        duration: 8,
        canvasSize: const CanvasSize(width: 8, height: 8),
        layers: [
          row('l', 'A', ['1'], mark: under),
          row('a', 'A', ['1']),
          createCameraLayer(cutId: cutId),
        ],
      );
      expect(
        board(two(under: key)).plan.writtenFileNames,
        ['A1.png', 'A1_2.png'],
        reason: '⛔premise: two of one name are told apart',
      );
      final (:rows, :plan) = board(two(under: layout));
      expect(plan.writtenFileNames, ['A1.png']);
      expect(of(rows, 'l').sheets.single.fileName, 'A1.png');
      // Another cut shown and this one again: read once more.
      expect(plan.leftOutOf(cutId).single.fileName, 'A1.png');
      expect(plan.leftOutOf(const CutId('other')), isEmpty);
    });

    // 🗣️I-153-Q5 (유저 2026-12-18): 「흐린 줄에 경고」 — of a cel that holds
    // a picture and wears no name.
    test('🚨a row tells how many of its drawings are no file for want of a '
        'name — whether its switch is on or off, and not of one with no '
        'picture, one no block places, or one that is the layer itself', () {
      Frame nameless(String id) => Frame(id: FrameId(id), duration: 1);
      Layer mixed(String id, {LayerMark mark = key, LayerKind? kind}) => Layer(
        id: LayerId(id),
        name: id,
        kind: kind ?? LayerKind.animation,
        mark: mark,
        frames: [
          frame('$id-1', '1'),
          nameless('$id-x'),
          nameless('$id-y'),
          nameless('$id-empty'),
          nameless('$id-loose'),
        ],
        timeline: {
          for (final (at, cel) in ['1', 'x', 'y', 'empty'].indexed)
            at: TimelineExposure.drawing(FrameId('$id-$cel'), length: 1),
        },
      );
      final cut = Cut(
        id: cutId,
        name: '301',
        duration: 8,
        canvasSize: const CanvasSize(width: 8, height: 8),
        layers: [
          mixed('off', mark: layout),
          mixed('on'),
          row('named', 'named', ['1']),
          Layer(
            id: const LayerId('new'),
            name: 'new',
            mark: key,
            frames: [nameless('new-x')],
          ),
          mixed('conte', kind: LayerKind.storyboard),
          Layer(
            id: const LayerId('book'),
            name: 'BOOK',
            kind: LayerKind.image,
            mark: key,
            frames: [nameless('book-x')],
          ),
          createCameraLayer(cutId: cutId),
        ],
      );
      final (:rows, :plan) = board(
        cut,
        drawn: (_, row, cel) => cel != FrameId('${row.value}-empty'),
      );
      expect(plan.unnamedOf(cutId), {
        const LayerId('off'): 2,
        const LayerId('on'): 2,
        const LayerId('new'): 1,
      });
      expect(plan.unnamedOf(const CutId('other')), isEmpty);
      expect(
        {
          for (final row in rows.whereType<ExportCelsLayerRow>())
            row.idValue: row.unnamed,
        },
        containsPair('new', 1),
      );
      int said(String id) => (of(rows, id) as ExportCelsLayerRow).unnamed;
      expect([said('off'), said('on'), said('named'), said('book')], [
        2,
        2,
        0,
        0,
      ]);
      expect(of(rows, 'new').sheets, isEmpty, reason: '⛔premise: no file');
      expect(of(rows, 'off').state, BooleanMix.off, reason: '⛔premise');
    });

    test('🚨a cut whose only drawing wants a name is a cut of the list — '
        'there is where it says so — and one with no drawing at all is not', () {
      Cut one(String id, List<Frame> frames) => Cut(
        id: CutId(id),
        name: id,
        duration: 8,
        canvasSize: const CanvasSize(width: 8, height: 8),
        layers: [
          Layer(id: LayerId('$id-a'), name: 'A', mark: key, frames: frames),
          createCameraLayer(cutId: CutId(id)),
        ],
      );
      final plan = buildExportCelGroupPlan(
        project: Project(
          id: const ProjectId('project'),
          name: 'Project',
          tracks: [
            Track(
              id: const TrackId('track'),
              name: 'Track',
              cuts: [
                one('nameless', [Frame(id: const FrameId('x'), duration: 1)]),
                one('blank', []),
                one('named', [frame('y', '1')]),
              ],
            ),
          ],
          createdAt: DateTime.utc(2026),
        ),
        activeCutId: const CutId('blank'),
        drawn: everyFrameDrawn,
        spec: celsAlone.copyWith(scope: ExportScopeKind.project),
      );
      expect(plan.listedCuts, {const CutId('nameless'), const CutId('named')});
    });

    test('🚨a block turned on in a row left out comes on alone, the row with '
        'it — as in any row that is off', () {
      final cut = film();
      final lo = of(board(cut).rows, 'l');
      final alone = exportFileSwitched(
        ExportProjectOverrides().withCelsDelta(
          cutId,
          exportRowPutIn(
            ExportCelsCutDelta(),
            lo,
            rules: resolveExportCelsSelection(cut: cut, spec: celsAlone),
            off: true,
          ),
        ),
        lo.sheets,
        lo.sheets.last,
        off: false,
      );
      final delta = alone.deltaFor(cutId)!;
      expect(delta.offRows, isEmpty);
      expect(delta.skippedCels, {ref('l', '1')});
      final now = of(board(cut, delta: delta).rows, 'l');
      expect([for (final sheet in now.sheets) sheet.written], [false, true]);
    });

    test('a row put in is the rules\' own where they have its base — taken '
        'out by hand, it is given back to them — and one the files hold is '
        'put in nowhere', () {
      final cut = film();
      final rules = resolveExportCelsSelection(cut: cut, spec: celsAlone);
      final out = ExportCelsCutDelta().withLayerOverride(
        const LayerId('b'),
        false,
      );
      final rows = board(cut, delta: out).rows;
      expect(of(rows, 'b').leftOut, isTrue, reason: '⛔premise');
      ExportCelsCutDelta put(ExportCelsBoardRow row) =>
          exportRowPutIn(out, row, rules: rules, off: false);
      expect(put(of(rows, 'b')).layerOverrides, isEmpty);
      expect(put(of(rows, 'a')), out);

      // One that holds a rider's drawings alone, none of them a file: there
      // is nothing to switch on but its base.
      final ExportCelSheet(cut: listed, :row, :frame, :look) =
          of(rows, 'a').sheets.first as ExportCelSheet;
      final refused = ExportCelsLayerRow(
        layer: (of(rows, 'b') as ExportCelsLayerRow).layer,
        state: BooleanMix.off,
        sheets: [
          ExportCelSheet(
            cut: listed,
            row: row,
            frame: frame,
            celName: '1',
            word: '1',
            refused: ExportCelRefusal.noPicture,
            look: look,
          ),
        ],
      );
      expect(put(refused).layerOverrides, isEmpty);
    });

    // 🗣️F-614 (유저 2026-11-19): 「색라벨 lo했을때 라벨없음행이 마지막
    // 출력리스트에서만 사라지면됨」 — the hand's switches and the attach
    // column as they were (Q1 · Q2 「지금대로」).
    test('🚨a row with no label and no file is not a row of a label\'s list '
        '— one of another label is, one with a file is, and 「라벨 없음」 '
        'lists it', () {
      const none = LayerMark.none;
      final cut = Cut(
        id: cutId,
        name: '301',
        duration: 8,
        canvasSize: const CanvasSize(width: 8, height: 8),
        layers: [
          row('e', 'E', const [], mark: none),
          row('l', 'L', ['1', '2'], mark: layout),
          row('a', 'A', ['1', '2']),
          row('n', 'N', ['1', '2'], mark: none),
          row('m', 'M', ['1'], mark: none),
          row('mr', 'M_r', ['1'], mark: layout, attachedTo: 'm'),
          createCameraLayer(cutId: cutId),
        ],
      );
      const lo = CelsExportSpec(kinds: {ExportCelKind.cel}, label: layout);
      final underLo = board(cut, spec: lo).rows;
      expect(ids(underLo), unorderedEquals(['l', 'a', 'm']));
      expect(
        of(underLo, 'a').state,
        BooleanMix.off,
        reason: 'another label: off',
      );
      expect(names(of(underLo, 'm').sheets), ['1'], reason: 'M_r is LO');

      final handed = board(
        cut,
        spec: lo,
        delta: ExportCelsCutDelta().withLayerOverride(
          const LayerId('n'),
          true,
        ),
      ).rows;
      expect(ids(handed), unorderedEquals(['l', 'a', 'm', 'n']));
      expect(names(of(handed, 'n').sheets), ['1', '2']);

      const unlabelled = CelsExportSpec(
        kinds: {ExportCelKind.cel},
        label: none,
      );
      final underNone = board(cut, spec: unlabelled).rows;
      expect(of(underNone, 'e').sheets, isEmpty, reason: 'E holds none');
    });

    // 🗣️H88 (유저 2026-11-26): 「기준레이어 이름 따라가도록」 — Q1 「기준
    // 이름 + 셀 이름」.
    test('a free attach row that is its stack\'s only picture lends the row '
        'its drawings — the row stays its base\'s, and its name', () {
      final rows = board(
        film(),
        delta: ExportCelsCutDelta().withLayerOverride(
          const LayerId('a'),
          false,
        ),
      ).rows;
      final a = of(rows, 'a');
      expect(a.name, 'A');
      expect(names(a.sheets), ['1', '2']);
      expect(
        {
          for (final sheet in a.sheets.whereType<ExportCelSheet>())
            sheet.row.name,
        },
        {'A_r'},
        reason: 'the drawings are the rider\'s',
      );
      expect(ids(rows), ['c', 'b', 'a', 'l'], reason: 'one row a stack');
    });

    test('🚨a row\'s switch says its files: on, mixed while some are off — '
        'and a row whose one file is off IS a row switched off', () {
      final some = board(
        film(),
        delta: ExportCelsCutDelta().withCelSkipped(ref('a', '2'), true),
      ).rows;
      expect(of(some, 'a').state, BooleanMix.mixed);
      expect(of(some, 'b').state, BooleanMix.on);

      final one = board(
        film(),
        delta: ExportCelsCutDelta().withCelSkipped(ref('c', '1'), true),
      ).rows;
      expect(of(one, 'c').state, BooleanMix.off);
    });

    // F-745 (유저 2026-12-22): 「행 on/off해도 블록 개별로 한건 남아있도록」.
    test('🚨a row switched off writes none of its files, whatever its blocks '
        'say — a stack\'s by its base, whichever row its drawings are', () {
      const a = LayerId('a');
      final own = board(
        film(),
        delta: ExportCelsCutDelta()
            .withCelSkipped(ref('a', '2'), true)
            .withRowOff(a, true),
      ).rows;
      expect(of(own, 'a').state, BooleanMix.off);
      expect(of(own, 'b').state, BooleanMix.on);

      final rider = ExportCelsCutDelta().withLayerOverride(a, false);
      final overrides = exportRowSwitched(
        ExportProjectOverrides().withCelsDelta(cutId, rider),
        of(board(film(), delta: rider).rows, 'a').sheets,
        on: false,
      );
      expect(overrides.deltaFor(cutId)?.offRows, {a});
      final off = board(film(), delta: overrides.deltaFor(cutId)).rows;
      expect(names(of(off, 'a').sheets), ['1', '2'], reason: '⛔premise: A_r\'s');
      expect(of(off, 'a').state, BooleanMix.off);
    });

    test('🚨a document\'s row is switched in the delta of each cut it is of, '
        'and a page turned on in it comes on alone', () {
      final cut = film();
      final other = Cut(
        id: const CutId('other'),
        name: '302',
        duration: 8,
        canvasSize: cut.canvasSize,
        layers: cut.layers,
      );
      ExportDocumentSheet page(Cut of, int page) => ExportDocumentSheet(
        kind: ExportCelKind.timesheet,
        listedIn: cut,
        of: of,
        named: of.name,
        page: page,
        pageCount: 2,
        fileName: 'TS${of.name}_${page + 1}.png',
      );
      final files = [page(cut, 0), page(cut, 1), page(other, 0)];
      List<bool> off(ExportProjectOverrides overrides) => [
        for (final file in files)
          switch (overrides.deltaFor(file.deltaCut)) {
            final delta? => file.isRowOffIn(delta) || file.isOffIn(delta),
            null => false,
          },
      ];

      // A page the hand turned off is off again when the row comes back.
      final byHand = exportFileSwitched(
        ExportProjectOverrides(),
        files,
        files[1],
        off: true,
      );
      expect(off(byHand), [false, true, false]);
      final rowOff = exportRowSwitched(byHand, files, on: false);
      expect(off(rowOff), [true, true, true]);
      for (final of in [cut, other]) {
        expect(rowOff.deltaFor(of.id)?.offDocuments, {ExportCelKind.timesheet});
      }
      expect(exportRowSwitched(rowOff, files, on: true), byHand);

      final alone = exportFileSwitched(rowOff, files, files[2], off: false);
      expect(off(alone), [true, true, false]);

      // One cut's sheet is off as a row — the group was made since — and the
      // other's stands: a page turned on moves nothing of the other's.
      final half = ExportProjectOverrides().withCelsDelta(
        cutId,
        ExportCelsCutDelta().withDocumentOff(ExportCelKind.timesheet, true),
      );
      expect(
        off(exportFileSwitched(half, files, files[0], off: false)),
        [false, true, false],
      );
    });

    test('a drawing that can be no file keeps its answer through its row\'s '
        'switch and through a block\'s beside it', () {
      final rows = board(film()).rows;
      final [one, ...rest] = of(rows, 'b').sheets.cast<ExportCelSheet>();
      final refused = ExportCelSheet(
        cut: one.cut,
        row: one.row,
        frame: one.frame,
        celName: one.celName,
        word: one.word,
        refused: ExportCelRefusal.noPicture,
        look: one.look,
      );
      final files = [refused, ...rest];
      final handed = ExportProjectOverrides().withCelsDelta(
        cutId,
        ExportCelsCutDelta()
            .withCelSkipped(ref('b', '1'), true)
            .withCelSkipped(ref('b', '2'), true)
            .withCelSkipped(ref('b', '3'), true),
      );
      expect(
        exportRowSwitched(handed, files, on: true).deltaFor(cutId)?.skippedCels,
        {ref('b', '1')},
      );
      final off = exportRowSwitched(ExportProjectOverrides(), files, on: false);
      expect(
        exportFileSwitched(
          off,
          files,
          files[1],
          off: false,
        ).deltaFor(cutId)?.skippedCels,
        {ref('b', '3')},
      );
    });

    test('a row of a kind that is off is not a row of the list', () {
      final rows = board(film(), spec: const CelsExportSpec(kinds: {})).rows;
      expect(rows, isEmpty);
    });
  });

  group('the attach column of a row', () {
    test('🚨is its base and the attach rows riding it, as the timeline '
        'stacks them — a document holds none', () {
      final cut = film();
      final rows = board(cut).rows;
      expect(stack(cut, of(rows, 'a')), ['ar', 'a']);
      expect(stack(cut, of(rows, 'b')), ['b']);
    });

    test('🚨an attach row a filter leaves out is not offered; the base always '
        'is', () {
      final cut = film();
      final rows = board(cut).rows;
      const noAttach = CelsExportSpec(
        kinds: {ExportCelKind.cel},
        label: key,
        attach: false,
      );
      expect(stack(cut, of(rows, 'a'), spec: noAttach), ['a']);

      // The base answers no filter here: 「LO」 leaves A out, and it is
      // still the stack's line.
      const lo = CelsExportSpec(kinds: {ExportCelKind.cel}, label: layout);
      expect(stack(cut, of(board(cut, spec: lo).rows, 'a'), spec: lo), ['a']);
    });
  });

  group('what the preview turns through on a row', () {
    test('the drawings that are written; one turned off is not among them', () {
      final rows = board(
        film(),
        delta: ExportCelsCutDelta().withCelSkipped(ref('a', '2'), true),
      ).rows;
      expect(names(exportCelsPages(of(rows, 'a'))), ['1', '3', '4']);
    });

    test('on a row that is OFF — every file of it off — all its files: it is '
        'still stood on to be looked at', () {
      final rows = board(
        film(),
        delta: ExportCelsCutDelta()
            .withCelSkipped(ref('b', '1'), true)
            .withCelSkipped(ref('b', '2'), true)
            .withCelSkipped(ref('b', '3'), true),
      ).rows;
      final off = of(rows, 'b');
      expect(off.state, BooleanMix.off);
      expect(names(exportCelsPages(off)), ['1', '2', '3']);
    });
  });

  group('standing', () {
    test('with nothing chosen it is the first row that holds a drawing', () {
      final rows = board(film()).rows;
      const standing = ExportCelsStanding();
      expect(standing.rowIn(rows)?.idValue, 'c');
      expect(standing.sheetIn(rows), isNull, reason: 'nothing is shown yet');
      final settled = standing.settledOn(rows);
      expect(
        (settled.row, settled.shown, settled.place),
        ('c', 'c-1', 0),
      );
    });

    test('standing on a row shows its drawing at the place remembered, and '
        'its first where it has none there', () {
      final rows = board(film()).rows;
      final onA = const ExportCelsStanding().standingOn('a',
        rows,
      );
      expect((onA.row, onA.shown), ('a', 'a-1'));

      final third = onA.stepped(2, rows);
      expect((third.shown, third.place), ('a-3', 2));

      // B has a third drawing: the same place.
      final onB = third.standingOn('b', rows);
      expect((onB.row, onB.shown, onB.place), ('b', 'b-3', 2));
      // C has one: its first — and the place is kept for the next row.
      final onC = onB.standingOn('c', rows);
      expect((onC.shown, onC.place), ('c-1', 2));
      final backOnA = onC.standingOn('a', rows);
      expect(backOnA.shown, 'a-3');
    });

    test('with nothing chosen it is the first row that HOLDS a drawing — not '
        'a row above it with none — and the first row where none does', () {
      const lo = CelsExportSpec(kinds: {ExportCelKind.cel}, label: layout);
      final rows = board(film(), spec: lo).rows;
      expect(ids(rows).first, 'c', reason: '⛔전제: C is first');
      expect(of(rows, 'c').leftOut, isTrue, reason: '⛔전제: none under LO');
      expect(const ExportCelsStanding().rowIn(rows)?.idValue, 'l');

      const nothing = CelsExportSpec(
        kinds: {ExportCelKind.cel},
        base: false,
        attach: false,
      );
      final bare = board(film(), spec: nothing).rows;
      expect(bare.every((row) => row.leftOut), isTrue, reason: '⛔전제');
      expect(const ExportCelsStanding().rowIn(bare)?.idValue, 'c');
    });

    // 유저 2026-10-08: 「그림 자체가 존재안하는 레이어는 서있는것도
    // 불가능한데, 서있을수는 있게하고」.
    test('a row with no file is stood on — nothing is shown, and the place '
        'is kept for the next row', () {
      final rows = board(film(lo: const [])).rows;
      final third = const ExportCelsStanding()
          .standingOn('a', rows)
          .stepped(2, rows);
      final onLo = third.standingOn('l', rows);
      expect((onLo.row, onLo.shown, onLo.place), ('l', null, 2));
      expect(onLo.rowIn(rows)?.idValue, 'l');
      expect(onLo.standingOn('a', rows).shown, 'a-3');
    });

    test('a row the list does not show is not stood on', () {
      final rows = board(film()).rows;
      final onA = const ExportCelsStanding().standingOn('a', rows);
      expect(onA.standingOn('f', rows), onA, reason: 'a folder is no row');
    });

    // 🗣️I-153-Q2 (유저 2026-11-04): 「셀 탭에 키 + 손가락 플립」 — the row
    // keys, and a flip across the rows, stand on the rail's next row.
    test('a row step stands on the row above or below at the place '
        'remembered, and stops at the list\'s ends', () {
      final rows = board(film(lo: const [])).rows;
      expect(ids(rows), ['c', 'b', 'a', 'l'], reason: '⛔전제');
      final third = const ExportCelsStanding()
          .standingOn('a', rows)
          .stepped(2, rows);

      final up = third.rowStepped(-1, rows);
      expect((up.row, up.shown, up.place), ('b', 'b-3', 2));
      final down = third.rowStepped(1, rows);
      expect((down.row, down.shown, down.place), ('l', null, 2));
      expect(down.rowStepped(-1, rows).shown, 'a-3');
      expect(third.rowStepped(-9, rows).row, 'c');

      expect(down.rowStepped(1, rows), down);
      final top = third.rowStepped(-2, rows);
      expect(top.rowStepped(-1, rows), top);
    });

    test('the flip reads a row a row and a drawing a run: a step onto '
        'another picture is another landing, one onto none is none', () {
      final rows = board(film(lo: const [])).rows;
      final onA = const ExportCelsStanding().standingOn('a', rows);
      String? landing(ExportCelsStanding standing) =>
          exportCelsFlipSnapshot(rows, standing).contentKey;

      final snapshot = exportCelsFlipSnapshot(rows, onA);
      expect(
        (snapshot.rowIndex, snapshot.frameIndex, snapshot.frameCount),
        (2, 0, 4),
      );
      expect(landing(onA), '2:0');
      expect(landing(onA.stepped(1, rows)), '2:1');
      expect(landing(onA.rowStepped(-1, rows)), '1:0');
      expect(landing(onA.rowStepped(1, rows)), isNull, reason: 'L shows none');
    });

    test('the steps stop at the row\'s ends', () {
      final rows = board(film()).rows;
      final onA = const ExportCelsStanding().standingOn('a',
        rows,
      );
      expect(onA.stepped(-1, rows).shown, 'a-1');
      expect(onA.stepped(9, rows).shown, 'a-4');
      expect(onA.stepped(9, rows).place, 3);
    });

    test('🗣️F-688-Q1: the drawing shown is turned off and stays shown, '
        'among what is written; ◀ ▶ from it go to the nearest written '
        'either side', () {
      final before = board(film()).rows;
      final onSecond = const ExportCelsStanding()
          .standingOn('a', before)
          .stepped(1, before);
      expect(onSecond.shown, 'a-2');

      final after = board(
        film(),
        delta: ExportCelsCutDelta().withCelSkipped(ref('a', '2'), true),
      ).rows;
      expect(onSecond.settledOn(after), same(onSecond));
      expect(
        names(exportCelsPagesShowing(of(after, 'a'), 'a-2')),
        ['1', '2', '3', '4'],
      );
      expect(names(exportCelsPagesShowing(of(after, 'a'), 'a-1')), [
        '1',
        '3',
        '4',
      ], reason: 'a written one shown: what is written, and no more');
      expect(onSecond.stepped(1, after).shown, 'a-3');
      expect(onSecond.stepped(-1, after).shown, 'a-1');
      expect(
        onSecond.stepped(1, after).stepped(-1, after).shown,
        'a-1',
        reason: 'stepped from, it is out of what ◀ ▶ step',
      );
    });

    test('the drawing shown is gone: the nearest one written takes its '
        'place — the next before the previous — and that place is '
        'remembered', () {
      final before = board(film()).rows;
      final onSecond = const ExportCelsStanding()
          .standingOn('a', before)
          .stepped(1, before);
      Cut withA(List<String> cels) {
        final cut = film();
        return Cut(
          id: cutId,
          name: cut.name,
          duration: cut.duration,
          canvasSize: cut.canvasSize,
          layers: [
            for (final layer in cut.layers)
              if (layer.id == const LayerId('a'))
                row('a', 'A', cels)
              else
                layer,
          ],
        );
      }

      final settled = onSecond.settledOn(board(withA(['1', '3', '4'])).rows);
      expect((settled.shown, settled.place), ('a-3', 1));
      expect(
        settled.settledOn(before).shown,
        'a-3',
        reason: 'the one that took its place is STOOD ON: back, the first '
            'does not take it back (유저 2026-10-06: 「서있는 상태나 '
            '마찬가지지」)',
      );

      // …and with no written one after it, the previous.
      final previous = onSecond.settledOn(
        board(
          withA(['1', '3', '4']),
          delta: ExportCelsCutDelta()
              .withCelSkipped(ref('a', '3'), true)
              .withCelSkipped(ref('a', '4'), true),
        ).rows,
      );
      expect(previous.shown, 'a-1');
    });

    test('the row stood on leaves the list: the first row left with a '
        'drawing is stood on', () {
      final rows = board(film()).rows;
      final onC = const ExportCelsStanding().standingOn('c', rows);
      final withoutC = film();
      final gone = board(
        Cut(
          id: cutId,
          name: withoutC.name,
          duration: withoutC.duration,
          canvasSize: withoutC.canvasSize,
          layers: [
            for (final layer in withoutC.layers)
              if (layer.id != const LayerId('c')) layer,
          ],
        ),
      ).rows;
      final settled = onC.settledOn(gone);
      expect((settled.row, settled.shown), ('b', 'b-1'));
    });

    test('a standing that still holds is left as it is', () {
      final rows = board(film()).rows;
      final onA = const ExportCelsStanding()
          .standingOn('a', rows)
          .stepped(1, rows);
      expect(identical(onA.settledOn(rows), onA), isTrue);
    });
  });
}
