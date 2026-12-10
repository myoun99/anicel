import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/layer_section_defaults.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/native/qa_video_decoder.dart';
import 'package:anicel/src/services/editing/default_cut_helpers.dart';
import 'package:anicel/src/services/editing/default_layer_helpers.dart';
import 'package:anicel/src/services/media/video_decode_worker.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/export/export_frame_renderer.dart';
import 'package:anicel/src/ui/export/export_plan.dart';
import 'package:anicel/src/ui/import/import_file_settings.dart';

import '../../helpers/carried_media_fixture.dart';
import '../../helpers/placed_sound_conform.dart';
import '../../helpers/poll_until.dart';
import '../../helpers/temp_dir.dart';

/// 🗣️유저 12-10 (a-session-opens-at-most-eight-movies-Q1 = 2 「보는 컷의
/// 동영상만 쥔다」): a movie stays open while something looks at its cut —
/// the canvas standing on it, an export walking it — and is let go when
/// that moves on. What it turned out to be stays. ↩️Each movie opened stayed
/// open for the life of the session, and the decoder's ninth was refused.
void main() {
  const cutA = CutId('cut-a');
  const cutB = CutId('cut-b');
  const cutC = CutId('cut-c');
  late Directory directory;
  late _ReadingOrder movies;

  /// The movie the decoder will not open from now on, if any.
  String? refused;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('anicel-looked-at');
    refused = null;
    debugVideoDecodeBackend = movies = _ReadingOrder(
      refuses: (path) => path == refused,
    );
  });

  tearDown(() {
    debugVideoDecodeBackend = null;
    deleteTempQuietly(directory);
  });

  /// How many times [path] is open right now — by anyone.
  int openNow(String path) =>
      movies.events.where((event) => event == 'open $path').length -
      movies.events.where((event) => event == 'close $path').length;

  int opensOf(String path) =>
      movies.events.where((event) => event == 'open $path').length;

  /// A movie at a path spelled as the pool spells it — with `/`, which the
  /// decoder is handed.
  Future<String> aMovie(String name) async => (await written(directory, name, [
    ...movieMagic.codeUnits,
    ...noise(4096),
  ])).replaceAll(r'\', '/');

  /// Three cuts, `a.mp4` placed on the first and `b.mp4` on the second, the
  /// third holding none, the session standing on the second. The warmer is
  /// held: what is open is the canvas's.
  Future<(EditorSessionManager, String, String)> placed(
    WidgetTester tester,
  ) async {
    final session = EditorSessionManager(
      initialProject: _threeCuts(),
      audioConformStore: soundConformStore(),
    );
    addTearDown(session.dispose);
    session.playbackRig.prerenderScheduler.beginInputHold();
    late final String a;
    late final String b;
    await tester.runAsync(() async {
      a = await aMovie('a.mp4');
      b = await aMovie('b.mp4');
      for (final (cut, movie) in [(cutA, a), (cutB, b)]) {
        session.selectCut(cut);
        await session.importDoors.importVideoFile(
          path: movie,
          settings: const ImportFileSettings(
            mode: ImportFileMode.reference,
            movieParts: MovieParts.picture,
          ),
        );
      }
      await pollUntil(() => openNow(a) == 0 && openNow(b) == 1);
    });
    return (session, a, b);
  }

  testWidgets('the canvas keeps the movies of the cut it stands on', (
    tester,
  ) async {
    final (session, a, b) = await placed(tester);
    expect((openNow(a), openNow(b)), (0, 1), reason: 'on the second cut');
    expect(
      session.movieCels.factsFor(a)?.frameCount,
      3,
      reason: 'what the first turned out to be stays, for the rail to draw',
    );

    await tester.runAsync(() async {
      session.selectCut(cutA);
      await pollUntil(() => openNow(a) == 1 && openNow(b) == 0);
    });
    expect((openNow(a), openNow(b)), (1, 0), reason: 'back on the first');

    await tester.runAsync(() async {
      session.selectGlobalFrame(
        session.trackFrameAxis().entryFor(cutC)!.startFrame - 1,
      );
      await pollUntil(() => openNow(a) == 0);
    });
    expect(session.activeCutId, isNull, reason: '⛔fixture: in the gap');
    expect((openNow(a), openNow(b)), (0, 0), reason: 'on no cut at all');

    await tester.runAsync(() async {
      session.selectCut(cutA);
      await pollUntil(() => openNow(a) == 1);
      session.selectCut(cutC);
      await pollUntil(() => openNow(a) == 0);
    });
    expect((openNow(a), openNow(b)), (0, 0), reason: 'on a cut of no movie');
  });

  testWidgets('the warmer keeps the cut it walks, until it walks another', (
    tester,
  ) async {
    final (session, _, b) = await placed(tester);
    final warm = session.playbackRig.prerenderScheduler.beforeCompose!;
    await tester.runAsync(() async {
      session.selectCut(cutA);
      await pollUntil(() => openNow(b) == 0);
      await warm(session.cutById(cutB)!, 1);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(openNow(b), 1, reason: 'the walk is on the second cut');
      await warm(session.cutById(cutA)!, 0);
      await pollUntil(() => openNow(b) == 0);
    });
    expect(openNow(b), 0, reason: 'the walk moved on');
  });

  testWidgets('an ask for no keeper keeps its movies for the ask alone', (
    tester,
  ) async {
    final (session, _, b) = await placed(tester);
    await tester.runAsync(() async {
      session.selectCut(cutA);
      await pollUntil(() => openNow(b) == 0);
      final before = opensOf(b);
      await session.movieCels.hydrate(session.cutById(cutB)!, 2);
      expect(opensOf(b), before + 1, reason: 'LIVENESS: the ask opened it');
      await pollUntil(() => openNow(b) == 0);
    });
    expect(openNow(b), 0, reason: 'a conte panel looks once');
  });

  testWidgets('a movie an ask is still reading is not let go under it', (
    tester,
  ) async {
    final (session, _, b) = await placed(tester);
    await tester.runAsync(() async {
      session.selectCut(cutA);
      await pollUntil(() => openNow(b) == 0);
      movies
        ..openGate = Completer<void>()
        ..frameGate = Completer<void>();
      final asking = session.movieCels.hydrate(session.cutById(cutB)!, 2);
      // Another ask ends while the first waits for its open — and lets go
      // of whatever nobody keeps.
      await session.movieCels.hydrate(
        session.cutById(cutA)!,
        0,
        keeps: session,
      );
      movies.openGate!.complete();
      // A close let loose meanwhile lands before the frame is read.
      await Future<void>.delayed(const Duration(milliseconds: 50));
      movies.frameGate!.complete();
      await asking;
    });
    expect(movies.read, isNotEmpty, reason: 'LIVENESS: a frame was read');
    expect(movies.readClosed, isEmpty, reason: 'none of a closed movie');
  });

  testWidgets('a movie that would not open again is not asked at each look', (
    tester,
  ) async {
    final (session, _, b) = await placed(tester);
    late final int before;
    await tester.runAsync(() async {
      session.selectCut(cutA);
      await pollUntil(() => openNow(b) == 0);
      refused = b;
      before = movies.tried.where((path) => path == b).length;
      for (var frame = 0; frame < 3; frame += 1) {
        await session.movieCels.hydrate(session.cutById(cutB)!, frame);
      }
    });
    expect(
      movies.tried.where((path) => path == b).length - before,
      1,
      reason: 'asked once, and remembered as such',
    );
  });

  testWidgets('an export keeps the cut it walks till the run is over', (
    tester,
  ) async {
    final (session, _, b) = await placed(tester);
    await tester.runAsync(() async {
      session.selectCut(cutA);
      await pollUntil(() => openNow(b) == 0);
      final renderer = ExportFrameRenderer(session: session);
      final image = await renderer.renderComposite(
        ExportFrameTask(cut: session.cutById(cutB)!, frameIndex: 1),
        ExportSizeMode.canvas,
      );
      image.dispose();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(openNow(b), 1, reason: 'between frames, the run keeps it');
      renderer.dispose();
      await pollUntil(() => openNow(b) == 0);
    });
    expect(openNow(b), 0, reason: 'the run over');
    await tester.pumpAndSettle();
  });
}

