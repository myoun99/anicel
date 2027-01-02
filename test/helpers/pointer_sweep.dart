import 'dart:io';
import 'dart:typed_data';

import 'package:anicel/src/services/brush_preset_file_service.dart';
import 'package:anicel/src/services/brush_tip_library_service.dart';
import 'package:anicel/src/ui/brush/brush_stroke_preview.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/theme/app_theme.dart';
import 'package:anicel/src/ui/widgets/app_icon_button.dart';
import 'package:anicel/src/ui/widgets/app_scrollbar.dart';
import 'package:anicel/src/ui/widgets/press_face.dart';
import 'package:anicel/src/ui/widgets/rail_glyph_button.dart';
import 'package:anicel/src/ui/widgets/static_raster.dart';
import 'package:anicel/src/ui/widgets/still_raster.dart';
import 'package:flutter/foundation.dart' show mapEquals;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart' show MouseTrackerAnnotation;
import 'package:flutter_test/flutter_test.dart';

import 'app_faces.dart';
import 'looks_hidden.dart';
import 'project_scratch_folder.dart';
import 'settle_async.dart';
import 'test_window.dart';
import 'until_the_brushes_land.dart';

/// On the real workspace, a pointer going onto ANY control of any panel
/// leaves every still region drawn from its image — what it lights is laid on
/// a sheet, or stands on a layer of its own (`LiveSheet`) — and what it
/// lights is SEEN there: nothing opaque stands between a look and the sheet
/// it is laid on ([hiddenLooks]), and a button and a scrollbar's thumb change
/// where they stand.
///
/// 🚨EVERY CONTROL THE PAGE HOLDS, not a list of them: what answers a mouse
/// is read off the page itself, panel after panel, so a control added to one
/// is held to the same from its first day. ↩️Each was passed over by its
/// name — the onion skin's numbers, the palette's places, the brushes, the
/// wells (cards an-ink-well-repaints-its-material-for-a-hover-it-lays-no-
/// ink-for, 2026-11-25, and a-hover-in-a-capsule-or-a-dock-takes-the-
/// regions-image-again) — and 🔬the first pass over all of them found six
/// kinds no list held (2027-01-02): the washes on the sheets of paper, the
/// edges pulled inside a dock, the caret beside a button, a tool setting's
/// action, a list's rows, the conte's pluses. The first reading of what each
/// of them lights found every button of a lane's row dark, and the docked
/// transport's: their looks lay on the dock's sheet, under the row's ground;
/// and the first time it was laid on a newer trunk, the letter after a
/// lane's last key, a button since that morning.
///
/// ↩️Nine files read a part of the page each, a page built for every test of
/// them: the strips, the tool column, the capsules, a panel's sill, the tabs,
/// the timeline's bar and its header, the scrollbars, the rows. What each of
/// them caught broken this catches (2027-01-02: 20 breaks, one at a time).
///
/// 🚨ONE FRAME A CONTROL, and one picture of the page at rest for all of
/// them: a test's file keeps a landing waiting, and the page is over a
/// thousand controls. ↩️Two frames and a picture before and after each, all
/// in one test: 🔬nine and a half minutes of it on the busy trunk's machine
/// (관제 2027-01-02). Its tests are a part of the page each, in files that
/// run beside each other (`a_pointer_over_any_control_…_test`).
class PointerSweep {
  PointerSweep._(this.tester, this.mouse);

  final WidgetTester tester;
  final TestGesture mouse;

  static const _capture = ValueKey<String>('pointer-sweep-capture');
  static const _size = Size(1600, 1000);

  /// Where a pointer is on no control: the canvas.
  static const away = Offset(800, 500);

  /// Draws the regions from their images, in the app's own faces: for the
  /// `main` of each of its tests.
  ///
  /// 🚨IN THE APP'S OWN FACES: what is counted of a light is the part of a
  /// face its words leave to its hover, and in the test font a word is a
  /// block — an onion skin's number a block ten pixels a side in a face
  /// fourteen by sixteen, its hover the two or three rows over and under it.
  /// Which of the two was the platform's rasteriser's to say: 27 pixels on
  /// Windows, 18 on Linux, the line between them at 19.5 — bundle PR 1506's
  /// one red (2026-11-30, card bundle-pr-1506-a-dock-onion-test-leaves-an-
  /// engine-screen-on-linux; the engine's screen that test left was its
  /// body failing midway). The app's faces are what the app draws, on
  /// every platform: its pages wear the app's theme (`buildAppTheme`), which
  /// names them, and the faces are loaded ([loadTheAppFaces]).
  static void register() {
    setUpAll(loadTheAppFaces);
    setUp(() {
      StillRaster.debugCachePaysOverride = true;
      StaticRaster.debugCapturePaysOverride = false;
    });
    tearDown(() {
      StillRaster.debugCachePaysOverride = null;
      StaticRaster.debugCapturePaysOverride = null;
    });
  }

