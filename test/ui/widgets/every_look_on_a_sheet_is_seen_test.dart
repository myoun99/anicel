import 'dart:typed_data';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/layer.dart' show celsFirstShownIn;
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/panels/layer_cel_row.dart';
import 'package:anicel/src/ui/theme/app_theme.dart';
import 'package:anicel/src/ui/timeline/layer_label_controls.dart'
    show LayerBlendModeChip;
import 'package:anicel/src/ui/widgets/face_well.dart';
import 'package:anicel/src/ui/widgets/live_sheet.dart';
import 'package:anicel/src/ui/widgets/press_face.dart';
import 'package:anicel/src/ui/widgets/rail_glyph_button.dart';
import 'package:anicel/src/ui/widgets/row_plate.dart';

import '../../helpers/a_session_of_painted_rows.dart' show drawingRow;
import '../../helpers/rail_group_button.dart';
import '../../helpers/the_layer_panel.dart';

/// THE SHEET'S LAW, HELD OVER THE APP ([LiveSheet]): a look a face lays on
/// a sheet is drawn UNDER all the sheet holds, so nothing opaque may stand
/// between the face and its sheet — or the look is seen nowhere.
///
/// 🔬Card a-timeline-rows-hover-is-hidden-under-its-plate (master 11-26):
/// every face in the timeline's rows laid its hover on the dock's sheet,
/// under its row's plate and the timeline's ground — lit, and not one
/// pixel of it on screen; and an outlined face laid there whole (Q3 of
/// card a-hover-in-a-capsule-or-a-dock-takes-the-regions-image-again)
/// vanished, edge and all.
const _capture = ValueKey<String>('every-look-capture');
const _size = Size(1600, 1000);
const _away = Offset(790, 990);

/// What paints an opaque ground of its own — over a sheet beyond it.
String? _opaque(RenderObject box) => switch (box) {
  RenderPhysicalModel(:final color) when color.a == 1 => 'a physical model',
  RenderPhysicalShape(:final color) when color.a == 1 => 'a physical shape',
  RenderRowPlate(:final decoration?) when (decoration.color?.a ?? 0) == 1 =>
    'a row plate',
  RenderDecoratedBox(
    position: DecorationPosition.background,
    :final decoration,
  )
      when switch (decoration) {
        BoxDecoration(:final color?) => color.a == 1,
        ShapeDecoration(:final color?) => color.a == 1,
        _ => false,
      } =>
    'a decorated box',
  _ when box.runtimeType.toString() == '_RenderColoredBox' => 'a coloured box',
  _ => null,
};

