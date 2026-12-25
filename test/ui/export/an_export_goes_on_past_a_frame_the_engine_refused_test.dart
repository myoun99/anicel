import 'package:flutter/widgets.dart' show ValueKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart' show GpuRefused;
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/services/editing/default_cut_helpers.dart'
    show createBareCut;
import 'package:anicel/src/ui/dialogs/unread_cel_window.dart';
import 'package:anicel/src/ui/export/export_plan.dart' show ExportFrameTask;
import 'package:anicel/src/native/engine_refusals.dart' show RefusedPlace;
import 'package:anicel/src/ui/export/refused_frames_of_a_run.dart';

/// What one export does with the frames the graphics device refuses (card
/// a-tall-wave-warp-is-refused-by-the-engine-and-blanks-the-canvas, 1.0.2 —
/// 관제: 「한 컷이 거절돼도 나머지 컷은 내보내지고, 무엇을 못 했는지 말해야
/// 합니다」), by the law of a picture that would not read (`UnreadCelsOfARun`).
void main() {
  const leaveOut = ValueKey<String>('refused-frame-leave-out');
  const drawAgain = ValueKey<String>('refused-frame-draw-again');
  final refused = GpuRefused('step 0 runs on 51983 tiles; a page holds 32767');

  /// A window the person answers by pressing [pressing], in order, and
  /// closes with none once they are through — and how many times it was up.
  ({Future<void> Function(GpuRefused, List<UnreadCelWay>) ask, List<int> asked})
  answering(List<ValueKey<String>> pressing) {
    final asked = <int>[0];
    return (
      asked: asked,
      ask: (why, ways) async {
        expect(why, same(refused));
        asked[0] += 1;
        if (asked[0] <= pressing.length) {
          final way = ways.singleWhere(
            (way) => way.key == pressing[asked[0] - 1],
          );
          expect(await way.press!(), isTrue);
        }
      },
    );
  }

  /// The frames 0 to 5 of c1 and the sixth of c2, as [run] takes them: those of
  /// [bad] refused, [out] what goes in their place.
  Future<List<Object?>> exported(
    RefusedFramesOfARun run,
    Set<RefusedPlace> bad,
    Future<void> Function(GpuRefused, List<UnreadCelWay>) ask,
  ) async => [
    for (final place in <RefusedPlace>[
      for (var at = 0; at < 6; at += 1) (of: 'c1', frame: at),
      (of: 'c2', frame: 6),
    ])
      await run.past<Object?>(
        () async => bad.contains(place) ? throw refused : place,
        place: place,
        without: () async => null,
        ask: ask,
      ),
  ];

  List<String> said(RefusedFramesOfARun run) => [
    for (final warning in run.leftOutSaid((at) => '${at + 1}'))
      warning.values['place']!,
  ];

  test('🚨what is refused is asked of once, and what is not goes out: the '
      'end names each, frames that follow one another on one line', () async {
    final run = RefusedFramesOfARun();
    final person = answering([leaveOut]);
    final bad = {
      (of: 'c1', frame: 1),
      (of: 'c1', frame: 2),
      (of: 'c1', frame: 3),
      (of: 'c1', frame: 5),
      (of: 'c2', frame: 6),
    };

    expect(await exported(run, bad, person.ask), [
      (of: 'c1', frame: 0),
      null,
      null,
      null,
      (of: 'c1', frame: 4),
      null,
      null,
    ]);

    expect(person.asked.single, 1);
    expect(said(run), ['c1 · 2–4', 'c1 · 6', 'c2 · 7']);
  });

  test('a file is named as it is, by itself', () async {
    final run = RefusedFramesOfARun();
    final person = answering([leaveOut]);
    for (final name in ['A1.png', 'A2.png']) {
      await run.past<Object?>(
        () async => throw refused,
        place: (of: name, frame: null),
        without: () async => null,
        ask: person.ask,
      );
    }
    expect(said(run), ['A1.png', 'A2.png']);
  });

  test('a frame of a film is named by its cut and where in it, one of a gap '
      'by the cut after it', () {
    final cut = createBareCut(cutId: const CutId('cut7'), name: '7');
    RefusedPlace at(int frame) =>
        refusedPlaceOf(ExportFrameTask(cut: cut, frameIndex: frame));
    expect(at(0), (of: 'c7', frame: 0));
    expect(at(12), (of: 'c7', frame: 12));
    expect(at(-1), (of: 'c7', frame: null));
  });

  test('a new export asks again', () async {
    final person = answering([leaveOut, leaveOut]);
    for (var run = 0; run < 2; run += 1) {
      await exported(RefusedFramesOfARun(), {(of: 'c2', frame: 6)}, person.ask);
    }
    expect(person.asked.single, 2);
  });

  test('a frame drawn again is not left out, and one refused again is asked '
      'of again', () async {
    final run = RefusedFramesOfARun();
    final person = answering([drawAgain, drawAgain]);
    var tries = 0;
    final made = await run.past<String>(
      () async => ++tries < 3 ? throw refused : 'made',
      place: (of: 'c1', frame: 0),
      without: () async => 'without',
      ask: person.ask,
    );
    expect((made, tries, person.asked.single), ('made', 3, 2));
    expect(said(run), isEmpty);
  });

  test('a window that went with neither pressed stops the export, and so '
      'does a device that is gone, or a freed thing asked of — unasked', () async {
    final run = RefusedFramesOfARun();
    final person = answering(const []);
    await expectLater(
      exported(run, {(of: 'c1', frame: 0)}, person.ask),
      throwsA(same(refused)),
    );
    expect(person.asked.single, 1);

    for (final other in [
      GpuRefused('the graphics device is gone'),
      GpuRefused('a plan was asked after it was freed'),
      StateError('the app\'s own'),
    ]) {
      await expectLater(
        run.past<Object?>(
          () async => throw other,
          place: (of: 'c1', frame: 0),
          without: () async => null,
          ask: person.ask,
        ),
        throwsA(same(other)),
      );
    }
    expect(person.asked.single, 1, reason: 'asked of none of them');
    expect(said(run), isEmpty);
  });
}
