import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart' show MouseTrackerAnnotation;
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/services/brush_preset_file_service.dart';
import 'package:anicel/src/services/brush_tip_library_service.dart';
import 'package:anicel/src/ui/conte/conte_tab_host.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/theme/app_theme.dart';
import 'package:anicel/src/ui/widgets/face_well.dart';
import 'package:anicel/src/ui/widgets/group_tab.dart';
import 'package:anicel/src/ui/widgets/lit_band.dart';
import 'package:anicel/src/ui/widgets/pill_strip.dart';
import 'package:anicel/src/ui/widgets/setting_source_button.dart';
import 'package:anicel/src/ui/widgets/static_raster.dart';
import 'package:anicel/src/ui/widgets/still_raster.dart';

import '../../helpers/app_faces.dart';
import '../../helpers/named_finders.dart';
import '../../helpers/project_scratch_folder.dart';
import '../../helpers/rail_group_button.dart';
import '../../helpers/until_the_brushes_land.dart';
import '../../helpers/until_the_panel_pictures_land.dart';

/// On the real workspace, a pointer going onto ANY control of any panel
/// leaves every still region drawn from its image: what it lights is laid on
/// a sheet, or stands on a layer of its own (`LiveSheet`).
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
/// action, a list's rows, the conte's pluses.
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

  /// The regions the app draws from an image at rest: all but the canvas's
  /// dock, and the looks of a sheet, which are what a pointer turns.
  Iterable<RenderStillRaster> stillRegions() => StillRaster.census.where(
    (region) =>
        region.attached &&
        region.debugLabel != 'looks' &&
        region.debugLabel != 'dock:center',
  );

  /// Frames until every region is drawn from its image.
  Future<void> untilStill(WidgetTester tester) async {
    List<String> moving() => [
      for (final region in stillRegions())
        if (!region.debugDrawnFromImage) region.debugLabel,
    ];
    for (var i = 0; i < 90 && moving().isNotEmpty; i += 1) {
      await frames(tester, 1);
    }
    expect(moving(), isEmpty, reason: '⛔premise: the page came to rest');
  }

  /// The page with the app's own brushes, on temp files: under FLUTTER_TEST
  /// the library loads from nothing and is empty.
  Future<TestGesture> pumpPage(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(_size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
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
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: _away);
    addTearDown(mouse.removePointer);
    return mouse;
  }

  Future<void> press(WidgetTester tester, Finder control) async {
    await tester.ensureVisible(control.first);
    await tester.pumpAndSettle();
    await tester.tap(control.first);
    await tester.pumpAndSettle();
  }

  Finder keyed(String key) => find.byKey(ValueKey<String>(key));

  String keyOf(Widget widget) => switch (widget.key) {
    ValueKey<String>(:final value) => value,
    _ => '',
  };

  RenderStillRaster? regionOf(RenderObject box) {
    for (var above = box.parent; above != null; above = above.parent) {
      if (above is RenderStillRaster) {
        return above;
      }
    }
    return null;
  }

  /// The names over [box], the nearest first — what a failure tells.
  String named(RenderObject box) {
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

  /// Everything on the page a mouse is told to, but what this sweep has
  /// passed over already.
  List<RenderBox> mouseTargets(WidgetTester tester, Set<RenderObject> read) {
    final found = <RenderBox>[];
    void walk(RenderObject node) {
      if (node is RenderBox &&
          node is MouseTrackerAnnotation &&
          node.hasSize &&
          !node.size.isEmpty &&
          read.add(node)) {
        found.add(node);
      }
      node.visitChildren(walk);
    }

    walk(tester.binding.renderViews.first);
    return found;
  }

  /// Where in [box] the pointer goes: its middle, and across one that holds
  /// more than a control — a sheet's spots answer one region between them.
  List<Offset> spotsOf(Rect box) => [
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

  testWidgets('🎯a pointer going onto any control, of any panel, leaves every '
      'region drawn from its image', (tester) async {
    final mouse = await pumpPage(tester);
    final read = Set<RenderObject>.identity();
    final passed = <String, int>{};
    final taking = <String>[];

    Future<void> passOver(RenderBox target, String shown) async {
      if (!target.attached || regionOf(target) == null) {
        return;
      }
      final box = target.localToGlobal(Offset.zero) & target.size;
      final onIt =
          (Offset.zero & _size).contains(box.center) &&
          tester
              .hitTestOnBinding(box.center)
              .path
              .any((hit) => identical(hit.target, target));
      if (!onIt) {
        return;
      }
      passed[shown] = (passed[shown] ?? 0) + 1;
      for (final spot in spotsOf(box)) {
        await mouse.moveTo(spot);
        for (var frame = 0; frame < 2; frame += 1) {
          await frames(tester, 1);
          for (final region in stillRegions()) {
            if (!region.debugDrawnFromImage) {
              taking.add(
                '$shown: ${region.debugLabel}, at $spot on ${named(target)}',
              );
              await untilStill(tester);
            }
          }
        }
      }
    }

    Future<void> sweep(String shown) async {
      await mouse.moveTo(_away);
      await untilStill(tester);
      for (final target in mouseTargets(tester, read)) {
        await passOver(target, shown);
      }
      await mouse.moveTo(_away);
      await frames(tester, 2);
    }

    await sweep('the page as it opens');

    // Each rail's groups, one open at a time, and each tab of them.
    for (final rail in [
      for (final right in const [false, true])
        for (var slot = 1; slot <= EditorWorkspace.railSlots; slot += 1)
          EditorWorkspace.railGroupId(right: right, slot: slot),
    ]) {
      final button = railGroupButton(rail);
      if (button.evaluate().isEmpty) {
        continue;
      }
      bool stands() =>
          stillRegions().any((region) => region.debugLabel == 'dock:$rail');
      final stood = stands();
      if (!stood) {
        await press(tester, button);
      }
      final tabs = [
        for (final tab
            in find
                .byWidgetPredicate(
                  (widget) =>
                      keyOf(widget).startsWith('panel-tab-') &&
                      !keyOf(widget).startsWith('panel-tab-overflow'),
                )
                .evaluate())
          if (regionOf(tab.renderObject!)?.debugLabel == 'dock:$rail')
            keyOf(tab.widget),
      ];
      expect(tabs, isNotEmpty, reason: '⛔premise: $rail stands open');
      for (final tab in tabs) {
        await press(tester, keyed(tab));
        await sweep('$rail, $tab');
      }
      if (!stood) {
        await press(tester, button);
      }
    }

    // Each tool's library, and its settings beside it.
    await press(tester, railGroupButton(toolSettingsGroupId));
    for (final tool in const [
      'eraser',
      'eyedropper',
      'fill',
      'text',
      'shape',
      'guide',
      'select',
      'move',
      'cut',
    ]) {
      await press(tester, keyed('tool-$tool-button'));
      if (tool == 'guide') {
        await press(tester, keyed('guide-add-symmetry'));
      }
      await sweep('the $tool');
    }
    await press(tester, railGroupButton(toolSettingsGroupId));

    // A lane turned down in the timeline, then each panel of the bottom.
    await press(
      tester,
      find.namedWhere((name) => name.startsWith('timeline-lane-toggle-')),
    );
    await sweep('a lane');
    for (final panel in const ['storyboard', 'conte', 'envelope']) {
      await press(tester, keyed('timeline-mode-$panel-button'));
      await sweep('the $panel');
      // The sheets ask for their pictures: each lands before the next
      // panel, and before the test ends.
      if (find.byType(ConteTabHost).evaluate().isNotEmpty) {
        await untilThePanelPicturesLand(
          tester,
          tester.widget<ConteTabHost>(find.byType(ConteTabHost)).thumbnails!,
        );
      }
    }

    expect(taking, isEmpty);
    printOnFailure('$passed');
    expect(
      passed.values.fold(0, (sum, count) => sum + count),
      greaterThan(500),
      reason: '⛔premise: the panels were passed over — $passed',
    );
  });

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

  /// What of [found] is on screen, within the region it stands in — not one
  /// scrolled out of it.
  List<RenderBox> shownOf(Finder found) => [
    for (final element in found.evaluate())
      if (element.renderObject case final RenderBox box when box.attached)
        if (box.localToGlobal(box.size.center(Offset.zero)) case final middle
            when (Offset.zero & _size).contains(middle))
          if (regionOf(box) case final region?
              when region.debugLabel.startsWith('dock:') &&
                  (region.localToGlobal(Offset.zero) & region.size).contains(
                    middle,
                  ))
            box,
  ];

  /// The hover of each of [faces] is seen where it stands.
  Future<void> light(
    WidgetTester tester,
    TestGesture mouse,
    Iterable<RenderBox> faces,
  ) async {
    await mouse.moveTo(_away);
    await frames(tester, 3);
    final rest = await shot(tester);
    for (final face in faces) {
      final box = face.localToGlobal(Offset.zero) & face.size;
      await mouse.moveTo(box.center);
      await frames(tester, 3);
      final lit = await shot(tester);
      final inside = box.shortestSide > 6 ? box.deflate(2) : box;
      expect(
        changedIn(inside, rest, lit),
        // A face lights but for its words, set in the app's faces (the head
        // of `main`): 🔬on Windows 85 % of an onion skin's number, 88 % of a
        // brush, 95 % of a size preset (2026-11-30). ↩️The line was a sixth
        // of the inside, set by a number in the test font — a block that
        // left its hover a quarter.
        greaterThan(inside.width * inside.height / 2),
        reason: 'the hover of ${named(face)} at $box is seen',
      );
    }
  }

  testWidgets('a control not chosen is seen lit where it stands: a brush, a '
      'group\'s tab, a setting\'s source, a pill, a list\'s row, a size, an '
      'onion skin\'s number, the edge beside the timeline\'s names', (
    tester,
  ) async {
    final mouse = await pumpPage(tester);
    // 🗣️유저 2026-11-25, card a-hover-in-a-capsule-or-a-dock-takes-the-
    // regions-image-again-Q2: 「투명 판으로 — 선택된 칸만 호버가 숨는다」.
    final unheld = [
      for (final brush in shownOf(
        find.byWidgetPredicate(
          (widget) => keyOf(widget).startsWith('brush-preset-chip-'),
        ),
      ))
        if (brush case RenderDecoratedBox(decoration: BoxDecoration())) brush,
    ];
    expect(unheld, isNotEmpty, reason: '⛔premise: one is not held');
    await light(tester, mouse, unheld.take(1));

    // The wells of the library: the groups, down its left side.
    final groups = shownOf(find.byType(FaceWell));
    expect(
      find.byType(GroupTab).evaluate().length,
      allOf(greaterThan(2), groups.length),
      reason: '⛔premise: the wells read are the groups\' tabs',
    );
    await light(tester, mouse, groups);
    await light(tester, mouse, shownOf(find.byType(LitBand)));

    await press(tester, railGroupButton(toolSettingsGroupId));
    for (final kind in const [SettingSourceButton, Pill]) {
      expect(find.byType(kind), findsWidgets, reason: '⛔premise: $kind');
    }
    await light(tester, mouse, [
      for (final well in shownOf(find.byType(FaceWell)))
        if (!groups.contains(well)) well,
    ]);
    await press(tester, railGroupButton(toolSettingsGroupId));

    await press(tester, railGroupButton('rail-L3'));
    final sizes = shownOf(
      find.byWidgetPredicate(
        (widget) => keyOf(widget).startsWith('tool-size-preset-'),
      ),
    );
    expect(sizes, isNotEmpty, reason: '⛔premise: the sizes');
    await light(tester, mouse, sizes.take(1));
    await press(tester, railGroupButton('rail-L3'));

    await press(tester, railGroupButton('rail-R4'));
    await press(tester, keyed('panel-tab-onion-skin'));
    await light(tester, mouse, shownOf(keyed('onion-peg-switch-before-1')));
    await press(tester, railGroupButton('rail-R4'));

    await press(tester, keyed('tool-select-button'));
    final rows = shownOf(
      find.descendant(
        of: find.byType(FaceWell),
        matching: find.byType(ListTile),
      ),
    );
    expect(rows.length, greaterThan(2), reason: '⛔premise: the shapes\' rows');
    await light(tester, mouse, rows);
  });
}
