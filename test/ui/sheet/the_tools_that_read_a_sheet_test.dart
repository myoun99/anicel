import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut_piece.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/sheet_marks.dart';
import 'package:anicel/src/models/sheet_paint_layer.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/services/canvas_flood_fill.dart';
import 'package:anicel/src/services/canvas_read_source.dart';
import 'package:anicel/src/services/canvas_selection_region.dart';
import 'package:anicel/src/services/canvas_selection_shape.dart';
import 'package:anicel/src/ui/brush/brush_tool_state.dart';
import 'package:anicel/src/ui/canvas/active_stroke_overlay.dart';
import 'package:anicel/src/ui/sheet/sheet_colours.dart';
import 'package:anicel/src/ui/sheet/sheet_cut.dart';
import 'package:anicel/src/ui/sheet/sheet_fill.dart';
import 'package:anicel/src/ui/sheet/sheet_image_cache.dart';
import 'package:anicel/src/ui/sheet/sheet_marks_seat.dart';
import 'package:anicel/src/ui/sheet/sheet_reads.dart';
import 'package:anicel/src/ui/sheet/sheet_windows.dart';

import '../../helpers/a_canvas_standing_on_a_frame.dart';
import '../../helpers/a_fill_on_the_engine.dart';
import '../../helpers/cel_text_fixture.dart' show textOf;

