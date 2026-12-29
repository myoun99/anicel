import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart' show GpuFloods;
import 'package:anicel/src/models/brush_dab.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/brush_history_policy.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/dirty_region.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/pasteboard_bounds.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/shape_tool_options.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/services/brush_frame_edit_session_store.dart';
import 'package:anicel/src/services/brush_frame_editing_coordinator.dart';
import 'package:anicel/src/services/brush_frame_store.dart';
import 'package:anicel/src/services/canvas_flood_fill.dart';
import 'package:anicel/src/services/canvas_selection.dart';
import 'package:anicel/src/services/canvas_selection_region.dart';
import 'package:anicel/src/services/plain_line_region.dart';

import '../helpers/a_canvas_standing_on_a_frame.dart';
import '../helpers/a_fill_on_the_engine.dart';
import '../helpers/fill_pieces.dart';
import '../helpers/surface_rgba_in_place.dart';

void main() {
  opensTheEnginesScreens();
  const canvasSize = CanvasSize(width: 8, height: 8);

  /// A closed box outline (2,2)..(5,5) — interior = (3..4, 3..4).
  Set<(int, int)> boxOutline() => {
    for (var x = 2; x <= 5; x += 1) ...{(x, 2), (x, 5)},
    for (var y = 3; y <= 4; y += 1) ...{(2, y), (5, y)},
  };

  /// What a fill reads of a frame of one row whose [ink] pixels — off the
  /// canvas too — are opaque black.
  FillReads readsOf(Set<(int, int)> ink) => fillReadsOfRows([
    fillRow(
      celOfPixels(canvasSize, {
        for (final at in ink) at: const [0, 0, 0, 255],
      }),
    ),
  ], canvasSize: canvasSize);

  // What the flood itself encloses — its tolerance, its growth under the
  // line, its ramp, its gaps — is the engine kernel's, pinned beside it
  // (`kernels/flood/tests.rs`). Here: what a range of it is, and how it is
  // laid.
  group('a fill range laid', () {
    test('wraps the region as COLOR STAMP pieces — a region inside one tile '
        'is one, centred on it (R15-⑥: exact bytes, no tip-mask '
        'resampling)', () async {
      final dab = (await fillRangeAt(
        canvasSize: canvasSize,
        reads: readsOf(boxOutline()),
        point: CanvasPoint(x: 3, y: 3),
        options: const FloodFillOptions(expandPx: 0, antiAlias: false),
      ))!.dabsIn(0xFF3366CC).single;

      expect(dab.size, 2);
      expect(dab.center, CanvasPoint(x: 4, y: 4));
      expect(dab.color, 0xFF3366CC);
      expect(dab.opacity, 1);
      final stamp = dab.stamp!;
      expect((stamp.width, stamp.height), (2, 2));
      for (final (x, y) in [(3, 3), (4, 3), (3, 4), (4, 4)]) {
        expect(
          piecesRgbaAt([dab], x, y),
          [0x33, 0x66, 0xCC, 255],
          reason: 'fill color at full mask coverage, byte-exact',
        );
      }
    });

    // 🚨A free gone answers every other test here as one that frees: the
    // engine counts what a press made for the app until each is freed
    // (`GpuFloods.liveBytes`; mutants FD07 · FD27 · FD28 lived,
    // 2026-11-12).
    test('a fill leaves nothing of its own on the engine: the picture it '
        'read and each mask it finished are freed', () async {
      final before = GpuFloods.liveBytes;
      var read = 0;
      final (:drawn, :over) = readsOf(boxOutline());
      final range = await fillRangeAt(
        canvasSize: canvasSize,
        reads: (
          drawn: drawn,
          over: (box) {
            final picture = over(box);
            read = GpuFloods.liveBytes - before;
            return picture;
          },
        ),
        point: CanvasPoint(x: 3, y: 3),
      );

      expect(range, isNotNull, reason: '⛔premise: it flooded');
      expect(read, greaterThan(0), reason: '⛔premise: a picture is counted');
      expect(GpuFloods.liveBytes, before);
    });

    test('a seed off the canvas fills nothing, and reads no picture', () async {
      expect(
        await fillRangeAt(
          canvasSize: canvasSize,
          reads: (
            drawn: null,
            over: (_) => fail('nothing is pressed: nothing to read'),
          ),
          point: CanvasPoint(x: -1, y: 0),
        ),
        isNull,
      );
    });

    // Board `an-area-dab-costs-its-box`: every fill lands as stamp pieces
    // cut on the cel's tiles (the area's: `an_area_is_laid_where_it_reaches_
    // test.dart`).
    test('a ring\'s fill is four pieces — a whole tile empty in its middle '
        'carries nothing — and lays exactly the ring', () async {
      // Two outlines: a frame round the page, and a box whose inside holds
      // the whole of tile (1, 1) — so the fill between them is a ring with
      // a hole a tile wide.
      const canvas = CanvasSize(width: 320, height: 320);
      bool isInk(int x, int y) {
        bool outline(int from, int to) =>
            (x >= from && x <= to && (y == from || y == to)) ||
            (y >= from && y <= to && (x == from || x == to));
        return outline(10, 300) || outline(120, 264);
      }

      final pieces =
          (await fillRangeAt(
            canvasSize: canvas,
            reads: fillReadsOfRows([
              fillRow(
                celOfPixels(canvas, {
                  for (var y = 0; y < canvas.height; y += 1)
                    for (var x = 0; x < canvas.width; x += 1)
                      if (isInk(x, y)) (x, y): const [0, 0, 0, 255],
                }),
              ),
            ], canvasSize: canvas),
            point: CanvasPoint(x: 50.5, y: 50.5),
            options: const FloodFillOptions(expandPx: 0, antiAlias: false),
          ))?.dabsIn(0xFF336699) ??
          const [];
      expect(pieces, hasLength(4), reason: 'rows 0 and 2 whole, row 1 split');
      for (var y = 0; y < canvas.height; y += 1) {
        for (var x = 0; x < canvas.width; x += 1) {
          final inRing =
              x > 10 &&
              x < 300 &&
              y > 10 &&
              y < 300 &&
              !(x >= 120 && x <= 264 && y >= 120 && y <= 264);
          expect(
            piecesAlphaAt(pieces, x, y),
            inRing ? 255 : 0,
            reason: '($x, $y)',
          );
        }
      }
      for (final piece in pieces) {
        final landing = piece.stamp!.landingRect(piece.center);
        expect(
          landing.left >= 256 ||
              landing.rightExclusive <= 128 ||
              landing.bottomExclusive <= 128 ||
              landing.top >= 256,
          isTrue,
          reason: 'tile (1, 1) is all hole: no piece carries it',
        );
      }
    });

    // Which pixels a flood takes is the kernel's; that it is asked with the
    // fill's own knobs is pinned here — its growth and its ramp beside the
    // area's (an_area_is_finished_as_the_bucket_is_test.dart).
    group('is flooded by the fill\'s own', () {
      const page = CanvasSize(width: 32, height: 32);

      /// How far across a fill pressed at [at] reaches, on a page of
      /// [pixels].
      Future<int> across(
        Map<(int, int), List<int>> pixels,
        CanvasPoint at,
        FloodFillOptions options,
      ) async => piecesBox(
        (await fillRangeAt(
          canvasSize: page,
          reads: fillReadsOfRows([
            fillRow(celOfPixels(page, pixels)),
          ], canvasSize: page),
          point: at,
          options: options,
        ))!.dabsIn(0xFF3366CC),
      ).width;

      test('TOLERANCE: a faint wash over half the page fills with the '
          'clear half within it, and walls a fill that takes none', () async {
        final wash = {
          for (var y = 0; y < 32; y += 1)
            for (var x = 16; x < 32; x += 1) (x, y): const [0, 0, 0, 20],
        };
        Future<int> reach(int tolerance) => across(
          wash,
          CanvasPoint(x: 4, y: 4),
          FloodFillOptions(
            tolerance: tolerance,
            expandPx: 0,
            antiAlias: false,
          ),
        );

        expect(await reach(32), 32);
        expect(await reach(0), 16);
      });

      test('GAP CLOSE: a ring with a pixel out of its wall leaks a plain '
          'fill to the page\'s edge, and holds one that closes gaps', () async {
        const black = [0, 0, 0, 255];
        final ring = {
          for (var i = 8; i <= 24; i += 1) ...{
            (i, 8): black,
            (i, 24): black,
            (8, i): black,
            (24, i): black,
          },
        }..remove((8, 16));
        Future<int> reach(int gap) => across(
          ring,
          CanvasPoint(x: 16, y: 16),
          FloodFillOptions(gapClosePx: gap, expandPx: 0, antiAlias: false),
        );

        expect(await reach(0), 32);
        expect(await reach(3), lessThanOrEqualTo(16));
      });
    });

    group('Fill Beyond Canvas (pasteboard)', () {
      /// A box outline from ([left], [top]) to ([right], [bottom]).
      Set<(int, int)> boxFrom(int left, int top, int right, int bottom) => {
        for (var x = left; x <= right; x += 1) ...{(x, top), (x, bottom)},
        for (var y = top + 1; y < bottom; y += 1) ...{(left, y), (right, y)},
      };

      /// A closed box from (-3,2) to (4,5): walls cross the canvas's left
      /// edge; interior = x in [-2, 3], y in [3, 4].
      Set<(int, int)> boxAcrossLeftEdge() => boxFrom(-3, 2, 4, 5);

      const past = FloodFillOptions(
        expandPx: 0,
        antiAlias: false,
        extendBeyondCanvas: true,
      );

      test('a closed region crossing the canvas edge fills whole, off-canvas '
          'pixels included — of one picture', () async {
        final reads = readsOf(boxAcrossLeftEdge());
        final asked = <DirtyRegion>[];
        final dab = (await fillRangeAt(
          canvasSize: canvasSize,
          reads: (
            drawn: reads.drawn,
            over: (box) {
              asked.add(box);
              return reads.over(box);
            },
          ),
          point: CanvasPoint(x: 0, y: 3),
          options: past,
        ))!.dabsIn(0xFF3366CC).single;

        // Interior 6×2 at world (-2, 3) → center (1, 4). It crosses the
        // cel grid at x = 0, and a run of neighbouring tiles is ONE piece.
        final stamp = dab.stamp!;
        expect((stamp.width, stamp.height), (6, 2));
        expect(dab.center, CanvasPoint(x: 1, y: 4));
        expect(dab.size, 6);
        expect(asked, hasLength(1), reason: 'the canvas is not asked for too');
      });

      test('the same region WITHOUT the option clips at the canvas edge '
          '(default boundary unchanged)', () async {
        final dab = (await fillRangeAt(
          canvasSize: canvasSize,
          reads: readsOf(boxAcrossLeftEdge()),
          point: CanvasPoint(x: 0, y: 3),
          options: const FloodFillOptions(expandPx: 0, antiAlias: false),
        ))!.dabsIn(0xFF3366CC).single;

        // Canvas boundary is the wall: interior x in [0, 3] only.
        expect((dab.stamp!.width, dab.stamp!.height), (4, 2));
        expect(dab.center, CanvasPoint(x: 2, y: 4));
      });

      // 🗣️F-747 (유저 2026-12-23): 「캔버스 밖까지 안둘러쌓여있어도 칠
      // 가능하게」, and how far (12-24): 「페이스트보드 끝까지」. ↩️It was
      // refused, and a notice said why; then it filled to the canvas's edge.
      group('a region nothing closes past the canvas', () {
        // Two legs down past the canvas's bottom edge, open below.
        final legs = {
          for (var x = 2; x <= 5; x += 1) (x, 2),
          for (var y = 3; y <= 11; y += 1) ...{(2, y), (5, y)},
        };

        Future<List<BrushDab>> pressed(
          Set<(int, int)> ink, {
          required double x,
          required double y,
        }) async =>
            (await fillRangeAt(
              canvasSize: canvasSize,
              reads: readsOf(ink),
              point: CanvasPoint(x: x, y: y),
              options: past,
            ))?.dabsIn(0xFF3366CC) ??
            const [];

        // The pasteboard of an 8 × 8 canvas.
        const pasteboard = (left: -8, top: -8, width: 24, height: 24);

        test('fills to the pasteboard\'s end, on the canvas and past it, '
            'wherever in it it is pressed', () async {
          for (final (x, y) in [(3.0, 5.0), (0.0, 0.0), (3.0, 14.0), (-7.0, 9.0)]) {
            final all = await pressed(legs, x: x, y: y);
            expect(piecesBox(all), pasteboard, reason: 'pressed at $x, $y');
            for (var y = -8; y < 16; y += 1) {
              for (var x = -8; x < 16; x += 1) {
                expect(
                  piecesRgbaAt(all, x, y),
                  legs.contains((x, y)) ? [0, 0, 0, 0] : [0x33, 0x66, 0xCC, 255],
                  reason: 'at ($x, $y)',
                );
              }
            }
          }
        });

        test('with nothing drawn fills the pasteboard', () async {
          for (final (x, y) in [(3.0, 3.0), (3.0, 9.0), (-8.0, -8.0)]) {
            expect(
              piecesBox(await pressed(const {}, x: x, y: y)),
              pasteboard,
            );
          }
        });

        test('fills nothing where it is pressed past the pasteboard', () async {
          for (final (x, y) in [(3.0, 16.0), (-9.0, 3.0)]) {
            expect(await pressed(legs, x: x, y: y), isEmpty);
            expect(await pressed(const {}, x: x, y: y), isEmpty);
          }
        });

        test('closed past it, pressed past it, fills whole', () async {
          final closed = {...legs, for (var x = 2; x <= 5; x += 1) (x, 12)};
          for (final y in [5.0, 9.0]) {
            expect(
              piecesBox(await pressed(closed, x: 3, y: y)),
              (left: 3, top: 3, width: 2, height: 9),
              reason: 'pressed at $y',
            );
          }
        });
      });

      test('what is drawn is told by its tiles, and not as the whole page '
          'it lies on', () {
        const page = CanvasSize(width: 1024, height: 1024);
        final reads = fillReadsOfRows([
          fillRow(
            celOfPixels(page, {
              for (final at in boxAcrossLeftEdge()) at: const [0, 0, 0, 255],
            }),
          ),
        ], canvasSize: page);
        expect(
          reads.drawn,
          DirtyRegion(
            left: -128,
            top: 0,
            rightExclusive: 128,
            bottomExclusive: 128,
          ),
        );
      });

      test('it reads what is drawn under its wall and a ring round it, '
          'once', () async {
        const size = CanvasSize(width: 4000, height: 3000);
        DirtyRegion box(int left, int top, int right, int bottom) =>
            DirtyRegion(
              left: left,
              top: top,
              rightExclusive: right,
              bottomExclusive: bottom,
            );
        const off = FloodFillOptions(expandPx: 0, antiAlias: false);
        for (final (name, drawn, options, read) in [
          ('nothing drawn: the pixel pressed', null, past, box(30, 30, 31, 31)),
          ('all of it on the canvas', box(9, 9, 90, 90), past, box(7, 7, 92, 92)),
          (
            'a box across the left edge',
            box(-40, 10, 60, 50),
            past,
            box(-42, 8, 62, 52),
          ),
          (
            'the same, the option off: as far as the canvas',
            box(-40, 10, 60, 50),
            off,
            box(0, 8, 62, 52),
          ),
          (
            'the same, its gaps closed and grown',
            box(-40, 10, 60, 50),
            past.copyWith(gapClosePx: 4, expandPx: 5),
            box(-55, -5, 75, 65),
          ),
          (
            'more than one buffer holds: a ring round the canvas',
            box(-4000, -3000, 8000, 6000),
            past,
            box(-1024, -1024, 5024, 4024),
          ),
          (
            'as far out, and small',
            box(-3990, 10, 100, 60),
            past,
            box(-3992, 8, 102, 62),
          ),
        ]) {
          final asked = <DirtyRegion>[];
          final range = await fillRangeAt(
            canvasSize: size,
            reads: (
              drawn: drawn,
              over: (over) {
                asked.add(over);
                return null;
              },
            ),
            point: CanvasPoint(x: 30, y: 30),
            options: options,
          );
          expect(range, isNull, reason: 'no picture to read');
          expect(asked, [read], reason: name);
        }
      });

      test('and where that is more than one buffer holds, it fills no '
          'farther than it read', () async {
        const size = CanvasSize(width: 4000, height: 3000);
        final range = (await fillRangeAt(
          canvasSize: size,
          reads: fillReadsOfRows([
            fillRow(
              celOfPixels(size, {
                for (final at in [(-3900, -2900), (7900, 5900)])
                  at: const [0, 0, 0, 255],
              }),
            ),
          ], canvasSize: size),
          point: CanvasPoint(x: 30, y: 30),
          options: past,
        ))!;
        expect(
          range.region.reach,
          DirtyRegion(
            left: -1024,
            top: -1024,
            rightExclusive: 5024,
            bottomExclusive: 4024,
          ),
        );
      });

      // The flood reads what is drawn and a ring round it (`_readUnder`): a
      // region whose finish or closed gap reaches past its line still reads
      // as closed.
      test('a grow, its ramp and a closed gap do not open a closed '
          'region', () async {
        for (final (name, ink, options) in [
          (
            'grown and softened',
            boxFrom(-3, 2, 4, 5),
            const FloodFillOptions(
              // Its ramp ends a pixel short of the pasteboard's wall.
              expandPx: 4,
              antiAlias: true,
              extendBeyondCanvas: true,
            ),
          ),
          (
            'a gap in its line out there',
            boxFrom(-6, 0, 6, 8).difference(const {(-6, 4)}),
            const FloodFillOptions(
              gapClosePx: 2,
              expandPx: 0,
              antiAlias: false,
              extendBeyondCanvas: true,
            ),
          ),
        ]) {
          final dabs = (await fillRangeAt(
            canvasSize: canvasSize,
            reads: readsOf(ink),
            point: CanvasPoint(x: 1, y: 3),
            options: options,
          ))!.dabsIn(0xFF3366CC);
          expect(piecesAlphaAt(dabs, -2, 3), 255, reason: name);
          expect(piecesAlphaAt(dabs, -8, 15), 0, reason: '$name: not out');
        }
      });

      test('🚨I-160 「연속 채우기」: ranges joined lay as one', () {
        FillRange square(int left) => FillRange.over(
          FloodFillRegion(
            left: left,
            top: 0,
            width: 2,
            height: 2,
            mask: Uint8List(4)..fillRange(0, 4, 255),
          ),
        );

        final both = square(0).joining(square(6));
        expect(both.covers(CanvasPoint(x: 1, y: 1)), isTrue);
        expect(both.covers(CanvasPoint(x: 7, y: 1)), isTrue);
        expect(both.covers(CanvasPoint(x: 4, y: 1)), isFalse);
        final region = both.region;
        expect((region.left, region.width, region.height), (0, 8, 2));
        expect(
          [for (var x = 0; x < 8; x += 1) region.mask[x]],
          [255, 255, 0, 0, 0, 0, 255, 255],
          reason: 'both laid, and nothing between them',
        );

      });

      test('an open tap WITHOUT the option floods to the canvas\'s '
          'wall', () async {
        final dab = (await fillRangeAt(
          canvasSize: canvasSize,
          reads: readsOf(const {}),
          point: CanvasPoint(x: 3, y: 3),
          options: const FloodFillOptions(expandPx: 0, antiAlias: false),
        ))!.dabsIn(0xFF3366CC).single;

        expect((dab.stamp!.width, dab.stamp!.height), (8, 8));
      });

      /// 🚨I-109: the wall is the pasteboard's in use — at 1.5x the 8 × 8
      /// canvas's stands 2 past each edge, x in [-2, 10).
      group('at the pasteboard\'s size', () {
        Future<List<BrushDab>> fill(
          Set<(int, int)> ink, {
          required CanvasPoint at,
          required PasteboardReach reach,
        }) async =>
            (await fillRangeAt(
              canvasSize: canvasSize,
              reads: readsOf(ink),
              point: at,
              options: past,
              pasteboardReach: reach,
            ))?.dabsIn(0xFF3366CC) ??
            const [];

        // 🚨EACH side by itself: a box open past one wall floods to that
        // wall alone (mutants FD09–FD11 lived on the left side's pin,
        // 2026-11-12), and fills up to it — ↩️refused as open till F-747.
        for (final (side, ink, at, box) in [
          (
            'left',
            boxFrom(-3, 2, 4, 5),
            CanvasPoint(x: 0, y: 3),
            (left: -2, top: 3, width: 6, height: 2),
          ),
          (
            'top',
            boxFrom(2, -3, 5, 4),
            CanvasPoint(x: 3, y: 0),
            (left: 3, top: -2, width: 2, height: 6),
          ),
          (
            'right',
            boxFrom(3, 2, 10, 5),
            CanvasPoint(x: 7, y: 3),
            (left: 4, top: 3, width: 6, height: 2),
          ),
          (
            'bottom',
            boxFrom(2, 3, 5, 10),
            CanvasPoint(x: 3, y: 7),
            (left: 3, top: 4, width: 2, height: 6),
          ),
        ]) {
          test('a box whose wall stands past the pasteboard\'s on the $side '
              'fills up to that', () async {
            final dabs = await fill(
              ink,
              at: at,
              reach: PasteboardReach.quarter,
            );
            expect(piecesBox(dabs), box);
          });
        }

        test('off, the fill beyond the canvas is the fill inside '
            'it', () async {
          final dab = (await fill(
            const {},
            at: CanvasPoint(x: 3, y: 3),
            reach: PasteboardReach.none,
          )).single;
          expect((dab.stamp!.width, dab.stamp!.height), (8, 8));
        });
      });
    });

    test(
      'committed through the stroke funnel the mask lands 1:1 unattenuated',
      () async {
        // The parity pin: hardness=1, opacity/flow=1 and dab size = mask
        // size must reproduce the region EXACTLY on the committed surface —
        // no falloff, no resampling drift.
        final dabs =
            (await fillRangeAt(
              canvasSize: canvasSize,
              reads: readsOf(boxOutline()),
              point: CanvasPoint(x: 3, y: 3),
              options: const FloodFillOptions(expandPx: 0, antiAlias: false),
            ))?.dabsIn(0xFF3366CC) ??
            const [];

        final coordinator = BrushFrameEditingCoordinator(
          initialFrameKey: const BrushFrameKey(
            projectId: ProjectId('project'),
            trackId: TrackId('track'),
            cutId: CutId('cut'),
            layerId: LayerId('fill'),
            pictureId: PictureId.first(FrameId('fill-frame')),
          ),
          frameStore: BrushFrameStore(),
          sessionStore: BrushFrameEditSessionStore(
            canvasSize: canvasSize,
            tileSize: 128,
          ),
          historyPolicy: const BrushHistoryPolicy(),
        );
        coordinator.commitSourceStroke(sourceDabs: dabs);

        final committed = coordinator.frameStore.bakedSurfaceOrNull(
          coordinator.activeFrameKey,
        )!;

        for (var y = 0; y < 8; y += 1) {
          for (var x = 0; x < 8; x += 1) {
            final inside = x >= 3 && x <= 4 && y >= 3 && y <= 4;
            expect(
              surfaceRgbaInPlace(committed, x, y),
              inside ? 0x3366CCFF : 0,
              reason: 'pixel ($x, $y)',
            );
          }
        }
      },
    );
  });

  // What the shape tool lays without the brush (I-69): its fill is one
  // outline — the group below — and its plain line an area of many pieces
  // with a hole in the middle.
  group('buildRegionFillDabs', () {
    // A rectangle (10,10)–(40,30) drawn six wide: the band runs three
    // either side of the trace.
    CanvasSelectionRegion ring() => plainLineRegion(
      points: [
        CanvasPoint(x: 10, y: 10),
        CanvasPoint(x: 40, y: 10),
        CanvasPoint(x: 40, y: 30),
        CanvasPoint(x: 10, y: 30),
      ],
      closed: true,
      width: 6,
      corners: ShapeCorners.sharp,
    )!;

    test('an area of many pieces is laid as ONE: whole across where they '
        'meet, and its hole stays a hole', () {
      final dabs = buildRegionFillDabs(
        region: ring(),
        color: 0xFF3366CC,
        antiAlias: false,
      );

      // Along the top band, from the corner piece on one side across both
      // ends of the side's own box to the corner piece on the other.
      for (var x = 7; x <= 42; x += 1) {
        expect(piecesAlphaAt(dabs, x, 7), 255, reason: 'the outer row at $x');
        expect(piecesAlphaAt(dabs, x, 12), 255, reason: 'the inner row at $x');
      }
      expect(piecesAlphaAt(dabs, 6, 10), 0, reason: 'three wide and no more');
      expect(piecesAlphaAt(dabs, 25, 13), 0, reason: 'the hole begins');
      expect(piecesAlphaAt(dabs, 25, 20), 0, reason: 'the hole');
      expect({for (final piece in dabs) piece.color}, {0xFF3366CC});
    });

    test('the edge is softened once, round the whole area — a join inside '
        'it is not an edge', () {
      final dabs = buildRegionFillDabs(
        region: ring(),
        color: 0xFF000000,
        antiAlias: true,
      );

      for (var x = 8; x <= 41; x += 1) {
        expect(piecesAlphaAt(dabs, x, 9), 255, reason: 'in the band at $x');
        expect(piecesAlphaAt(dabs, x, 10), 255, reason: 'in the band at $x');
      }
      expect(
        piecesAlphaAt(dabs, 25, 7),
        inExclusiveRange(0, 255),
        reason: 'an edge',
      );
      expect(piecesAlphaAt(dabs, 25, 12), inExclusiveRange(0, 255));
    });

    test('an area that covers no pixel lays nothing', () {
      // A sliver between two rows of pixel centres.
      final dabs = buildRegionFillDabs(
        region: CanvasSelectionRegion.shape(
          CanvasSelectionShape.rect(left: 0, top: 0.6, right: 10, bottom: 1.4),
        ),
        color: 0xFF000000,
        antiAlias: true,
      );
      expect(dabs, isEmpty);
    });
  });

  /// A shape fill: one outline, filled as the fill tool lays it.
  List<BrushDab> shapeFill({
    required CanvasSelectionShape shape,
    required int color,
    double opacity = 1.0,
    bool antiAlias = true,
  }) => buildRegionFillDabs(
    region: CanvasSelectionRegion.shape(shape),
    color: color,
    opacity: opacity,
    antiAlias: antiAlias,
  );

  group('a shape fill', () {
    test('fills the outline with the colour, corners and all', () {
      // 유저 확정: 올가미 채우기는 A — 내부에 뭐가 있든 채운다. There is no
      // picture in this test at all, which is the point: a shape fill has
      // no seed, no tolerance and nothing to read.
      final dabs = shapeFill(
        shape: CanvasSelectionShape.rect(
          left: 10,
          top: 10,
          right: 40,
          bottom: 30,
        ),
        color: 0xFF3366CC,
        antiAlias: false,
      );
      expect(piecesAlphaAt(dabs, 25, 20), 255, reason: 'the middle');
      expect(
        piecesAlphaAt(dabs, 11, 11),
        255,
        reason: 'a corner is inside a box',
      );
      expect(piecesAlphaAt(dabs, 5, 20), 0, reason: 'outside stays out');
      expect(piecesRgbaAt(dabs, 13, 10)[0], anyOf(0, 0x33));
      expect({for (final piece in dabs) piece.color}, {0xFF3366CC});
    });

    // TP1: 유저 — "필 툴도 불투명도 설정하면 그거대로 채워지게".
    test('the fill carries an opacity, and defaults to full', () {
      // The coverage MASK is untouched by opacity — a half-opaque fill is
      // still the same shape. What carries it is the dab, because the
      // stroke funnel multiplies a stamp dab by `BrushDab.opacity`; that
      // multiply is why the cut stamp had to hard-code 1 before every tool
      // had a field of its own.
      final shape = CanvasSelectionShape.rect(
        left: 0,
        top: 0,
        right: 10,
        bottom: 10,
      );
      const antiAlias = false;
      final full = shapeFill(
        shape: shape,
        color: 0xFF000000,
        antiAlias: antiAlias,
      );
      expect({for (final piece in full) piece.opacity}, {1.0},
          reason: 'unasked is unchanged');

      final half = shapeFill(
        shape: shape,
        color: 0xFF000000,
        opacity: 0.5,
        antiAlias: antiAlias,
      );
      expect({for (final piece in half) piece.opacity}, {0.5});
      expect(
        piecesAlphaAt(half, 5, 5),
        piecesAlphaAt(full, 5, 5),
        reason: 'the mask is the shape, not the strength',
      );
    });

    test('the ellipse loses the box corners it was drawn in', () {
      final dabs = shapeFill(
        shape: CanvasSelectionShape.ellipse(
          left: 0,
          top: 0,
          right: 60,
          bottom: 60,
        ),
        color: 0xFF000000,
        antiAlias: false,
      );
      expect(piecesAlphaAt(dabs, 30, 30), 255);
      expect(piecesAlphaAt(dabs, 2, 2), 0);
    });

    test('an outline enclosing nothing fills nothing', () {
      // Three collinear points have no area — the same rule that makes a
      // lasso dragged in a straight line cut nothing.
      final dabs = shapeFill(
        shape: CanvasSelectionShape([
          CanvasPoint(x: 0, y: 0),
          CanvasPoint(x: 10, y: 0),
          CanvasPoint(x: 20, y: 0),
        ]),
        color: 0xFF000000,
      );
      expect(dabs, isEmpty);
    });

    test('anti-alias softens the edge and leaves the inside alone', () {
      // 유저 확정 ②: AA follows the fill, on by default. It is the SAME
      // post-pass the flood uses — that is why it needed no rasterizer.
      final shape = CanvasSelectionShape.rect(
        left: 10,
        top: 10,
        right: 40,
        bottom: 30,
      );
      final hard = shapeFill(
        shape: shape,
        color: 0xFF000000,
        antiAlias: false,
      );
      final soft = shapeFill(
        shape: shape,
        color: 0xFF000000,
        antiAlias: true,
      );
      expect(piecesAlphaAt(hard, 10, 20), 255);
      expect(piecesAlphaAt(soft, 10, 20), lessThan(255));
      expect(piecesAlphaAt(soft, 10, 20), greaterThan(0));
      expect(piecesAlphaAt(soft, 25, 20), 255, reason: 'only the edge softens');
    });
  });
}
