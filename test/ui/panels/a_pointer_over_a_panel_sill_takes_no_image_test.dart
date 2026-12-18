import 'dart:typed_data';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/panels/panel_sill.dart';
import 'package:anicel/src/ui/widgets/app_icon_button.dart';
import 'package:anicel/src/ui/widgets/press_face.dart';
import 'package:anicel/src/ui/widgets/static_raster.dart';
import 'package:anicel/src/ui/widgets/still_raster.dart';

import '../../helpers/rail_group_button.dart';

/// Card a-hover-in-a-capsule-or-a-dock-takes-the-regions-image-again
/// (2026-11-24), on the real workspace: what a panel stands on its tab's
/// sill (`PanelSill`, I-212) — the buttons it uses often, then its ⋮ — is
/// lit in place on a layer a still region draws live (`LiveSheet.inPlace`),
/// so a pointer going onto each of them leaves the dock drawn from its
/// image, and the dock's image is cut no wider than what stands over it.
/// Read with each rail group's dock opened in turn and each of its tabs
/// shown: every panel stands its own controls.
///
/// ↩️Until I-212 (12-10) these stood in a row over the panel's list
/// (`EditorPanelHeader`), a sheet laid on its ground, and this read the
/// brush library's header; the sill took them (b0083bb28) and no panel
/// on the workspace has that row now.
const _capture = ValueKey<String>('sill-capture');
const _away = Offset(800, 500);

/// A dock's sill: where it stands, and the faces standing on it.
typedef _Sill = ({RenderBox box, List<PressFace> faces});

