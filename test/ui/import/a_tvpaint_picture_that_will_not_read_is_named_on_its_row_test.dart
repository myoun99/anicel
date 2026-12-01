import 'dart:io';

import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/session/tvpp_import_door.dart'
    show readTvppProject;
import 'package:flutter_test/flutter_test.dart';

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
      ..layerHead('B', end: 2, count: 3)
      ..layerExt(const {0: '1', 1: '2', 2: '1'})
      ..zchkSlot(srawRecord(picture(0x40), w, h))
      ..zchkSlot(srawRecord(picture(0x80), w, h))
      // Named 1 again, and it will not read: no picture to be the first 1
      // by, so it takes the next number B wears nowhere — 3.
      ..zchkSlot(
        srawRecord(picture(0xc0), w, h, corruptFirstTileSize: true),
      )
      ..clipConfig();
    final path = '${temp.path}${Platform.pathSeparator}b.tvpp';
    File(path).writeAsBytesSync(b.bytes);

    final read = await readTvppProject(tvppPath: path);
    final session = EditorSessionManager(initialProject: read!.project);
    addTearDown(session.dispose);
    final warnings = await session.tvppDoor.bake(read);

    final cut = session.repository.requireProject().tracks.single.cuts.single;
    final row = cut.layers.singleWhere((layer) => layer.name == 'B');
    final unread = row.frames.singleWhere(
      (cel) => cel.id == row.timeline[2]!.frameId,
    );
    expect(unread.name, '3', reason: 'the settle names it');
    final place = '${cut.name} · B · 3 · ${session.framePlaceLabel(2)}';
    expect(
      [for (final warning in warnings) (warning.key, warning.values['file'])],
      [('celUnreadable', place)],
    );
  });
}
