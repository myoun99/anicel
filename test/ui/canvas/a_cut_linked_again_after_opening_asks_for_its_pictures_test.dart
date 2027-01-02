import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/services/playback/frame_demand.dart';
import 'package:anicel/src/ui/playback/stacked_frame_picture.dart';

import '../../helpers/two_linked_cuts.dart';

/// A frame's picture is kept under what the frame shows
/// ([FramePictureKey]), a row's cel told by its id and its revision. Two
/// linked cuts parted keep the ids of their cels, so what tells the picture
/// drawn apart from the shared one is the revision alone — of cels a file
/// gave as of cels drawn here.
///
/// ↩️Every cel of a file was at one revision: linked again after the film
/// was opened, the cut asked for the picture it had shown before, on the
/// canvas and in a run alike (found 2027-01-02, as its small pictures were
/// given the same answer).
void main() {
  for (final opened in [false, true]) {
    testWidgets('🎯linked again, a cut asks for another picture of its frame — '
        'and for its own once that is taken back'
        '${opened ? ', the film opened from its file' : ''}', (tester) async {
      final drawn = TwoLinkedCuts()..drawApart();
      final film = opened ? (await tester.runAsync(drawn.reopened))! : drawn;
      FramePictureKey keyIn(CutId cut) =>
          film.s.playbackRig.framePictures.keyOf(
            standingPicturesOf(
              film.cutOf(cut),
              film.rowOf(cut).timeline.keys.single,
              film.s.onionSkin.settings.value.placement,
            ).frame,
          );
      const one = TwoLinkedCuts.one;
      final (shared, apart) = (keyIn(one), keyIn(film.two));

      film.linkAgain();
      expect(
        film.shown(),
        (TwoLinkedCuts.shared, TwoLinkedCuts.shared),
        reason: '⛔premise: linked',
      );
      expect(keyIn(film.two), isNot(apart));
      expect(keyIn(one), shared, reason: 'the cut it is linked with stands');

      film.s.undo();
      expect(
        film.shown(),
        (TwoLinkedCuts.shared, TwoLinkedCuts.drawnApart),
        reason: '⛔premise: parted again',
      );
      expect(keyIn(film.two), apart);
    });
  }
}