Project _threeCuts() {
  const trackId = TrackId('track-a');
  Cut cut(String id, int sequence) => createDefaultCut(
    cutId: CutId(id),
    name: id,
    layerId: defaultLayerIdForSequence(sequence),
  );
  return Project(
    id: const ProjectId('looked-at'),
    name: 'Looked at',
    createdAt: DateTime.utc(2026, 12, 10),
    tracks: [
      Track(
        id: trackId,
        name: 'V1',
        // A gap before the third: a place to stand on no cut at all.
        cuts: [
          cut('cut-a', 1),
          cut('cut-b', 9),
          cut('cut-c', 17).copyWith(leadingGapFrames: 4),
        ],
        seLayers: [createTrackSeLayer(trackId: trackId, slot: 1)],
      ),
    ],
  );
}

/// A decoder that, as a real one, reads nothing by a handle it has closed —
/// and says which frames were asked of one.
class _ReadingOrder extends ClosingVideoBackend {
  _ReadingOrder({super.refuses});

  final Set<int> _closed = {};

  /// Every open asked, refused or not, by path.
  final List<String> tried = [];

  @override
  Future<({int token, QaVideoInfo info})?> open(
    String path, {
    ({int offset, int length, bool framed})? span,
  }) {
    tried.add(path);
    return super.open(path, span: span);
  }

  /// Frames read, by handle.
  final List<int> read = [];

  /// Frames asked of a closed handle.
  final List<int> readClosed = [];

  @override
  Future<void> close(int token) {
    _closed.add(token);
    return super.close(token);
  }

  /// While set, every frame waits for it — the moment a read has been asked
  /// and the decoder has not answered yet.
  Completer<void>? frameGate;

  @override
  Future<Uint8List?> frame(int token, int index) async {
    await frameGate?.future;
    if (_closed.contains(token)) {
      readClosed.add(token);
      return null;
    }
    read.add(token);
    return super.frame(token, index);
  }
}
