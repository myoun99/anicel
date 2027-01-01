import 'dart:async' show unawaited;
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:gpu_engine/gpu_engine.dart';

import '../models/brush_stamp_image.dart';
import 'app_gpu_engine.dart';
import 'engine_selection_masks.dart';

/// What a stamp made of a mask is made of on the engine
/// ([EngineStampPictures.ofMask]): its coverage as the engine has it, laid
/// under its paint, a pixel it covers taken wholly where `whole` — and
/// what that coverage is kept for there ([EngineSelectionMasks.keptFor]),
/// where letting go of the stamp lets go of it (`coverageKeptFor`).
/// `everywhere` is whether it covers every pixel of its box, whole.
/// `heldHere` is how many bytes what makes that coverage holds here to
/// make it again ([EngineStampPictures.bytesHere]).
typedef StampOfMask = ({
  GpuMask Function() coverage,
  Object? coverageKeptFor,
  int heldHere,
  bool everywhere,
  bool whole,
  GpuPaint paint,
});

/// The pictures of the stamps the engine lands, each on it once: a selection
/// moved lands the same one at each step of the drag. On the engine the
/// app has ([KeptOnTheAppsEngine]): once the app lets this one go, a stamp
/// is handed up again to the next — and one the engine made is made again
/// there, as it was made ([_makes]).
abstract final class EngineStampPictures {
  static final _pictures = KeptOnTheAppsEngine<Expando<GpuStampPicture>>();

  static Expando<GpuStampPicture> get _of => _pictures.of(Expando.new);

  /// What makes the picture of each stamp the engine made ([carried],
  /// [meshed]), on the engine the app has by then: of the stamp it was made
  /// of — whose bytes are here, or which the engine made in its turn — and
  /// the numbers it was made by.
  ///
  /// 🗣️gpu-canonical-store-Q11 (유저 2026-11-10): 「RAM 에 사본을 두고 앱을
  /// 유지한다」 — 「잃는 것은 그리던 획 정도다」. The bytes of a stamp the
  /// engine made never came here, so a float carried over a posed row, or
  /// warped, was lost with its device. Every such stamp is made of bytes
  /// that ARE here, so what is kept is the making, not a copy read back:
  /// nothing waits for a clock to be safe, and nothing is read from the GPU
  /// that nothing asked the bytes of.
  static final Expando<GpuStampPicture Function()> _makes = Expando();

  /// [stamp]'s picture: what the engine made it as ([carried], [meshed]),
  /// or its bytes handed over the first time it is asked for.
  static GpuStampPicture of(BrushStampImage stamp) =>
      _of[stamp] ??= _makes[stamp]?.call() ?? _handedUp(stamp);

  /// The stamp each one [carried] or [meshed] was made of.
  static final Expando<BrushStampImage> _madeOf = Expando();