  /// The page with the app's own brushes, on temp files — under FLUTTER_TEST
  /// the library loads from nothing and is empty — and a mouse beside it.
  static Future<PointerSweep> ofTheApp(WidgetTester tester) async {
    openTestWindow(tester, _size);
    final directory = (await tester.runAsync(
      () => Directory.systemTemp.createTemp('presets'),
    ))!;
    deleteAfterSessionEnds(directory);
    await tester.pumpWidget(
      RepaintBoundary(
        key: _capture,
        child: MaterialApp(
          theme: buildAppTheme(),
          home: HomePage(
            presetFileService: BrushPresetFileService(
              filePath: '${directory.path}/brush_presets.json',
            ),
            tipLibraryService: BrushTipLibraryService(
              directoryPath: '${directory.path}/tips',
            ),
          ),
        ),
      ),
    );
    await untilTheBrushesLand(tester);
    // A device of its own: a helper that opens a list by hovering it brings
    // the tester's own mouse, and leaves it there.
    final mouse = TestGesture(
      dispatcher: tester.sendEventToBinding,
      kind: PointerDeviceKind.mouse,
      pointer: tester.nextPointer,
      device: 2,
    );
    await mouse.addPointer(location: away);
    addTearDown(mouse.removePointer);
    return PointerSweep._(tester, mouse);
  }

  /// What was passed over already: a control is passed over where it is seen
  /// first.
  final Set<RenderObject> _read = Set<RenderObject>.identity();

  final Map<String, int> _passed = <String, int>{};
  final List<String> _taking = <String>[];
  final List<String> _takenOnce = <String>[];
  final Set<String> _hidden = <String>{};
  final Set<String> _held = <String>{};
  final List<String> _dark = <String>[];
  int _lit = 0;

  /// Passes what the page holds now by, for a test of what it opens next:
  /// the page as it opens is a test's own.
  void leaveWhatStands() => _targets();

  /// A pointer onto every control the page holds and has not been passed
  /// over on, one after another: the page as [shown] names it.
  Future<void> over(String shown) async {
    await mouse.moveTo(away);
    await _untilThePicturesLand();
    await untilStill();
    _hidden.addAll({
      for (final MapEntry(key: face, value: covers) in hiddenLooks().entries)
        '${named(face)}: under ${covers.join(', ')}',
    });
    _held.addAll(_heldForNothing());
    final targets = {
      for (final target in _targets())
        if (_spotsOver(target) case final spots when spots.isNotEmpty)
          target: spots,
    };
    _passed[shown] = targets.length;
    final rest = targets.isEmpty ? null : await shotOf(Offset.zero & _size);
    for (final MapEntry(key: target, value: spots) in targets.entries) {
      await _passOver(target, spots, shown, rest!);
    }
    await mouse.moveTo(_at = away);
    await frames(2);
  }

  /// What the passes found: nothing — of [targets] controls and more, [lit]
  /// of them and more buttons or thumbs that light.
  void expectClean({required int targets, required int lit}) {
    printOnFailure('$_passed, $_lit lit');
    expect(_hidden, isEmpty, reason: 'a look is seen over what lies under it');
    expect(_taking, isEmpty, reason: 'a region is taken again for no pointer');
    expect(
      _takenOnce.length,
      lessThan(5),
      reason: 'a region is taken for the first pointer on it: more than the '
          'pictures that land as the pointer goes — $_takenOnce',
    );
    expect(_held, isEmpty, reason: 'an image holds what it shows');
    expect(_dark, isEmpty, reason: 'a hover is seen where it stands');
    expect(_lit, greaterThan(lit), reason: '⛔premise: the buttons were lit');
    expect(
      _passed.values.fold(0, (sum, count) => sum + count),
      greaterThan(targets),
      reason: '⛔premise: the panels were passed over — $_passed',
    );
  }

