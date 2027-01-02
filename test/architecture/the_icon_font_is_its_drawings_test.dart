import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:anicel/src/ui/widgets/drawn_icons.dart';
import 'package:anicel/src/ui/widgets/icon_while_on.dart';
import 'package:flutter/services.dart' show FontLoader;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../tool/icon_font/font_file.dart';
import '../../tool/icon_font/icon_font.dart';
import '../../tool/icon_font/svg_drawing.dart';

/// 🗣️The app's own icons are drawings the user chose (유저 2026-12-31, card
/// icons-say-what-they-open), and the font the app wears is made of them by
/// `tool/icon_font/icon_font.dart`.
void main() {
  const drawings = 'tool/icon_font/drawings';

  test('🚨the font was made of the drawings as they stand — run '
      '`dart tool/icon_font/icon_font.dart` after one changes', () {
    expect(Directory(drawings).listSync(), isNotEmpty);
    expect(versionOf(File(iconFont).readAsBytesSync()), drawingsDigest());
  });

  test('every icon a drawing makes has its name', () {
    final names = File(iconNames).readAsStringSync();
    for (final name in iconsDrawn().keys) {
      final camel = name.replaceAllMapped(
        RegExp('_(.)'),
        (letter) => letter[1]!.toUpperCase(),
      );
      expect(names, contains(' $camel ='), reason: name);
    }
  });

  test('what an SVG says that the tool does not read stops it', () {
    const open = '<svg viewBox="0 0 24 24">';
    for (final mark in [
      '<path fill="currentColor" d="M0 0Q1 1 2 2z"/>',
      '<path fill="currentColor" filter="url(#a)" d="M0 0h2v2z"/>',
      '<path fill="none" stroke="currentColor" stroke-width="1" d="M0 0h2"/>',
      '<polygon points="0,0 1,1 2,0"/>',
      '<g transform="skewX(3)"/>',
    ]) {
      expect(
        () => SvgDrawing.of('$open$mark</svg>'),
        throwsFormatException,
        reason: mark,
      );
    }
    expect(
      () => SvgDrawing.of('<svg viewBox="0 0 16 16"></svg>'),
      throwsFormatException,
    );
  });

  test('an icon that is on is the one drawn so, and any other stays', () {
    final names = File(iconNames).readAsStringSync();
    for (final name in drawnWhileOn().keys.where(iconsDrawn().containsKey)) {
      final camel = name.replaceAllMapped(
        RegExp('_(.)'),
        (letter) => letter[1]!.toUpperCase(),
      );
      expect(names, contains('    $camel: ${camel}On,'), reason: name);
    }
    expect(iconWhileOn(DrawnIcons.solo, on: true), DrawnIcons.soloOn);
    expect(iconWhileOn(DrawnIcons.solo, on: false), DrawnIcons.solo);
    expect(iconWhileOn(DrawnIcons.soloOn, on: true), DrawnIcons.soloOn);
    expect(iconWhileOn(DrawnIcons.transform, on: true), DrawnIcons.transform);
  });

  test('a panel that is on is its frame filled, its picture taken out', () {
    final off = iconsDrawn();
    for (final MapEntry(key: name, value: on) in drawnWhileOn().entries) {
      if (!name.startsWith('panel_')) {
        continue;
      }
      final drawn = layersOf(off[name]!).single.shape;
      // A point on the frame's line, and one of its empty corners inside.
      expect(drawn.holds(12, 2), isTrue, reason: '⛔premise: $name');
      expect(on.holds(4.4, 4.4), isTrue, reason: '$name is filled');
      expect(drawn.holds(4.4, 4.4), isFalse, reason: '$name is not, off');
      // Half of the twenty pictures' own ink at least is a hole.
      var kept = 0;
      var inked = 0;
      for (var x = 4.5; x < 20; x += .5) {
        for (var y = 4.5; y < 20; y += .5) {
          if (drawn.holds(x, y)) {
            inked += 1;
            kept += on.holds(x, y) ? 1 : 0;
          }
        }
      }
      expect(inked, greaterThan(20), reason: '⛔premise: $name');
      expect(kept, 0, reason: '$name: its picture is a hole');
    }
  });

  testWidgets('an icon stands in its square as its drawing does — each layer '
      'of it, and what is cut out of it', (tester) async {
    final font = File(iconFont).readAsBytesSync();
    await tester.runAsync(
      () => (FontLoader(
        DrawnIcons.solo.fontFamily!,
      )..addFont(Future.value(ByteData.sublistView(font)))).load(),
    );
    const side = 96;
    final drawn = iconsDrawn();
    final on = drawnWhileOn();
    final rowSpan = layersOf(drawn['row_span']!);
    expect(
      [for (final (icon: _, :ink) in DrawnIcons.rowSpan) ink],
      [.45, 1],
      reason: 'the lines over and under the row are faint',
    );
    for (final (name, icon, shape) in [
      for (final (at, layer) in rowSpan.indexed)
        ('row_span $at', DrawnIcons.rowSpan[at].icon, layer.shape),
      for (final (name, icon) in [
        ('solo', DrawnIcons.solo),
        ('keep_colour', DrawnIcons.keepColour),
        ('panel_tools', DrawnIcons.panelTools),
        ('onion_skin', DrawnIcons.onionSkin),
      ])
        (name, icon, layersOf(drawn[name]!).single.shape),
      ('solo, on', DrawnIcons.soloOn, on['solo']!),
      ('onion_skin, on', DrawnIcons.onionSkinOn, on['onion_skin']!),
      ('repeat, on', DrawnIcons.repeatOn, on['repeat']!),
      (
        'panel_timesheet, on',
        DrawnIcons.panelTimesheetOn,
        on['panel_timesheet']!,
      ),
    ]) {
      final shown = await tester.runAsync(() => _inkOf(icon, side));
      // The outlines filled, in the drawing's own square.
      final path = ui.Path();
      for (final line in shape.outlines()) {
        path.addPolygon([
          for (final point in line) ui.Offset(point.x, point.y) * (side / 24),
        ], true);
      }
      final wanted = await tester.runAsync(
        () => _inkOn(
          side,
          (canvas) => canvas.drawPath(path, ui.Paint()..color = _black),
        ),
      );
      // Who lays the letter rounds its edges his own way: the same icon is
      // 1 to 4 % off its drawing on Windows and 6 % on GitHub's Linux
      // (2027-01-02). So it is held to what its own shape makes of a move:
      // less than a quarter of what half a unit of the square would.
      final moved = <double>[
        for (final by in const [ui.Offset(.5, 0), ui.Offset(0, .5)])
          _apart(
            wanted!,
            (await tester.runAsync(
              () => _inkOn(
                side,
                (canvas) => canvas.drawPath(
                  path.shift(by * (side / 24)),
                  ui.Paint()..color = _black,
                ),
              ),
            ))!,
          ),
      ].reduce(math.max);
      expect(moved, greaterThan(.05), reason: '⛔premise: $name draws');
      expect(
        _apart(wanted!, shown!),
        lessThan(moved / 4),
        reason: name,
      );
    }
  });
}

