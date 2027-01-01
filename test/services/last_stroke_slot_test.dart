import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart' show GpuColour;

import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/brush_blend_mode.dart';
import 'package:anicel/src/models/brush_dab.dart';
import 'package:anicel/src/models/brush_stamp_image.dart';
import 'package:anicel/src/models/brush_tip_shape.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut_piece.dart';
import 'package:anicel/src/models/dirty_region.dart';
import 'package:anicel/src/native/engine_stamp_pictures.dart';
import 'package:anicel/src/services/brush_stroke_commit_data.dart';
import 'package:anicel/src/services/cut_piece_slot.dart';
import 'package:anicel/src/services/last_stroke_slot.dart';
import 'package:anicel/src/ui/session/outgoing_copy.dart';
import 'package:anicel/src/ui/session/pixel_board.dart';
import 'package:anicel/src/ui/session/pixel_clip.dart';

/// What 확정 holds between strokes (confirm-button) — the pixels to lay
/// down again, and nothing that belongs to the cel they came from.
void main() {
  BrushDab dab({BrushStampImage? stamp, double x = 4}) => BrushDab(
    center: CanvasPoint(x: x, y: 4),
    color: 0xFF000000,
    size: 2,
    opacity: 1,
    flow: 1,
    hardness: 1,
    tipShape: BrushTipShape.round,
    pressure: 1,
    sequence: 0,
    stamp: stamp,
  );

  /// A stamp made of a mask, [heldHere] bytes of its coverage kept here,
  /// its picture never made.
  BrushStampImage ofMask(String id, {required int heldHere}) =>
      EngineStampPictures.ofMask(
        id: id,
        width: 3,
        height: 2,
        coverage: () => throw StateError('no engine is asked'),
        coverageKeptFor: null,
        heldHere: heldHere,
        whole: false,
        paint: const GpuColour(0xFF000000),
        rgba: () => throw StateError('no picture is made'),
      );

  /// A stamp 2 × 2 whose bytes are held elsewhere, each read of them
  /// counted on [reads].
  BrushStampImage carriedAs(String id, {required List<int> reads}) =>
      BrushStampImage.read(
        id: id,
        width: 2,
        height: 2,
        rgba: () {
          reads.add(1);
          return Uint8List(16);
        },
      );

  test('it keeps what lays the stroke down again, and lets the promotion go '
      '— those tiles were blended against the cel it left', () {
    final slot = LastStrokeSlot();
    addTearDown(slot.dispose);
    final pixels = Uint8List(16);
    final bounds = DirtyRegion(
      left: 0,
      top: 0,
      rightExclusive: 2,
      bottomExclusive: 2,
    );
    slot.hold(
      BrushStrokeCommitData(
        sourceDabs: [dab()],
        strokePixels: pixels,
        strokeBounds: bounds,
        blendMode: BrushBlendMode.erase,
        strokeOpacity: 0.5,
        promotedBase: BitmapSurface(
          canvasSize: const CanvasSize(width: 8, height: 8),
        ),
        promotedTiles: const [],
        end: CanvasPoint(x: 4, y: 4),
      ),
      step: null,
    );

    final held = slot.heldOn(null).single.stroke;
    expect(held.end, CanvasPoint(x: 4, y: 4), reason: 'I-119');
    expect(held.sourceDabs, hasLength(1));
    expect(identical(held.strokePixels, pixels), isTrue);
    expect(held.strokeBounds, bounds);
    expect(held.blendMode, BrushBlendMode.erase, reason: '지우개면 지우개로');
    expect(held.strokeOpacity, 0.5);
    expect(held.promotedBase, isNull, reason: '⛔떠난 셀의 그림을 붙잡지 않는다');
    expect(held.promotedTiles, isNull);
  });

  test('🎯what landed in one step is held whole, in its order — and nothing '
      'of another', () {
    final slot = LastStrokeSlot();
    addTearDown(slot.dispose);
    final sheet = _Sheet();
    void drawn(double x, Object? step, {LaysAStrokeAgain? on, String? box}) =>
        slot.hold(
          BrushStrokeCommitData(sourceDabs: [dab(x: x)]),
          step: step,
          sheet: on,
          box: box,
        );
    List<(String?, double)> held(LaysAStrokeAgain? sheet) => [
      for (final (:box, :stroke) in slot.heldOn(sheet))
        (box, stroke.sourceDabs.single.center.x),
    ];
    final (one, next) = (Object(), Object());

    drawn(1, null);
    drawn(2, null);
    expect(held(null), [(null, 2.0)], reason: 'each a step of its own');
    drawn(3, one);
    drawn(4, one);
    expect(held(null), [(null, 3.0), (null, 4.0)]);
    drawn(5, next);
    expect(held(null), [(null, 5.0)]);

    drawn(6, next, on: sheet, box: 'a');
    expect(held(null), isEmpty, reason: 'drawn on the sheet last');
    drawn(7, next, on: sheet, box: 'b');
    expect(held(sheet), [('a', 6.0), ('b', 7.0)]);
    drawn(8, next);
    expect(held(sheet), isEmpty);
    expect(held(null), [(null, 8.0)]);
  });

  test('its bytes are its pixels and each picture its dabs stamp, once', () {
    final slot = LastStrokeSlot();
    addTearDown(slot.dispose);
    final stamp = BrushStampImage(
      id: 'piece',
      width: 2,
      height: 2,
      rgba: Uint8List(16),
    );
    slot.hold(
      BrushStrokeCommitData(
        sourceDabs: [dab(stamp: stamp), dab(stamp: stamp, x: 6)],
        strokePixels: Uint8List(40),
      ),
      step: null,
    );
    expect(slot.strokeBytes, 40 + 16, reason: '같은 그림을 찍은 둘은 한 번');
  });

  test('every stroke of one step is counted, and a picture two of them '
      'stamp once', () {
    final slot = LastStrokeSlot();
    addTearDown(slot.dispose);
    final stamp = BrushStampImage(
      id: 'piece',
      width: 2,
      height: 2,
      rgba: Uint8List(16),
    );
    final step = Object();
    for (final pixels in [40, 24]) {
      slot.hold(
        BrushStrokeCommitData(
          sourceDabs: [dab(stamp: stamp)],
          strokePixels: Uint8List(pixels),
        ),
        step: step,
      );
    }
    expect(slot.strokeBytes, 40 + 24 + 16);
  });

  // F-627 (2026-12-02): a set of pictures by their `==` folded two alike
  // into one — and told them apart by reading both.
  test('two pictures alike are two held, and telling them apart reads '
      'neither', () {
    final slot = LastStrokeSlot();
    addTearDown(slot.dispose);
    BrushStampImage alike() =>
        BrushStampImage(id: 'alike', width: 2, height: 2, rgba: Uint8List(16));
    final reads = <int>[];
    slot.hold(
      BrushStrokeCommitData(
        sourceDabs: [
          dab(stamp: alike()),
          dab(stamp: alike(), x: 6),
          dab(stamp: carriedAs('carried', reads: reads)),
          dab(stamp: carriedAs('carried', reads: reads), x: 6),
        ],
      ),
      step: null,
    );

    expect(slot.strokeBytes, 16 + 16);
    expect(reads, isEmpty);
  });

  // F-627 (2026-12-01): the row is what the app holds in RAM. ↩️Counted
  // by its size till then, read here or not.
  test('a picture whose bytes are held elsewhere counts nothing till they '
      'are read here, and counting is not what reads them', () {
    final slot = LastStrokeSlot();
    addTearDown(slot.dispose);
    var reads = 0;
    final carried = BrushStampImage.read(
      id: 'carried',
      width: 3,
      height: 2,
      rgba: () {
        reads += 1;
        return Uint8List(24);
      },
    );
    slot.hold(
      BrushStrokeCommitData(sourceDabs: [dab(stamp: carried)]),
      step: null,
    );

    expect(slot.strokeBytes, 0);
    expect(reads, 0);

    carried.rgba;
    expect(slot.strokeBytes, 24, reason: 'read here: held here');
    expect(reads, 1);
  });

  // F-627 (2026-12-02): a bucket's fill is held as its pieces' coverage,
  // a byte a pixel, beside its mask on the engine — and its picture is
  // never made here.
  test('a stamp made of a mask counts what its coverage keeps here', () {
    final slot = LastStrokeSlot();
    addTearDown(slot.dispose);
    slot.hold(
      BrushStrokeCommitData(
        sourceDabs: [
          dab(stamp: ofMask('a flood\'s piece', heldHere: 6)),
          dab(stamp: ofMask('an area\'s piece', heldHere: 0), x: 6),
        ],
      ),
      step: null,
    );

    expect(slot.strokeBytes, 6);
  });

  test('the cut slot\'s own picture, stamped, is counted on that slot\'s '
      'row and not here — till the slot holds another', () {
    final slot = LastStrokeSlot();
    addTearDown(slot.dispose);
    final cut = CutPieceSlot();
    addTearDown(cut.dispose);
    BrushStampImage picture(String id) =>
        BrushStampImage(id: id, width: 2, height: 2, rgba: Uint8List(16));
    final piece = picture('piece');
    cut.hold(CutPiece(image: piece, originLeft: 0, originTop: 0));
    slot.hold(
      BrushStrokeCommitData(
        sourceDabs: [dab(stamp: piece)],
        strokePixels: Uint8List(40),
      ),
      step: null,
    );

    expect(cut.pieceBytes, 16);
    expect(slot.strokeBytes, 40, reason: 'the piece is the cut slot\'s');

    // One of the same bytes is another picture: held here alone.
    cut.hold(CutPiece(image: picture('piece'), originLeft: 0, originTop: 0));
    expect(slot.strokeBytes, 40 + 16);
  });

  test('the cut slot counts its piece by the bytes here, and counting is '
      'not what reads them', () {
    final cut = CutPieceSlot();
    addTearDown(cut.dispose);
    var reads = 0;
    cut.hold(
      CutPiece(
        image: BrushStampImage.read(
          id: 'carried',
          width: 2,
          height: 2,
          rgba: () {
            reads += 1;
            return Uint8List(16);
          },
        ),
        originLeft: 0,
        originTop: 0,
      ),
    );

    expect(cut.pieceBytes, 0);
    expect(reads, 0);
  });

  // F-627 (2026-12-02): one law for every holder of a stamp
  // (`EngineStampPictures.bytesHere`). ↩️The cut slot asked the stamp
  // alone, and 픽셀 복사's board asked it for its bytes — reading back from
  // the engine what it counted.
  test('the cut slot and 픽셀 복사\'s board count a piece as the held '
      'stroke does — a mask\'s by what its coverage keeps here — and '
      'reading none', () {
    final cut = CutPieceSlot();
    addTearDown(cut.dispose);
    final board = PixelBoard(OutgoingCopy());
    void hold(CutPiece piece) =>
        board.hold(PixelClip.one(piece), forOthers: piece, of: const []);
    addTearDown(board.dispose);
    CutPiece pieceOf(BrushStampImage image) =>
        CutPiece(image: image, originLeft: 0, originTop: 0);
    final flood = ofMask('a flood\'s piece', heldHere: 6);
    cut.hold(pieceOf(flood));
    hold(pieceOf(flood));

    expect(cut.pieceBytes, 6);
    expect(board.heldBytes, 6);

    final reads = <int>[];
    final carried = carriedAs('carried', reads: reads);
    cut.hold(pieceOf(carried));
    hold(pieceOf(carried));

    expect([cut.pieceBytes, board.heldBytes], [0, 0]);
    expect(reads, isEmpty);
    carried.rgba;
    expect([cut.pieceBytes, board.heldBytes], [16, 16]);
  });

  test('a canvas coming or going is news — the ↵ has to hear it', () async {
    final slot = LastStrokeSlot();
    addTearDown(slot.dispose);
    slot.hold(
      BrushStrokeCommitData(sourceDabs: [dab()]),
      step: null,
    );
    var heard = 0;
    slot.addListener(() => heard += 1);

    expect(slot.canReinput, isFalse, reason: '받을 캔버스가 없다');
    slot.reinputHandler = () {};
    await Future<void>.delayed(Duration.zero);
    expect(slot.canReinput, isTrue);
    expect(heard, 1);

    slot.reinputHandler = null;
    await Future<void>.delayed(Duration.zero);
    expect(slot.canReinput, isFalse);
    expect(heard, 2);
  });
}

final class _Sheet implements LaysAStrokeAgain {
  @override
  bool get canLayAgain => true;

  @override
  void layAgain() {}
}
