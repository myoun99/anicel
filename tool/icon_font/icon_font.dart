import 'dart:io';

import 'font_file.dart';
import 'glyph_shape.dart';
import 'svg_drawing.dart';

/// Makes the app's own icons of their drawings:
///
///     dart tool/icon_font/icon_font.dart
///
/// writes [iconFont] and the names its glyphs go by, [iconNames]. Run it
/// after a drawing changes: `the_icon_font_is_its_drawings_test` is red till
/// then.
///
/// ★A FONT, as Material's icons are: every place an icon stands takes an
/// `IconData`, a page of them is laid from one atlas, and ink that lets
/// light through is even where two strokes cross.
///
/// 🗣️The drawings are the user's choice (유저 2026-12-31, card
/// icons-say-what-they-open: 「패널 A로하고」 · 「시아게는 4」 · 「솔로는
/// 5로하자」). `drawings/panel` holds what stands in a panel's frame, and a
/// button that means the same wears it without the frame ([_unframed]).
void main() {
  final icons = iconsDrawn();
  final glyphs = <Outlines>[];
  final names = StringBuffer(_head);
  for (final name in icons.keys.toList()..sort()) {
    final layers = layersOf(icons[name]!);
    names.write(_declared(name, layers, _firstCode + glyphs.length));
    glyphs.addAll([for (final layer in layers) layer.shape.outlines()]);
  }
  names.write('}\n');
  File(iconNames).writeAsStringSync('$names');
  File(iconFont).writeAsBytesSync(
    fontFile(
      family: _family,
      version: drawingsDigest(),
      firstCode: _firstCode,
      glyphs: glyphs,
    ),
  );
  stdout.writeln('${icons.length} icons, ${glyphs.length} glyphs');
}

const String iconFont = 'assets/fonts/AnicelIcons.ttf';
const String iconNames = 'lib/src/ui/widgets/drawn_icons.dart';
const String _home = 'tool/icon_font';
const String _family = 'Anicel Icons';
const int _firstCode = 0xE000;

/// Every icon by its name, as the drawings laid one over another in it.
Map<String, List<SvgDrawing>> iconsDrawn() => {
  for (final name in _named('panel'))
    'panel_$name': [_drawn('frame'), _drawn('panel/$name')],
  for (final name in _unframed) name: [_drawn('panel/$name', bare: true)],
  for (final name in _named('bare')) name: [_drawn('bare/$name')],
  for (final name in _named('.'))
    if (name != 'frame') name: [_drawn(name)],
};

/// What a panel shows that a button shows too, without the panel's frame —
/// but for the timesheet and the envelope, which are nothing without an edge
/// and have one of their own (`drawings/bare`).
const List<String> _unframed = [
  'effects',
  'onion_skin',
  'tool_settings',
  'tools',
];

/// How much larger a drawing stands without its frame, and how much finer its
/// pens are then: as large as an icon is, and drawn as heavily.
const double _bareScale = 1.42;
const double _barePens = 0.82;

/// The part of an icon that takes [ink] of the colour it is drawn in.
typedef IconLayer = ({double ink, Shape shape});

/// What the font is made from, told in few letters: the drawings and this
/// tool. The font carries it as its version.
String drawingsDigest() {
  final files = [
    for (final file in Directory(_home).listSync(recursive: true))
      if (file is File) file.path.replaceAll(r'\', '/'),
  ]..sort();
  var sum = 0x811C9DC5;
  for (final path in files) {
    final said = File(path).readAsStringSync().replaceAll('\r\n', '\n');
    for (final unit in '$path\n$said'.codeUnits) {
      sum = ((sum ^ unit) * 0x01000193) & 0xFFFFFFFF;
    }
  }
  return sum.toRadixString(16).padLeft(8, '0');
}

List<String> _named(String folder) => [
  for (final file in Directory('$_home/drawings/$folder').listSync())
    if (file is File) file.uri.pathSegments.last.replaceAll('.svg', ''),
]..sort();

SvgDrawing _drawn(String name, {bool bare = false}) => SvgDrawing.of(
  File('$_home/drawings/$name.svg').readAsStringSync(),
  scale: bare ? _bareScale : 1,
  pens: bare ? _barePens : 1,
);

/// [drawings] laid one over another, by how much ink their marks take — the
/// faintest first, and none of it under what takes all of it.
List<IconLayer> layersOf(List<SvgDrawing> drawings) {
  final shapes = <double, Shape>{};
  for (final (:mark, :ink, :cuts) in [
    for (final drawing in drawings) ...drawing.marks,
  ]) {
    if (cuts) {
      for (final shape in shapes.values) {
        shape.cut(mark);
      }
    } else {
      (shapes[ink] ??= Shape()).add(mark);
    }
  }
  final whole = shapes[1.0];
  for (final MapEntry(key: ink, value: shape) in shapes.entries) {
    if (ink < 1 && whole != null) {
      shape.cutBy(whole);
    }
  }
  return [
    for (final ink in shapes.keys.toList()..sort())
      (ink: ink, shape: shapes[ink]!),
  ];
}

const String _head =
    '''
import 'package:flutter/widgets.dart' show IconData;

/// THE APP'S OWN ICONS, by what each is a picture of. ⚠️Written by
/// `tool/icon_font/icon_font.dart` from the drawings beside it — ⛔not by
/// hand.
///
/// What an action's button wears is said in one place, and not here
/// (`editorActionIcon`, `editorActionGlyph`).
///
/// One whose parts take less than all of the ink is a list of them, the
/// faintest first (`LayeredGlyph`).
abstract final class DrawnIcons {
  static const String _family = '$_family';
''';

String _declared(String name, List<IconLayer> layers, int code) {
  final words = name.split('_');
  final camel = [
    words.first,
    for (final word in words.skip(1)) word[0].toUpperCase() + word.substring(1),
  ].join();
  String icon(int at) =>
      'IconData(0x${at.toRadixString(16).toUpperCase()}, fontFamily: _family)';
  if (layers.length == 1) {
    return '  static const IconData $camel =\n      ${icon(code)};\n';
  }
  return [
    '  static const List<({IconData icon, double ink})> $camel = [\n',
    for (final (at, layer) in layers.indexed)
      '    (icon: ${icon(code + at)}, ink: ${layer.ink}),\n',
    '  ];\n',
  ].join();
}