  /// Lets go of [stamp]'s picture on the engine the app has, where the
  /// engine made it ([lifted], [carried], [meshed]), and of the picture of
  /// each stamp it was made of there, back to the first: how each is made
  /// stays ([_makes]), so a stamp asked for again is made again ([of]). A
  /// stamp whose bytes are here keeps what it has. One made of a mask lets
  /// go of the mask its coverage is kept as, where it names what that is
  /// kept for ([ofMask]'s `coverageKeptFor`) — a selection's erase: the
  /// selection's clip keeps how to make it again.
  ///
  /// 🗣️a-transform-box-that-ended-keeps-its-mask-and-pictures-alive (관제
  /// 2026-12-01 09:39 · 브러시/렌더링 11:36): ↩️「one made of a mask keeps
  /// what it has」 was ⓑ's reach, not a law — ⓑ measured the pictures the
  /// engine made; a mask stamp's picture is its mask, whose owner (the
  /// clip) had no way to let it go. 🔬A confirm kept one a cel: +76 MB of
  /// masks a confirm, 81.9 → 157.9 (S5_BA cut 352 · 218 cels, Surface Pro
  /// 11, 08:42 · 08:45) — 436 after two, each held by its cel's clip, which
  /// the records of the tiles it landed hold through the lift's making
  /// (11:41), through a save and the history emptied.
  ///
  /// 🗣️a-transform-box-that-ended-keeps-its-mask-and-pictures-alive ⓑ
  /// (관제 2026-12-01 07:40, 브러시/렌더링 07:57): 「확정이 끝난 스탬프의
  /// 그림은 놓고 만드는 법만 쥔다」. 🔬What a confirmed box's records kept on
  /// the engine was these pictures, all of it: 1,771.5 MB a confirm — the
  /// lifts 1,345.1, the warps 426.4 —, let go of by no rest, save or history
  /// clear (S5_BA cut 352 · 218 cels, Surface Pro 11, 07:21). Nothing on
  /// the engine they were made on asks for them again once landed: a redo
  /// puts the picture its step holds back, and a record lays its stamp
  /// again only on the next engine (`EngineTileLedger._makesAgain`), whose
  /// pictures are its own.
  ///
  /// ⛔NOT A STAMP SOMETHING LAYS AGAIN (브러시/렌더링 07:57 ②): the stamp
  /// tool's piece, whose bytes are here, is laid again by its 확정 and at
  /// every step of a drag — handed up again at each.
  static void letGo(BrushStampImage stamp) {
    if (_masks[stamp]?.coverageKeptFor case final keptFor?) {
      EngineSelectionMasks.letGo(keptFor);
    }
    for (
      BrushStampImage? one = stamp;
      one != null && _makes[one] != null;
      one = _madeOf[one]
    ) {
      _of[one] = null;
    }
  }

  /// Test seam: whether [stamp] has its picture on the engine the app has.
  @visibleForTesting
  static bool debugHolds(BrushStampImage stamp) => _of[stamp] != null;

  /// Test seam: whether [stamp] is made again as it was made ([_makes]) —
  /// holding what it was made of —, not handed up from its bytes.
  @visibleForTesting
  static bool debugMakesAgain(BrushStampImage stamp) => _makes[stamp] != null;

  static GpuStampPicture _handedUp(BrushStampImage stamp) {
    debugHandedUp += 1;
    return GpuStampPicture(
      appGpuEngine,
      stamp.rgba,
      stamp.width,
      stamp.height,
    );
  }

  /// Test seams: the stamps whose bytes were handed over, and the carried
  /// ones whose bytes were read back — the pin that a float carried over a
  /// posed row hands its picture up once, and that no step of the hand
  /// hands one up or reads one back.
  @visibleForTesting
  static int debugHandedUp = 0;
  @visibleForTesting
  static int debugReadBack = 0;

  /// [stamp] carried through [inverse] — a point of the output to [stamp]'s,
  /// the nine of a `ResampleTransform` — over an output [width] × [height],
  /// as [GpuStampLanding.carried] says: a stamp named [id] that is the
  /// engine's picture of the whole output, or of its [window]. It lands
  /// without its bytes ever coming here; what asks for them
  /// ([BrushStampImage.rgba]) reads them from the engine, once.
  ///
  /// 🗣️gpu-canonical-store ⑪ (관제 2026-11-10 18:14: 「자세 있음 … 선 =
  /// master 이하」) — 🔬a 26.7 MB stamp crossing a posed row on the CPU and
  /// coming up again was 87–112 ms of every step of the hand that carried
  /// it, main PC, 2026-11-11.
  static BrushStampImage carried(
    BrushStampImage stamp, {
    required String id,
    required List<double> inverse,
    required double radiusFloor,
    required GpuSampling sampling,
    required int width,
    required int height,
    (int, int, int, int)? window,
  }) {
    final through = List<double>.unmodifiable(inverse);
    final made = _made(
      () => appGpuStampLanding.carried(
        of(stamp),
        inverse: through,
        radiusFloor: radiusFloor,
        sampling: sampling,
        width: width,
        height: height,
        window: window,
      ),
      id: id,
    );
    _madeOf[made] = stamp;
    return made;
  }

