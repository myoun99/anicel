import 'dart:typed_data';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/theme/app_theme.dart';
import 'package:anicel/src/ui/widgets/app_icon_button.dart';
import 'package:anicel/src/ui/widgets/live_sheet.dart';
import 'package:anicel/src/ui/widgets/press_face.dart';
import 'package:anicel/src/ui/widgets/rail_glyph_button.dart';
import 'package:anicel/src/ui/widgets/static_raster.dart';
import 'package:anicel/src/ui/widgets/still_raster.dart';

import '../../helpers/lifting_buttons.dart';
import '../../helpers/rail_group_button.dart';
import '../../helpers/test_window.dart';

/// Card the-left-tool-strip-rebakes-on-every-hover (11-22), on the real
/// workspace: the strips no dock holds — the two tool strips and the top
/// strip — keep their images under a pointer passing along them, and what
/// their buttons light is seen where each button stands.
///
/// 🚨Pinned on the real page for the half a unit test cannot see: a look
/// laid on the sheet under a strip is drawn under ALL the strip paints
/// (`LiveSheet`), so a button standing on a ground painted inside the strip
/// would light nothing — and nothing about the capture counts says so.
const _capture = ValueKey<String>('strip-capture');
const _away = Offset(800, 500);

/// Every pill of a strip is a region of its own ([StripPill]), named so.
const _strip = 'strip:';
const _colours = 'strip:${EditorWorkspace.rightGroupId}';
const _projects = 'strip:projects';

/// The pills this test's page shows: two of the tools' strip and its panels',
/// the panels' on the other, the colours among them, and three of the top
/// one.
const _pills = [
  'strip:history',
  'strip:tools',
  'strip:${EditorWorkspace.leftGroupId}',
  _colours,
  'strip:app',
  'strip:floor',
  _projects,
];