void main() {
  /// How many looks the sheets under a well were read to hold.
  var wells = 0;

  Future<void> pumpApp(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(_size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      RepaintBoundary(
        key: _capture,
        // The app's own colours: a plate and the line on it are seen, or
        // not, by them.
        child: MaterialApp(theme: buildAppTheme(), home: const HomePage()),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<TestGesture> pumpPage(WidgetTester tester) async {
    await pumpApp(tester);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: _away);
    addTearDown(mouse.removePointer);
    return mouse;
  }

  /// Every face on a sheet and every box that laid a look on one — a well
  /// (`FaceWell`), a strip of them — and what opaque stands between it
  /// and that sheet's host: none, by the law.
  Map<String, List<String>> hiddenFaces(WidgetTester tester) {
    final hidden = <String, List<String>>{};
    final laid = <RenderBox>{};
    for (final element in find.byWidgetPredicate((_) => true).evaluate()) {
      final face = element.renderObject;
      if (face is RenderBox && face is PressFace && face.attached) {
        if (face.debugLaysOnSheet) {
          laid.add(face);
        }
      }
      if (element.widget is FaceWell || element.widget is SharedFace) {
        final boxes = LiveSheet.underOf(element)?.debugBoxes ?? const [];
        laid.addAll(boxes);
        wells += boxes.length;
      }
    }
    for (final face in laid) {
      final between = <String>[];
      var above = face.parent;
      while (above != null &&
          above.runtimeType.toString() != '_RenderHost') {
        if (_opaque(above) case final what?) {
          between.add(what);
        }
        above = above.parent;
      }
      if (above != null && between.isNotEmpty) {
        hidden['${face.runtimeType} at ${face.localToGlobal(Offset.zero)}'] =
            between;
      }
    }
    return hidden;
  }

  testWidgets('🎯nothing opaque stands between a face and the sheet it lays '
      'its look on — at rest, with the tool settings and the brushes open, '
      'and with two projects', (tester) async {
    await pumpPage(tester);
    expect(hiddenFaces(tester), isEmpty, reason: 'at rest');
    expect(
      find.byType(RowPlate),
      findsWidgets,
      reason: '⛔전제: the timeline\'s rows are walked',
    );
    await pressToolSettingsButton(tester);
    await tester.pumpAndSettle();
    wells = 0;
    expect(hiddenFaces(tester), isEmpty, reason: 'the tool settings');
    expect(wells, greaterThan(0), reason: '⛔전제: its wells are read');
    await tester.tap(find.byKey(const ValueKey<String>('panel-tab-brushes')));
    await tester.pumpAndSettle();
    expect(hiddenFaces(tester), isEmpty, reason: 'the brushes');
    for (final key in const ['top-strip-project-button', 'menu-file-new']) {
      await tester.tap(find.byKey(ValueKey<String>(key)));
      await tester.pumpAndSettle();
    }
    expect(hiddenFaces(tester), isEmpty, reason: 'two projects');
  });

  testWidgets('🎯nothing opaque stands between a face of the layer panel and '
      'its sheet, on a line stood on or not, and a blend\'s edge is seen on '
      'every one (F-768)', (tester) async {
    await pumpApp(tester);
    final session = tester
        .widget<EditorWorkspace>(find.byType(EditorWorkspace))
        .session;
    final row = drawingRow(session, const [2]);
    session
      ..selectFrameIndex(0)
      ..celLayers.add(
        row,
        celsFirstShownIn(session.layerById(row)!).first.cel,
      );
    await tester.pumpAndSettle();
    await openTheLayerPanel(tester);
    expect(hiddenFaces(tester), isEmpty);

    List<LayerCelRow> listed() => [
      ...tester.widgetList<LayerCelRow>(find.byType(LayerCelRow)),
    ];
    Finder chipOf(LayerCelRow line) => find.descendant(
      of: find.byWidget(line),
      matching: find.byType(LayerBlendModeChip),
    );
    // Past the panel's right side, where it is too narrow for its rows.
    await Scrollable.ensureVisible(
      tester.element(
        chipOf(listed().firstWhere((line) => line.standOf().stood)),
      ),
      alignment: 0.5,
    );
    await tester.pumpAndSettle();
    final lines = [
      for (final line in listed())
        if (line.face.cel != null &&
            chipOf(line).hitTestable().evaluate().isNotEmpty)
          line,
    ];
    expect(
      {for (final line in lines) line.standOf().stood},
      {true, false},
      reason: '⛔전제: one stood on in sight, others not',
    );

    late ByteData shot;
    await tester.runAsync(() async {
      final image = await tester
          .renderObject<RenderRepaintBoundary>(find.byKey(_capture))
          .toImage();
      shot = (await image.toByteData())!;
      image.dispose();
    });
    int lightAt(int x, int y) {
      final i = (y * _size.width.toInt() + x) * 4;
      return shot.getUint8(i) + shot.getUint8(i + 1) + shot.getUint8(i + 2);
    }

    final edges = {
      for (final line in lines)
        '${line.face.at}': () {
          final chip = tester.getRect(chipOf(line));
          // In past its left edge, short of its word: how far that is from
          // the ground outside it, in whichever pixels it lies.
          final y = chip.center.dy.round();
          final left = chip.left.floor();
          final ground = lightAt(left - 2, y);
          return [
            for (var x = left - 1; x <= left + 1; x += 1)
              (lightAt(x, y) - ground).abs(),
          ].reduce((a, b) => a + b);
        }(),
    };
    for (final MapEntry(:key, :value) in edges.entries) {
      expect(value, greaterThan(24), reason: '$key of $edges');
    }
  });

  testWidgets('🎯a face in a timeline row lights where it stands', (
    tester,
  ) async {
    final mouse = await pumpPage(tester);

    Future<Uint8List> shot() async {
      for (var frame = 0; frame < 6; frame += 1) {
        tester.binding.scheduleFrame();
        await tester.pump(const Duration(milliseconds: 16));
      }
      late ByteData data;
      await tester.runAsync(() async {
        final image = await tester
            .renderObject<RenderRepaintBoundary>(find.byKey(_capture))
            .toImage();
        data = (await image.toByteData())!;
        image.dispose();
      });
      return data.buffer.asUint8List();
    }

    final faces = tester
        .renderObjectList<RenderRailGlyphFace>(
          find.descendant(
            of: find.byType(RowPlate),
            matching: find.byType(RailGlyphButton),
          ),
        )
        .where((face) => face.attached)
        .take(4)
        .toList();
    expect(faces, isNotEmpty, reason: '⛔전제: the rows hold glyphs');
    for (final face in faces) {
      final box = face.localToGlobal(Offset.zero) & face.size;
      await mouse.moveTo(_away);
      final rest = await shot();
      await mouse.moveTo(box.center);
      final lit = await shot();
      expect(face.debugState.hovered, isTrue, reason: '⛔전제: $box');
      expect(face.debugLayerInk, isNotNull, reason: '⛔전제: $box has ink');
      var changed = 0;
      for (var y = box.top.ceil(); y < box.bottom.floor(); y += 1) {
        for (var x = box.left.ceil(); x < box.right.floor(); x += 1) {
          final i = (y * _size.width.toInt() + x) * 4;
          if ((rest[i] - lit[i]).abs() > 1 ||
              (rest[i + 1] - lit[i + 1]).abs() > 1 ||
              (rest[i + 2] - lit[i + 2]).abs() > 1) {
            changed += 1;
          }
        }
      }
      expect(
        changed,
        greaterThan(box.width * box.height / 4),
        reason: 'the hover of the row face at $box is seen',
      );
    }
  });
}
