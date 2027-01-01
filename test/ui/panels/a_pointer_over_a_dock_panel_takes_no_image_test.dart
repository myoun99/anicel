import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/services/brush_preset_file_service.dart';
import 'package:anicel/src/services/brush_tip_library_service.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/panels/tool_size_preset_panel.dart';
import 'package:anicel/src/ui/theme/app_theme.dart';
import 'package:anicel/src/ui/widgets/face_well.dart';
import 'package:anicel/src/ui/widgets/group_tab.dart';
import 'package:anicel/src/ui/widgets/pill_strip.dart';
import 'package:anicel/src/ui/widgets/setting_source_button.dart';
import 'package:anicel/src/ui/widgets/static_raster.dart';
import 'package:anicel/src/ui/widgets/still_raster.dart';

import '../../helpers/app_faces.dart';
import '../../helpers/named_finders.dart';
import '../../helpers/project_scratch_folder.dart';
import '../../helpers/rail_group_button.dart';
import '../../helpers/until_the_brushes_land.dart';

/// Card an-ink-well-repaints-its-material-for-a-hover-it-lays-no-ink-for
/// (2026-11-25), on the real workspace: a dock's panel stands on a sheet
/// that paints the dock's ground (`EditorPanelTabs`, `LiveSheet.ground`),
/// and its clear plates lay their hover on it — so a pointer going onto
/// each onion skin number, size preset and palette place leaves the dock
/// drawn from its image. ↩️Each was an InkWell, whose highlight had a
/// Material paint again: the dock's image taken again at every one.
///
/// And every well (`FaceWell`): a brush group's tab, a pill of a strip, a
/// setting's source (card a-hover-in-a-capsule-or-a-dock-takes-the-regions-
/// image-again-Q3, 유저 2026-11-26: 「채움까지 불빛 층에」). ↩️Until 2027-01-02
/// each took the dock's image as the pointer came onto it and as it left.
const _capture = ValueKey<String>('dock-panel-capture');
const _size = Size(1600, 1000);
const _away = Offset(800, 500);