  Future<void> frames(int count) async {
    for (var i = 0; i < count; i += 1) {
      tester.binding.scheduleFrame();
      await tester.pump(const Duration(milliseconds: 16));
    }
  }

  /// The regions the app draws from an image at rest: all but the canvas's
  /// dock, and the looks of a sheet, which are what a pointer turns.
  static Iterable<RenderStillRaster> stillRegions() =>
      StillRaster.census.where(
        (region) =>
            region.attached &&
            region.debugLabel != 'looks' &&
            region.debugLabel != 'dock:center',
      );

  /// How many images the regions of each name have taken ([stillRegions]).
  static Map<String, int> _imagesTaken() => {
    for (final MapEntry(key: name, value: taken)
        in StillRaster.censusTakenByRegion.entries)
      if (name != 'looks' && name != 'dock:center') name: taken.takes,
  };

  /// Until what the page asked for has landed — every brush's stroke, and
  /// then till no region is taken again for a while: each picture lands by
  /// itself, turns of the machine's clock after its row, and takes the
  /// region it is in again, which is no pointer's doing.
  Future<void> _untilThePicturesLand() async {
    final landed = await settleAsync(
      tester,
      () => find
          .byType(BrushStrokePreview)
          .evaluate()
          .every(
            (row) => find
                .descendant(
                  of: find.byElementPredicate((e) => identical(e, row)),
                  matching: find.byType(RawImage),
                )
                .evaluate()
                .isNotEmpty,
          ),
    );
    expect(landed, isTrue, reason: '⛔premise: the brushes\' strokes landed');
    for (var i = 0; i < 40; i += 1) {
      final before = _imagesTaken();
      await lendBothClocks(tester, rounds: 8);
      if (mapEquals(_imagesTaken(), before)) {
        return;
      }
    }
  }

  /// Frames until every region is drawn from its image.
  Future<void> untilStill() async {
    List<String> moving() => [
      for (final region in stillRegions())
        if (!region.debugDrawnFromImage) region.debugLabel,
    ];
    for (var i = 0; i < 90 && moving().isNotEmpty; i += 1) {
      await frames(1);
    }
    expect(moving(), isEmpty, reason: '⛔premise: the page came to rest');
  }

  Future<void> press(Finder control) async {
    await tester.ensureVisible(control.first);
    await tester.pumpAndSettle();
    await tester.tap(control.first);
    await tester.pumpAndSettle();
  }

  static Finder keyed(String key) => find.byKey(ValueKey<String>(key));

  static String keyOf(Widget widget) => switch (widget.key) {
    ValueKey<String>(:final value) => value,
    _ => '',
  };

  static RenderStillRaster? regionOf(RenderObject box) {
    for (var above = box.parent; above != null; above = above.parent) {
      if (above is RenderStillRaster) {
        return above;
      }
    }
    return null;
  }

  /// The names over [box], the nearest first — what a failure tells.
  static String named(RenderObject box) {
    final names = <String>[];
    (box.debugCreator as DebugCreator?)?.element.visitAncestorElements((
      above,
    ) {
      if (keyOf(above.widget) case final name when name.isNotEmpty) {
        names.add(name);
      }
      return names.length < 2;
    });
    return names.join(' in ');
  }

  static AppScrollbar _barOf(RenderAppScrollbarThumb thumb) =>
      (thumb.debugCreator! as DebugCreator).element
          .findAncestorWidgetOfExactType<AppScrollbar>()!;

  /// Everything on the page a mouse is told to, but what was read before.
  List<RenderBox> _targets() {
    final found = <RenderBox>[];
    void walk(RenderObject node) {
      if (node is RenderBox &&
          (node is MouseTrackerAnnotation || node is RenderAppScrollbarThumb) &&
          node.hasSize &&
          !node.size.isEmpty &&
          _read.add(node)) {
        found.add(node);
      }
      node.visitChildren(walk);
    }

    walk(tester.binding.renderViews.first);
    return found;
  }

