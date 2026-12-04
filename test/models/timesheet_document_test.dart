import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/camera_instruction.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/camera_pose.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/cut_camera.dart';
import 'package:anicel/src/models/cut_metadata.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/layer_mark.dart';
import 'package:anicel/src/models/layer_process.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/timesheet_document.dart';
import 'package:anicel/src/models/timesheet_info.dart';
import 'package:anicel/src/models/transition_geometry.dart';

Layer _layer(
  String id, {
  LayerKind kind = LayerKind.animation,
  bool onTimesheet = true,
  List<Frame> frames = const [],
  Map<int, TimelineExposure>? timeline,
  String? attachedTo,
  LayerMark mark = LayerMark.none,
}) {
  return Layer(
    id: LayerId(id),
    name: id,
    kind: kind,
    mark: mark,
    onTimesheet: onTimesheet,
    frames: frames,
    timeline: timeline ?? const {},
    attachedToLayerId: attachedTo == null ? null : LayerId(attachedTo),
  );
}

Cut _cut({
  List<Layer> layers = const [],
  int duration = 48,
  CutCamera? camera,
}) {
  return Cut(
    id: const CutId('cut-1'),
    name: 'Cut 1',
    layers: layers,
    duration: duration,
    canvasSize: const CanvasSize(width: 1280, height: 720),
    camera: camera,
  );
}

TimesheetDocument _document(
  Cut cut, {
  int fps = 24,
  int pageSeconds = 6,
  TimesheetInfo info = TimesheetInfo.empty,
}) {
  return TimesheetDocument.fromCut(
    cut: cut,
    projectName: 'Project',
    fps: fps,
    pageSeconds: pageSeconds,
    info: info,
  );
}

TimesheetColumn _firstActionColumn(TimesheetDocument document) {
  return document.columns.firstWhere(
    (column) => column.kind == TimesheetColumnKind.action,
  );
}

