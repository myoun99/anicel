import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/ui/sheet/sheet_playhead.dart';

/// 🗣️F-711 (유저 2026-12-15): 「왼쪽끝의 컷 이름 칸이랑 오른쪽끝의 초수
/// 칸에만 칠하도록. 즉 사각형 두개가됨? 그 사이는 칠하지않음」 — the sheets'
/// one playhead layer washes each place it is handed, and nothing between.
void main() {
  test('two places, two washes, and the paper between them clear', () async {
    const paper = Size(100, 20);
    final painter = SheetPlayheadPainter(
      placeOf: () => const [
        Rect.fromLTRB(0, 0, 10, 20),
        Rect.fromLTRB(90, 0, 100, 20),
      ],
      paper: paper,
      facts: Object(),
    );
    final recorder = ui.PictureRecorder();
    painter.paint(Canvas(recorder), paper);
    final image = await recorder.endRecording().toImage(100, 20);
    final bytes = (await image.toByteData())!;
    int alphaAt(int x, int y) => bytes.getUint8((y * 100 + x) * 4 + 3);

    expect(alphaAt(5, 10), isNonZero, reason: 'the cut name');
    expect(alphaAt(95, 10), isNonZero, reason: 'the seconds');
    expect(alphaAt(50, 10), 0, reason: 'the picture between them');
  });
}
