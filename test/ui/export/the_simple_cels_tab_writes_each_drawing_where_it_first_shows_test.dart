import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/export_cel_naming.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/held_blocks.dart' show FrameSpan;
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/layer_mark.dart';
import 'package:anicel/src/models/layer_process.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/ui/export/export_cel_group_plan.dart'
    show CelDrawn;
import 'package:anicel/src/ui/export/export_simple_cels_plan.dart';

import '../../helpers/every_frame_drawn.dart';

/// I-220: the Simple Cels tab writes each drawing of the layer in hand once,
/// as the screen of the frame it first shows at, named as a cel is.
void main() {
  Frame drawing(String id, {String? name}) =>
      Frame(id: FrameId(id), duration: 1, name: name);

  final one = drawing('a1', name: '1');
  final two = drawing('a2', name: '2');
  final three = drawing('a3', name: '3');
  final four = drawing('a4', name: '4');
  final mark = drawing('a-mark');

  /// 「A」: 1 held two frames, 2 held two, 1 again, 3 held two, the
  /// in-between mark, then 4 — on frames 8 and 9, past the cut's six.
  final a = Layer(
    id: const LayerId('a'),
    name: 'A',
    frames: [one, two, three, four, mark],
    mark: const LayerMark(process: LayerProcess.key),
    timeline: {
      0: TimelineExposure.drawing(one.id, length: 2),
      2: TimelineExposure.drawing(two.id, length: 2),
      4: TimelineExposure.drawing(one.id, length: 1),
      5: TimelineExposure.drawing(three.id, length: 2),
      7: TimelineExposure.drawing(mark.id, length: 1),
      8: TimelineExposure.drawing(four.id, length: 2),
    },
  );

  Project projectWith(List<Layer> layers) => Project(
    id: const ProjectId('project'),
    name: 'Project',
    tracks: [
      Track(
        id: const TrackId('track'),
        name: 'Track',
        cuts: [
          Cut(
            id: const CutId('cut'),
            name: 'CUT1',
            duration: 6,
            canvasSize: const CanvasSize(width: 8, height: 8),
            layers: layers,
          ),
        ],
      ),
    ],
    createdAt: DateTime.utc(2026),
  );

  /// Each file of [row] as `name@frame`.
  List<String> files(
    Layer row, {
    List<Layer> others = const [],
    FrameSpan? span,
    ExportCelNaming naming = const ExportCelNaming(),
    CelDrawn drawn = everyFrameDrawn,
  }) {
    final project = projectWith([row, ...others]);
    final cut = project.tracks.single.cuts.single;
    return [
      for (final file in buildExportSimpleCelsPlan(
        project: project,
        cut: cut,
        row: row,
        span: span,
        naming: naming,
        fileExtension: 'png',
        drawn: drawn,
      ))
        '${file.fileName}@${file.task.frameIndex}',
    ];
  }

  test('each drawing is one file, where it first shows, over the layer '
      'whole — past the cut\'s end too', () {
    expect(files(a), ['A1.png@0', 'A2.png@2', 'A3.png@5', 'A4.png@8']);
  });

  test('the timeline\'s selection keeps the drawings that show in it, each '
      'where it first shows there', () {
    expect(files(a, span: (start: 2, endExclusive: 6)), [
      'A2.png@2',
      'A1.png@4',
      'A3.png@5',
    ]);
  });

  test('a drawing with nothing drawn on it is no file', () {
    expect(
      files(a, drawn: (cut, row, cel) => cel != two.id),
      ['A1.png@0', 'A3.png@5', 'A4.png@8'],
    );
  });

  test('the names are the Cels tab\'s: digits and a suffix', () {
    expect(
      files(a, naming: const ExportCelNaming(frameDigits: 4, suffix: 's')),
      ['A0001s.png@0', 'A0002s.png@2', 'A0003s.png@5', 'A0004s.png@8'],
    );
  });

  test('and the letters of the row\'s own correction, where the labels say '
      'the suffix', () {
    const byLabel = ExportCelNaming(suffixFrom: ExportCelSuffix.label);
    expect(files(a, naming: byLabel).first, 'A1.png@0');
    expect(
      files(
        a.copyWith(
          mark: const LayerMark(
            process: LayerProcess.key,
            revise: LayerRevise.animationDirector,
          ),
        ),
        naming: byLabel,
      ),
      ['A1s.png@0', 'A2s.png@2', 'A3s.png@5', 'A4s.png@8'],
    );
  });

  test('an art row\'s files lead with its kind\'s prefix', () {
    final art = Layer(
      id: const LayerId('bg'),
      name: 'BG',
      frames: [one],
      mark: const LayerMark(process: LayerProcess.art),
      timeline: {0: TimelineExposure.drawing(one.id, length: 6)},
    );
    expect(files(art), ['_BG1.png@0']);
  });

  test('an image row\'s unnamed picture goes out under the row\'s name', () {
    final picture = drawing('book');
    final book = Layer(
      id: const LayerId('book'),
      name: 'BOOK',
      kind: LayerKind.image,
      frames: [picture],
      mark: const LayerMark(process: LayerProcess.key),
      timeline: {0: TimelineExposure.drawing(picture.id, length: 6)},
    );
    expect(files(book), ['BOOK.png@0']);
  });

  test('another row of the cut is no file of it', () {
    final b = Layer(
      id: const LayerId('b'),
      name: 'B',
      frames: [drawing('b1', name: '1')],
      mark: const LayerMark(process: LayerProcess.key),
      timeline: {
        0: const TimelineExposure.drawing(FrameId('b1'), length: 6),
      },
    );
    expect(files(a, others: [b]), [
      'A1.png@0',
      'A2.png@2',
      'A3.png@5',
      'A4.png@8',
    ]);
  });
}
