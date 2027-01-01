import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/brush_dab.dart';
import 'package:anicel/src/models/brush_stamp_image.dart';
import 'package:anicel/src/models/brush_tip_shape.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/cut_piece.dart';
import 'package:anicel/src/native/engine_tile_ledger.dart';
import 'package:anicel/src/services/brush_stroke_commit_data.dart';
import 'package:anicel/src/services/cut_piece_slot.dart';
import 'package:anicel/src/services/last_stroke_slot.dart';
import 'package:anicel/src/ui/diagnostics/memory_census.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/session/pixel_clip.dart';

import '../../helpers/tiles_on_the_engine.dart';

/// A record that holds [what], [bytes] of it, and is never made again here.
final class _Holds implements LandsAgain {
  _Holds(this.what, this.bytes);

  final Object what;
  final int bytes;

  @override
  List<LandedTile> again(List<TileAsk> asks) =>
      throw StateError('no device goes here');

  @override
  void countHeld(void Function(Object what, int bytes) count) =>
      count(what, bytes);
}

/// 🗣️유저 2026-12-01 (F-627): 「RAM에 남는 그림 항목? 아직 뭐가 있는지
/// 확인하고」 — what the records of landings hold here, to make again the
/// tiles the engine alone holds, is on the census: a part of the drawings
/// row (`records`). A picture another row counts is that row's however
/// many records lay it — the cut piece's, the held stroke's, 픽셀 복사's
/// board's —, and the bytes leave the row once no tile stands on them.
void main() {
  testWidgets('what the records hold is on the drawings row — but what '
      'another row counts', (tester) async {
    await tester.pumpWidget(
      MaterialApp(home: HomePage(initialProject: createDefaultProject())),
    );
    await tester.pumpAndSettle();
    final session = tester
        .widget<EditorWorkspace>(find.byType(EditorWorkspace))
        .session;
    int records() => collectMemoryCensus([session]).items
        .firstWhere((item) => item.id == 'drawings')
        .parts
        .firstWhere((part) => part.name == 'records')
        .bytes;
    BrushStampImage pictureOf(String id) =>
        BrushStampImage(id: id, width: 10, height: 10, rgba: Uint8List(400));
    CutPiece pieceOf(BrushStampImage image) =>
        CutPiece(image: image, originLeft: 0, originTop: 0);
    final before = records();
    final picture = pictureOf('laid');

    final tile = landedOn(
      EngineTileLedger.instance,
      [null],
      2,
      again: _Holds(picture, 400),
    ).single;
    expect(records() - before, 400);

    final cut = CutPieceSlot()..hold(pieceOf(picture));
    expect(records() - before, 0, reason: 'the cut piece\'s row');
    cut.dispose();
    expect(records() - before, 400);

    final held = LastStrokeSlot()
      ..hold(
        BrushStrokeCommitData(
          sourceDabs: [
            BrushDab(
              center: CanvasPoint(x: 5, y: 5),
              color: 0xFF000000,
              size: 10,
              opacity: 1,
              flow: 1,
              hardness: 1,
              tipShape: BrushTipShape.square,
              pressure: 1,
              sequence: 0,
              stamp: picture,
            ),
          ],
        ),
        step: null,
      );
    expect(records() - before, 0, reason: 'the held stroke\'s row');
    held.dispose();
    expect(records() - before, 400);

    void copied(BrushStampImage image) {
      final piece = pieceOf(image);
      session.appClipboard.pixels.hold(
        PixelClip.one(piece),
        forOthers: piece,
        of: const [],
      );
    }

    copied(picture);
    expect(records() - before, 0, reason: '픽셀 복사\'s board, on its row');
    copied(pictureOf('copied'));
    expect(records() - before, 400);

    tile.readPixels((_, _) {});
    expect(records(), before, reason: 'no tile stands on it');

    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });
}