  /// [stamp], its top-left pixel at [at] on the canvas, through a mesh as
  /// [GpuStampLanding.meshed] says: a stamp named [id] that is the engine's
  /// picture of [window] of the canvas, landed and read as [carried]'s.
  static BrushStampImage meshed(
    BrushStampImage stamp, {
    required String id,
    required (double, double) at,
    required int columns,
    required int rows,
    required List<double> source,
    required List<double> destination,
    required double radiusFloor,
    required GpuSampling sampling,
    required (int, int, int, int) window,
  }) {
    final rest = List<double>.unmodifiable(source);
    final dragged = List<double>.unmodifiable(destination);
    final made = _made(
      () => appGpuStampLanding.meshed(
        of(stamp),
        at: at,
        columns: columns,
        rows: rows,
        source: rest,
        destination: dragged,
        radiusFloor: radiusFloor,
        sampling: sampling,
        window: window,
      ),
      id: id,
    );
    _madeOf[made] = stamp;
    return made;
  }

  /// What a selection took off a cel on the engine
  /// ([GpuCelPixels.liftPicture]) — [picture] — as a stamp named [id],
  /// landed and read as [carried]'s, which [lift] takes again on the next
  /// engine: of the cel as it stood when it was taken, a value nothing
  /// writes after.
  ///
  /// ↩️The lift read its box back into bytes here and the float handed the
  /// same bytes up again as its picture — 🔬with the UI thread's GC the big
  /// buffers fed, a share of the 359–422 ms of the transform box's first
  /// press (S5_BA cut 352 · 62 rows × 36 frames, main PC, 11-19, board
  /// `lifting-a-cel-goes-gpu-cpu-gpu-and-zero-fills`). 🔬Kept on the
  /// engine, that press went 353 → 298 ms on a Surface Pro 11 (medians of
  /// five, the same 62 rows); 28 → 26 ms with six rows.
  static BrushStampImage lifted(
    GpuStampPicture picture, {
    required String id,
    required GpuStampPicture Function() lift,
  }) => _keptAs(picture, make: lift, id: id);

  /// [stamp]'s bytes, where the engine keeps it and makes it again
  /// ([lifted], [liftedLater], [carried], [meshed]), asked of the engine
  /// with no wait for the GPU here ([GpuStampPicture.toldPixels]) — and
  /// held here once told: what made it is let go of then, and the next
  /// engine is handed them up ([of]). One whose bytes are here already is
  /// left as it is. A read that fails leaves it as it was: made again as it
  /// was made, its bytes read where they are asked.
  ///
  /// 🗣️card whole-canvas-pixel-verbs-are-slow-on-a-5000-canvas ③
  /// (브러시/렌더링 2026-12-10): a cut piece outlives the cel it was cut
  /// from, and made again off that cel it held the cel's every tile for as
  /// long as it lived — so 픽셀 복사 read its bytes back at the press:
  /// 🔬68–192 ms of a copy's 105–244 on the desktop's VM, the press → the
  /// UI's answer 129–160 ms on a Surface Pro 11 (12-09, 5000² · F1). It
  /// holds its cel till they are told, and no longer.
  static void readAhead(BrushStampImage stamp) {
    final picture = _makes[stamp] == null ? null : _of[stamp];
    if (picture == null) {
      return;
    }
    _reading[stamp] = picture
        .toldPixels()
        .then((bytes) {
          _told[stamp] = bytes;
          // Taken in as its own, as a read here takes them ([_readBack]).
          stamp.rgba;
          _told[stamp] = null;
          _makes[stamp] = null;
        })
        .catchError((Object _) {}, test: (e) => e is GpuRefused);
  }

  /// [stamp]'s bytes for whoever reads them for itself, off the press that
  /// made it (a cut piece's preview, a copy going out to the other
  /// programs): as it holds them, once a read ahead of them is told
  /// ([readAhead]), and where it holds none asked of the engine here — told,
  /// and the stamp left as it was, no byte and no picture kept for having
  /// been read. Read where they are, waited for, where the engine refuses.
  static Future<Uint8List> rgbaOnceTold(BrushStampImage stamp) async {
    await _reading[stamp];
    if (_makes[stamp] == null || stamp.bytesHere > 0) {
      return stamp.rgba;
    }
    final held = _of[stamp] != null;
    try {
      return await of(stamp).toldPixels();
    } on GpuRefused {
      return stamp.rgba;
    } finally {
      if (!held) {
        letGo(stamp);
      }
    }
  }

