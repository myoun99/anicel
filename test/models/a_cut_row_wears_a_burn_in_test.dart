import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/property_track.dart';
import 'package:anicel/src/models/se_name_tag.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_burn_in.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/models/track_transform_lane_carrier.dart';
import 'package:anicel/src/models/transform_track.dart';

/// 🗣️I-234 (유저 2026-12-21): the V row's burn-in — the cut, its panel and
/// the two times over the picture.
void main() {
  Track track({TrackBurnIn? burnIn}) => Track(
    id: const TrackId('v'),
    name: 'V',
    cuts: const [],
    burnIn: burnIn,
  );

  Track reopened(Track track) => Track.fromJson(
    jsonDecode(jsonEncode(track.toJson())) as Map<String, dynamic>,
  );

  test('a track nobody set one on is written as it was, and has one that is '
      'off', () {
    expect(track().toJson().containsKey('burnIn'), isFalse);
    expect(reopened(track()).burnIn, TrackBurnIn.untouched);
    expect(track().burnIn.enabled, isFalse);
  });

  test('its switch, its letters and where it is carried come back from the '
      'file, each', () {
    for (final (what, burnIn) in [
      ('the switch', TrackBurnIn(enabled: true)),
      (
        'the letters',
        TrackBurnIn(
          tag: SeNameTag.burnIn.copyWith(
            style: SeNameTag.burnIn.style.copyWith(fontSize: 50),
          ),
        ),
      ),
      (
        'a key of the letters',
        TrackBurnIn(
          tag: SeNameTag.burnIn.copyWith(
            track: SeNameTagTrack(
              fontSize: PropertyTrack<double>(
                keys: {3: const PropertyKey<double>(20)},
              ),
            ),
          ),
        ),
      ),
      (
        'where it is carried',
        TrackBurnIn(
          pose: TransformTrack(
            keyframes: {
              30: TransformPose(center: CanvasPoint(x: 10, y: 20)),
            },
          ),
        ),
      ),
    ]) {
      final written = track(burnIn: burnIn);
      expect(written.toJson().containsKey('burnIn'), isTrue, reason: what);
      expect(reopened(written).burnIn, burnIn, reason: what);
      expect(
        reopened(written),
        reopened(track()).copyWith(burnIn: burnIn),
        reason: what,
      );
      expect(written, isNot(track()), reason: what);
      expect(written.burnIn, isNot(TrackBurnIn.untouched), reason: what);
    }
  });

  test('its tag is of its own kind — back from the file too, and as it '
      'stands on a frame', () {
    final set = TrackBurnIn(
      tag: SeNameTag.burnIn.copyWith(
        track: SeNameTagTrack(
          bold: PropertyTrack<bool>(keys: {0: const PropertyKey<bool>(false)}),
        ),
      ),
    );
    final tag = reopened(track(burnIn: set)).burnIn.tag;
    expect(tag.kind, SeNameTagKind.burnIn);
    expect(tag.resolveAt(0).kind, SeNameTagKind.burnIn);
    expect(tag.resolveAt(0).style.bold, isFalse);
    expect(tag.fresh, SeNameTag.burnIn);
    expect(const SeNameTag().fresh, const SeNameTag());
    expect(SeNameTag.burnIn, isNot(const SeNameTag()));
  });

  test('the V row wears it, and a track wearing the row is that track', () {
    final set = track(
      burnIn: TrackBurnIn(
        enabled: true,
        tag: SeNameTag.burnIn.copyWith(
          style: SeNameTag.burnIn.style.copyWith(fontSize: 50),
        ),
        pose: TransformTrack(
          keyframes: {4: TransformPose(center: CanvasPoint(x: 1, y: 2))},
        ),
      ),
    );
    expect(trackWearing(set, trackLaneCarrier(set)), set);
    final row = trackLaneCarrier(set);
    expect(row.transformEnabled, isTrue);
    expect(row.seNameTag, set.burnIn.tag);
    expect(row.transformTrack, set.burnIn.pose);
    expect(
      trackWearing(set, row.copyWith(transformEnabled: false)).burnIn,
      set.burnIn.copyWith(enabled: false),
    );
  });

  test('a time is hours, minutes, seconds and frames, the frames counted '
      'from 1 as the ruler counts them', () {
    expect(burnInClock(0, 24), '00:00:00:01');
    expect(burnInClock(23, 24), '00:00:00:24');
    expect(burnInClock(24, 24), '00:00:01:01');
    expect(burnInClock(24 * 61 + 5, 24), '00:01:01:06');
    expect(burnInClock(24 * 3600 * 2 + 24 * 60 * 3, 24), '02:03:00:01');
    expect(burnInClock(30, 30), '00:00:01:01');
  });
}