void main() {
  group('TimesheetDocument pages', () {
    test('splits into pageSeconds*fps pages, padding the last', () {
      final document = _document(_cut(duration: 150));

      expect(document.pageFrameCount, 144);
      expect(document.pages, hasLength(2));
      expect(document.pages[1].startFrame, 144);
      expect(document.rowCount, 288);
      expect(document.playbackFrameCount, 150);
    });

    test('short cut still fills one page', () {
      final document = _document(_cut(duration: 10));

      expect(document.pages, hasLength(1));
      expect(document.rowCount, 144);
    });

    test('duration label uses the sheet 초+コマ notation', () {
      expect(_document(_cut(duration: 60)).durationLabel, '2+12');
      expect(_document(_cut(duration: 48)).durationLabel, '2+0');
    });

    test('a page splits into two 72-row halves', () {
      expect(_document(_cut()).halfFrameCount, 72);
    });

    test('header reads TimesheetInfo, title falling back to the project', () {
      final plain = _document(_cut());
      expect(plain.title, 'Project');
      expect(plain.episode, '');
      expect(plain.artist, '');

      final overridden = _document(
        _cut(),
        info: const TimesheetInfo(title: 'YOASOBI', episode: 'MV'),
      );
      expect(overridden.title, 'YOASOBI');
      expect(overridden.episode, 'MV');
    });

    test('🎯the 作業者 is the CUT\'s 러프원화 worker — not another stage\'s, '
        'nor a correction\'s', () {
      // 유저 2026-10-05 (F-291): 「타임시트에 적히는 이름 기준이 원화이름인데,
      // 그게아니라 레이아웃 아니면 러프원화의 이름임. 기본적으로
      // 러프원화이름이면 될거같고」 — and 10-08 (F-291-Q1), the stages are
      // the cut's.
      final document = _document(
        _cut().copyWith(
          metadata: const CutMetadata()
              .withStaffName(
                const LayerMark(process: LayerProcess.roughKey),
                '大川',
              )
              .withStaffName(const LayerMark(process: LayerProcess.key), '原')
              .withStaffName(
                const LayerMark(process: LayerProcess.layout),
                'LO',
              )
              .withStaffName(
                const LayerMark(
                  process: LayerProcess.roughKey,
                  revise: LayerRevise.animationDirector,
                ),
                '作監',
              ),
        ),
      );
      expect(document.artist, '大川');
    });
  });

  group('TimesheetDocument columns', () {
    test('onTimesheet animation layers fill the ACTION slots in order, headed '
        'by their real names; unbacked slots print no placeholder letters, '
        'and the CELL block, with no 動画 row, prints nothing', () {
      final document = _document(
        _cut(
          layers: [
            _layer('Line'),
            _layer('hidden', onTimesheet: false),
            _layer('board', kind: LayerKind.storyboard),
            _layer('Color'),
          ],
        ),
      );

      final actionColumns = document.columns
          .where((column) => column.kind == TimesheetColumnKind.action)
          .toList();
      expect(actionColumns, hasLength(8), reason: 'fixed ACTION slots');
      expect(actionColumns[0].label, 'Line');
      expect(actionColumns[0].layerName, 'Line');
      expect(actionColumns[1].label, 'Color');
      expect(actionColumns[1].layerName, 'Color');
      expect(actionColumns[2].label, isEmpty, reason: 'no A/B/C letters');
      expect(actionColumns[2].layerName, isNull);

      final celColumns = document.columns
          .where((column) => column.kind == TimesheetColumnKind.cel)
          .toList();
      expect(celColumns, hasLength(8), reason: 'CELL form columns');
      expect(
        celColumns.every(
          (column) =>
              column.label.isEmpty &&
              column.layerName == null &&
              column.cells.every(
                (cell) => cell.kind == TimesheetCellKind.empty,
              ),
        ),
        isTrue,
        reason:
            'F-406-Q1: the ACTION rows\' names are not mirrored over the '
            'CELL block any more',
      );
      expect(
        document.columns
            .where((column) => column.kind == TimesheetColumnKind.se)
            .map((column) => column.label),
        ['S1', 'S2'],
      );
      expect(
        document.columns
            .where((column) => column.kind == TimesheetColumnKind.camera)
            .map((column) => column.label),
        ['1', '2'],
      );
    });

    group('🎯F-406 — a 動画 row prints in the CELL block (유저 2026-10-19: '
        '「색라벨 공정이 동화면 타임시트용지패널의 CELL란에 표시하도록. '
        '액션란에는 표시안함. 동화의 어떤 수정공정이던 CELL란표시」)', () {
      final frames = [
        Frame(
          id: const FrameId('f1'),
          duration: 1,
          name: '1',
        ),
        Frame(id: const FrameId('f2'), duration: 1),
      ];
      final timeline = {
        0: const TimelineExposure.drawing(FrameId('f1'), length: 3),
        5: const TimelineExposure.drawing(FrameId('f2'), length: 2),
      };
      const inbetween = LayerMark(process: LayerProcess.inbetween);
      List<TimesheetColumn> block(
        TimesheetDocument document,
        TimesheetColumnKind kind,
      ) => [
        for (final column in document.columns)
          if (column.kind == kind) column,
      ];
      List<(TimesheetCellKind, String?)> printed(TimesheetColumn column) => [
        for (final cell in column.cells) (cell.kind, cell.label),
      ];

      test('in its own place among the 動画 and 仕上げ rows, whatever its '
          'revise — and not in the ACTION block, which lays the rest in '
          'turn', () {
        // F-431 (유저 2026-10-21): 「시아게 공정쪽 레이어도 동일하게
        // CELL란에 등록」.
        final document = _document(
          _cut(
            layers: [
              _layer('IB', mark: inbetween),
              _layer('Line'),
              _layer(
                'IB-check',
                mark: const LayerMark(
                  process: LayerProcess.inbetween,
                  revise: LayerRevise.inbetweenCheck,
                ),
              ),
              _layer('Color', mark: const LayerMark(process: LayerProcess.key)),
              _layer(
                'Paint',
                mark: const LayerMark(process: LayerProcess.finish),
              ),
              _layer(
                'Paint-check',
                mark: const LayerMark(
                  process: LayerProcess.finish,
                  revise: LayerRevise.cellCheck,
                ),
              ),
            ],
          ),
        );

        expect(
          [
            for (final column in block(document, TimesheetColumnKind.action))
              column.label,
          ].take(3),
          ['Line', 'Color', ''],
        );
        expect(
          [
            for (final column in block(document, TimesheetColumnKind.cel))
              (column.label, column.layerName),
          ].take(5),
          [
            ('IB', 'IB'),
            ('IB-check', 'IB-check'),
            ('Paint', 'Paint'),
            ('Paint-check', 'Paint-check'),
            ('', null),
          ],
        );
      });

      test('by the ACTION block\'s law — the cells it would print there, '
          'and the drag preview it would take there', () {
        Cut cutOf(LayerMark mark) => _cut(
          layers: [
            _layer('IB', mark: mark, frames: frames, timeline: timeline),
          ],
          duration: 8,
        );
        final asAction = block(
          _document(cutOf(LayerMark.none)),
          TimesheetColumnKind.action,
        ).first;
        final asCell = block(
          _document(cutOf(inbetween)),
          TimesheetColumnKind.cel,
        ).first;

        expect(printed(asCell), printed(asAction));
        expect(
          printed(asAction).first,
          (TimesheetCellKind.drawing, '1'),
          reason: 'premise: the row prints something',
        );
        expect(asCell.layerId, const LayerId('IB'));
        expect(asCell.previewCellsBuilder, isNotNull);
      });

      test('only the ACTION block marks the books among its rows — the CELL '
          'block marks none, its rows laid like the ACTION block\'s '
          '(F-430)', () {
        final document = _document(
          _cut(
            layers: [
              _layer('A'),
              _layer('IB1', mark: inbetween),
              Layer(
                id: const LayerId('book'),
                name: 'BOOK',
                kind: LayerKind.image,
                mark: const LayerMark(process: LayerProcess.art),
                frames: [
                  Frame(
                    id: const FrameId('book-f'),
                    duration: 1,
                    name: '2',
                  ),
                ],
              ),
              _layer('IB2', mark: inbetween),
              _layer('B'),
            ],
          ),
        );
        expect(document.books, [(boundary: 1, label: 'BOOK2')]);
        final firstCell = document.columns.indexWhere(
          (column) => column.kind == TimesheetColumnKind.cel,
        );
        expect(document.columns[firstCell].label, 'IB1');
      });
    });

    test('🗣️H103: a row labelled 美術 that holds one picture stays off the '
        'ACTION block with its sheet toggle ON — the toggle is the 끼움 '
        '표시\'s there (D24) — image row and animation row alike; with more '
        'pictures it is written in an ACTION column, and an image row under '
        'another label is a column as an animation row is', () {
      // 유저 2026-11-30: 「타임시트는 이미지레이어고 시트올리기on에 액션란쪽
      // 색라벨? … 애니메이션레이어이랑 동일 규칙 적용. 즉 셀로서 등장. 거기서
      // 색라벨이 미술쪽이면 북으로서 등장」 · Q4 「북이긴 한데, 타임시트 자체는
      // 셀쪽에 적힘 … bg나 북에서 타이밍을 적는 일이 있기때문」 · 「토메
      // (1장홀드)면 이미지레이어랑 동일하게. 북쪽에 적히도록」.
      // ↩️D24 · F-578: an image row was never a column, whatever it wore.
      const art = LayerMark(process: LayerProcess.art);
      Frame cel(String id) =>
          Frame(id: FrameId(id), duration: 1, name: id);
      final document = _document(
        _cut(
          layers: [
            _layer('A'),
            _layer(
              'BG',
              kind: LayerKind.image,
              mark: art,
              frames: [cel('bg1')],
              timeline: const {
                0: TimelineExposure.drawing(FrameId('bg1'), length: 1),
              },
            ),
            _layer(
              'HOLD',
              mark: art,
              frames: [cel('h1')],
              timeline: const {
                0: TimelineExposure.drawing(FrameId('h1'), length: 48),
              },
            ),
            _layer(
              'BOOK',
              mark: art,
              frames: [cel('k1'), cel('k2')],
              timeline: const {
                0: TimelineExposure.drawing(FrameId('k1'), length: 12),
                12: TimelineExposure.drawing(FrameId('k2'), length: 12),
              },
            ),
            _layer(
              'STILL',
              kind: LayerKind.image,
              mark: const LayerMark(process: LayerProcess.layout),
              frames: [cel('s1')],
              timeline: const {
                0: TimelineExposure.drawing(FrameId('s1'), length: 1),
              },
            ),
            _layer(
              'PAINT',
              kind: LayerKind.image,
              mark: const LayerMark(process: LayerProcess.finish),
            ),
          ],
        ),
      );

      List<String> columnsOf(TimesheetColumnKind kind) => [
        for (final column in document.columns)
          if (column.kind == kind) ?column.layerName,
      ];
      expect(
        columnsOf(TimesheetColumnKind.action),
        ['A', 'BOOK', 'STILL'],
        reason: 'layerTakesSheetCelColumn is the ONE gate',
      );
      expect(columnsOf(TimesheetColumnKind.cel), ['PAINT']);
      expect(document.books, [(boundary: 1, label: 'BGbg1,HOLDh1')]);
    });

    /// 🚨AN ATTACH ROW IS NOT A COLUMN. It is a display accessory of its
    /// base — the rail hides its sheet toggle for exactly that reason
    /// (유저: 「부속 레이어엔 타임시트 on/off 버튼이 없도록 만들었어. 자기
    /// 열 안 가지도록 해왔을텐데」) — but the row keeps `onTimesheet: true`,
    /// which nothing clears, and this gate never asked. So every attach
    /// row took a column: a synced one printed an EMPTY one (its timing
    /// lives on its base) and a free one printed its own cel numbers.
    test('an attach row takes no ACTION column, whatever its sheet flag '
        'still says', () {
      final document = _document(
        _cut(
          layers: [
            _layer('A'),
            _layer('A색', attachedTo: 'A'),
            _layer('B'),
          ],
        ),
      );

      final actionLayers = document.columns
          .where((column) => column.kind == TimesheetColumnKind.action)
          .map((column) => column.layerName)
          .whereType<String>();
      expect(actionLayers, ['A', 'B']);
    });

    test('more animation layers than the 6-second strip\'s 8 take the '
        '3-second sheet (timesheet-sheet-capacity-Q1), and past its 19 they '
        'grow its ACTION block', () {
      List<TimesheetColumn> actionsOf(int layers) => _document(
        _cut(layers: [for (var i = 0; i < layers; i += 1) _layer('L$i')]),
      ).columns
          .where((column) => column.kind == TimesheetColumnKind.action)
          .toList();

      final ten = actionsOf(10);
      expect(ten, hasLength(19));
      expect(ten[9].layerName, 'L9');
      expect(ten[10].layerName, isNull);

      final twentyOne = actionsOf(21);
      expect(twentyOne, hasLength(21));
      expect(twentyOne[20].layerName, 'L20');
    });

    test('SE layers fill the S slots and extra ones grow the section', () {
      final twoSe = _document(
        _cut(layers: [_layer('se1', kind: LayerKind.se)]),
      );
      final seColumns = twoSe.columns
          .where((column) => column.kind == TimesheetColumnKind.se)
          .toList();
      expect(seColumns, hasLength(2));
      expect(seColumns[0].layerName, 'se1');
      expect(seColumns[1].layerName, isNull);

      final threeSe = _document(
        _cut(
          layers: [
            for (var i = 0; i < 3; i += 1) _layer('se$i', kind: LayerKind.se),
          ],
        ),
      );
      expect(
        threeSe.columns
            .where((column) => column.kind == TimesheetColumnKind.se)
            .length,
        3,
      );
    });
  });

  group('TimesheetDocument cells', () {
    test('drawing starts write the frame NAME verbatim; unnamed cels print '
        'the in-between division mark (R5-④ — no invented numbers)', () {
      final document = _document(
        _cut(
          layers: [
            _layer(
              'A',
              frames: [
                Frame(
                  id: const FrameId('f1'),
                  duration: 1,
                  name: 'A1',
                ),
                Frame(id: const FrameId('f2'), duration: 1),
                // A blank name is no name — the same Frame.celNumber the cel
                // export files by decides it (유저 2026-09-09: 「이름 없으면
                // 중간나누기 마크」).
                Frame(
                  id: const FrameId('f3'),
                  duration: 1,
                  name: '  ',
                ),
              ],
              timeline: {
                0: const TimelineExposure.drawing(FrameId('f1'), length: 3),
                4: const TimelineExposure.drawing(FrameId('f2'), length: 2),
                6: const TimelineExposure.drawing(FrameId('f3'), length: 2),
              },
            ),
          ],
          duration: 8,
        ),
      );

      final cells = _firstActionColumn(document).cells;
      expect(cells[0].kind, TimesheetCellKind.drawing);
      expect(cells[0].label, 'A1');
      expect(cells[1].kind, TimesheetCellKind.held);
      expect(cells[2].kind, TimesheetCellKind.held);
      expect(cells[4].kind, TimesheetCellKind.drawing);
      expect(cells[4].mark, unnamedDrawingMark, reason: 'unnamed = the in-between mark');
      expect(cells[4].label, isEmpty, reason: 'and no word beside it');
      expect(cells[5].kind, TimesheetCellKind.held);
      expect(cells[6].kind, TimesheetCellKind.drawing);
      expect(cells[6].mark, unnamedDrawingMark, reason: 'a blank name is the mark too');
    });

    test('a block whose drawing the layer does not hold prints `?` — never '
        'a number, and never the mark', () {
      final document = _document(
        _cut(
          layers: [
            _layer(
              'A',
              timeline: {
                0: const TimelineExposure.drawing(FrameId('gone'), length: 2),
              },
            ),
          ],
          duration: 4,
        ),
      );

      final cells = _firstActionColumn(document).cells;
      expect(cells[0].kind, TimesheetCellKind.drawing);
      expect(cells[0].label, '?');
      expect(cells[0].mark, isNull);
    });

    test('X sits only on the first row of an empty run; block-owned dots '
        'show ● on their held rows', () {
      final document = _document(
        _cut(
          layers: [
            _layer(
              'A',
              frames: [
                Frame(id: const FrameId('f1'), duration: 1),
              ],
              timeline: {
                0: const TimelineExposure.drawing(
                  FrameId('f1'),
                  length: 3,
                  breakdownMarks: {1: InbetweenMark.two},
                ),
              },
            ),
          ],
          duration: 6,
        ),
      );

      final cells = _firstActionColumn(document).cells;
      expect(cells[0].kind, TimesheetCellKind.drawing);
      expect(cells[1].kind, TimesheetCellKind.mark);
      expect(cells[1].spanOffset, 1, reason: 'dot rows keep their span data');
      expect(
        cells[1].mark,
        InbetweenMark.two,
        reason: 'the dot wears mark 2 — the mark an unnamed head wears',
      );
      expect(cells[2].mark, isNull);
      expect(cells[2].kind, TimesheetCellKind.held);
      expect(cells[3].kind, TimesheetCellKind.emptyRunStart);
      expect(
        cells[4].kind,
        TimesheetCellKind.emptyRunSpan,
        reason: 'one X per empty run',
      );
      expect(cells[4].spanOffset, 1, reason: 'counted from the X (F-430)');
    });

    test('🗣️I-130: a dot wearing mark 1 shows its ○ on its held row', () {
      final document = _document(
        _cut(
          layers: [
            _layer(
              'A',
              frames: [
                Frame(id: const FrameId('f1'), duration: 1),
              ],
              timeline: {
                0: const TimelineExposure.drawing(
                  FrameId('f1'),
                  length: 3,
                  breakdownMarks: {2: InbetweenMark.one},
                ),
              },
            ),
          ],
          duration: 3,
        ),
      );

      final cells = _firstActionColumn(document).cells;
      expect(cells[1].mark, isNull);
      expect(cells[2].kind, TimesheetCellKind.mark);
      expect(cells[2].mark, InbetweenMark.one);
      expect(cells[2].spanOffset, 2);
    });

    // 🗣️I-185 (유저 2026-12-01 「우리 앱 타임시트에서도 물론 동그라미나
    // 삼각형 쳐서 보여줌」, Q1 「그림마다」): the ring is the drawing's,
    // worn on every block of it; an unnamed drawing's mark stays its dot.
    test('🗣️I-185: a named drawing\'s head mark rings its number on every '
        'block of it; an unnamed one wears it as its dot', () {
      final document = _document(
        _cut(
          layers: [
            _layer(
              'A',
              frames: [
                Frame(
                  id: const FrameId('key'),
                  duration: 1,
                  name: 'A1',
                  headMark: InbetweenMark.two,
                ),
                Frame(id: const FrameId('plain'), duration: 1, name: 'A2'),
                Frame(
                  id: const FrameId('tick'),
                  duration: 1,
                  headMark: InbetweenMark.one,
                ),
              ],
              timeline: {
                0: const TimelineExposure.drawing(FrameId('key'), length: 2),
                2: const TimelineExposure.drawing(FrameId('plain'), length: 2),
                4: const TimelineExposure.drawing(FrameId('tick'), length: 2),
                6: const TimelineExposure.drawing(FrameId('key'), length: 2),
              },
            ),
          ],
          duration: 8,
        ),
      );

      final cells = _firstActionColumn(document).cells;
      expect(
        [for (final at in [0, 2, 4, 6]) (cells[at].label, cells[at].ring)],
        [
          ('A1', InbetweenMark.two),
          ('A2', null),
          ('', null),
          ('A1', InbetweenMark.two),
        ],
      );
      expect(
        cells[4].mark,
        InbetweenMark.one,
        reason: 'an unnamed head wears the hand\'s mark as its dot',
      );
    });

    test('SE columns carry the name/dialogue label and never mark X runs', () {
      final document = _document(
        _cut(
          layers: [
            _layer(
              'voice',
              kind: LayerKind.se,
              frames: [
                Frame(
                  id: const FrameId('se-f1'),
                  duration: 3,
                  name: '안녕하세요',
                ),
              ],
              timeline: {
                2: const TimelineExposure.drawing(FrameId('se-f1'), length: 3),
              },
            ),
          ],
          duration: 12,
        ),
      );

      final seColumn = document.columns.firstWhere(
        (column) => column.kind == TimesheetColumnKind.se,
      );
      expect(seColumn.cells[2].kind, TimesheetCellKind.drawing);
      expect(seColumn.cells[2].label, '안녕하세요');
      expect(seColumn.cells[3].kind, TimesheetCellKind.held);
      // SE columns stay blank between entries on paper — no X anywhere.
      expect(
        seColumn.cells.where(
          (cell) =>
              cell.kind == TimesheetCellKind.emptyRunStart ||
              cell.kind == TimesheetCellKind.emptyRunSpan,
        ),
        isEmpty,
      );
    });

    test('instruction rows fill CAM 2+ with writing, mark span and A→B', () {
      final document = TimesheetDocument.fromCut(
        cut: _cut(
          layers: [
            _layer('A'),
            Layer(
              id: const LayerId('cam-inst'),
              name: 'CAM 1',
              kind: LayerKind.instruction,
              frames: const [],
              timeline: const {},
              instructions: {
                2: const InstructionEvent(
                  instructionId: 'pan',
                  length: 4,
                  valueA: 'A',
                  valueB: 'B',
                ),
                10: const InstructionEvent(
                  instructionId: 'fi',
                  length: 1,
                  text: 'ゆっくりFI',
                ),
              },
            ),
          ],
          duration: 24,
        ),
        projectName: 'Project',
        fps: 24,
        pageSeconds: 6,
        instructionDefById: CameraInstructionSet.standard.defById,
      );

      final cameraColumns = document.columns
          .where((column) => column.kind == TimesheetColumnKind.camera)
          .toList();
      expect(cameraColumns, hasLength(2));
      expect(cameraColumns[1].layerName, 'CAM 1');

      final cells = cameraColumns[1].cells;
      expect(cells[2].kind, TimesheetCellKind.instructionStart);
      expect(cells[2].label, 'PAN', reason: 'vocabulary-name fallback');
      expect(cells[2].spanLength, 4);
      expect(cells[2].valueA, 'A');
      expect(cells[2].markType, CameraInstructionMarkType.bar);
      expect(cells[3].kind, TimesheetCellKind.instructionSpan);
      expect(cells[5].kind, TimesheetCellKind.instructionEnd);
      expect(cells[5].valueB, 'B');
      // Every covered row re-derives the span's mark geometry (page-half
      // crossing rule): offset within the span plus the full extent.
      expect(
        [
          for (final row in [2, 3, 4, 5]) cells[row].spanOffset,
        ],
        [0, 1, 2, 3],
      );
      expect(
        [
          for (final row in [3, 4, 5]) cells[row].spanLength,
        ],
        [4, 4, 4],
      );
      // Free per-event text wins over the vocabulary name; the FI def
      // carries its fade-wedge mark onto the cells.
      expect(cells[10].kind, TimesheetCellKind.instructionStart);
      expect(cells[10].label, 'ゆっくりFI');
      expect(cells[10].spanLength, 1);
      expect(cells[10].markType, CameraInstructionMarkType.fi);
      expect(cells[11].kind, TimesheetCellKind.empty);
    });

    // 🗣️I-72-block-without-instruction: 「없으면 아무 표시도 안함」.
    test('a span with no mark prints none — 「(없음)」 — where a dangling '
        'one prints the plain line; both keep what they write', () {
      final document = TimesheetDocument.fromCut(
        cut: _cut(
          layers: [
            _layer('A'),
            Layer(
              id: const LayerId('cam-inst'),
              name: 'CAM 1',
              kind: LayerKind.instruction,
              frames: const [],
              timeline: const {},
              instructions: {
                2: const InstructionEvent(
                  instructionId: null,
                  length: 3,
                  valueA: 'C',
                  valueB: 'D',
                ),
                8: const InstructionEvent(instructionId: 'gone', length: 2),
              },
            ),
          ],
        ),
        projectName: 'Project',
        fps: 24,
        pageSeconds: 6,
        instructionDefById: CameraInstructionSet.standard.defById,
      );

      final cells = document.columns
          .where((column) => column.kind == TimesheetColumnKind.camera)
          .toList()[1]
          .cells;
      expect(cells[2].kind, TimesheetCellKind.instructionStart);
      expect(cells[2].markType, isNull);
      expect(cells[2].label, '');
      expect((cells[2].valueA, cells[4].valueB), ('C', 'D'));
      expect(cells[8].markType, CameraInstructionMarkType.bar);
      expect(cells[8].label, 'gone');
    });

    test('D31: the transition row prints as one more CAM column through '
        'the instruction recipe, at its PROJECTED cut-local position', () {
      // The clone the session's cut-view projection hands over: an O.L
      // that really crosses the cut end, re-keyed to its cut-local start.
      final transition = Layer(
        id: const LayerId('t-transitions'),
        name: 'Transition',
        kind: LayerKind.transition,
        frames: const [],
        timeline: const {},
        instructions: {
          20: const InstructionEvent(instructionId: 'ol', length: 6),
        },
      );
      final document = TimesheetDocument.fromCut(
        cut: _cut(duration: 24),
        projectName: 'Project',
        fps: 24,
        pageSeconds: 6,
        instructionDefById: CameraInstructionSet.standard.defById,
        transitionLayer: transition,
      );

      final cameraColumns = document.columns
          .where((column) => column.kind == TimesheetColumnKind.camera)
          .toList();
      expect(cameraColumns, hasLength(2), reason: 'the spare fixed slot '
          'absorbs the transition — no layout change');
      expect(cameraColumns[1].layerName, 'Transition');
      final cells = cameraColumns[1].cells;
      expect(cells[20].kind, TimesheetCellKind.instructionStart);
      expect(cells[20].spanLength, 6);
      expect(cells[20].markType, CameraInstructionMarkType.ol);
      expect(
        cells[25].kind,
        TimesheetCellKind.instructionEnd,
        reason: 'the mark legitimately runs into the のりしろ rows',
      );
    });

    test('D31: no transition layer (or its timesheet flag off — the '
        'caller\'s gate) keeps the CAM block exactly as before', () {
      final document = _document(_cut());
      expect(
        document.columns
            .where((column) => column.kind == TimesheetColumnKind.camera)
            .length,
        2,
      );
      expect(
        document.columns
            .where((column) => column.kind == TimesheetColumnKind.camera)
            .map((column) => column.layerName)
            .toList(),
        [null, null],
      );
    });

    test('a third instruction row grows the CAM block past the fixed 2', () {
      Layer instruction(String id) => Layer(
        id: LayerId(id),
        name: id,
        kind: LayerKind.instruction,
        frames: const [],
        timeline: const {},
      );
      final document = _document(
        _cut(layers: [instruction('cam-1'), instruction('cam-2')]),
      );

      expect(
        document.columns
            .where((column) => column.kind == TimesheetColumnKind.camera)
            .length,
        3,
        reason: 'camera keys + two instruction rows',
      );
    });

    test('drawing starts carry spanLength for vertical sheet text', () {
      final document = _document(
        _cut(
          layers: [
            _layer(
              'voice',
              kind: LayerKind.se,
              frames: [
                Frame(
                  id: const FrameId('f1'),
                  duration: 5,
                  name: 'せりふ',
                ),
              ],
              timeline: {
                1: const TimelineExposure.drawing(FrameId('f1'), length: 5),
              },
            ),
          ],
          duration: 12,
        ),
      );

      final seColumn = document.columns.firstWhere(
        (column) => column.kind == TimesheetColumnKind.se,
      );
      expect(seColumn.cells[1].spanLength, 5);
    });

    test('rows beyond the playback range stay paper-blank', () {
      final document = _document(_cut(layers: [_layer('A')], duration: 10));

      final cells = _firstActionColumn(document).cells;
      expect(cells[0].kind, TimesheetCellKind.emptyRunStart);
      expect(cells[9].kind, TimesheetCellKind.emptyRunSpan);
      expect(cells[10].kind, TimesheetCellKind.empty);
      expect(cells[143].kind, TimesheetCellKind.empty);
    });

    // F-430: 「액션란이랑 셀란 늘림선 따로따로 적용가능하게」.
    test('each block draws its stretch line by its own threshold; the SE '
        'and camera columns draw none', () {
      final document = _document(
        _cut(layers: [_layer('A')]),
        info: const TimesheetInfo(
          exposureBarThreshold: 2,
          cellExposureBarThreshold: 5,
        ),
      );

      expect(document.stretchLineOver(TimesheetColumnKind.action), 2);
      expect(document.stretchLineOver(TimesheetColumnKind.cel), 5);
      expect(document.stretchLineOver(TimesheetColumnKind.se), isNull);
      expect(document.stretchLineOver(TimesheetColumnKind.camera), isNull);
      expect(
        _document(_cut(layers: [_layer('A')])).stretchLineOver(
          TimesheetColumnKind.cel,
        ),
        TimesheetInfo.defaultCellExposureBarThreshold,
      );
    });

    test('camera keyframes land in the first camera column with spans', () {
      final document = _document(
        _cut(
          duration: 12,
          camera: CutCamera(
            keyframes: {
              2: CameraPose(center: CanvasPoint(x: 0, y: 0)),
              6: CameraPose(center: CanvasPoint(x: 5, y: 5), zoom: 2),
            },
          ),
        ),
      );

      final cameraColumns = document.columns
          .where((column) => column.kind == TimesheetColumnKind.camera)
          .toList();
      final cells = cameraColumns.first.cells;
      expect(cells[2].kind, TimesheetCellKind.cameraKey);
      expect(cells[3].kind, TimesheetCellKind.cameraSpan);
      expect(cells[5].kind, TimesheetCellKind.cameraSpan);
      expect(cells[6].kind, TimesheetCellKind.cameraKey);
      expect(cells[7].kind, TimesheetCellKind.empty);
      expect(
        cameraColumns[1].cells[2].kind,
        TimesheetCellKind.empty,
        reason: 'the second camera slot stays blank',
      );
    });
  });

  group('TimesheetDocument header fields', () {
    test('the memo text is the cut note', () {
      final document = TimesheetDocument.fromCut(
        cut: Cut(
          id: const CutId('cut-1'),
          name: 'Cut 1',
          layers: const [],
          duration: 48,
          canvasSize: const CanvasSize(width: 1280, height: 720),
          metadata: const CutMetadata(pageNotes: ['カットO.L']),
        ),
        projectName: 'Project',
        fps: 24,
      );

      expect(document.memoTextOf(0), 'カットO.L');
    });

    test('visibleHeaderFields keeps printing order minus hidden boxes', () {
      final all = _document(_cut());
      expect(all.visibleHeaderFields, TimesheetHeaderField.values);

      final trimmed = _document(
        _cut(),
        info: const TimesheetInfo(
          hiddenFields: {
            TimesheetHeaderField.scene,
            TimesheetHeaderField.sheet,
          },
        ),
      );
      // R7-⑥: the episode box (Ep.no) leads, like the reference forms.
      expect(trimmed.visibleHeaderFields, const [
        TimesheetHeaderField.episode,
        TimesheetHeaderField.title,
        TimesheetHeaderField.cut,
        TimesheetHeaderField.time,
        TimesheetHeaderField.name,
      ]);
    });
  });

  group('SE globalization on the printed sheet', () {
    // A 24-frame cut starting at global 24. The track SE row: a sound
    // spilling in from the previous cut, one CROSSING this cut's end
    // (starts frame 40, runs to 52), and one wholly in the NEXT cut (50…
    // no — 56, past the cut end at 48).
    Layer trackSe() => Layer(
      id: const LayerId('track-se'),
      name: 'S1',
      kind: LayerKind.se,
      frames: [
        Frame(id: const FrameId('sp'), duration: 8),
        Frame(id: const FrameId('cr'), duration: 12),
        Frame(id: const FrameId('nx'), duration: 4),
      ],
      timeline: {
        20: const TimelineExposure.drawing(FrameId('sp'), length: 8),
        40: const TimelineExposure.drawing(FrameId('cr'), length: 12),
        56: const TimelineExposure.drawing(FrameId('nx'), length: 4),
      },
    );

    TimesheetColumn seColumn() => TimesheetDocument.fromCut(
      cut: _cut(duration: 24),
      projectName: 'Project',
      fps: 24,
      pageSeconds: 1,
      trackSeLayers: [trackSe()],
      cutStartFrame: 24,
    ).columns.firstWhere((column) => column.kind == TimesheetColumnKind.se);

    test('the sheet stays the CUT\'s page: the display window is open-'
        'ended now, but sounds starting at or past the cut end stay off '
        'the printed rows', () {
      final column = seColumn();
      // The next cut's sound (global 56 = local 32, past duration 24)
      // must not land in ANY row — the sheet's rowCount (a page multiple)
      // is larger than the cut, and its slack rows print nothing.
      for (var row = 24; row < column.cells.length; row += 1) {
        expect(
          column.cells[row].kind == TimesheetCellKind.drawing,
          isFalse,
          reason: 'row $row must not carry the next cut\'s entry',
        );
      }
      // The crossing sound (local 16, runs to 28) still prints, held rows
      // past the red line included.
      expect(column.cells[16].kind, TimesheetCellKind.drawing);
    });

    test('the sheet carries the timeline\'s crossing marks: ~ flags for '
        'the cut-end crossing AND the spill-in start', () {
      final column = seColumn();
      expect(column.crossesCutEnd, isTrue, reason: 'sound runs past 48');
      expect(column.spillsInAtStart, isTrue, reason: 'sound from before 24');
    });
  });

  group('のりしろ on the sheet', () {
    // The design's own numbers: this cut is c21, 3+0 long, sitting at
    // global 48; a 1+0 O.L centred on that boundary runs [36, 60).
    const fps = 24;
    const cutStart = 48;
    final cut = Cut(
      id: const CutId('c21'),
      name: 'c21',
      layers: const [],
      duration: 3 * fps,
      canvasSize: const CanvasSize(width: 100, height: 100),
    );

    TimesheetDocument sheet({
      List<TransitionSpan> spans = const [],
      List<Layer> trackSeLayers = const [],
    }) => TimesheetDocument.fromCut(
      cut: cut,
      projectName: 'p',
      fps: fps,
      cutStartFrame: cutStart,
      transitionSpans: spans,
      trackSeLayers: trackSeLayers,
    );

    test('no transition means no のりしろ — the sheet is the conte 尺', () {
      final document = sheet();

      expect(document.transitionHandles, CutTransitionHandles.none);
      expect(document.drawnFrameCount, document.playbackFrameCount);
    });

    test('a span inside the cut still means nothing', () {
      // [72, 96) — comfortably inside c21, crossing neither boundary.
      final document = sheet(spans: const [(start: 72, length: 24, mark: CameraInstructionMarkType.ol)]);

      expect(document.transitionHandles, CutTransitionHandles.none);
      expect(document.drawnFrameCount, 3 * fps);
    });

    test('an O.L across the cut head adds 0+12 to what the sheet asks for', () {
      final document = sheet(spans: const [(start: 36, length: 24, mark: CameraInstructionMarkType.ol)]);

      expect(document.transitionHandles.head, 12);
      // 3+0 (3+12): the conte 尺 is untouched, the drawn 尺 is longer.
      expect(document.playbackFrameCount, 3 * fps);
      expect(document.drawnFrameCount, 3 * fps + 12);
      expect(document.durationLabel, '3+0');
      expect(document.drawnDurationLabel, '3+12');
    });

    // 🗣️F-358 (유저 2026-10-17): 「컷 엔드라인(OL여백이든 뭐든 총합적인
    // 엔드라인)」.
    test('🚨F-358: a sound crosses the cut\'s end at the line the sheet is '
        'drawn to — one ending inside the のりしろ does not', () {
      // An O.L across the cut's END at 120 reaches 12 frames past it: the
      // sheet is drawn to local 84, its 尺 72.
      bool crosses(int start, int length) {
        final sound = Layer(
          id: const LayerId('track-se'),
          name: 'S1',
          kind: LayerKind.se,
          frames: [
            Frame(id: const FrameId('s'), duration: length),
          ],
          timeline: {
            start: TimelineExposure.drawing(
              const FrameId('s'),
              length: length,
            ),
          },
        );
        final column = sheet(
          spans: const [
            (start: 108, length: 24, mark: CameraInstructionMarkType.ol),
          ],
          trackSeLayers: [sound],
        ).columns.firstWhere((c) => c.kind == TimesheetColumnKind.se);
        return column.crossesCutEnd;
      }

      expect(crosses(100, 26), isFalse, reason: 'local [52, 78) ends by 84');
      expect(crosses(110, 30), isTrue, reason: 'local [62, 92) runs past 84');
    });

    // 🗣️I-73-ol-sheet-columns · F-358 (유저 2026-10-17): 「컷 엔드라인(OL
    // 여백이든 뭐든 총합적인 엔드라인) 넘어가는건 안보이게하고」.
    test('🚨a sound in the のりしろ is the sheet\'s, on the row of the cut\'s '
        'own frame it plays at — one past the drawn end is not', () {
      // O.L-s across both ends: the cut's own frame 0 is the track's 36,
      // twelve before its place, and it is drawn to its own 96 — the
      // track's 132, twelve past its end.
      final sounds = Layer(
        id: const LayerId('track-se'),
        name: 'S1',
        kind: LayerKind.se,
        frames: [
          for (final id in ['head', 'tail', 'past'])
            Frame(id: FrameId(id), duration: 2),
        ],
        timeline: const {
          40: TimelineExposure.drawing(FrameId('head'), length: 2),
          125: TimelineExposure.drawing(FrameId('tail'), length: 2),
          134: TimelineExposure.drawing(FrameId('past'), length: 2),
        },
      );
      final column = sheet(
        spans: const [
          (start: 36, length: 24, mark: CameraInstructionMarkType.ol),
          (start: 108, length: 24, mark: CameraInstructionMarkType.ol),
        ],
        trackSeLayers: [sounds],
      ).columns.firstWhere((c) => c.kind == TimesheetColumnKind.se);

      expect(
        [
          for (var row = 0; row < column.cells.length; row += 1)
            if (column.cells[row].kind == TimesheetCellKind.drawing) row,
        ],
        [4, 89],
      );
    });

    test('a sheet without transitions prints one number, as it always did', () {
      expect(sheet().durationLabel, '3+0');
      expect(sheet().drawnDurationLabel, isNull);
    });

    test('のりしろ can push the sheet onto another page', () {
      // A cut exactly one page long: the handle has nowhere to go but a
      // second sheet of paper, and 撮ま! says the rows must be there
      // ("シートは必ずここまで記入する").
      final onePage = Cut(
        id: const CutId('c30'),
        name: 'c30',
        layers: const [],
        duration: 6 * fps,
        canvasSize: const CanvasSize(width: 100, height: 100),
      );
      final document = TimesheetDocument.fromCut(
        cut: onePage,
        projectName: 'p',
        fps: fps,
        cutStartFrame: 0,
        // Crosses the cut's END at 144, reaching 12 frames past it.
        transitionSpans: const [(start: 132, length: 24, mark: CameraInstructionMarkType.ol)],
      );

      expect(document.transitionHandles.tail, 12);
      expect(document.drawnFrameCount, 6 * fps + 12);
      expect(document.pages.length, 2);
      expect(document.rowCount, greaterThanOrEqualTo(document.drawnFrameCount));
    });
  });
}