  /// Each read ahead on its way ([readAhead]), ending as its bytes are
  /// taken in, or its read failed.
  static final Expando<Future<void>> _reading = Expando();

  /// The bytes each stamp read ahead was told ([readAhead]), as it takes
  /// them in.
  static final Expando<Uint8List> _told = Expando();

  /// [lifted] with no word from the GPU yet: a stamp named [id], the size
  /// of the [box] it was taken over, whose picture is the one the engine
  /// handed out as it took the lift ([GpuCelPixels.lifted]) — and which
  /// [lift] takes, waited for, where none was taken ([lifted] null), where
  /// the lift is told refused, and on the next engine.
  ///
  /// 🗣️opening-a-transform-box-holds-the-ui-over-half-a-second (브러시/렌더링
  /// 2026-11-25 ⓑ1): a lift that knows what it takes without asking the GPU
  /// whether it took any — every inked tile under it taken whole
  /// (`liftTakingWholeTiles`) — has nothing to wait for at the press.
  ///
  /// 🗣️the-first-stretch-of-a-box-waits-for-the-lift-to-answer (2026-11-26):
  /// NOR DOES WHAT ASKS FOR ITS PICTURE FIRST — a warp's first step, a
  /// landing: the engine laid it before them. ↩️The picture came with the
  /// GPU's word, and a step asked before it lifted again through [lift],
  /// waited for (🔬S5_BA cut 352 · 62 rows: the box's first read 914–923
  /// ms, 11-26 01:13).
  static BrushStampImage liftedLater(
    ({GpuStampPicture picture, Future<bool> took})? lifted, {
    required String id,
    required ({int left, int top, int width, int height}) box,
    required GpuStampPicture Function() lift,
  }) {
    final pictures = _of;
    return _withoutBytes(
      id: id,
      width: box.width,
      height: box.height,
      rgba: _readBack,
      keep: (made) {
        _makes[made] = lift;
        if (lifted == null) {
          return;
        }
        final (:picture, :took) = lifted;
        pictures[made] = picture;
        // A lift told refused leaves the picture to [lift], whose waited
        // door says why where it is asked.
        unawaited(
          took.catchError((Object _) {
            if (identical(pictures[made], picture)) {
              pictures[made] = null;
            }
            return false;
          }, test: (e) => e is GpuRefused),
        );
      },
    );
  }

  /// What [make] makes on the engine, as a stamp named [id] whose bytes are
  /// read from there the first time they are asked for — and which [make]
  /// makes again on the next engine ([_makes]): its numbers are its own
  /// from here, nothing writes them after.
  static BrushStampImage _made(
    GpuStampPicture Function() make, {
    required String id,
  }) => _keptAs(make(), make: make, id: id);

  /// [picture], which [make] made, as [_made] says.
  static BrushStampImage _keptAs(
    GpuStampPicture picture, {
    required GpuStampPicture Function() make,
    required String id,
  }) {
    return _withoutBytes(
      id: id,
      width: picture.width,
      height: picture.height,
      rgba: _readBack,
      keep: (made) {
        _of[made] = picture;
        _makes[made] = make;
      },
    );
  }

  /// The bytes of [made], a stamp kept on the engine, read back from there —
  /// what [lifted]'s, [liftedLater]'s and [_made]'s stamps answer the first
  /// time anything asks for their bytes.
  static Uint8List _readBack(BrushStampImage made) {
    if (_told[made] case final told?) {
      return told;
    }
    debugReadBack += 1;
    return of(made).pixels();
  }

  /// The stamps made of a mask rather than of a picture (stamp.rs
  /// `Source::Mask`), and what each is made of on the engine
  /// ([madeOfMask]).
  static final Expando<StampOfMask> _masks = Expando();

