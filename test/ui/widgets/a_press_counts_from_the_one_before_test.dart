import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/ui/widgets/handed_over.dart';

/// 🗣️F-748: what the next press of a control counts from.
void main() {
  testWidgets('a value handed over stands until the next frame, and asks for '
      'that one itself', (tester) async {
    await tester.pumpWidget(const SizedBox());
    expect(tester.binding.hasScheduledFrame, isFalse, reason: '⛔premise');

    final handed = HandedOver<int>();
    expect(handed.orBuilt(1), 1);
    handed.note(3);
    expect(handed.orBuilt(1), 3);
    handed.note(4);
    expect(handed.orBuilt(1), 4);

    // 🚨A host that makes nothing of it builds nothing: the control would
    // count from what was refused until something else moved.
    expect(tester.binding.hasScheduledFrame, isTrue);
    await tester.pump();
    expect(handed.orBuilt(1), 1);
  });
}
