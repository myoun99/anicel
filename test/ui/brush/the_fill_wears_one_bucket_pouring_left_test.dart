import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/ui/brush/brush_tool_state.dart';
import 'package:anicel/src/ui/brush/tool_glyph.dart';
import 'package:anicel/src/ui/brush/tool_library_panel.dart';
import 'package:anicel/src/ui/brush/tool_press.dart';
import 'package:anicel/src/ui/brush/tools_panel.dart';
import 'package:anicel/src/ui/shortcuts/editor_action_registry.dart'
    show toolActionIdFor;
import 'package:anicel/src/ui/theme/app_theme.dart';

import '../../helpers/app_faces.dart';
import '../../helpers/dart_sources.dart';

/// 🗣️F-645 (유저 2026-12-03): 「지금의 아래에 막대 없는 채우기 아이콘(현
/// 채우기도구 커서 아이콘)을 채우기도구로서 두고, 방향도 커서랑 똑같이
/// 왼쪽되도록. 그러고 색 편집의 색변환은 아래에 막대가 있는 버전의 채우기
/// 아이콘을 쓰도록. 방향도 왼쪽으로」.
///
/// The cursor's place is `the_bucket_drops_where_it_fills_test`; the colour
/// convert's row is `pixel_verbs_reach_the_ui_test`.
void main() {
  setUpAll(loadIcons);

  /// Every pixel's alpha of [glyph], painted white in an icon's square of
  /// [side] at [_scale]×, with half a square of room on every side: ink a
  /// turn or a lowering puts outside the square is ink on the button too.
  Future<_Ink> inkOf(WidgetTester tester, Widget glyph, double side) async {
    final key = GlobalKey();
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Center(
          child: RepaintBoundary(
            key: key,
            child: Padding(
              padding: EdgeInsets.all(side / 2),
              child: IconTheme(
                data: IconThemeData(
                  size: side,
                  color: const Color(0xFFFFFFFF),
                ),
                child: glyph,
              ),
            ),
          ),
        ),
      ),
    );
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(key),
    );
    final bytes = (await tester.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: _scale);
      try {
        return (await image.toByteData())!;
      } finally {
        image.dispose();
      }
    }))!;
    final square = (side * _scale).round();
    final n = 2 * square;
    return _Ink(n, square, [
      for (var i = 0; i < n * n; i += 1) bytes.getUint8(i * 4 + 3),
    ]);
  }

  group('🎯the glyph\'s pose', () {
    testWidgets('⛔premise: the font\'s own glyph has its bar and pours '
        'right', (tester) async {
      final ink = await inkOf(tester, const Icon(FillGlyph.icon), 22);
      expect(ink.hasABar, isTrue);
      expect(ink.poursLeft, isFalse);
    });

    for (final side in [16.0, 18.0, 20.0, 22.0]) {
      testWidgets('the tool\'s bucket at $side pours left with no bar', (
        tester,
      ) async {
        final ink = await inkOf(
          tester,
          const FillGlyphIcon(FillGlyph.tool),
          side,
        );
        expect(ink.hasABar, isFalse);
        expect(ink.poursLeft, isTrue);
      });

      testWidgets('the colour convert\'s bucket at $side pours left over '
          'its bar', (tester) async {
        final ink = await inkOf(
          tester,
          const FillGlyphIcon(FillGlyph.withBar),
          side,
        );
        expect(ink.hasABar, isTrue);
        expect(ink.poursLeft, isTrue);
      });
    }
  });

  bool wearsTheTool(Widget widget) =>
      widget is FillGlyphIcon && widget.glyph == FillGlyph.tool;

  testWidgets('the rail\'s fill button wears the tool\'s bucket', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: Material(
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: ToolsPanel.dockWidth,
              height: 800,
              child: ToolsPanel(tool: CanvasTool.brush, onPress: (_) {}),
            ),
          ),
        ),
      ),
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey<String>('tool-fill-button')),
        matching: find.byWidgetPredicate(wearsTheTool),
      ),
      findsOneWidget,
    );
  });

  testWidgets('the tool library\'s fill tile wears the tool\'s bucket', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ToolLibraryPanel(
            tool: CanvasTool.fill,
            onPress: (_) {},
            brushLibrary: const SizedBox.shrink(),
          ),
        ),
      ),
    );
    final tile = toolActionIdFor(const ToolTilePress(CanvasTool.fill));
    expect(
      find.descendant(
        of: find.byKey(ValueKey<String>('sub-$tile')),
        matching: find.byWidgetPredicate(wearsTheTool),
      ),
      findsOneWidget,
    );
  });

  test('🚨the fill\'s glyph is named in ONE file — the pose every place '
      'reads, so no place draws it its own way', () {
    final glyph = RegExp(r'Icons\.format_color_fill\w*');
    expect([
      for (final file in dartFilesUnder('lib'))
        if (glyph.hasMatch(file.readAsStringSync())) libPath(file),
    ], ['lib/src/ui/brush/tool_glyph.dart']);
  });
}

const double _scale = 4;

/// [n] by [n] pixels' alphas, row by row, around an icon's square of
/// [square] pixels in their middle.
class _Ink {
  _Ink(this.n, this.square, this.alpha);

  final int n;
  final int square;
  final List<int> alpha;

  bool _inked(int x, int y) => alpha[y * n + x] > 64;

  int _inkIn(int y) => [for (var x = 0; x < n; x += 1) x].where(
    (x) => _inked(x, y),
  ).length;

  /// A row inked across most of the square: the glyph's colour bar.
  bool _isTheBar(int y) => _inkIn(y) >= square * 0.8;

  bool get hasABar => [for (var y = 0; y < n; y += 1) y].any(_isTheBar);

  /// The ink of the bucket's lowest rows, above any bar, lies left of the
  /// middle: the drop is the lowest thing the bucket holds and the bucket's
  /// corner is narrow, so their middle is the side the drop falls at.
  bool get poursLeft {
    final rows = [
      for (var y = 0; y < n; y += 1)
        if (_inkIn(y) > 0 && !_isTheBar(y)) y,
    ];
    final lowest = rows.reduce((a, b) => a > b ? a : b);
    var weight = 0;
    var moment = 0;
    for (final y in rows.where((y) => y > lowest - square * 0.15)) {
      for (var x = 0; x < n; x += 1) {
        weight += alpha[y * n + x];
        moment += alpha[y * n + x] * x;
      }
    }
    return moment / weight < n / 2;
  }
}