  /// A stamp named [id], [width] × [height], made of a mask: what
  /// [coverage] makes on the engine — on the engine the app has, as it asks
  /// —, laid under [paint], a pixel it covers at all taken wholly where
  /// [whole], else by its byte; [rgba] its bytes for what reads them here.
  /// A fill's pieces in their colour or under their gradient
  /// (`canvas_flood_fill.dart`), and a selection's erase
  /// (`selectionEraseDab`): the selection's own mask, laid by the eraser
  /// ([GpuStampLanding.landMask]). [coverageKeptFor] is what [coverage]'s
  /// mask is kept for ([EngineSelectionMasks.keptFor]), which [letGo] lets
  /// go of; null where the stamp keeps it. [heldHere] is how many bytes
  /// [coverage] holds here to make the mask again — a flood's piece keeps
  /// its share of the mask the CPU read; none where it is made of what
  /// something else holds and counts (an area's spelling, a selection's
  /// own mask) —, what a census counts the stamp by ([bytesHere]).
  /// [everywhere] where the coverage is every pixel of the stamp, whole: a
  /// landing that needs no byte of it asks for none.
  ///
  /// ↩️Till 2026-11-14 the erase was a picture: the CPU made the
  /// selection's mask, built an RGBA image of it and handed it up, at every
  /// lift and every cut that takes — as much work as the selection is large
  /// (board `a-selection-mask-is-built-on-the-cpu-at-every-move`). Till
  /// 2026-11-15 a fill's pieces were too, painted a pixel at a time — under
  /// a gradient at every frame it was dragged (board
  /// `a-gradient-fill-preview-paints-its-range-on-the-cpu-every-frame`).
  static BrushStampImage ofMask({
    required String id,
    required int width,
    required int height,
    required GpuMask Function() coverage,
    required Object? coverageKeptFor,
    int heldHere = 0,
    bool everywhere = false,
    required bool whole,
    required GpuPaint paint,
    required Uint8List Function() rgba,
  }) => _withoutBytes(
    id: id,
    width: width,
    height: height,
    rgba: (_) => rgba(),
    keep: (made) => _masks[made] = (
      coverage: coverage,
      coverageKeptFor: coverageKeptFor,
      heldHere: heldHere,
      everywhere: everywhere,
      whole: whole,
      paint: paint,
    ),
  );

  /// How many bytes are held here for [stamp] now, asked without reading
  /// any: its own where they are here ([BrushStampImage.bytesHere]), and
  /// what a stamp made of a mask keeps to make its coverage again
  /// ([ofMask]'s `heldHere`) — what a census counts a stamp by.
  ///
  /// 🔬F-627 (2026-12-02): a bucket's fill held for 확정 keeps a byte a
  /// pixel of each piece's box here — the flood's mask, cut — beside its
  /// mask on the engine. ↩️Counted by the stamp's size, four bytes a
  /// pixel of a picture never made here; by its own bytes alone, none.
  static int bytesHere(BrushStampImage stamp) =>
      stamp.bytesHere + (_masks[stamp]?.heldHere ?? 0);

  /// What [stamp] is made of on the engine if it is made of a mask
  /// ([ofMask]) — null where it is a picture ([of]).
  static StampOfMask? madeOfMask(BrushStampImage stamp) => _masks[stamp];

  /// A stamp named [id], [width] × [height], whose bytes [rgba] reads the
  /// first time anything asks for them, and what made it [keep]s — the one
  /// place a stamp is made without its bytes
  /// (`a_stamp_without_its_bytes_is_made_in_one_place_test`).
  static BrushStampImage _withoutBytes({
    required String id,
    required int width,
    required int height,
    required Uint8List Function(BrushStampImage made) rgba,
    required void Function(BrushStampImage made) keep,
  }) {
    late final BrushStampImage made;
    made = BrushStampImage.read(
      id: id,
      width: width,
      height: height,
      rgba: () => rgba(made),
    );
    keep(made);
    return made;
  }
}