  /// Where in [box] the pointer goes: its middle, and across one that holds
  /// more than a control — a sheet's spots answer one region between them.
  static List<Offset> _spotsOf(Rect box) => [
    box.center,
    if (box.width > 60 && box.height > 60)
      for (final (x, y) in const [
        (0.1, 0.1),
        (0.2, 0.3),
        (0.3, 0.5),
        (0.5, 0.7),
        (0.7, 0.9),
        (0.9, 0.6),
        (0.8, 0.2),
      ])
        box.topLeft + Offset(box.width * x, box.height * y),
  ];

  bool _isReachedAt(RenderBox target, Offset place) =>
      (Offset.zero & _size).contains(place) &&
      tester
          .hitTestOnBinding(place)
          .path
          .any(
            (hit) =>
                identical(hit.target, target) ||
                target is RenderAppScrollbarThumb &&
                    identical(hit.target, target.parent),
          );

  /// Where the pointer goes over [target], none where it comes to none of it
  /// — behind another, or scrolled out: as [_spotsOf] has it, where its
  /// middle is reached, and where it answers only where it paints — the
  /// layer of the conte's handles, laid over the whole panel — the first
  /// place that does. ↩️Its middle alone was asked, and the handles were
  /// passed by (till 2027-01-02).
  List<Offset> _spotsOver(RenderBox target) {
    if (!target.attached || regionOf(target) == null) {
      return const [];
    }
    final box = placeOf(target);
    if (_isReachedAt(target, box.center)) {
      return _spotsOf(box);
    }
    bool answers(Offset place) => target.hitTest(
      BoxHitTestResult(),
      position: target.globalToLocal(place),
    );
    if (answers(box.center)) {
      return const [];
    }
    for (var y = box.top + 4; y < box.bottom; y += 8) {
      for (var x = box.left + 1; x < box.right; x += 2) {
        final place = Offset(x, y);
        if (answers(place) && _isReachedAt(target, place)) {
          return [place];
        }
      }
    }
    return const [];
  }

  static Rect placeOf(RenderBox box) =>
      box.localToGlobal(Offset.zero) & box.size;

  /// The picture of [box], on whole pixels inside it.
  Future<PageShot> shotOf(Rect box) async {
    final at = Rect.fromLTRB(
      box.left.ceilToDouble(),
      box.top.ceilToDouble(),
      box.right.floorToDouble(),
      box.bottom.floorToDouble(),
    );
    final page = tester
        .renderObject<RenderRepaintBoundary>(find.byKey(_capture))
        .debugLayer! as OffsetLayer;
    late ByteData data;
    await tester.runAsync(() async {
      final image = await page.toImage(at);
      data = (await image.toByteData())!;
      image.dispose();
    });
    return PageShot._(at, data.buffer.asUint8List());
  }

  /// A pointer onto [target], at each of [spots]: no region is taken again,
  /// and its hover is seen ([_light]) against the page at [rest].
  Future<void> _passOver(
    RenderBox target,
    List<Offset> spots,
    String shown,
    PageShot rest,
  ) async {
    for (final (i, spot) in spots.indexed) {
      for (final region in await _takenGoingTo(spot)) {
        _taking.add(
          '$shown: $region, at $spot on ${named(target)}, or as the pointer '
          'left the one before',
        );
      }
      if (i == 0) {
        await _light(target, shown, rest);
      }
    }
  }

  Offset _at = away;

  /// The regions taken again for the pointer going on [to] from where it is.
  ///
  /// 🚨IT GOES THERE AGAIN where one was, from where it was before: a picture
  /// landing in that frame — a brush's stroke, a word, a cut's — takes its
  /// region once, and a hover every time. One that takes it for its first
  /// pointer alone is told by how many there are ([_takenOnce]): 🔬every row
  /// took an image of nothing so, six to ten of them in a test, where up to
  /// two pictures landed (2027-01-02).
  Future<Set<String>> _takenGoingTo(Offset to) async {
    final from = _at;
    _at = to;
    var taken = await _takenIn(1, to);
    _takenOnce.addAll([for (final region in taken) '$region, at $to']);
    for (var again = 0; again < 5 && taken.isNotEmpty; again += 1) {
      await mouse.moveTo(from);
      await frames(3);
      await untilStill();
      taken = await _takenIn(3, to);
    }
    return taken;
  }

