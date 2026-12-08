import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/services/playback/playback_frame_mapping.dart';
import 'package:anicel/src/services/playback/playback_lap.dart';

/// [PlaybackLap]: the frames a run's clock goes round — all of them, or the
/// frames selected (playback-plays-the-selected-range, 유저 2026-12-01:
/// 「선택구간만 재생 만들자. tvp처럼」), on the run's own axis.
void main() {
  const lap = PlaybackLap(start: 3, endExclusive: 7);

  test('a frame counted on past the end comes round to the start', () {
    expect(lap.fold(3), 3);
    expect(lap.fold(6), 6);
    expect(lap.fold(7), 3);
    expect(lap.fold(12), 4);
  });

  test('how far on a frame lies goes round the end', () {
    expect(lap.ahead(4, 6), 2);
    expect(lap.ahead(6, 3), 1);
    expect(lap.ahead(5, 5), 0);
  });

  test('a seek stands on the lap\'s end nearest it', () {
    expect(lap.clamp(0), 3);
    expect(lap.clamp(5), 5);
    expect(lap.clamp(40), 6);
  });

  group('the frames of a run selected on its track', () {
    // A cut alone: its frame 0 is the track's frame 10, and it runs 8.
    const window = PlaybackWindow(
      trackId: TrackId('track'),
      trackStart: 10,
      frames: 8,
    );

    test('🎯are counted on the run\'s axis, not the track\'s', () {
      expect(
        PlaybackLap.over(window, (start: 12, endExclusive: 15)),
        const PlaybackLap(start: 2, endExclusive: 5),
      );
    });

    test('are cut to the run where they reach past it', () {
      expect(
        PlaybackLap.over(window, (start: 6, endExclusive: 12)),
        const PlaybackLap(start: 0, endExclusive: 2),
      );
      expect(
        PlaybackLap.over(window, (start: 16, endExclusive: 30)),
        const PlaybackLap(start: 6, endExclusive: 8),
      );
    });

    test('are none where they cover none of its frames', () {
      expect(PlaybackLap.over(window, (start: 0, endExclusive: 10)), isNull);
      expect(PlaybackLap.over(window, (start: 18, endExclusive: 20)), isNull);
    });

    test('are none where nothing is selected', () {
      expect(PlaybackLap.over(window, null), isNull);
    });
  });
}
