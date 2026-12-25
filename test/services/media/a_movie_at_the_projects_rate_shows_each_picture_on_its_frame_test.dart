import 'dart:io';

import 'package:anicel/src/models/movie_clock.dart';
import 'package:anicel/src/models/project_frame_rate.dart';
import 'package:anicel/src/native/qa_video_decoder.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/encoded_movie.dart';
import '../../helpers/os_video_codec.dart';
import '../../helpers/project_scratch_folder.dart';

/// 🚨A MOVIE THIS APP EXPORTED, BROUGHT BACK INTO A PROJECT OF ITS RATE,
/// SHOWS EVERY PICTURE ON THE FRAME IT WAS DRAWN ON — as many frames as it
/// has pictures, at 23.976 (a new project's), 29.97 and 59.94 too.
///
/// ⛔Each picture is held to what was WRITTEN there, never to what the
/// movie's own clock answers: a rate read a millionth slow moved the clock
/// and what was asked of it alike (card a-movie-whose-last-picture-is-held-
/// loses-pictures, 2026-12-25: Windows' writer says those rates rounded,
/// and for a day every picture stood a frame late).
void main() {
  tearDown(QaVideoDecoder.instance.close);

  const noPull = (numerator: 1, denominator: 1);
  const pulled = (numerator: 1001, denominator: 1000);
  const ntsc24 = ProjectFrameRate.ntsc(24);
  for (final (project, speed, movie, name) in [
    (ntsc24, noPull, ntsc24, '23.976'),
    (const ProjectFrameRate.ntsc(30), noPull, const ProjectFrameRate.ntsc(30), '29.97'),
    (const ProjectFrameRate.ntsc(60), noPull, const ProjectFrameRate.ntsc(60), '59.94'),
    (ProjectFrameRate.fps24, noPull, ProjectFrameRate.fps24, '24'),
    (ProjectFrameRate.fps24, pulled, ntsc24, '23.976, pulled into 24,'),
  ]) {
    test('🎯a movie at $name is as many frames as it has pictures, each on '
        'its own', () async {
      final decoder = osVideoDecoderOrSkip();
      if (decoder == null) {
        return;
      }
      final directory = Directory.systemTemp.createTempSync('qa_movie_rate');
      deleteAfterSessionEnds(directory);
      final path = '${directory.path}${Platform.pathSeparator}movie.mp4';
      const pictures = 11;
      int redOf(int picture) => 20 + picture * 20;
      if (!await writeEncodedMovie(
        path,
        frames: pictures,
        fps: (numerator: movie.numerator, denominator: movie.denominator),
        picture: (frame, _) => (red: redOf(frame), green: 0, blue: 0),
      )) {
        return;
      }
      final document = decoder.openDocument(path);
      expect(document, isNotNull, reason: decoder.lastError);
      final clock = movieClockFor(
        projectRate: project,
        audioSpeed: speed,
        movie: document!.info,
      );

      expect(clock.projectFramesCovering(document.info.frameCount), pictures);
      for (var frame = 0; frame < pictures; frame += 1) {
        final red = decoder.frameOf(document, clock.movieFrameAt(frame))![0];
        expect(
          (red - redOf(frame)).abs(),
          lessThan(10),
          reason: 'frame $frame shows a red of $red, not its picture\'s '
              '${redOf(frame)}',
        );
      }
    });
  }
}
