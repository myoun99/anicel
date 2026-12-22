import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/conte/conte_camera_room.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/cut_metadata.dart';
import 'package:anicel/src/models/sheet_memo_side.dart';
import 'package:anicel/src/models/layer_mark.dart';
import 'package:anicel/src/models/layer_process.dart';
import 'package:anicel/src/models/layer_section_defaults.dart';

void main() {
  group('CutMetadata', () {
    test('empty metadata has no memo', () {
      const metadata = CutMetadata.empty();

      expect(metadata.memo, '');
      expect(metadata.rightMemo, '');
      expect(metadata.writtenMemo, '');
    });

    // 🗣️F-542 (유저 2026-11-02): 「타임시트 메모란, 텍스트 공간 왼쪽 오른쪽
    // 두개로 나누자」 · Q1: 「둘 다 동일한 메모」.
    test('🚨each side has a memo of its own, by the one law', () {
      const right = SheetMemoSide.right;
      final written = const CutMetadata.empty()
          .withMemo('Left')
          .withMemo('Right', side: right);
      expect(written.memo, 'Left');
      expect(written.memoOn(SheetMemoSide.left), 'Left');
      expect(written.memoOn(right), 'Right');
      expect(written.rightMemo, 'Right');
      expect(written.writtenMemo, 'Left\nRight', reason: 'the left first');
      expect(written.withMemo('', side: right).rightMemo, '');
      expect(written.withMemo('', side: right).memo, 'Left');

      final saved = written.toJson();
      expect(saved['rightPageNotes'], ['Right']);
      expect(CutMetadata.fromJson(saved), written);
      expect(
        const CutMetadata.empty().toJson(),
        isNot(contains('rightPageNotes')),
      );

      const one = CutMetadata(rightMemo: 'a');
      expect(one, const CutMetadata(rightMemo: 'a'));
      expect(one.hashCode, const CutMetadata(rightMemo: 'a').hashCode);
      expect(one, isNot(const CutMetadata(rightMemo: 'b')));
      expect(one, isNot(const CutMetadata(memo: 'a')));
      expect(one.copyWith(memo: 'b').rightMemo, 'a');
      expect(one.toString(), contains('rightMemo: a'));
    });

    test('🗣️the colour label is part of the value — metadata differing only '
        'in its label is different metadata (유저 2026-09-26: 컷별 색라벨)', () {
      const key = LayerMark(process: LayerProcess.key);
      const labelled = CutMetadata(mark: key);

      expect(labelled, isNot(const CutMetadata()));
      expect(labelled, const CutMetadata(mark: key));
      expect(labelled.hashCode, const CutMetadata(mark: key).hashCode);
    });

    test('value equality uses the memos', () {
      const metadata = CutMetadata(memo: 'Check expression.');
      const sameMetadata = CutMetadata(memo: 'Check expression.');
      const differentMetadata = CutMetadata(memo: 'FX-heavy cut.');

      expect(metadata, sameMetadata);
      expect(metadata.hashCode, sameMetadata.hashCode);
      expect(metadata, isNot(differentMetadata));
    });

    test('withMemo changes that side\'s memo only', () {
      const metadata = CutMetadata(memo: 'Original note', rightMemo: 'R');

      expect(
        metadata.withMemo('Updated note'),
        const CutMetadata(memo: 'Updated note', rightMemo: 'R'),
      );
    });

    test('toJson writes the memo as the first page\'s, and nothing when '
        'there is none', () {
      // A build that keeps a memo by page reads it on the page it is on.
      expect(const CutMetadata(memo: 'General').toJson(), {
        'pageNotes': ['General'],
      });
      expect(const CutMetadata.empty().toJson(), isEmpty);
    });

    // 🗣️F-740 (유저 2026-12-21): 「우리앱도 첫번째 페이지에만 메모란
    // 작성가능하게. 두번째부턴 삭제」 — a file a build of F-301 wrote may
    // have memos on later pages: they are kept, on the first page's.
    test('🚨fromJson reads a memo written on later pages as the first '
        'page\'s, a line each in page order — none lost, no blank lines', () {
      expect(
        CutMetadata.fromJson({
          'pageNotes': ['General', '', 'Third'],
          'rightPageNotes': ['', 'R2'],
        }),
        const CutMetadata(memo: 'General\nThird', rightMemo: 'R2'),
      );
      expect(
        CutMetadata.fromJson({
          'pageNotes': ['General'],
        }),
        const CutMetadata(memo: 'General'),
      );
    });

    // The save law (유저 2026-10-06): an older shape is not read — the
    // archive refuses its format by number (v11).
    test('fromJson reads no one-per-cut note', () {
      expect(
        CutMetadata.fromJson({'note': 'General'}),
        const CutMetadata.empty(),
      );
    });

    test('fromJson defaults missing memos to empty metadata', () {
      final metadata = CutMetadata.fromJson({
        'actionMemo': 'Old action.',
        'dialogueMemo': 'A: Wait!',
      });

      expect(metadata, const CutMetadata.empty());
    });

    test('I-82: a cut takes the format\'s camera room until it keeps one of '
        'its own — written only then, and given back by null', () {
      expect(const CutMetadata.empty().conteCameraRoom, isNull);
      expect(
        const CutMetadata.empty().toJson().containsKey('conteCameraRoom'),
        isFalse,
      );
      for (final room in ConteCameraRoom.values) {
        final own = const CutMetadata.empty().copyWith(conteCameraRoom: room);
        expect(CutMetadata.fromJson(own.toJson()), own, reason: '$room');
        expect(own, isNot(const CutMetadata.empty()), reason: '$room');
        expect(
          own.copyWith(scene: 'S1').conteCameraRoom,
          room,
          reason: 'another change keeps it',
        );
        expect(
          own.copyWith(conteCameraRoom: null),
          const CutMetadata.empty(),
          reason: 'null gives it back to the format',
        );
      }
      expect(
        CutMetadata.fromJson(const {'conteCameraRoom': 'unknown'})
            .conteCameraRoom,
        isNull,
      );
    });
  });

  group('Cut metadata', () {
    test('defaults to empty metadata', () {
      final cut = _cut();

      expect(cut.metadata, const CutMetadata.empty());
    });

    test('copyWith updates metadata and preserves other fields', () {
      final cut = _cut();
      const metadata = CutMetadata(memo: 'FX-heavy cut.');

      final updatedCut = cut.copyWith(metadata: metadata);

      expect(updatedCut.metadata, metadata);
      expect(updatedCut.id, cut.id);
      expect(updatedCut.name, cut.name);
      expect(updatedCut.layers, cut.layers);
      expect(updatedCut.duration, cut.duration);
      expect(updatedCut.canvasSize, cut.canvasSize);
    });

    test('round-trips non-empty metadata through JSON', () {
      final cut = _cut().copyWith(
        metadata: const CutMetadata(memo: 'FX-heavy cut.'),
      );

      final restoredCut = Cut.fromJson(cut.toJson());

      // Loading backfills the SE/instruction fixture rows.
      expect(
        restoredCut,
        cut.copyWith(layers: withEnsuredSectionLayers(cut.id, cut.layers)),
      );
      expect(restoredCut.metadata, cut.metadata);
    });

    test('fromJson defaults missing metadata to empty metadata', () {
      final json = _cut().toJson()..remove('metadata');

      final restoredCut = Cut.fromJson(json);

      expect(restoredCut.metadata, const CutMetadata.empty());
    });

    test('equality includes metadata', () {
      final cut = _cut();
      final cutWithMetadata = cut.copyWith(
        metadata: const CutMetadata(memo: 'Camera shakes after impact.'),
      );

      expect(cutWithMetadata, isNot(cut));
      expect(
        cutWithMetadata,
        _cut().copyWith(
          metadata: const CutMetadata(memo: 'Camera shakes after impact.'),
        ),
      );
    });
  });
}

Cut _cut() {
  return Cut(
    id: const CutId('cut-1'),
    name: 'Cut 1',
    layers: const [],
    duration: 24,
    canvasSize: const CanvasSize(width: 1920, height: 1080),
  );
}