const _black = ui.Color(0xFF000000);

/// How far [shown] is from [wanted], as a share of the ink that is wanted.
double _apart(List<int> wanted, List<int> shown) {
  var apart = 0;
  var inked = 0;
  for (var i = 0; i < wanted.length; i += 1) {
    apart += (wanted[i] - shown[i]).abs();
    inked += wanted[i];
  }
  return apart / inked;
}

/// How much of each pixel [icon] inks, laid in a square of [side].
Future<List<int>> _inkOf(IconData icon, int side) {
  final glyph = TextPainter(
    textDirection: TextDirection.ltr,
    text: TextSpan(
      text: String.fromCharCode(icon.codePoint),
      style: TextStyle(
        inherit: false,
        color: _black,
        fontSize: side.toDouble(),
        fontFamily: icon.fontFamily,
        height: 1,
        leadingDistribution: TextLeadingDistribution.even,
      ),
    ),
  )..layout();
  return _inkOn(side, (canvas) => glyph.paint(canvas, Offset.zero));
}

Future<List<int>> _inkOn(int side, void Function(ui.Canvas) draw) async {
  final recorder = ui.PictureRecorder();
  draw(ui.Canvas(recorder));
  final image = await recorder.endRecording().toImage(side, side);
  final pixels = (await image.toByteData())!;
  image.dispose();
  return [
    for (var at = 3; at < pixels.lengthInBytes; at += 4) pixels.getUint8(at),
  ];
}