  Future<Set<String>> _takenIn(int count, Offset to) async {
    final taken = <String>{};
    final before = _imagesTaken();
    await mouse.moveTo(to);
    for (var i = 0; i < count; i += 1) {
      await frames(1);
      taken.addAll([
        for (final region in stillRegions())
          if (!region.debugDrawnFromImage) region.debugLabel,
      ]);
    }
    if (taken.isNotEmpty) {
      await untilStill();
    }
    return taken..addAll([
      for (final MapEntry(key: name, value: takes) in _imagesTaken().entries)
        if (takes != before[name]) name,
    ]);
  }

  /// The hover of [target], under the pointer, is seen where it stands: a
  /// button's state layer across its face, a scrollbar's thumb in its other
  /// colour. Not read of a plate: what stands on it may cover it whole — a
  /// swatch's colour, a brush's own fill (🗣️유저 2026-11-25, 「선택된 칸만
  /// 호버가 숨는다」) — and [hiddenLooks] has its sheet's half.
  Future<void> _light(RenderBox target, String shown, PageShot rest) async {
    // A dead face shows no hover, nor one covered by what stands on it —
    // nor the thumb of a bar that takes no press.
    final lights = switch (target) {
      RenderAppScrollbarThumb() => _barOf(target).enabled,
      RenderRailGlyphFace() || RenderIconButtonPressFace() => switch (target
          as PressFace) {
        final face =>
          face.onPress != null &&
              face.debugState.hovered &&
              face.debugStateLayer?.color != null,
      },
      _ => false,
    };
    if (!lights) {
      return;
    }
    if (target is RenderAppScrollbarThumb) {
      // Its colour turns in a moment of its own.
      await tester.pump(const Duration(milliseconds: 300));
    }
    _lit += 1;
    final box = placeOf(target);
    final share = (await shotOf(box)).changedFrom(rest);
    if (share < 1 / 4) {
      _dark.add(
        '$shown: ${(share * 100).round()} % of ${named(target)}, '
        '${box.width.round()} by ${box.height.round()}',
      );
    }
  }

  /// What a region's image holds for nothing: a capsule's or a strip's own
  /// ground, which is painted around it — an image of one colour, as large
  /// as the region — and a rail's dock past half over its own size. A
  /// picture painted after the tab strip in the dock's own picture reaches
  /// the whole dock: only its piece over the strip stays above it, in a part
  /// of its own (`_Strata._lay`). ↩️Before 11-25 all of it did, a part the
  /// dock's size.
  Set<String> _heldForNothing() {
    final held = <String>{};
    final ratio = tester.view.devicePixelRatio;
    const most = 1.5;
    for (final region in stillRegions()) {
      final pixels = region.size * ratio;
      if (region.debugLabel.startsWith('dock:rail-') &&
          region.rasterBytes >
              pixels.width.ceil() * pixels.height.ceil() * 4 * most) {
        held.add('${region.debugLabel}: ${region.rasterBytes} bytes of $pixels');
      }
      if (!region.debugLabel.startsWith('capsule:') &&
          !region.debugLabel.startsWith('strip:')) {
        continue;
      }
      void walk(RenderObject node) {
        if (node is RenderStillRaster) {
          return;
        }
        if (node is RenderBox && node.hasSize && node.size == region.size) {
          if (coverOf(node) case final ground?) {
            held.add('${region.debugLabel}: $ground');
          }
        }
        node.visitChildren(walk);
      }

      region.visitChildren(walk);
    }
    return held;
  }
}

/// A part of the page as it was drawn, [at] whole pixels of it.
class PageShot {
  const PageShot._(this.at, this._bytes);

  final Rect at;
  final Uint8List _bytes;

  /// How much of it is another than in [whole], which holds it: 0 none, 1
  /// all.
  double changedFrom(PageShot whole) {
    final wide = at.width.toInt();
    final tall = at.height.toInt();
    final row = whole.at.width.toInt();
    final left = (at.left - whole.at.left).toInt();
    final top = (at.top - whole.at.top).toInt();
    var changed = 0;
    for (var y = 0; y < tall; y += 1) {
      for (var x = 0; x < wide; x += 1) {
        final its = (y * wide + x) * 4;
        final was = ((top + y) * row + left + x) * 4;
        if ((_bytes[its] - whole._bytes[was]).abs() > 2 ||
            (_bytes[its + 1] - whole._bytes[was + 1]).abs() > 2 ||
            (_bytes[its + 2] - whole._bytes[was + 2]).abs() > 2) {
          changed += 1;
        }
      }
    }
    return changed / (wide * tall);
  }
}