void main() {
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

  Future<TestGesture> pumpPage(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(1600, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      const RepaintBoundary(
        key: _capture,
        child: MaterialApp(home: HomePage()),
      ),
    );
    await tester.pumpAndSettle();
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: _away);
    addTearDown(mouse.removePointer);
    await frames(tester, 60);
    return mouse;
  }

  RenderStillRaster? dockOf(RenderObject box) {
    for (var above = box.parent; above != null; above = above.parent) {
      if (above is RenderStillRaster && above.debugLabel.startsWith('dock:')) {
        return above;
      }
    }
    return null;
  }

  /// The way a pointer comes to a sill's controls: onto the dock by its
  /// strip, just left of the sill — counted with them, from off the dock.
  /// ⚠️Counted from there on purpose: with the sill lit in place on a tick
  /// of its own that is not drawn live, the dock took its image again as
  /// the pointer came here and none on the controls after it (12-11).
  Offset besideThe(RenderBox sill) =>
      sill.localToGlobal(Offset(-8, sill.size.height / 2));

  /// The sill [dock] stands — every face on it that lights, whatever
  /// button it is (an icon button, a pill, the ⋮) — or null for none.
  _Sill? sillOf(RenderStillRaster dock) {
    for (final sill in find.byType(PanelSill).evaluate()) {
      final box = sill.renderObject! as RenderBox;
      if (!box.attached || !identical(dockOf(box), dock)) {
        continue;
      }
      final faces = <PressFace>[];
      for (final element in find
          .descendant(
            of: find.byWidget(sill.widget),
            matching: find.byWidgetPredicate((_) => true),
          )
          .evaluate()) {
        final face = element.renderObject;
        if (face is PressFace && face.attached && !faces.contains(face)) {
          faces.add(face);
        }
      }
      return (box: box, faces: faces);
    }
    return null;
  }

  /// The keys on screen that start with [prefix].
  List<String> keysFrom(String prefix) => [
    for (final element in find
        .byWidgetPredicate(
          (widget) => switch (widget.key) {
            ValueKey<String>(:final value) => value.startsWith(prefix),
            _ => false,
          },
        )
        .evaluate())
      (element.widget.key! as ValueKey<String>).value,
  ];

  /// The dock [label] while it stands, or null.
  RenderStillRaster? dockLabelled(String label) {
    for (final region in StillRaster.census) {
      if (region.attached && region.debugLabel == label) {
        return region;
      }
    }
    return null;
  }

  /// Each rail group's dock in turn, opened by its button where it ships
  /// closed and closed again after, and each tab on it shown
  /// (`panel-tab-<id>`): [read] of the sill the dock stands for the tab —
  /// a tab whose sill holds nothing is read of nothing. How many sills
  /// were read.
  Future<int> eachSill(
    WidgetTester tester,
    Future<void> Function(RenderStillRaster dock, _Sill sill) read,
  ) async {
    final rails = [
      for (final right in const [false, true])
        for (var slot = 1; slot <= EditorWorkspace.railSlots; slot += 1)
          if (railGroupButton(
            EditorWorkspace.railGroupId(right: right, slot: slot),
          ).evaluate().isNotEmpty)
            EditorWorkspace.railGroupId(right: right, slot: slot),
    ];
    var count = 0;
    for (final rail in rails) {
      final button = railGroupButton(rail);
      final opens = dockLabelled('dock:$rail') == null;
      if (opens) {
        await tester.ensureVisible(button);
        await tester.pumpAndSettle();
        await tester.tap(button);
        await tester.pumpAndSettle();
      }
      final dock = dockLabelled('dock:$rail');
      final tabs = [
        for (final key in keysFrom('panel-tab-'))
          if (!key.startsWith('panel-tab-overflow') &&
              dock != null &&
              identical(
                dockOf(tester.renderObject(find.byKey(ValueKey<String>(key)))),
                dock,
              ))
            ValueKey<String>(key),
      ];
      for (final tab in tabs) {
        await tester.tap(find.byKey(tab));
        await frames(tester, 60);
        final sill = sillOf(dock!);
        if (sill == null || sill.faces.isEmpty) {
          continue;
        }
        count += 1;
        await read(dock, sill);
      }
      if (opens) {
        await tester.tap(button);
        await tester.pumpAndSettle();
      }
    }
    return count;
  }

  testWidgets('🎯a pointer going onto each control of a panel\'s sill leaves '
      'its dock drawn from its image, and takes none again', (tester) async {
    final mouse = await pumpPage(tester);
    var hovered = 0;
    final read = await eachSill(tester, (dock, sill) async {
      final label = dock.debugLabel;
      await mouse.moveTo(_away);
      await frames(tester, 30);
      expect(dock.debugDrawnFromImage, isTrue, reason: '$label, at rest');
      final before = dock.debugCaptureCount;
      await mouse.moveTo(besideThe(sill.box));
      await frames(tester, 30);
      for (final face in sill.faces) {
        await mouse.moveTo(face.localToGlobal(face.size.center(Offset.zero)));
        await frames(tester, 2);
        if (face.debugState.hovered) {
          hovered += 1;
        }
        expect(
          dock.debugDrawnFromImage,
          isTrue,
          reason:
              '$label, on the control at '
              '${face.localToGlobal(Offset.zero)}',
        );
      }
      await mouse.moveTo(besideThe(sill.box));
      await frames(tester, 30);
      expect(dock.debugCaptureCount, before, reason: label);
    });
    expect(read, greaterThanOrEqualTo(2), reason: 'panels stand controls');
    expect(hovered, greaterThanOrEqualTo(2), reason: 'controls were hovered');
  });

  testWidgets('🎯a pointer going onto a sill\'s ⋮ leaves its dock drawn from '
      'its image, and takes none again', (tester) async {
    // Card an-ink-well-repaints-its-material-for-a-hover-it-lays-no-ink-for
    // (2026-11-24): the ⋮ that lists a panel's settings
    // (`PanelSettingsButton`) — read by where it stands, whatever it is
    // made of, so a ⋮ that went back to an ink well is read as well.
    // ↩️It was the brush library header's list door, a `PanelFlyoutTrigger`.
    final mouse = await pumpPage(tester);
    var doors = 0;
    await eachSill(tester, (dock, sill) async {
      for (final door in find
          .descendant(
            of: find.byType(PanelSill),
            matching: find.byType(PanelSettingsButton),
          )
          .evaluate()) {
        final box = door.renderObject! as RenderBox;
        if (!identical(dockOf(box), dock)) {
          continue;
        }
        doors += 1;
        await mouse.moveTo(_away);
        await frames(tester, 30);
        final before = dock.debugCaptureCount;
        await mouse.moveTo(besideThe(sill.box));
        await frames(tester, 30);
        await mouse.moveTo(box.localToGlobal(box.size.center(Offset.zero)));
        await frames(tester, 3);
        expect(dock.debugDrawnFromImage, isTrue, reason: 'on the ⋮');
        await mouse.moveTo(besideThe(sill.box));
        await frames(tester, 30);
        expect(dock.debugCaptureCount, before, reason: dock.debugLabel);
      }
    });
    expect(doors, greaterThanOrEqualTo(1), reason: 'the sills have a ⋮');
  });

  testWidgets('the dock\'s image is cut no wider than what stands over its '
      'sill', (tester) async {
    await pumpPage(tester);
    final ratio = tester.view.devicePixelRatio;
    final read = await eachSill(tester, (dock, _) async {
      final size = dock.size * ratio;
      final whole = size.width.ceil() * size.height.ceil() * 4;
      // ⚠️A picture painted after the strip in the dock's own picture
      // reaches the whole dock and touches what stands over it: only its
      // piece in that box stays above it (`_Strata._lay`). ↩️Before 11-25
      // all of it did, a part of the image the dock's size — twice the
      // dock.
      expect(
        dock.rasterBytes,
        lessThan(whole * 1.2),
        reason: '${dock.debugLabel}: ${dock.debugLiveTicks}',
      );
    });
    expect(read, greaterThanOrEqualTo(2), reason: 'panels stand controls');
  });

  testWidgets('every icon button of a panel\'s sill lights across its face', (
    tester,
  ) async {
    final mouse = await pumpPage(tester);

    Future<Uint8List> shot() async {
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

    var lit = 0;
    await eachSill(tester, (dock, sill) async {
      await mouse.moveTo(_away);
      await frames(tester, 2);
      final rest = await shot();
      // The icon buttons: a state layer across the face, as the timeline
      // bar's are read (`a_pointer_over_the_timeline_bar_takes_no_image_
      // test`) — a pill's name cell lights a sliver of itself, and a dead
      // face shows no hover.
      final icons = {
        for (final element in find
            .descendant(
              of: find.byType(AppIconButton),
              matching: find.byWidgetPredicate((_) => true),
            )
            .evaluate())
          if (element.renderObject case final PressFace face) face,
      };
      for (final face in sill.faces) {
        if (!icons.contains(face) || face.onPress == null) {
          continue;
        }
        final box = face.localToGlobal(Offset.zero) & face.size;
        await mouse.moveTo(box.center);
        await frames(tester, 2);
        if (!face.debugState.hovered) {
          continue;
        }
        lit += 1;
        final hovered = await shot();
        final inside = box.deflate(2);
        expect(
          changedIn(inside, rest, hovered),
          greaterThan(inside.width * inside.height / 3),
          reason: 'the hover of the control at $box is seen',
        );
        await mouse.moveTo(_away);
        await frames(tester, 2);
      }
    });
    expect(lit, greaterThanOrEqualTo(2), reason: 'controls were hovered');
  });
}