void main() {
  // 🚨IN THE APP'S OWN FACES: what [lights] counts is the part of a face
  // its words leave to its hover, and in the test font a word is a block —
  // an onion skin's number a block ten pixels a side in a face fourteen
  // by sixteen, its hover the two or three rows over and under it. Which
  // of the two was the platform's rasteriser's to say: 27 pixels on
  // Windows, 18 on Linux, the line between them at 19.5 — bundle PR 1506's
  // one red (2026-11-30, card bundle-pr-1506-a-dock-onion-test-leaves-an-
  // engine-screen-on-linux; the engine's screen that test left was its
  // body failing midway). The app's faces are what the app draws, on
  // every platform: its pages wear the app's theme (`buildAppTheme`), which
  // names them, and the faces are loaded (`loadTheAppFaces`).
  setUpAll(loadTheAppFaces);

  setUp(() {
    StillRaster.debugCachePaysOverride = true;
    StaticRaster.debugCapturePaysOverride = false;
  });

  tearDown(() {
    StillRaster.debugCachePaysOverride = null;
    StaticRaster.debugCapturePaysOverride = null;
  });

  Future<void> frames(WidgetTester tester, int count) async {
    for (var i = 0; i < count; i += 1) {
      tester.binding.scheduleFrame();
      await tester.pump(const Duration(milliseconds: 16));
    }
  }

  Future<void> openPalette(WidgetTester tester) async {
    final color = find.byKey(const ValueKey<String>('tool-color-button'));
    await tester.ensureVisible(color);
    await tester.pumpAndSettle();
    await tester.tap(color);
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey<String>('panel-tab-color-palette')),
    );
    await tester.pumpAndSettle();
  }

  /// The page with the onion skin panel open — and the colour palette's
  /// too, where [palette].
  ///
  /// ⚠️Each is passed over in the layout it is opened in alone: with the
  /// palette's dock open too, the onion's dock let a hover go by without
  /// taking an image even where the numbers were the InkWells that took one
  /// each (mutant run, 2026-11-25) — a pin there pins nothing.
  Future<TestGesture> pumpPage(
    WidgetTester tester, {
    bool palette = false,
  }) async {
    await tester.binding.setSurfaceSize(_size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      RepaintBoundary(
        key: _capture,
        child: MaterialApp(theme: buildAppTheme(), home: const HomePage()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(railGroupButton('rail-R4'));
    await tester.pumpAndSettle();
    final onion = find.byKey(const ValueKey<String>('panel-tab-onion-skin'));
    await tester.ensureVisible(onion);
    await tester.pumpAndSettle();
    await tester.tap(onion);
    await tester.pumpAndSettle();
    if (palette) {
      await openPalette(tester);
    }
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: _away);
    addTearDown(mouse.removePointer);
    await frames(tester, 60);
    return mouse;
  }

  RenderStillRaster regionOf(RenderObject box) {
    for (var above = box.parent; above != null; above = above.parent) {
      if (above is RenderStillRaster) {
        return above;
      }
    }
    throw StateError('$box stands in no still region');
  }

  Future<Uint8List> shot(WidgetTester tester) async {
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(_capture),
    );
    late ByteData data;
    await tester.runAsync(() async {
      final image = await boundary.toImage();
      data = (await image.toByteData())!;
      image.dispose();
    });
    return data.buffer.asUint8List();
  }

  int changedIn(Rect box, Uint8List a, Uint8List b) {
    var changed = 0;
    for (var y = box.top.ceil(); y < box.bottom.floor(); y += 1) {
      for (var x = box.left.ceil(); x < box.right.floor(); x += 1) {
        final i = (y * _size.width.toInt() + x) * 4;
        if ((a[i] - b[i]).abs() > 2 ||
            (a[i + 1] - b[i + 1]).abs() > 2 ||
            (a[i + 2] - b[i + 2]).abs() > 2) {
          changed += 1;
        }
      }
    }
    return changed;
  }

  String keyOf(Widget widget) => switch (widget.key) {
    ValueKey<String>(:final value) => value,
    _ => '',
  };

  /// What of [found] is on screen.
  List<RenderBox> shownOf(Finder found) => [
    for (final element in found.evaluate())
      if (element.renderObject case final RenderBox box
          when box.attached &&
              (Offset.zero & _size).contains(
                box.localToGlobal(box.size.center(Offset.zero)),
              ))
        box,
  ];

  /// What is on screen of what [wanted] names by its key.
  List<RenderBox> plates(
    WidgetTester tester,
    bool Function(String key) wanted,
  ) => shownOf(find.byWidgetPredicate((widget) => wanted(keyOf(widget))));

  /// The wells a dock shows within itself — not one scrolled out of it.
  List<RenderBox> wellsShown() => [
    for (final well in shownOf(find.byType(FaceWell)))
      if (regionOf(well) case final region
          when region.debugLabel.startsWith('dock:') &&
              (region.localToGlobal(Offset.zero) & region.size).contains(
                well.localToGlobal(well.size.center(Offset.zero)),
              ))
        well,
  ];

  /// Each of [boxes] with the pointer on it leaves its dock drawn from its
  /// image, and the pointer gone, the dock has taken none again.
  Future<void> passOver(
    WidgetTester tester,
    TestGesture mouse,
    List<RenderBox> boxes,
  ) async {
    for (final box in boxes) {
      final region = regionOf(box);
      final before = region.debugCaptureCount;
      await mouse.moveTo(box.localToGlobal(box.size.center(Offset.zero)));
      await frames(tester, 3);
      expect(
        region.debugDrawnFromImage,
        isTrue,
        reason: '${region.debugLabel}, on ${box.localToGlobal(Offset.zero)}',
      );
      await mouse.moveTo(_away);
      await frames(tester, 30);
      expect(
        region.debugCaptureCount,
        before,
        reason: '${region.debugLabel}, at ${box.localToGlobal(Offset.zero)}',
      );
    }
  }

  /// The hover of [face] is seen where it stands.
  Future<void> lights(
    WidgetTester tester,
    TestGesture mouse,
    RenderBox face,
  ) async {
    final box = face.localToGlobal(Offset.zero) & face.size;
    final rest = await shot(tester);
    await mouse.moveTo(box.center);
    await frames(tester, 3);
    final lit = await shot(tester);
    final inside = box.deflate(2);
    expect(
      changedIn(inside, rest, lit),
      // A face lights but for its words, set in the app's faces (the head
      // of `main`): 🔬on Windows 85 % of an onion skin's number, 88 % of a
      // brush, 95 % of a size preset (2026-11-30). ↩️The line was a sixth
      // of the inside, set by a number in the test font — a block that
      // left its hover a quarter.
      greaterThan(inside.width * inside.height / 2),
      reason: 'the hover of the face at $box is seen',
    );
    await mouse.moveTo(_away);
    await frames(tester, 30);
  }

  testWidgets('🎯a pointer going onto each onion skin number leaves its '
      'dock drawn from its image, and takes none again', (tester) async {
    final mouse = await pumpPage(tester);
    final numbers = plates(
      tester,
      (key) => key.startsWith('onion-peg-switch-'),
    );
    expect(numbers, hasLength(16), reason: 'the numbers are there');
    await passOver(tester, mouse, numbers);
  });

  testWidgets('🎯a pointer going onto each palette place leaves its dock '
      'drawn from its image, and takes none again', (tester) async {
    final mouse = await pumpPage(tester, palette: true);
    final palette = plates(
      tester,
      (key) => key.startsWith('palette-') && key.contains('-slot-'),
    );
    expect(palette.length, greaterThan(15), reason: 'the places are there');
    await passOver(tester, mouse, palette);
  });

  // 🗣️유저 2026-11-25, card a-hover-in-a-capsule-or-a-dock-takes-the-
  // regions-image-again-Q2: 「투명 판으로 — 선택된 칸만 호버가 숨는다」.
  testWidgets('🎯a pointer going onto each brush in the library leaves its '
      'dock drawn from its image, and a brush not held lights where it '
      'stands', (tester) async {
    await tester.binding.setSurfaceSize(_size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    // The built-in brushes, on temp files: under FLUTTER_TEST the library
    // loads from nothing and is empty.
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
    await tester.pumpAndSettle();
    final tab = find.byKey(const ValueKey<String>('panel-tab-brushes'));
    await tester.ensureVisible(tab);
    await tester.pumpAndSettle();
    await tester.tap(tab);
    await tester.pumpAndSettle();
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: _away);
    addTearDown(mouse.removePointer);
    await frames(tester, 60);
    final brushes = plates(
      tester,
      (key) => key.startsWith('brush-preset-chip-'),
    );
    expect(brushes.length, greaterThan(1), reason: 'the brushes are there');
    await passOver(tester, mouse, brushes);
    final unheld = brushes.where(
      (face) => switch (face) {
        RenderDecoratedBox(:final decoration) => decoration is BoxDecoration,
        _ => false,
      },
    );
    expect(unheld, isNotEmpty, reason: '⛔premise: one is not held');
    await lights(tester, mouse, unheld.first);

    // The library's groups, down its left side.
    final groups = wellsShown();
    expect(
      find.byType(GroupTab).evaluate().length,
      allOf(greaterThan(2), groups.length),
      reason: '⛔premise: the wells read are the groups\' tabs',
    );
    await passOver(tester, mouse, groups);
    for (final group in groups) {
      await lights(tester, mouse, group);
    }
  });

  testWidgets('🎯a pointer going onto each well of the brush\'s settings — '
      'a setting\'s source, a pill of a strip — leaves its dock drawn from '
      'its image, takes none again, and is seen', (tester) async {
    final mouse = await pumpPage(tester);
    await tester.tap(railGroupButton('rail-L2'));
    await tester.pumpAndSettle();
    final tab = find.byKey(
      const ValueKey<String>('panel-tab-brush-settings'),
    );
    await tester.tap(tab);
    await tester.pumpAndSettle();
    await frames(tester, 60);
    final wells = wellsShown();
    expect(
      find.byType(SettingSourceButton),
      findsWidgets,
      reason: '⛔premise: the settings\' sources',
    );
    expect(find.byType(Pill), findsWidgets, reason: '⛔premise: the strips');
    expect(wells.length, greaterThan(4), reason: 'the wells are there');
    await passOver(tester, mouse, wells);
    for (final well in wells) {
      await lights(tester, mouse, well);
    }
  });

  testWidgets('an onion skin number lights where it stands', (tester) async {
    final mouse = await pumpPage(tester);
    await lights(
      tester,
      mouse,
      tester.renderObject<RenderBox>(
        find.byKey(const ValueKey<String>('onion-peg-switch-before-1')),
      ),
    );
  });

  testWidgets('🎯in a panel with a frame, each size preset takes its dock no '
      'image and lights where it stands — the frame fills nothing over the '
      'sheet', (tester) async {
    final mouse = await pumpPage(tester);
    // Its own button on the left strip (유저 2026-12-14 — ↩️a tab of the
    // onion's group, which [pumpPage] opens).
    await tester.tap(railGroupButton('rail-L3'));
    await tester.pumpAndSettle();
    final tab = find.byKey(const ValueKey<String>('panel-tab-tool-size'));
    await tester.ensureVisible(tab);
    await tester.pumpAndSettle();
    await tester.tap(tab);
    await tester.pumpAndSettle();
    await frames(tester, 30);
    final sizes = plates(
      tester,
      (key) =>
          key.startsWith('tool-size-preset-') &&
          key != ToolSizePresetPanel.addKey &&
          key != ToolSizePresetPanel.deleteKey,
    );
    expect(sizes.length, greaterThan(4), reason: 'the presets are there');
    await passOver(tester, mouse, sizes);
    await lights(tester, mouse, sizes.first);
  });

  testWidgets("🎯a pointer going down a lane's key buttons in the timeline "
      'leaves its dock drawn from its image, and takes none again', (
    tester,
  ) async {
    final mouse = await pumpPage(tester);
    final twirl = find.namedWhere(
      (name) => name.startsWith('timeline-lane-toggle-'),
    );
    await tester.ensureVisible(twirl.first);
    await tester.pumpAndSettle();
    await tester.tap(twirl.first);
    await tester.pumpAndSettle();
    await frames(tester, 30);
    final keys = plates(
      tester,
      (key) =>
          key.startsWith('timeline-lane-') &&
          (key.contains('-lane-prev-key-') ||
              key.contains('-lane-key-toggle-') ||
              key.contains('-lane-next-key-')),
    );
    expect(keys.length, greaterThan(5), reason: 'the lanes are down');
    await passOver(tester, mouse, keys);
  });
}
