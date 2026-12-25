import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/ui/home_page.dart';

import '../../helpers/rail_group_button.dart';

/// 🎯AN OUTLINED BUTTON'S EDGE GOES WITH THE BUTTON (card
/// an-outlined-button-leaves-its-edge-behind, 유저 2026-12-01: 「브러시
/// 도구설정에서만 보이는 리셋이나 설정버튼이 다른 도형도구 툴설정패널에서 버튼
/// 외곽선만 등장」): the brush's reset and detail buttons lay their edge on
/// the dock's sheet (`LiveSheet`), their glyph in their own picture — and
/// the tool settings keep the brush's panel with another tool in hand
/// (`KeyedKeepAliveStack`). With the shape tool in hand, where they stood
/// is what the shape's settings show there.
const _capture = ValueKey<String>('outlined-edge-capture');
const _size = Size(1600, 1000);
const _buttons = ['brush-reset-button', 'brush-detail-button'];

void main() {
  Future<Uint8List> shot(WidgetTester tester) async {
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

  /// The pixels of [box] in which [a] and [b] differ.
  int apart(Uint8List a, Uint8List b, Rect box) {
    final width = _size.width.toInt();
    var differing = 0;
    for (var y = box.top.floor(); y < box.bottom.ceil(); y += 1) {
      for (var x = box.left.floor(); x < box.right.ceil(); x += 1) {
        final i = (y * width + x) * 4;
        if ((a[i] - b[i]).abs() > 1 ||
            (a[i + 1] - b[i + 1]).abs() > 1 ||
            (a[i + 2] - b[i + 2]).abs() > 1) {
          differing += 1;
        }
      }
    }
    return differing;
  }

  Future<void> pick(WidgetTester tester, String tool) async {
    await tester.tap(find.byKey(ValueKey<String>('tool-$tool-button')));
    await tester.pumpAndSettle();
  }

  testWidgets('🎯with the shape tool in hand, where the brush\'s reset and '
      'detail buttons stood shows what the shape\'s settings show', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(_size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      const RepaintBoundary(
        key: _capture,
        child: MaterialApp(home: HomePage()),
      ),
    );
    await tester.pumpAndSettle();
    // The shape's settings before the brush's were ever shown.
    await pick(tester, 'shape');
    await pressToolSettingsButton(tester);
    await tester.pumpAndSettle();
    await scrollRailToItsEnd(tester, right: false);
    await tester.pumpAndSettle();
    final alone = await shot(tester);

    await pick(tester, 'brush');
    // At the foot of the brush's own list, which the panel is shorter than.
    await tester.ensureVisible(find.byKey(ValueKey<String>(_buttons.first)));
    await tester.pumpAndSettle();
    final stood = {
      for (final key in _buttons)
        key: tester.getRect(find.byKey(ValueKey<String>(key))),
    };
    final brush = await shot(tester);
    for (final MapEntry(key: name, value: box) in stood.entries) {
      expect(
        apart(brush, alone, box),
        greaterThan(box.width * box.height / 4),
        reason: '⛔premise: $name is seen at $box with the brush in hand',
      );
    }

    await pick(tester, 'shape');
    expect(
      find.byKey(const ValueKey<String>('brush-reset-button')),
      findsNothing,
      reason: '⛔premise: the shape tool\'s settings stand in the panel',
    );
    expect(
      find.byKey(
        const ValueKey<String>('brush-reset-button'),
        skipOffstage: false,
      ),
      findsOneWidget,
      reason: '⛔premise: the brush\'s panel is kept, shown not',
    );
    final shape = await shot(tester);
    for (final MapEntry(key: name, value: box) in stood.entries) {
      expect(
        apart(shape, alone, box),
        0,
        reason: 'where $name stood with the brush in hand',
      );
    }
  });
}
