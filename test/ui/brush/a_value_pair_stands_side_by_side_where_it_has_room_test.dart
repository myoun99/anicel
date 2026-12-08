import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/ui/brush/brush_tool_state.dart';
import 'package:anicel/src/ui/brush/tool_setting_rows.dart';
import 'package:anicel/src/ui/brush/tool_settings_panel.dart';
import 'package:anicel/src/ui/theme/app_theme.dart';
import 'package:anicel/src/ui/widgets/field_slider.dart';
import 'package:anicel/src/ui/widgets/value_box_row.dart';

/// 🗣️F-668 (유저 2026-12-08): 「x랑 y값 조절하는곳 fx같은거 그대로 법
/// 통일해서 사용 — 예를들어 변형도구의 x랑 y 바꾸는거, 해당 영역에서
/// 좌우공간 있으면 fx처럼 X Y 같은열에 표시한다던가. 없으면 지금처럼
/// 한줄마다」 — a setting's two numbers stand on its name's line by the fx
/// rail's own row where they have the rail's room, and a line each where
/// they do not.
void main() {
  Finder key(String keyValue) => find.byKey(ValueKey<String>(keyValue));

  /// The least row width whose value room is at least [room]
  /// ([ToolSettingValuePair.valueIn]).
  double rowFor(double room) {
    var low = 0.0;
    var high = 4000.0;
    for (var step = 0; step < 60; step += 1) {
      final middle = (low + high) / 2;
      if (ToolSettingValuePair.valueIn(
            middle,
            end: FieldSlider.handsReach,
          ) >=
          room) {
        high = middle;
      } else {
        low = middle;
      }
    }
    return high;
  }

  Future<void> pumpPair(WidgetTester tester, double width) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: width,
              child: const ToolSettingValuePair(
                label: 'P',
                first: SizedBox(
                  key: ValueKey<String>('first'),
                  width: double.infinity,
                  height: 20,
                ),
                second: SizedBox(
                  key: ValueKey<String>('second'),
                  width: double.infinity,
                  height: 20,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  testWidgets('🚨the pair stands on one line from the fx rail\'s room, and '
      'a line each a pixel short of it', (tester) async {
    const room = ValueBoxRow.pairExtent;
    await pumpPair(tester, rowFor(room));
    expect(
      tester.getTopLeft(key('second')).dy,
      tester.getTopLeft(key('first')).dy,
      reason: 'side by side, as the rail lays a lane\'s pair',
    );
    expect(
      tester.getTopLeft(key('second')).dx,
      tester.getTopRight(key('first')).dx + ValueBoxRow.gap,
    );
    expect(
      tester.getSize(key('first')).width,
      tester.getSize(key('second')).width,
    );
    expect(
      tester.getTopRight(key('second')).dx -
          tester.getTopLeft(key('first')).dx,
      moreOrLessEquals(
        ToolSettingValuePair.valueIn(
          rowFor(room),
          end: FieldSlider.handsReach,
        ),
      ),
      reason: 'the room the law reads is the room the row lays',
    );

    await pumpPair(tester, rowFor(room - 1));
    expect(
      tester.getTopLeft(key('second')).dy,
      greaterThan(tester.getBottomLeft(key('first')).dy),
      reason: 'the second under the first, its line nameless',
    );
    expect(
      tester.getTopLeft(key('second')).dx,
      tester.getTopLeft(key('first')).dx,
    );
  });

  testWidgets('🚨the transform tool\'s pairs take the law: a line each in a '
      'narrow panel, side by side in a wide one', (tester) async {
    Future<void> pumpMove(double width) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(),
          home: Scaffold(
            body: SizedBox(
              width: width,
              height: 900,
              child: ToolSettingsPanel(
                state: BrushToolState.defaults.copyWith(tool: CanvasTool.move),
                onChanged: (_) {},
              ),
            ),
          ),
        ),
      );
      await tester.pump();
    }

    const pairs = [
      ('move-x-field', 'move-y-field'),
      ('move-scale-x-field', 'move-scale-y-field'),
      ('move-anchor-x-field', 'move-anchor-y-field'),
    ];
    await pumpMove(300);
    for (final (x, y) in pairs) {
      expect(
        tester.getTopLeft(key(y)).dy,
        greaterThan(tester.getTopLeft(key(x)).dy),
        reason: '$y under $x',
      );
    }
    await pumpMove(700);
    for (final (x, y) in pairs) {
      expect(
        tester.getTopLeft(key(y)).dy,
        tester.getTopLeft(key(x)).dy,
        reason: '$y beside $x',
      );
      expect(
        tester.getTopLeft(key(y)).dx,
        greaterThan(tester.getTopRight(key(x)).dx),
      );
    }
  });
}