/// 🗣️유저 2026-12-30 (sheets-ink-takes-the-canvas-tools-Q2): 「페인트는
/// 참조가 표시면 모두에서고 레이어면 직접 그린 잉크만 포함 … 밖에서는
/// 표시면 표시대로하고 레이어면 그림칸의 안쪽으로 새어들어가진 않도록
/// 경계지키는정도」.
///
/// A paper 40 by 20: a box on its left half kept at two pixels to a unit,
/// one on its right half at one, a printed rule across it at y 10, and a
/// picture in the right half's upper right corner.
void main() {
  opensTheEnginesScreens();
  const paper = Rect.fromLTWH(100, 50, 40, 20);
  const picture = Rect.fromLTRB(130, 50, 140, 58);

  BrushFrameKey keyOf(String cel) => BrushFrameKey(
    projectId: const ProjectId('p'),
    trackId: const TrackId('t'),
    cutId: const CutId('c'),
    layerId: LayerId(cel),
    pictureId: const PictureId.first(FrameId('f')),
  );
  final left = SheetInkWindow(
    id: 'left',
    key: keyOf('left'),
    placement: const SheetInkPlacement(
      window: Rect.fromLTWH(100, 50, 20, 20),
      scale: 2,
      // Its surface begins somewhere in the cel.
      origin: Offset(6, 4),
    ),
  );
  final right = SheetInkWindow(
    id: 'right',
    key: keyOf('right'),
    placement: const SheetInkPlacement(
      window: Rect.fromLTWH(120, 50, 20, 20),
      scale: 1,
    ),
  );

  SheetPictureWindow pictureWindow() {
    final overlay = ActiveStrokeOverlayModel();
    addTearDown(overlay.dispose);
    return SheetPictureWindow(
      id: 'picture',
      key: keyOf('picture'),
      picture: (
        picture: const SheetPicture(
          SheetPaintLayer.picture,
          slot: picture,
          frame: picture,
          cutId: 'c',
          pictureFrame: 0,
        ),
        canvas: [
          picture.topLeft,
          picture.topRight,
          picture.bottomRight,
          picture.bottomLeft,
        ],
        canvasToPaper: Matrix4.translationValues(130, 50, 0),
      ),
      placement: null,
      overlay: overlay,
    );
  }

  /// The ink of the two boxes, at each one's own pixels.
  BitmapSurface inkOf(
    SheetWindow window,
    Map<String, Set<(int, int)>> inked,
  ) => celOfPixels(const CanvasSize(width: 60, height: 60), {
    for (final at in inked[window.id] ?? const <(int, int)>{})
      at: const [200, 0, 0, 255],
  });

  /// The paper with its rule.
  final ruled = (
    paper: paper,
    of: 'ruled',
    prints: (ui.Canvas canvas, double scale) => canvas.drawRect(
      Rect.fromLTWH(0, 10 * scale, 40 * scale, scale),
      Paint()..color = const ui.Color(0xFF000000),
    ),
  );

  /// Whether a fill pressed at paper point [press] of [from] takes a paper
  /// point.
  Future<bool Function(Offset paper)> fill(
    Offset press, {
    required CanvasReadSource source,
    SheetInkWindow? from,
    Map<String, Set<(int, int)>> inked = const {},
    bool withPicture = false,
    bool pastTheCanvas = false,
  }) async {
    final window = from ?? left;
    final at = window.placement.pixelOf(press);
    final range = await sheetFillRange(
      (
        from: window,
        point: CanvasPoint(x: at.dx, y: at.dy),
        paper: ruled,
      ),
      cels: (
        windows: [left, right, if (withPicture) pictureWindow()],
        celOf: (window) => inkOf(window, inked),
        photoFiles: null,
      ),
      options: FloodFillOptions(
        expandPx: 0,
        antiAlias: false,
        source: source,
        extendBeyondCanvas: pastTheCanvas,
      ),
      opacity: 1,
    );
    return (at) {
      final pixel = window.placement.pixelOf(at);
      return range!.region.covers(pixel.dx.floor(), pixel.dy.floor());
    };
  }

  test('read as shown, it stops at a printed rule and goes on into the next '
      'box — over the whole paper, no further', () async {
    final takes = await fill(
      const Offset(105, 55),
      source: CanvasReadSource.display,
    );
    expect(takes(const Offset(100.5, 50.5)), isTrue, reason: 'the corner');
    expect(takes(const Offset(135, 55)), isTrue, reason: 'the next box');
    expect(takes(const Offset(105, 60.5)), isFalse, reason: 'the rule');
    expect(takes(const Offset(105, 65)), isFalse, reason: 'past the rule');
    expect(takes(const Offset(99.5, 55)), isFalse, reason: 'off the paper');
    expect(takes(const Offset(140.5, 55)), isFalse, reason: 'off the paper');
  });

  test('read as the layer, it goes over what is printed and stops at ink — '
      'the next box\'s too', () async {
    final takes = await fill(
      const Offset(105, 55),
      source: CanvasReadSource.layer,
      inked: {
        // The right box's own pixels: a line down it at x 130 of the paper.
        'right': {for (var y = 0; y < 20; y += 1) (10, y)},
      },
    );
    expect(takes(const Offset(105, 60.5)), isTrue, reason: 'the rule');
    expect(takes(const Offset(105, 65)), isTrue, reason: 'past the rule');
    expect(takes(const Offset(125, 55)), isTrue, reason: 'the next box');
    expect(takes(const Offset(130.5, 55)), isFalse, reason: 'its ink');
    expect(takes(const Offset(135, 55)), isFalse, reason: 'past its ink');
  });

  test('read as shown, ink stops it as well', () async {
    final takes = await fill(
      const Offset(105, 55),
      source: CanvasReadSource.display,
      inked: {
        'right': {for (var y = 0; y < 20; y += 1) (10, y)},
      },
    );
    expect(takes(const Offset(125, 55)), isTrue);
    expect(takes(const Offset(135, 55)), isFalse);
  });

  test('with 「캔버스 밖」 on it goes round no line that crosses the whole '
      'paper: there is nothing past the edge to go round by', () async {
    for (final source in CanvasReadSource.values) {
      final takes = await fill(
        const Offset(105, 55),
        source: source,
        pastTheCanvas: true,
        inked: {
          'right': {for (var y = 0; y < 20; y += 1) (10, y)},
        },
      );
      expect(takes(const Offset(125, 55)), isTrue, reason: '$source');
      expect(takes(const Offset(135, 55)), isFalse, reason: '$source');
    }
  });

  test('read as the layer, a picture\'s edge walls it, pressed on blank '
      'paper or on ink of any colour', () async {
    for (final inked in [
      <String, Set<(int, int)>>{},
      {
        // Ink all over the right box, the picture's place among it.
        'right': {
          for (var y = 0; y < 20; y += 1)
            for (var x = 0; x < 20; x += 1) (x, y),
        },
      },
    ]) {
      final takes = await fill(
        const Offset(125, 65),
        from: right,
        source: CanvasReadSource.layer,
        inked: inked,
        withPicture: true,
      );
      expect(takes(const Offset(125, 52)), isTrue, reason: 'beside it');
      expect(takes(const Offset(135, 65)), isTrue, reason: 'under it');
      expect(takes(const Offset(135, 54)), isFalse, reason: 'in it: $inked');
    }
  });

  test('ink a box keeps past what it shows stops nothing', () async {
    final takes = await fill(
      const Offset(105, 55),
      source: CanvasReadSource.layer,
      inked: {
        // The left cel's pixels past its box's right edge (6 + 40).
        'left': {for (var y = 0; y < 60; y += 1) (50, y)},
      },
    );
    expect(takes(const Offset(122.5, 55)), isTrue);
    expect(takes(const Offset(135, 55)), isTrue);
  });

  test('a fill with 「캔버스 밖」 on still ends at the paper\'s edge',
      () async {
    final range = await sheetFillRange(
      (
        from: left,
        point: CanvasPoint(x: 16, y: 14),
        paper: (paper: paper, of: 'blank', prints: (_, _) {}),
      ),
      cels: (
        windows: [left, right],
        celOf: (window) => inkOf(window, const {}),
        photoFiles: null,
      ),
      options: const FloodFillOptions(expandPx: 0, extendBeyondCanvas: true),
      opacity: 1,
    );
    final region = range!.region;
    expect(region.covers(6, 4), isTrue, reason: 'the paper\'s corner');
    expect(region.covers(85, 43), isTrue, reason: 'the opposite one');
    expect(
      [
        region.covers(5, 4),
        region.covers(6, 3),
        region.covers(86, 43),
        region.covers(85, 44),
      ],
      everyElement(isFalse),
      reason: 'two pixels to a unit, and not a pixel past the paper',
    );
  });

  for (final source in CanvasReadSource.values) {
    test('a cut over two boxes has the ink of both — and the letters, read '
        'as shown alone: ${source.name}', () async {
      const size = CanvasSize(width: 60, height: 60);
      final letters = celOfPixels(size, {
        for (var x = 10; x < 14; x += 1) (x, 5): const [0, 0, 200, 255],
      });
      final ink = inkOf(right, {
        'right': {(5, 5)},
      });
      final cels = {
        left: inkOf(left, {
          'left': {(36, 14)},
        }),
        right: ink.withTexts([textOf(1, plate: letters.tiles)]),
      };
      CutPiece? piece;
      final cut = sheetCutOf(
        _Seat(
          cels,
          tool: BrushToolState.defaults.copyWith(cutSource: source),
          paper: ruled,
        ),
        CanvasSelectionRegion.shape(
          CanvasSelectionShape.rect(left: 110, top: 52, right: 138, bottom: 59),
        ),
        begunAt: const Offset(110, 52),
        hand: (cut) => piece = cut,
      )!;
      await cut.ahead((_) {});
      cut.step();

      // The blue of the letters, and the red of each box: ten units and a
      // half from one to the other, two pixels to a unit.
      final image = piece!.image;
      var blue = false;
      final red = <int>[];
      for (var at = 0; at < image.rgba.length; at += 4) {
        final [r, _, b, a] = image.rgba.sublist(at, at + 4);
        final column = at ~/ 4 % image.width;
        if (a > 127 && b > r + 100) blue = true;
        if (a > 127 && r > b + 100) red.add(column);
      }
      red.sort();
      expect(red.last - red.first, 21, reason: 'the ink of the two');
      expect(blue, source == CanvasReadSource.display);
    });
  }

  // 🗣️유저 2026-12-30 (sheets-ink-takes-the-canvas-tools-Q3): 「스포이트는
  // 설정대로 표시/레이어에 맞춰서. 표시는 말한대로 보이는색그대로, 레이어는
  // 잉크만」.
  group('the eyedropper', () {
    const inkArgb = 0xFFC80000;
    late SheetColours colours;
    late int drawn;
    late Object printed;
    late Color rule;
    setUp(() {
      colours = SheetColours();
      drawn = 0;
      printed = 'ruled';
      rule = const Color(0xFF000000);
    });

    int? take(Offset at, CanvasReadSource source) => colours.at(
      at,
      source: source,
      reads: (
        windows: () => throw StateError('its cels say them'),
        papers: () => [
          (
            paper: paper,
            of: printed,
            prints: (canvas, scale) {
              drawn += 1;
              canvas
                ..drawRect(
                  Rect.fromLTWH(0, 0, 40 * scale, 20 * scale),
                  Paint()..color = const Color(0xFFFFFFFF),
                )
                ..drawRect(
                  Rect.fromLTWH(0, 10 * scale, 40 * scale, scale),
                  Paint()..color = rule,
                );
            },
          ),
        ],
        windowsMeeting: (_) => fail('no reading asks where a thing lands'),
        fillOnPicture: (_, _, _) async => null,
        // Tells what it was asked: the canvas point, and how it is read.
        colourOnPicture: (_, point, source) =>
            point.x.floor() * 100 + point.y.floor() * 10 + source.index,
        cutOnPicture: (_, _, {required takeWhatItCuts}) => null,
      ),
      cels: (
        windows: [left, right, pictureWindow()],
        celOf: (window) => inkOf(window, {
          // Ink at x 125, y 60.5 of the paper — on the rule.
          'right': {(5, 10)},
        }),
        photoFiles: null,
      ),
    );

    /// [take]n once the paper is read.
    Future<int?> taken(Offset at, CanvasReadSource source) async {
      final now = take(at, source);
      await colours.coming;
      return now ?? take(at, source);
    }

    test('as shown, it takes what is printed, and the ink over it', () async {
      const shown = CanvasReadSource.display;
      expect(await taken(const Offset(105, 55), shown), 0xFFFFFFFF);
      expect(await taken(const Offset(105, 60.5), shown), 0xFF000000);
      expect(await taken(const Offset(125.5, 60.5), shown), inkArgb);
      expect(await taken(const Offset(99, 55), shown), isNull);
    });

    test('of the layer, it takes the ink alone', () async {
      const layer = CanvasReadSource.layer;
      expect(await taken(const Offset(105, 60.5), layer), isNull);
      expect(await taken(const Offset(125.5, 60.5), layer), inkArgb);
      expect(drawn, 0, reason: 'nothing printed was read for it');
    });

    test('in a picture it is the canvas\'s own, by the same source',
        () async {
      for (final source in CanvasReadSource.values) {
        expect(
          await taken(const Offset(133.5, 54.5), source),
          3 * 100 + 4 * 10 + source.index,
        );
      }
    });

    test('a paper is drawn once, till it prints anything else or is '
        'forgotten', () async {
      const at = Offset(105, 60.5);
      const shown = CanvasReadSource.display;
      await taken(at, shown);
      await taken(const Offset(105, 55), shown);
      expect(drawn, 1);

      rule = const Color(0xFF00FF00);
      printed = 'another';
      expect(take(at, shown), isNull, reason: 'not the paper as it was');
      expect(await taken(at, shown), 0xFF00FF00);
      expect(drawn, 2);

      rule = const Color(0xFF0000FF);
      colours.forget();
      expect(await taken(at, shown), 0xFF0000FF);
      expect(drawn, 3);
    });

    test('🚨a paper forgotten on its way is not what the next asking is '
        'answered with, though the two show the same', () async {
      const at = Offset(105, 60.5);
      const shown = CanvasReadSource.display;
      expect(take(at, shown), isNull);
      final first = colours.coming!;

      colours.forget();
      rule = const Color(0xFF0000FF);
      expect(take(at, shown), isNull);
      final next = colours.coming!;
      await Future.wait([first, next]);

      expect(drawn, 2);
      expect(take(at, shown), 0xFF0000FF);
      expect(colours.coming, isNull);
    });
  });
}

/// A sheet of [cels] on [paper], with [tool] in hand.
final class _Seat implements SheetMarksSeat {
  _Seat(this.cels, {required this.tool, required SheetPaperShown paper})
    : reads = (
        windows: () => [...cels.keys],
        windowsMeeting: (_) => fail('a cut lands nowhere'),
        papers: () => [paper],
        fillOnPicture: (_, _, _) async => null,
        colourOnPicture: (_, _, _) => null,
        cutOnPicture: (_, _, {required takeWhatItCuts}) => null,
      );

  final Map<SheetWindow, BitmapSurface> cels;

  @override
  final BrushToolState tool;

  @override
  final SheetReads reads;

  @override
  List<SheetWindow> get fillWindows => [...cels.keys];

  @override
  BitmapSurface celOf(SheetWindow window) => cels[window]!;

  @override
  SheetImageLookup? get photoFiles => null;

  @override
  Object? noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
