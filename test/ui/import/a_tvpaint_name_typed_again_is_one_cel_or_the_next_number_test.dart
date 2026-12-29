import 'dart:io';

import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/session/tvpp_import_door.dart'
    show readTvppProject;
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/surface_rgba_in_place.dart';
import '../../helpers/temp_dir.dart';
import '../../models/import/tvpp_test_builder.dart';

/// 🗣️tvpp-repeats-of-one-name-come-in-as-1-1-Q1 (유저 2026-12-01)
/// 「같은 그림은 한 셀 · 다른 그림은 다음 숫자」, and 「셀란엔 숫자만들어가」:
/// TVPaint stores a drawing again at every slot that shows it, so a layer
/// that names drawings alike opens as ONE cel for a name and its picture, a
/// name and another picture takes the next number the layer does not wear,
/// and no cel is called 「1-1」. ↩️Cut 23's B (あるふぁYOU) read 1 · 2 · 1-1
/// · 2-1 … till then.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const w = 130;
  const h = 70;

  late Directory temp;
  setUp(() => temp = Directory.systemTemp.createTempSync('tvpp-typed'));
  tearDown(() => deleteTempQuietly(temp));

  int shade(int x, int y, int k) => premulBgra(
    (x * 3 + k * 40) & 0xff,
    (y * 5 + k * 70) & 0xff,
    60 + k * 40,
    255,
  );

  /// A picture of the 130 × 70 grid's tiles (0 1 2 over 3 4 5), each tile
  /// listed shaded its own way.
  List<int> picture(Map<int, int> tiles) {
    final px = List<int>.filled(w * h, 0);
    tiles.forEach((t, k) {
      final x0 = (t % 3) * 64;
      final y0 = (t ~/ 3) * 64;
      for (var y = 0; y < (t ~/ 3 == 1 ? 6 : 64); y++) {
        for (var x = 0; x < (t % 3 == 2 ? 2 : 64); x++) {
          px[(y0 + y) * w + x0 + x] = shade(x, y, k);
        }
      }
    });
    return px;
  }

  final one = picture({1: 0, 2: 1, 4: 2});
  // Two's tiles 1 and 4 are one's.
  final two = picture({1: 0, 2: 3, 4: 2});
  final another = picture({1: 7, 4: 8});
  final three = picture({2: 9});

  /// [surface] shows [premul] — the format's own floor unpremultiply.
  bool shows(BitmapSurface surface, List<int> premul) {
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final v = premul[y * w + x];
        final a = v & 0xff;
        final straight = a == 0
            ? 0
            : (((v >> 8) & 0xff) * 255 ~/ a) << 24 |
                  (((v >> 16) & 0xff) * 255 ~/ a) << 16 |
                  (((v >> 24) & 0xff) * 255 ~/ a) << 8 |
                  a;
        if (surfaceRgbaInPlace(surface, x, y) != straight) {
          return false;
        }
      }
    }
    return true;
  }

  test('🚨a name and its picture again is ONE cel; a name and another '
      'picture is the next number; no cel is 「1-1」', () async {
    final b = TvppBuilder()
      ..clipProperties('t')
      ..clipHeader(width: w, height: h)
      ..layerHead('B', end: 5, count: 6)
      ..layerExt(const {0: '1', 1: '2', 2: '1', 3: '2', 4: '1', 5: '3'})
      ..zchkSlot(srawRecord(one, w, h))
      ..zchkSlot(srawRecord(two, w, h))
      // One's picture again — written as TVPaint writes a picture that
      // keeps tiles of the one before: tiles 1 and 4 POINT at two's, which
      // are one's. Another record; the same picture.
      ..zchkSlot(srawRecord(one, w, h, fromTheLast: {1: 1, 4: 4}))
      ..zchkSlot(srawRecord(two, w, h))
      ..zchkSlot(srawRecord(another, w, h))
      ..zchkSlot(srawRecord(three, w, h))
      ..clipConfig();
    final path = '${temp.path}${Platform.pathSeparator}b.tvpp';
    File(path).writeAsBytesSync(b.bytes);

    final read = await readTvppProject(tvppPath: path);
    final planned = read!.project.tracks.single.cuts.single.layers
        .singleWhere((layer) => layer.name == 'B');
    final drawn = [
      for (var frame = 0; frame < 6; frame += 1)
        planned.timeline[frame]!.frameId!,
    ];
    expect(drawn.toSet(), hasLength(6), reason: 'TVPaint stores six pictures');

    final session = EditorSessionManager(initialProject: read.project);
    addTearDown(session.dispose);
    expect(await session.tvppDoor.bake(read), isEmpty);

    final cut = session.repository.requireProject().tracks.single.cuts.single;
    final row = cut.layers.singleWhere((layer) => layer.name == 'B');
    String? nameOn(int frame) => row.frames
        .singleWhere((cel) => cel.id == row.timeline[frame]!.frameId)
        .name;
    expect(
      [for (var frame = 0; frame < 6; frame += 1) nameOn(frame)],
      ['1', '2', '1', '2', '4', '3'],
      reason: 'one and two again are their cels; another picture named 1 '
          'takes the first number B wears nowhere',
    );
    expect(row.frames.map((cel) => cel.name), ['1', '2', '4', '3']);
    expect(row.timeline[2]!.frameId, drawn[0]);
    expect(row.timeline[3]!.frameId, drawn[1]);
    for (final cel in row.frames) {
      expect(cel.name, isNot(contains('-')), reason: '셀란엔 숫자만');
    }

    final store = session.renderCaches.brushFrameStore;
    BitmapSurface? held(FrameId cel) => store.bakedSurfaceOrNull(
      session.brushFrameKeyForCut(cut, row.id, PictureId.first(cel)),
    );
    expect(held(drawn[0]), isNotNull);
    expect(shows(held(drawn[0])!, one), isTrue);
    expect(shows(held(drawn[1])!, two), isTrue);
    expect(shows(held(drawn[4])!, another), isTrue);
    expect(shows(held(drawn[5])!, three), isTrue);
    expect(
      [held(drawn[2]), held(drawn[3])],
      [isNull, isNull],
      reason: '🚨a drawing that is another lands no picture of its own — a '
          'save writes every cel the store holds',
    );
  });

  test('🚨the picture read first under a LATER drawing of the name goes home '
      'to the first the timeline shows', () async {
    final b = TvppBuilder()
      ..clipProperties('t')
      ..clipHeader(width: w, height: h)
      ..layerHead('B', end: 2, count: 3)
      ..layerExt(const {0: '2', 1: '1', 2: '1'})
      ..zchkSlot(srawRecord(two, w, h))
      // Read after the picture before, once every picture that stands
      // alone was — so the 1 after it, which does, lands first.
      ..zchkSlot(srawRecord(one, w, h, fromTheLast: {1: 1, 4: 4}))
      ..zchkSlot(srawRecord(one, w, h))
      ..clipConfig();
    final path = '${temp.path}${Platform.pathSeparator}home.tvpp';
    File(path).writeAsBytesSync(b.bytes);

    final read = await readTvppProject(tvppPath: path);
    final planned = read!.project.tracks.single.cuts.single.layers
        .singleWhere((layer) => layer.name == 'B');
    final drawn = [
      for (var frame = 0; frame < 3; frame += 1)
        planned.timeline[frame]!.frameId!,
    ];
    final session = EditorSessionManager(initialProject: read.project);
    addTearDown(session.dispose);
    expect(await session.tvppDoor.bake(read), isEmpty);

    final cut = session.repository.requireProject().tracks.single.cuts.single;
    final row = cut.layers.singleWhere((layer) => layer.name == 'B');
    expect(row.frames.map((cel) => cel.id), [drawn[0], drawn[1]]);
    expect(row.frames.map((cel) => cel.name), ['2', '1']);
    expect(row.timeline[2]!.frameId, drawn[1]);
    final store = session.renderCaches.brushFrameStore;
    BitmapSurface? held(FrameId cel) => store.bakedSurfaceOrNull(
      session.brushFrameKeyForCut(cut, row.id, PictureId.first(cel)),
    );
    expect(shows(held(drawn[1])!, one), isTrue);
    expect(held(drawn[2]), isNull);
  });
}
