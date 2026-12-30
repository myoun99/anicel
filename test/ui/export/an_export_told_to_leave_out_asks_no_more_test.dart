import 'package:flutter/widgets.dart' show ValueKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/services/brush_frame_store.dart'
    show CelKeptIn, CelReadMiss, CelUnreadableNow;
import 'package:anicel/src/ui/dialogs/unread_cel_window.dart';
import 'package:anicel/src/ui/export/unread_cels_of_a_run.dart';

/// What one export does with the pictures it meets that would not read —
/// 🗣️an-export-goes-out-without-a-cel-it-could-not-read-a-moment-Q2 (유저
/// 12-16 「추천대로」 = b): 「뺀 채로 내보내기」 once, and the rest of that
/// export leaves such pictures out unasked; the next export asks again.
void main() {
  BrushFrameKey cel(String frame) => BrushFrameKey(
    projectId: const ProjectId('p'),
    trackId: const TrackId('t'),
    cutId: const CutId('c'),
    layerId: const LayerId('l'),
    pictureId: PictureId.first(FrameId(frame)),
  );

  const leaveOut = ValueKey<String>('unread-cel-leave-out');
  const readAgain = ValueKey<String>('unread-cel-read-again');

  /// A window the person answers by pressing [pressing], in order — and
  /// how many times it was put up.
  ({Future<void> Function(List<UnreadCelWay>) ask, List<int> asked})
  answering(List<ValueKey<String>> pressing) {
    final asked = <int>[0];
    var next = 0;
    return (
      asked: asked,
      ask: (ways) async {
        asked[0] += 1;
        while (next < pressing.length) {
          final way = ways.singleWhere((way) => way.key == pressing[next]);
          next += 1;
          if (await way.press!()) {
            return;
          }
        }
      },
    );
  }

  test('the second picture that does not read is left out with no window, '
      'and the end names both', () async {
    final run = UnreadCelsOfARun();
    final person = answering([leaveOut]);

    expect(
      await run.met(cel('1'), ask: person.ask, readAgain: () async => false),
      isTrue,
    );
    expect(person.asked.single, 1);
    expect(
      await run.met(cel('2'), ask: person.ask, readAgain: () async => false),
      isTrue,
    );
    expect(person.asked.single, 1, reason: 'not asked again');
    expect(run.leftOut, {cel('1'), cel('2')});
  });

  test('a new export asks again', () async {
    final first = UnreadCelsOfARun();
    final person = answering([leaveOut, leaveOut]);
    await first.met(cel('1'), ask: person.ask, readAgain: () async => false);

    final next = UnreadCelsOfARun();
    await next.met(cel('1'), ask: person.ask, readAgain: () async => false);
    expect(person.asked.single, 2);
    expect(next.leftOut, {cel('1')});
  });

  test('a picture read again is not left out, and the next one that does '
      'not read is asked of again', () async {
    final run = UnreadCelsOfARun();
    var reads = false;
    final person = answering([readAgain, readAgain, readAgain]);
    expect(
      await run.met(
        cel('1'),
        ask: person.ask,
        readAgain: () async {
          final read = reads;
          reads = true;
          return read;
        },
      ),
      isTrue,
      reason: 'read the second time it was asked to',
    );
    expect(run.leftOut, isEmpty);

    await run.met(cel('2'), ask: person.ask, readAgain: () async => true);
    expect(person.asked.single, 2);
    expect(run.leftOut, isEmpty);
  });

  test('a window that went with neither pressed makes no frame again', () async {
    final run = UnreadCelsOfARun();
    final person = answering([readAgain]);
    expect(
      await run.met(cel('1'), ask: person.ask, readAgain: () async => false),
      isFalse,
    );
    expect(run.leftOut, isEmpty);
  });

  group('a render of the run, drawn past them (past)', () {
    CelUnreadableNow missOf(BrushFrameKey cel) => CelUnreadableNow(
      cel,
      why: CelReadMiss.gone,
      keptIn: CelKeptIn.runsRoom,
    );

    /// A render that would not read each of [unread] it has not been told
    /// to leave out — as a renderer handed the run's [leftOut] draws.
    Future<String> Function() drawing(
      UnreadCelsOfARun run,
      List<BrushFrameKey> unread,
    ) => () async {
      for (final cel in unread) {
        if (!run.leftOut.contains(cel)) {
          throw missOf(cel);
        }
      }
      return 'drawn';
    };

    test('left out once, it is drawn again without each, and the end has '
        'why of each', () async {
      final run = UnreadCelsOfARun();
      final person = answering([leaveOut]);
      final misses = <CelUnreadableNow>[];

      expect(
        await run.past(
          drawing(run, [cel('1'), cel('2')]),
          ask: (miss, ways) {
            misses.add(miss);
            return person.ask(ways);
          },
          readAgain: (_) async => false,
        ),
        'drawn',
      );
      expect(person.asked.single, 1);
      expect(misses.single.cel, cel('1'), reason: 'asked of the first');
      expect(run.leftOut, {cel('1'), cel('2')});
      expect(run.leftOutWhy.map((miss) => miss.cel), [cel('1'), cel('2')]);
    });

    test('🚨a picture left out that would not read again stops it — a '
        'renderer not handed what to leave out would be asked of for ever', () async {
      final run = UnreadCelsOfARun();
      final person = answering([leaveOut]);
      // A renderer that draws [cel('1')] whatever it is told — and, so a
      // run that would ask for ever is seen to, gives up past a few.
      var draws = 0;
      await expectLater(
        run.past<String>(
          () async {
            draws += 1;
            if (draws > 4) {
              return 'drawn for ever';
            }
            throw missOf(cel('1'));
          },
          ask: (miss, ways) => person.ask(ways),
          readAgain: (_) async => false,
        ),
        throwsA(isA<CelUnreadableNow>()),
      );
      expect(person.asked.single, 1, reason: 'asked once, then stopped');
      expect(draws, 2, reason: 'drawn, left out, drawn again — and stopped');
    });

    test('a window that went with neither pressed stops it with why', () async {
      final run = UnreadCelsOfARun();
      await expectLater(
        run.past(
          drawing(run, [cel('1')]),
          ask: (miss, ways) async {},
          readAgain: (_) async => false,
        ),
        throwsA(
          isA<CelUnreadableNow>().having((miss) => miss.cel, 'cel', cel('1')),
        ),
      );
    });
  });
}
