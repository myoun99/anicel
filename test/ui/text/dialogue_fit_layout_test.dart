import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/se_dialogue_spacing.dart';
import 'package:anicel/src/ui/text/dialogue_fit_layout.dart';

/// 🗣️F-496 ③ (유저 2026-10-28): 「왼쪽정렬로 둬서 1코마부터 첫번째 글자가
/// 시작되도록. 대사 오프셋은 이 시작되는 위치를 변경함. 1코마기준으로
/// 움직임. 글자별 코마는 … 3코마로 설정하면 글자 하나당 3코마의 공간을
/// 차지하는느낌」.
void main() {
  // Twelve frames of 10.
  List<DialogueGlyphSlot> slots(
    int glyphs, {
    int frames = 12,
    SeDialogueSpacing spacing = SeDialogueSpacing.standard,
    List<int> edges = const [],
  }) => dialogueGlyphSlots(
    glyphCount: glyphs,
    frames: frames,
    mainExtent: frames * 10.0,
    spacing: spacing,
    edges: edges,
  );

  test('glyph i stands on the frame i koma in, its koma to grow into', () {
    expect(slots(3), [
      (cellStart: 0.0, cellExtent: 10.0, roomExtent: 30.0),
      (cellStart: 30.0, cellExtent: 10.0, roomExtent: 30.0),
      (cellStart: 60.0, cellExtent: 10.0, roomExtent: 30.0),
    ], reason: 'from the first frame, three a glyph — the standard');
  });

  test('the offset moves the first glyph by frames, and the rest with it',
      () {
    expect(
      slots(
        2,
        spacing: const SeDialogueSpacing(offset: 2, komaPerGlyph: 4),
      ).map((slot) => slot.cellStart),
      [20.0, 60.0],
    );
  });

  test('glyphs too many for the frames after the offset share them '
      'evenly — the offset stays where it was set', () {
    expect(
      slots(4, frames: 6, spacing: const SeDialogueSpacing(offset: 2)),
      [
        for (final at in [20.0, 30.0, 40.0, 50.0])
          (cellStart: at, cellExtent: 10.0, roomExtent: 10.0),
      ],
    );
    expect(
      slots(8, frames: 4).first,
      (cellStart: 0.0, cellExtent: 5.0, roomExtent: 5.0),
      reason: 'half a frame each: its cell no longer than its share',
    );
  });

  /// What [found] stands on and has to grow into, in frames.
  List<(Matcher, Matcher)> shares(List<(double, double)> found) => [
    for (final (at, room) in found)
      (closeTo(at * 10, 1e-9), closeTo(room * 10, 1e-9)),
  ];
  void expectShares(
    List<DialogueGlyphSlot> found,
    List<(double, double)> wanted, {
    String? reason,
  }) {
    expect(found, hasLength(wanted.length), reason: reason);
    for (final (index, (at, room)) in shares(wanted).indexed) {
      expect(found[index].cellStart, at, reason: '$index · $reason');
      expect(found[index].roomExtent, room, reason: '$index · $reason');
    }
  }

  // ↩️F-496-Q4 (12-18 「글자는 늘 한 코마 위에」) stood each on the first whole
  // koma of its share: 0, 3, 6, 9 of these eleven, three koma to each but
  // the last.
  test('🗣️F-729-Q1: the moment their koma do not all fit, the glyphs share '
      'the frames evenly — every one the same width', () {
    expectShares(slots(4), [(0, 3), (3, 3), (6, 3), (9, 3)],
        reason: '⛔전제: twelve koma hold three each');
    expectShares(slots(4, frames: 11), [
      (0, 2.75), (2.75, 2.75), (5.5, 2.75), (8.25, 2.75),
    ], reason: 'a koma short');
    expect(
      slots(4, frames: 11).map((slot) => slot.cellExtent),
      everyElement(10.0),
      reason: 'a glyph its frame holds stands in the middle of a frame',
    );
    expectShares(
      slots(4, frames: 12, spacing: const SeDialogueSpacing(offset: 2)),
      [(2, 2.5), (4.5, 2.5), (7, 2.5), (9.5, 2.5)],
      reason: 'counted from the offset, which stays where it was set',
    );
  });

  // ↩️F-496-Q3 asked the koma the glyph stood on.
  test('🗣️F-729-Q1: a glyph across a cut\'s edge is of the cut the middle '
      'of its share is in, and each cut\'s share its frames evenly', () {
    // Shares of 2.75: the middles are 1.375, 4.125, 6.875 and 9.625.
    final found = slots(4, frames: 11, edges: [6]);
    expectShares(found, [(0, 3), (3, 3), (6, 2.5), (8.5, 2.5)]);
    expect(dialogueGlyphsShownIn(found, to: 60), (first: 0, end: 2));
    expect(dialogueGlyphsShownIn(found, from: 60), (first: 2, end: 4));
  });

  test('a glyph whose middle lies on the edge is the next cut\'s', () {
    // Shares of two: the second glyph's middle is the third frame's start.
    expectShares(
      slots(3, frames: 6, edges: [3]),
      [(0, 3), (3, 1.5), (4.5, 1.5)],
    );
    // Seven to thirty: shares of 30/7 — the fourth's middle is 15, whatever
    // a division comes to.
    expect(
      slots(7, frames: 30, edges: [15], spacing: const SeDialogueSpacing(
        komaPerGlyph: 5,
      )).map((slot) => slot.cellStart < 150),
      [true, true, true, false, false, false, false],
    );
  });

  test('every edge inside the glyphs\' frames divides them — a cut too '
      'short for a glyph has none, and the others keep to their own', () {
    expectShares(slots(4, frames: 11, edges: [4, 6]), [
      (0, 4), (4, 2), (6, 2.5), (8.5, 2.5),
    ]);
    expectShares(slots(4, frames: 11, edges: [3, 4]), [
      (0, 3), (4, 7 / 3), (4 + 7 / 3, 7 / 3), (4 + 14 / 3, 7 / 3),
    ], reason: 'no middle lies on the fourth frame');
    for (final (edges, reason) in const [
      ([-3, 0], 'before the offset'),
      ([1], 'where they start'),
      ([11], 'where the block ends'),
      ([20], 'past the block'),
    ]) {
      expectShares(
        slots(
          4,
          frames: 11,
          edges: edges,
          spacing: const SeDialogueSpacing(offset: 1),
        ),
        [(1, 2.5), (3.5, 2.5), (6, 2.5), (8.5, 2.5)],
        reason: reason,
      );
    }
    for (final count in [3, 4]) {
      expect(
        slots(count, edges: [4]),
        slots(count),
        reason: 'glyphs whose koma all fit — the last of them to the end '
            '— stand on them, cut or no cut',
      );
    }
  });

  test('an offset past the block stands on its last frame', () {
    expect(
      slots(1, frames: 4, spacing: const SeDialogueSpacing(offset: 9)),
      [(cellStart: 30.0, cellExtent: 10.0, roomExtent: 10.0)],
    );
  });

  test('no glyphs, or a block of no frames, lay nothing', () {
    expect(slots(0), isEmpty);
    expect(slots(3, frames: 0), isEmpty);
  });

  test('🚨F-358: a window shows the glyphs whose frame it holds — the '
      'whole block\'s, not its own share laid again', () {
    // Cell centres 5, 35, 65.
    final three = slots(3);
    expect(dialogueGlyphsShownIn(three), (first: 0, end: 3));
    expect(
      dialogueGlyphsShownIn(three, from: 35),
      (first: 1, end: 3),
      reason: 'a centre on the opening edge is the window\'s',
    );
    expect(
      dialogueGlyphsShownIn(three, from: 36, to: 65),
      (first: 2, end: 2),
      reason: 'and one on the closing edge is the next window\'s',
    );
    expect(dialogueGlyphsShownIn(const [], from: 10), (first: 0, end: 0));
  });

  // F-93's narrowing moved to `word_condensation_test.dart` with the rule
  // itself — it is every block word's now, not the dialogue's alone.
}
