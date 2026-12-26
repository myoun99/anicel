import 'dart:io';

import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/session/tvpp_import_door.dart'
    show readTvppProject;
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/a_memory_log_held.dart';
import '../../helpers/temp_dir.dart';
import '../../models/import/tvpp_test_builder.dart';

/// Card a-tvpaint-picture-that-will-not-read-is-named-by-an-inner-key: a
/// TVPaint picture that would not read is said by where the timeline shows
/// its cel — its cut, its row, its cel and the frame its block starts on —
/// not by the bake's key into the file (`tvpp:<layer>:<stream>:<slot>`).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const w = 130;
  const h = 70;

  late Directory temp;
  setUp(() => temp = Directory.systemTemp.createTempSync('tvpp-unread'));
  tearDown(() => deleteTempQuietly(temp));

  List<int> picture(int shade) => List<int>.generate(
    w * h,
    (i) => i % w < 64 && i ~/ w < 64 ? (shade << 24) | 0xff : 0,
  );

  test('🚨a picture that will not read is named by its cut, its row, its '
      'cel as the settle named it, and its frame', () async {
    final b = TvppBuilder()
      ..clipProperties('t')
      ..clipHeader(width: w, height: h)
      ..layerHead('B', end: 3, count: 4)
      ..layerExt(const {0: '1', 1: '1', 2: '1', 3: '1'})
      ..zchkSlot(srawRecord(picture(0x40), w, h))
      // The first 1's picture again: that cel, so it wears no number.
      ..zchkSlot(srawRecord(picture(0x40), w, h))
      // Named 1 again, and it will not read: no picture to be the first 1
      // by, so it takes the first number B wears nowhere — 2 once the
      // repeat is the first 1, where the plan before the pictures said 3.
      ..zchkSlot(
        srawRecord(picture(0xc0), w, h, corruptFirstTileSize: true),
      )
      // Another picture named 1: 3 — the name the plan gave the one that
      // will not read.
      ..zchkSlot(srawRecord(picture(0x80), w, h))
      ..clipConfig();
    final path = '${temp.path}${Platform.pathSeparator}b.tvpp';
    File(path).writeAsBytesSync(b.bytes);

    final read = await readTvppProject(tvppPath: path);
    final session = EditorSessionManager(initialProject: read!.project);
    addTearDown(session.dispose);
    final progress = <double>[];
    // What the next launch says of a kill in it is one line, written first.
    final warnings = await MemoryLogHeld().seenWaitedFor(
      () => session.tvppDoor.bake(read, onProgress: progress.add),
      begun: () => progress.isNotEmpty,
    );

    final cut = session.repository.requireProject().tracks.single.cuts.single;
    final row = cut.layers.singleWhere((layer) => layer.name == 'B');
    String? nameOn(int frame) => row.frames
        .singleWhere((cel) => cel.id == row.timeline[frame]!.frameId)
        .name;
    expect(
      [for (var frame = 0; frame < 4; frame += 1) nameOn(frame)],
      ['1', '1', '2', '3'],
      reason: '⛔premise: the settle names the one that will not read 2, '
          'and 3 is another picture',
    );
    final place = '${cut.name} · B · 2 · ${session.framePlaceLabel(2)}';
    expect(
      [for (final warning in warnings) (warning.key, warning.values['file'])],
      [('celUnreadable', place)],
    );
  });
}