void main() {
  setUp(() {
    StillRaster.debugCachePaysOverride = true;
    // Where the still images run, the bakes paint through (Impeller).
    StaticRaster.debugCapturePaysOverride = false;
  });

  tearDown(() {
    StillRaster.debugCachePaysOverride = null;
    StaticRaster.debugCapturePaysOverride = null;
  });

  Future<void> frames(WidgetTester tester, int count) async {
    for (var i = 0; i < count; i += 1) {
      tester.binding.scheduleFrame();
      await tester.pump();
    }
  }

  Future<TestGesture> pumpPage(WidgetTester tester) async {
    openTestWindow(tester, const Size(1600, 1000));
    await tester.pumpWidget(
      RepaintBoundary(
        key: _capture,
        // The app's own theme: what a button lights is the ink's, and the
        // pill it lights is the palette's.
        child: MaterialApp(theme: buildAppTheme(), home: const HomePage()),
      ),
    );
    await tester.pumpAndSettle();
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: _away);
    addTearDown(mouse.removePointer);
    // One region is taken a frame.
    await frames(tester, 30);
    return mouse;
  }

  Map<String, RenderStillRaster> strips() => {
    for (final region in StillRaster.census.where((r) => r.attached))
      if (region.debugLabel.startsWith(_strip)) region.debugLabel: region,
  };

  testWidgets('🎯a pointer passing along a strip leaves it drawn from its '
      'image on every frame, and takes none again', (tester) async {
    final mouse = await pumpPage(tester);
    final regions = strips();
    expect(regions.keys, containsAll(_pills));

    // The SHOWN project's tab among them: a filled plate, its fill laid on
    // the strip's sheet and its ✕'s hover over it (🗣️card a-hover-in-a-
    // capsule-or-a-dock-takes-the-regions-image-again-Q3, 유저 2026-11-26).
    // ↩️It stood aside, a fill of its own whose ✕ lit in place on it — the
    // strip taken again for it.
    expect(
      find.byKey(const ValueKey<String>('project-tab-0')),
      findsOneWidget,
      reason: 'the open project has a tab',
    );

    final taken = <String, int>{};
    for (final MapEntry(key: label, value: region) in regions.entries) {
      expect(region.debugDrawnFromImage, isTrue, reason: '$label, at rest');
      final box = region.localToGlobal(Offset.zero) & region.size;
      final down = box.height > box.width;
      final length = down ? box.height : box.width;
      final before = region.debugCaptureCount;
      for (var along = 2.0; along < length - 2; along += 6) {
        final at = down
            ? Offset(box.center.dx, box.top + along)
            : Offset(box.left + along, box.center.dy);
        await mouse.moveTo(at);
        await tester.pump();
        expect(
          region.debugDrawnFromImage,
          isTrue,
          reason: '$label, the pointer ${along.round()} along it',
        );
      }
      await mouse.moveTo(_away);
      await frames(tester, 30);
      taken[label] = region.debugCaptureCount - before;
    }
    // The colour pair stands on a tick of its own: cut out as it first
    // moves, and taken back once it has stood still — the tick's law
    // (`TickSceneLayer`), not the hover's.
    expect(taken.remove(_colours), lessThanOrEqualTo(2));
    expect(taken.values.toSet(), {0}, reason: '$taken');
  });

  /// The filled faces standing on [looks] — whose insides a sheet holds at
  /// rest (Q3 of card a-hover-in-a-capsule-or-a-dock-takes-the-regions-
  /// image-again: the shown project's tab, an outlined button).
  int filledOn(LiveLooks looks) => {
    for (final element in find.byWidgetPredicate((_) => true).evaluate())
      if (element.renderObject case final PressFace face
          when face.debugLaysOnSheet &&
              !face.debugState.hovered &&
              face.debugStateLayer?.color != null &&
              identical(LiveSheet.underOf(element), looks))
        face,
  }.length;

  testWidgets('🎯a strip no pointer is on has no look laid but the insides '
      'of its filled faces — its sheets ask no more of a frame', (
    tester,
  ) async {
    final mouse = await pumpPage(tester);
    final onStrips = [
      for (final face
          in find.byType(RailGlyphButton, skipOffstage: true).evaluate())
        if ((face.renderObject! as PressFace).debugLaysOnSheet) face,
    ];
    expect(onStrips.length, greaterThan(12), reason: 'the strips hold tools');
    int laidAround(Element face) =>
        LiveSheet.underOf(face)!.debugLaid -
        filledOn(LiveSheet.underOf(face)!) +
        LiveSheet.overOf(face)!.debugLaid;
    expect(
      filledOn(
        LiveSheet.underOf(
          tester.element(find.byKey(const ValueKey<String>('project-tab-0'))),
        )!,
      ),
      greaterThanOrEqualTo(1),
      reason: '⛔전제: the shown tab is filled',
    );
    for (final face in onStrips) {
      expect(laidAround(face), 0, reason: 'at rest');
    }

    // The count sees a look: one under the face a pointer is on.
    final tool = onStrips.first;
    final box = tool.renderObject! as RenderBox;
    await mouse.moveTo(box.localToGlobal(box.size.center(Offset.zero)));
    await frames(tester, 2);
    expect(laidAround(tool), 1);

    await mouse.moveTo(_away);
    await frames(tester, 2);
    for (final face in onStrips) {
      expect(laidAround(face), 0, reason: 'the pointer left');
    }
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

  /// How many pixels of [box] differ between [a] and [b].
  int changedIn(Rect box, Uint8List a, Uint8List b) {
    const width = 1600;
    var changed = 0;
    for (var y = box.top.ceil(); y < box.bottom.floor(); y += 1) {
      for (var x = box.left.ceil(); x < box.right.floor(); x += 1) {
        final i = (y * width + x) * 4;
        if ((a[i] - b[i]).abs() > 2 ||
            (a[i + 1] - b[i + 1]).abs() > 2 ||
            (a[i + 2] - b[i + 2]).abs() > 2) {
          changed += 1;
        }
      }
    }
    return changed;
  }

  testWidgets('🎯a pointer on the tab of a project behind leaves the top '
      'strip drawn from its image, and its hover is seen there', (
    tester,
  ) async {
    final mouse = await pumpPage(tester);
    // A second project: the first one's tab goes behind.
    for (final key in const ['top-strip-project-button', 'menu-file-new']) {
      await tester.tap(find.byKey(ValueKey<String>(key)));
      await tester.pumpAndSettle();
    }
    await mouse.moveTo(_away);
    await frames(tester, 30);
    final behind = find.byKey(const ValueKey<String>('project-tab-0'));
    final plate = tester.renderObject<RenderRailPlateFace>(behind);
    final region = strips()[_projects]!;
    expect(region.debugDrawnFromImage, isTrue, reason: 'at rest');

    final before = region.debugCaptureCount;
    final rest = await shot(tester);
    final box = plate.localToGlobal(Offset.zero) & plate.size;
    // Along the plate, short of the ✕ at its end.
    for (var x = box.left + 4; x < box.right - 30; x += 6) {
      await mouse.moveTo(Offset(x, box.center.dy));
      await tester.pump();
      expect(region.debugDrawnFromImage, isTrue, reason: '${x - box.left}');
    }
    expect(plate.debugState.hovered, isTrue);
    // Its hover, beside the shown tab's fill (Q3).
    expect(LiveSheet.underOf(tester.element(behind))!.debugLaid, 2);
    final hovered = await shot(tester);
    // Before the name, in the tab's own room (its padding of 18), clear of
    // its round end: the test font draws each glyph a solid block in the
    // name's colour, over the hover as over the rest, so what the name covers
    // shows nothing.
    final inside = Rect.fromLTRB(
      box.left + 8,
      box.center.dy - 10,
      box.left + 17,
      box.center.dy + 10,
    );
    expect(
      changedIn(inside, rest, hovered),
      greaterThan(inside.width * inside.height / 3),
      reason: 'the hover of the tab at $box is seen',
    );

    await mouse.moveTo(_away);
    await frames(tester, 30);
    expect(region.debugCaptureCount, before);
  });

  testWidgets('every button on a strip lights where it stands', (tester) async {
    final mouse = await pumpPage(tester);

    bool onAStrip(RenderObject face) {
      for (var above = face.parent; above != null; above = above.parent) {
        if (above is RenderStillRaster) {
          return above.debugLabel.startsWith(_strip);
        }
      }
      return false;
    }

    final faces = <RenderBox>[
      ...tester.renderObjectList<RenderRailGlyphFace>(
        find.byType(RailGlyphButton, skipOffstage: true),
      ),
      ...tester.renderObjectList<RenderIconButtonPressFace>(
        find.byType(IconButtonPressFace, skipOffstage: true),
      ),
    ].where(onAStrip).toList();
    expect(faces.length, greaterThan(12), reason: 'the strips hold buttons');

    // ⚠️A look laid on the sheet keeps none of an opacity its box is
    // painted under (`LiveSheet`): a face under one stands aside
    // (`LiveSheet.inPlace`).
    for (final face in faces) {
      for (
        var above = face.parent;
        above is! RenderStillRaster;
        above = above!.parent
      ) {
        expect(
          above,
          isNot(anyOf(isA<RenderOpacity>(), isA<RenderAnimatedOpacity>())),
          reason: 'over the face at ${face.localToGlobal(Offset.zero)}',
        );
      }
    }

    final rest = await shot(tester);
    var lit = 0;
    for (final face in faces) {
      final box = face.localToGlobal(Offset.zero) & face.size;
      await mouse.moveTo(box.center);
      await frames(tester, 2);
      final state = (face as PressFace).debugState;
      final ink = switch (face) {
        RenderRailGlyphFace() => face.debugLayerInk,
        RenderIconButtonPressFace() => face.debugLayerInk,
        _ => null,
      };
      if (!state.hovered || ink == null) {
        // Covered there, or dead: a dead face shows no hover.
        continue;
      }
      lit += 1;
      final hovered = await shot(tester);
      expect(
        changedIn(box.deflate(2), rest, hovered),
        greaterThan(box.deflate(2).size.width * box.deflate(2).size.height / 3),
        reason: 'the hover of the face at $box is seen',
      );
      await mouse.moveTo(_away);
      await frames(tester, 2);
    }
    expect(lit, greaterThan(12), reason: 'buttons were hovered');
  });

  testWidgets('a button offered a thing in flight paints itself, under the '
      'outline it is offered with', (tester) async {
    await pumpPage(tester);
    final button = railGroupButton(EditorWorkspace.leftGroupId);
    final offered = railGroupButton(
      EditorWorkspace.railGroupId(right: true, slot: 6),
    );
    expect(offered, findsNothing, reason: 'an empty slot shows for a carry');
    expect(LiveSheet.overOf(tester.element(liftIn(button))), isNotNull);

    final lift = await tester.startGesture(tester.getCenter(button));
    await tester.pump(const Duration(milliseconds: 20));
    await lift.moveBy(const Offset(30, 0));
    await tester.pump();
    // The outline lies over the button: a look on the sheet over the
    // strip would lie over the outline.
    expect(
      tester.renderObject<PressFace>(offered).debugLaysOnSheet,
      isFalse,
    );
    // What is carried is offered nothing, and is on its strip's sheet yet.
    expect(LiveSheet.overOf(tester.element(liftIn(button))), isNotNull);
    await lift.up();
    await tester.pumpAndSettle();
  });
}
