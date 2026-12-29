import 'dart:async' show StreamSubscription, unawaited;

import 'package:flutter/foundation.dart' show ChangeNotifier, Listenable;

import '../../core/in_flight.dart';
import '../../models/bitmap_surface.dart';
import '../../models/brush_frame_key.dart';
import '../../models/canvas_size.dart';
import '../../models/composite_tree.dart';
import '../../models/cut.dart';
import '../../models/frame_id.dart';
import '../../models/layer.dart';
import '../../models/media_asset.dart' show MediaCarry;
import '../../models/media_reference.dart';
import '../../models/movie_cel.dart';
import '../../models/movie_clock.dart';
import '../../models/project_frame_rate.dart';
import '../../models/transform_pose.dart';
import '../../native/qa_video_decoder.dart' show QaVideoInfo;
import '../../services/brush_frame_store.dart' show CelReadMiss;
import '../../services/cel_content_notes.dart' show UnreadableCels;
import '../../services/cut_frame_composite_plan.dart'
    show
        CutFrameCompositeEntry,
        CutFrameCompositeRow,
        celsDrawnBy,
        filmTreeOf;
import '../../services/import/cel_picture.dart'
    show MovieFramePicture, MovieFrameUnread;
import '../../services/import/raster_cel_import.dart' show layCelPicture;
import '../../services/layer_pose_matrix.dart' show picturePlacement;
import '../../services/media/media_byte_source.dart'
    show HeldBytesMove, HeldMediaBytes, HoldMediaBytes, readOnHeldBytes;
import '../../services/media/movie_bytes.dart';
import '../../services/media/video_decode_worker.dart';
import 'movie_allowance.dart';
import 'render_caches.dart';
import 'session_roles.dart';

/// One movie open for reading. The token is the READER's — it minted it and
/// only it can read or close by it (「a handle says which movie is whose」),
/// so the reader is kept beside it rather than asked for again; `close` puts
/// the movie back and only then the bytes it was reading ([openHeldMovie]);
/// `moved` says each time those bytes have an answer somewhere else, or are
/// about to, and `again` holds the same bytes wherever they are then.
typedef _OpenMovie = ({
  VideoDecodeBackend reader,
  int token,
  QaVideoInfo info,
  Future<void> Function() close,
  Stream<HeldBytesMove> moved,
  Future<HeldMediaBytes> Function() again,
});

/// A movie by the bytes it shows: the row's pool path, and the carry the
/// pool names there (`ProjectFile.mediaCarryFor`; null for a file the pool
/// points at).
///
/// 🚨★★★**THE PATH ALONE DOES NOT SAY WHICH BYTES.** Removed and carried
/// again, a path means another carry's bytes — and an undo can bring the
/// first back. Kept by path, the first carry's document and pictures
/// answered the new rows (card `recarry-after-remove-reads-the-old`), and a
/// row placed as a link read the original even after the file was carried.
typedef _Movie = ({String path, MediaCarry? carry});

/// One picture of a movie, as a canvas shows it: the movie, the movie
/// frame, the canvas it was laid on and the pose it stands at there (the
/// row's reference fx, I-68).
typedef _MoviePicture = (
  _Movie movie,
  int movieFrame,
  CanvasSize canvas,
  TransformPose pose,
);

/// Decodes the MOVIE cels a cut shows into the cel store (미디어 배치 라운드
/// 6; 08-31 「굽지 않고 재생할 때 디코드」).
///
/// The compositor only ever asks the store; this is what fills it. The
/// playback warmer awaits it before a frame composes (「초록 바는 지금 그림에
/// 쓰는 그 캐시와 예산이다」) and the editing canvas asks for the frame it
/// shows — a movie is decoded where it is looked at, never all at once. A
/// movie that will not open leaves its span empty, said so as a cel that
/// cannot be read is ([_refuse]); a relink, which is a new path, brings it
/// back.
///
/// ⚠️It holds no pixels of its own. The store keeps the pictures, under the
/// hot tier's byte budget; this only knows which decode is running, and
/// which picture is still somewhere to be shared.
class MovieCelHydrator {
  MovieCelHydrator({
    required ProjectAccess project,
    required ChangeSink changes,
    required RenderCaches renderCaches,
    required ProjectFrameRate Function() frameRate,
    required HoldMediaBytes holdBytes,
    required MediaCarry? Function(String path) carryFor,
    required Stream<Set<String>> readsAgain,
    required int Function() allowance,
  }) : _project = project,
       _changes = changes,
       _renderCaches = renderCaches,
       _frameRate = frameRate,
       _holdBytes = holdBytes,
       _carryFor = carryFor,
       _allowance = allowance {
    _readingAgain = readsAgain.listen(readAgain);
  }

  /// What the open movies may cost together: the allowance's movie line
  /// (`CacheBudgetLine.movies`), as the session sets it — asked at every
  /// [hydrate].
  final int Function() _allowance;

  /// The pool telling which files are read again ([readAgain]).
  late final StreamSubscription<Set<String>> _readingAgain;

  final ProjectAccess _project;
  final ChangeSink _changes;
  final RenderCaches _renderCaches;
  final ProjectFrameRate Function() _frameRate;

  /// Where a movie row's bytes are — the project's own copy first
  /// (`ProjectFile.holdMediaBytes`). 🪦This opened the ROW'S PATH, the
  /// file the movie was imported from: a carried movie went blank on the
  /// canvas the moment that file was deleted — or on another machine — and
  /// played the edited file once it was changed (card
  /// `carried-bytes-every-reader`).
  final HoldMediaBytes _holdBytes;

  /// Which carry the pool names at a path right now
  /// (`ProjectFile.mediaCarryFor`) — the other half of what a movie is
  /// ([_Movie]).
  final MediaCarry? Function(String path) _carryFor;

  /// [path] as the movie it shows right now.
  _Movie _movieAt(String path) => (path: path, carry: _carryFor(path));

  /// Each movie's open document — open while it is kept ([hydrate]); a
  /// movie that would not open is remembered as such instead of retried at
  /// every frame. Only one carry of a path is open at a time ([_movieFor]).
  final Map<_Movie, Future<_OpenMovie?>> _opened = {};

  /// What each movie TURNED OUT TO BE, once its open has answered.
  final Map<_Movie, QaVideoInfo> _facts = {};

  final _MoviePictures _pictures = _MoviePictures();

  /// What each cel's installed picture is OF: the movie, its frame, the
  /// canvas, and the pose it is laid at ([MediaReference.laid]). A cel keeps
  /// its key when its row is pointed at another movie (I-47) or its file is
  /// laid elsewhere (I-68), and the store knows only that it holds A picture
  /// at that canvas — so a picture of another movie, or laid at another
  /// pose, is decoded again here.
  ///
  /// Kept while the store lets the picture go: decoded again, the same one
  /// is put back as itself ([BrushFrameStore.putBackMovieCel]).
  final Map<BrushFrameKey, _MoviePicture> _shown = {};

  /// Set by [dispose]. A decode still on its way installs nothing: the store
  /// it would fill goes with the session.
  bool _disposed = false;

  /// Where [key]'s installed movie picture was laid — the pose it was
  /// decoded at — or null while none has been. A row whose file is laid
  /// elsewhere shows that picture moved there until the new one is decoded
  /// (`EditingStackMap`).
  TransformPose? laidAt(BrushFrameKey key) => _shown[key]?.$4;

  /// Whether [key]'s installed picture is one of [reference] — its movie,
  /// laid where it says.
  bool _showsItsReference(BrushFrameKey key, MediaReference reference) =>
      switch (_shown[key]) {
        (final movie, _, _, final pose) =>
          movie == _movieAt(reference.assetPath) && pose == reference.laid,
        null => false,
      };

  /// What the DECODER said [path] is, or null while nothing has opened it.
  ///
  /// 🚨★★★THE FILE'S OWN TRUTH, ASKED SYNCHRONOUSLY — the shape
  /// [AudioConformStore.failureFor] already has, and for the same reason: a
  /// widget cannot await, so the fact is learned where it is learned anyway
  /// and left here to be read. ⛔NOT the pool's copy. `MediaAsset.sourceFps`
  /// is a `double` and its `frameCount` was written at registration, while
  /// this is what the decoder answered about the file that is there now.
  ///
  /// ⚠️Of the carry the pool names at [path] NOW — another carry's facts
  /// describe other bytes.
  QaVideoInfo? factsFor(String path) => _facts[_movieAt(path)];

  /// Decodes every movie cel [cut] composes at [frameIndex] that the store
  /// has not got at the cut's canvas — the rows the composite plan itself
  /// resolves, so a hidden row is decoded only where another's chain or
  /// matte reads it (🗣️I-132-Q23 「꺼도 맵으로 읽는다」). ↩️It asked the rows
  /// shown: a movie whose eye was shut lent no picture.
  ///
  /// 🗣️유저 12-10 (a-session-opens-at-most-eight-movies-Q1 = 2 「보는 컷의
  /// 동영상만 쥔다」): what [keeps] — the canvas the session stands on, the
  /// warmer filling ahead, an export — asks for, it keeps open: the movies
  /// of the cut it asked last, until it asks for another cut's. An ask for
  /// no keeper (a conte panel's picture) keeps its movies for the ask
  /// alone. Every other movie is let go ([_letGoOfUnkept]). ↩️Each movie
  /// opened stayed open for the life of the session, and the ninth would
  /// not open (the decoder's eight places).
  ///
  /// Where not [fills], the movies are opened and kept as asked, and none
  /// of their pictures is filled: for who shows the frame by another
  /// picture.
  Future<void> hydrate(
    Cut cut,
    int frameIndex, {
    Object? keeps,
    bool fills = true,
  }) =>
      // EVERY movie row of the cut is OPENED that the allowance has room
      // for, not only the ones composing at this frame. What the file turns
      // out to be is what the rail's reference button says about the row,
      // and a row whose block the playhead has not reached yet is exactly
      // the row someone is looking at when they wonder.
      _withMoviesOf(
        cut.layers,
        keeps,
        (movies) => _picturesOf(
          cut,
          celsDrawnBy(filmTreeOf(cut, frameIndex)),
          movies,
          fills: fills,
        ),
      );

  /// [hydrate] for a picture of [cut] drawn apart from its film
  /// ([CutApart]): [drawn] is all of it, and its movies are all that is
  /// asked for.
  Future<void> hydrateApart(
    Cut cut,
    List<CompositeNode<CutFrameCompositeRow>> drawn, {
    Object? keeps,
  }) {
    final cels = celsDrawnBy(drawn);
    return _withMoviesOf(
      [for (final cel in cels) cel.layer],
      keeps,
      (movies) => _picturesOf(cut, cels, movies),
    );
  }

  /// Opens the movies [rows] show, as many as the allowance has room for,
  /// and kept as [keeps] asks — and waits for them with what [pictures]
  /// begins of those opened.
  Future<void> _withMoviesOf(
    List<Layer> rows,
    Object? keeps,
    Iterable<Future<void>> Function(Set<_Movie> movies) pictures,
  ) async {
    // Asked on every session change: a cut with no movie in it answers
    // before the composite visit runs.
    if (_disposed || !rows.any(isMovieReference)) {
      if (keeps != null) {
        letGo(keeps);
      }
      return;
    }
    final movies = _room.ask({
      for (final row in _inAllowanceOrder(rows))
        _movieAt(row.mediaReference!.assetPath),
    }, keeps);
    final jobs = [
      for (final movie in movies) _movieFor(movie),
      ...pictures(movies),
    ];
    try {
      await Future.wait(jobs);
    } finally {
      _room.answered(movies, keeps);
      _letGoOfUnkept();
    }
  }

  /// The pictures of [cels] of [cut] that the store has not got, each begun
  /// as it is come to — those of [movies], the ones open; none where not
  /// [fills].
  Iterable<Future<void>> _picturesOf(
    Cut cut,
    Iterable<CutFrameCompositeEntry> cels,
    Set<_Movie> movies, {
    bool fills = true,
  }) sync* {
    final store = _renderCaches.brushFrameStore;
    // What a row pointed at another movie since could not show is not that
    // one's to answer for.
    _refused
        .where(
          (cel, movie) =>
              cel.cutId == cut.id &&
              switch (cut.layers.byId(cel.layerId)?.mediaReference) {
                final reference? => _movieAt(reference.assetPath) != movie,
                null => true,
              },
        )
        .forEach(_forget);
    for (final entry in cels) {
      final movieCel = movieCelOf(entry.frame.id);
      final reference = entry.layer.mediaReference;
      if (movieCel == null || reference == null) {
        continue;
      }
      final key = _project.brushFrameKeyForCut(
        cut,
        entry.layer.id,
        PictureId.first(entry.frame.id),
      );
      // A movie past the allowance stands as blank paper — its pictures
      // decoded while it fitted too, or it would show some frames and not
      // others.
      if (!movies.contains(_movieAt(reference.assetPath))) {
        _forget(key);
        continue;
      }
      if (!fills ||
          (store.hasMovieCel(key, cut.canvasSize) &&
              _showsItsReference(key, reference))) {
        continue;
      }
      yield _fill(key, cut, reference, movieCel.elapsed);
    }
  }

  /// [keeper] keeps no movie open any more — an export run over, a session
  /// standing on no cut ([hydrate]).
  void letGo(Object keeper) {
    if (_room.letGo(keeper)) {
      _letGoOfUnkept();
    }
  }

  /// Whether the movie [path]'s rows show is one a keeper asked for and the
  /// allowance had no room for ([hydrate]) — its rows stand blank, warned,
  /// till it fits or they are rasterized.
  bool isPastAllowance(String path) => _room.isPast(_movieAt(path));

  /// What the movies open now cost, as the allowance counts them
  /// ([movieOpenBytesOf]) — the memory census's row of their decoders.
  int get openBytes {
    var bytes = 0;
    for (final movie in _opened.keys) {
      bytes += _costOf(movie);
    }
    return bytes;
  }

  /// Who holds which movie, and what the allowance has room for.
  late final _Room _room = _Room(
    allowance: _allowance,
    costOf: _costOf,
    changes: _changes,
  );

  /// What [movie] costs open ([movieOpenBytesOf]) — by its size once an
  /// open has said it. A movie that would not open costs nothing: it holds
  /// no decoder.
  int _costOf(_Movie movie) {
    if (_wouldNotOpen.contains(movie)) {
      return 0;
    }
    final facts = _facts[movie];
    return movieOpenBytesOf(width: facts?.width, height: facts?.height);
  }

  final _WouldNotOpen _wouldNotOpen = _WouldNotOpen();

  /// Whether the movie [path]'s rows show did not open here the last time
  /// it was asked — not one picture of it can be had, so every block of
  /// those rows is red (`LayerStack.celCannotBeReadForLayer`).
  bool doesNotOpen(String path) =>
      _wouldNotOpen.isNotEmpty && _wouldNotOpen.contains(_movieAt(path));

  /// Each time [doesNotOpen] can answer otherwise.
  Listenable get opensMoved => _wouldNotOpen;

  /// Closes every movie no keeper keeps and no ask is using. What each
  /// turned out to be stays ([factsFor] — the file's own truth, which a
  /// rail drew by), and so do its pictures: opened again, it is the same
  /// movie.
  void _letGoOfUnkept() {
    if (_disposed) {
      return;
    }
    for (final movie in [..._opened.keys]) {
      if (_room.holds(movie) || _wouldNotOpen.contains(movie)) {
        continue;
      }
      unawaited(_close(_opened.remove(movie)!));
    }
  }

  Future<void> _fill(
    BrushFrameKey key,
    Cut cut,
    MediaReference reference,
    int elapsed,
  ) async {
    final at = _movieAt(reference.assetPath);
    final movie = await _movieFor(at);
    if (_disposed) {
      return;
    }
    if (movie == null) {
      _refuse(key, at, _wouldNotOpen.why(at));
      return;
    }
    final movieFrame = movieClockFor(
      projectRate: _frameRate(),
      audioSpeed: _project.repository.requireProject().audioSpeed,
      movie: movie.info,
    ).movieFrameAt(elapsed);
    final shows = (at, movieFrame, cut.canvasSize, reference.laid);
    final picture = await _pictures.of(movie, shows);
    if (_disposed) {
      return;
    }
    // Past the allowance while it decoded — an ask after this one had no
    // room for it — it stands blank as that ask left it.
    if (_room.isPast(at)) {
      _forget(key);
      return;
    }
    if (picture == null) {
      _refuse(key, at, CelReadMiss.busy);
      return;
    }
    final store = _renderCaches.brushFrameStore;
    _refused.letGo(key);
    if (_shown[key] == shows) {
      store.putBackMovieCel(key, picture);
    } else {
      store.installMovieCel(key, picture);
    }
    _shown[key] = shows;
  }

  /// [key] shows no movie picture, and what it showed was another movie's,
  /// or laid at another pose ([hydrate] fills only a key whose picture is
  /// not the row's).
  ///
  /// 🚨Measured 2026-11-14 (`a_reference_movie_shows_its_picture_test`, 「a
  /// movie that will not open leaves its span empty」): a row pointed at a
  /// file that does not open kept showing the frame of the movie it had
  /// named. The test passed while no frame got laid inside its clock — a
  /// frame uploaded to the engine never came back there — and failed the
  /// day a frame was cut on the decoder's side, which does.
  void _forget(BrushFrameKey key) {
    _renderCaches.brushFrameStore.forgetMovieCel(key);
    _shown.remove(key);
    _refused.letGo(key);
  }

  /// [key]'s picture of [movie] cannot be had, for [why]: the movie does
  /// not open, or the frame does not decode. What it showed goes as
  /// [_forget] lets it go, and it is one of [_refused].
  void _refuse(BrushFrameKey key, _Movie movie, CelReadMiss? why) {
    if (why == null) {
      // Opened anew meanwhile: that open answers for it.
      _forget(key);
      return;
    }
    _renderCaches.brushFrameStore.refuseMovieCel(key, why);
    _shown.remove(key);
    _refused.note(key, movie);
  }

  late final _RefusedCels _refused = _RefusedCels(
    _renderCaches.layerFrameImageCache.unreadable,
  );

  /// [movie]'s open document — opened once, and the moment it answers its
  /// facts become askable ([factsFor]).
  ///
  /// 🚨THE FACT ARRIVES LATE, SO WHOEVER DREW WITHOUT IT IS TOLD. A rail
  /// that read [factsFor] before the open landed drew the row as if the file
  /// were long enough; nothing else would ever call it back.
  Future<_OpenMovie?> _movieFor(_Movie movie) async {
    final opening = _opened[movie] ??= _openAnew(movie);
    final opened = await opening;
    if (opened == null && !_wouldNotOpen.contains(movie)) {
      final why = await _whyNotOpen(movie.path, _holdBytes);
      // Asked again: the row's fact and its picture wait for one opening,
      // and the first of them to read why has told the rows.
      if (identical(_opened[movie], opening) &&
          !_wouldNotOpen.contains(movie)) {
        _wouldNotOpen.note(movie, why);
      }
    }
    if (opened == null || _disposed || _facts.containsKey(movie)) {
      return opened;
    }
    _facts[movie] = opened.info;
    _changes.notifyChanged();
    return opened;
  }

  /// Opens [movie] — after letting go of any other carry of its path, the
  /// one the pool no longer names. ⛔One carry of a path open at a time:
  /// the other would hold its bytes for the rest of the session — a staged
  /// copy a save cannot retire, an entry a push-down has to step around.
  Future<_OpenMovie?> _openAnew(_Movie movie) {
    _letGoOf([
      for (final other in _opened.keys)
        if (other.path == movie.path && other != movie) other,
    ]);
    return _following(movie, _openOn(movie.path, _holdBytes));
  }

  /// [opening], followed each time the bytes it reads move
  /// ([HeldMovie.moved]).
  Future<_OpenMovie?> _following(_Movie movie, Future<_OpenMovie?> opening) {
    unawaited(
      opening
          .then((opened) {
            opened?.moved.listen(
              (move) => unawaited(
                _follow(movie, opening, opened, move)
                    // One that will not open again has nothing to follow.
                    .catchError((Object _) {}),
              ),
            );
          })
          // An open that failed has nothing to follow; its asker hears why.
          .catchError((Object _) {}),
    );
    return opening;
  }

  /// [movie]'s bytes have an answer somewhere else — a save absorbed the
  /// staged copy [was] reads into the project file, or wrote that file anew
  /// elsewhere. Opened again on the new
  /// answer FIRST, and only once that is open does it take [was]'s place and
  /// [was] close: a frame asked meanwhile is read where it was, and one
  /// already asked of [was] is answered before it closes — the decoder
  /// answers in the order it is asked ([IsolateVideoDecodeBackend]). The
  /// pictures and the facts stay: the same carry is the same bytes. An
  /// answer that will not open leaves [was] reading.
  ///
  /// 🚨★★★**HELD FOR THE SESSION, THE COPY WOULD HAVE STAYED FOR THE
  /// SESSION.** A row opens its movie once; the save retires the staged
  /// copy it reads only when the reader lets go, and this reader never did —
  /// so the copy sat on disk beside the entry that replaced it until the app
  /// quit (card `canvas-holds-staged-for-session`; 유저 08-27: 「사본 남으면
  /// 진짜 용서안할게」).
  ///
  /// ⚠️A save REPLACING the file [was] reads cannot wait for a new answer —
  /// there is none until it has replaced the file, and it cannot while [was]
  /// holds it open ([HeldBytesMove.replacing]). Then [was] goes FIRST and the
  /// movie opens again after: the open waits for the save to end, and a
  /// frame asked meanwhile waits for the open (card
  /// `rewrite-under-offset-readers`).
  ///
  /// 🚨Opened again on [opened]'s OWN bytes ([HeldMovie.again]), never on
  /// what [movie]'s path names by then: removed from the pool or carried
  /// again, it names another carry — and the pictures already drawn, and
  /// what the movie turned out to be, are this one's (audit 09-25).
  Future<void> _follow(
    _Movie movie,
    Future<_OpenMovie?> was,
    _OpenMovie opened,
    HeldBytesMove move,
  ) async {
    if (_disposed || !identical(_opened[movie], was)) {
      return;
    }
    if (move == HeldBytesMove.replacing) {
      _opened[movie] = _following(
        movie,
        _close(was).then((_) => _openAgain(movie, opened)),
      );
      return;
    }
    final opening = _openAgain(movie, opened);
    final fresh = await opening;
    if (fresh == null || _disposed || !identical(_opened[movie], was)) {
      // Nothing to move to — or [was] was let go meanwhile, by whoever
      // closed it.
      //
      // ⚠️MUTANT SURVIVES, the identity arm alone (2026-09-26). A close is
      // [dispose] now, which the `_disposed` arm answers too; what the
      // identity arm answers by itself is [_openAnew] letting go of another
      // carry of this path while this follow waits — and the pool names a
      // new carry for a path a row still shows only through a removal,
      // which takes the row with it. It was pinned through the replace's
      // `reset` until a file opened as a session of its own (I-7).
      await _close(opening);
      return;
    }
    _opened[movie] = _following(movie, opening);
    await _close(was);
  }

  /// Closes [movies] and forgets what each turned out to be, and showed.
  void _letGoOf(List<_Movie> movies) {
    for (final movie in movies) {
      final document = _opened.remove(movie);
      _facts.remove(movie);
      _wouldNotOpen.letGo(movie);
      _pictures.letGo(movie);
      if (document != null) {
        unawaited(_close(document));
      }
    }
  }

  /// [opened]'s bytes opened again, wherever they are now.
  Future<_OpenMovie?> _openAgain(_Movie movie, _OpenMovie opened) =>
      _openOn(movie.path, (_) => opened.again());

  /// Lets go of every movie of [paths] — its open document, what it turned
  /// out to be, the pictures decoded of it and which cels show them — so
  /// the next frame that shows one opens its file again
  /// (`MediaPool.readAgain`).
  ///
  /// 🗣️I-205 (유저 2026-12-09 「갱신버튼」): a movie the pool points at is
  /// kept by its path alone ([_Movie] — it has no carry), so its file read
  /// again is still the movie this opened. A carried one is carried anew,
  /// and is another movie by its carry.
  void readAgain(Set<String> paths) {
    _letGoOf([
      for (final movie in _opened.keys)
        if (paths.contains(movie.path)) movie,
    ]);
    _shown.removeWhere((_, shown) => paths.contains(shown.$1.path));
    _refused.where((_, movie) => paths.contains(movie.path)).forEach(_forget);
    _changes.notifyChanged();
  }

  /// Whether [path]'s movie opens, its file read again ([readAgain]) — the
  /// hand's 「다시 읽기」 of a picture of it that could not be had
  /// (`UnreadPictures.readAgain`).
  Future<bool> opensReadAgain(String path) async {
    readAgain({path});
    return await _movieFor(_movieAt(path)) != null;
  }

  /// Closes every movie this opened, each by the reader that opened it.
  ///
  /// 🪦A `reset` did the same for a session whose whole project was about
  /// to be REPLACED, until a file opened as a session of its own (I-7,
  /// 2026-09-26). 🚨A movie is kept by its path and carry ([_Movie]) — and
  /// a file the pool points at has no carry, in this project or the next:
  /// kept across a load, a row of the next project with the same path
  /// decoded the LAST project's bytes and facts, and that project's file
  /// stayed open until the app quit (audit 2026-09-24). A hydrator now
  /// lives and goes with the one project its session holds.
  ///
  /// ⚠️Asked again it closes what is open still, and that is all: who has to
  /// wait for the closing asks before the session's own teardown does.
  Future<void> dispose() {
    if (!_disposed) {
      _disposed = true;
      _wouldNotOpen.dispose();
      unawaited(_readingAgain.cancel());
    }
    return _closeEveryMovie();
  }

  Future<void> _closeEveryMovie() async {
    final opened = [..._opened.values];
    _opened.clear();
    _facts.clear();
    _wouldNotOpen.letGoOfAll();
    _pictures.letGoOfAll();
    _shown.clear();
    for (final document in opened) {
      await _close(document);
    }
  }
}

/// Opens the movie at [path] on the bytes [hold] holds of it, by the reader
/// in use now — null where it would not open.
Future<_OpenMovie?> _openOn(String path, HoldMediaBytes hold) async {
  final reader = videoDecodeBackend;
  final movie = await openHeldMovie(reader, hold, path);
  return movie == null
      ? null
      : (
          reader: reader,
          token: movie.token,
          info: movie.info,
          close: movie.close,
          moved: movie.moved,
          again: movie.again,
        );
}

/// Why the movie at [path] did not open ([_openOn]): its bytes are not
/// there, or they are and this device does not read them.
Future<CelReadMiss> _whyNotOpen(String path, HoldMediaBytes hold) =>
    readOnHeldBytes(
      hold,
      path,
      (source) async => switch (movieOpening(source)) {
        final at? => CelReadMiss.of(at.path),
        null => CelReadMiss.gone,
      },
    );

/// Closes the movie [document] opened, by the reader that opened it.
///
/// ⚠️Each on its own: one movie that failed to open, or will not close,
/// must not keep the rest open — and the bytes they hold.
Future<void> _close(Future<_OpenMovie?> document) async {
  try {
    final movie = await document;
    if (movie != null) {
      await movie.close();
    }
  } on Object {
    // Nothing further to put back for that one.
  }
}

/// The movie rows of [rows] in the order their movies take the allowance
/// ([_Room]): the rows shown, top of the rail first — the last of the cut's
/// list — then the hidden ones, the same way.
///
/// ⚖️저장 2026-12-10 (-Q2 = 1): a hidden row shows nothing, so it takes the
/// room last — a movie being looked at is never the one left blank for one
/// that is not. The top first, as the picture stacks it: what is on top is
/// what is seen.
List<Layer> _inAllowanceOrder(List<Layer> rows) => [
  for (final shown in [true, false])
    for (final row in rows.reversed)
      if (isMovieReference(row) && row.isVisible == shown) row,
];

/// The movies whose last open answered nothing — remembered as such, so no
/// look asks the file again ([MovieCelHydrator._letGoOfUnkept] leaves them
/// be) until it is read again ([MovieCelHydrator.readAgain]) — each with why
/// its pictures cannot be had. It tells each time it changes.
class _WouldNotOpen extends ChangeNotifier {
  final Map<_Movie, CelReadMiss> _why = {};

  bool get isNotEmpty => _why.isNotEmpty;
  bool contains(_Movie movie) => _why.containsKey(movie);
  CelReadMiss? why(_Movie movie) => _why[movie];

  void note(_Movie movie, CelReadMiss why) {
    _why[movie] = why;
    notifyListeners();
  }

  void letGo(_Movie movie) {
    if (_why.remove(movie) != null) {
      notifyListeners();
    }
  }

  /// Told to nobody: the movies are closed with who showed them.
  void letGoOfAll() => _why.clear();
}

/// The pictures decoded of the open movies.
class _MoviePictures {
  /// Pictures being decoded right now: positions that show one frame of the
  /// file — and askers that come back before it lands — wait for ONE
  /// decode.
  final InFlight<_MoviePicture, BitmapSurface?> _decoding = InFlight();

  /// Pictures decoded before, for as long as the store still holds them —
  /// the next position showing the same movie frame takes the same
  /// surface. Weak, because the store's budget decides how long a picture
  /// lives, not this.
  final Map<_MoviePicture, WeakReference<BitmapSurface>> _decoded = {};

  /// The picture [at] of [movie] — null where the frame does not decode.
  Future<BitmapSurface?> of(_OpenMovie movie, _MoviePicture at) {
    final kept = _decoded[at]?.target;
    if (kept != null) {
      return Future.value(kept);
    }
    _decoded.remove(at);
    return _decoding.join(at, () => _decode(movie, at));
  }

  Future<BitmapSurface?> _decode(_OpenMovie movie, _MoviePicture at) async {
    final (_, movieFrame, canvas, pose) = at;
    final picture = MovieFramePicture(
      movie.reader,
      movie.token,
      movieFrame,
      movie.info,
    );
    try {
      // Where the row's reference fx stands the frame (I-68). ↩️It was the
      // pool's fit for the file, fitted to the canvas as it was at each
      // decode — so a canvas grown since put the movie in its middle.
      // Whole, past the wall (F-374-Q8: 「참조 그림은 벽 밖까지 통째로」).
      final surface = await layCelPicture(
        picture: picture,
        canvas: canvas,
        placement: picturePlacement(pose, picture.size),
        whole: true,
      );
      _decoded[at] = WeakReference(surface);
      return surface;
    } on MovieFrameUnread {
      return null;
    }
  }

  void letGo(_Movie movie) => _decoded.removeWhere((at, _) => at.$1 == movie);

  void letGoOfAll() => _decoded.clear();
}

/// The cels whose movie picture could not be had, each with the movie it was
/// asked of. Each is a cel that cannot be read, as any other, for as long —
/// in [_unreadable], the session's record of them: its block red, named by
/// the canvas's warning, and an export stops to ask of it (🗣️유저 2026-12-16
/// 「투명하게 공개하고 선택지 주는게 중요」). ↩️It was forgotten and no more:
/// a project with an H.265 movie, opened on a PC with no decoder of it,
/// showed white paper and exported it without a word (card a-placed-movie-
/// that-does-not-open-leaves-a-blank-without-a-word).
class _RefusedCels {
  _RefusedCels(this._unreadable);

  final UnreadableCels _unreadable;
  final Map<BrushFrameKey, _Movie> _movieOf = {};

  void note(BrushFrameKey cel, _Movie movie) {
    _movieOf[cel] = movie;
    _unreadable.note(cel);
  }

  void letGo(BrushFrameKey cel) {
    if (_movieOf.remove(cel) != null) {
      _unreadable.clear(cel);
    }
  }

  /// The ones [ofThose] says so of.
  List<BrushFrameKey> where(
    bool Function(BrushFrameKey cel, _Movie movie) ofThose,
  ) => [
    for (final MapEntry(key: cel, value: movie) in _movieOf.entries)
      if (ofThose(cel, movie)) cel,
  ];
}

/// Who holds which movie, and what the allowance has room for: the movies
/// each keeper of [MovieCelHydrator.hydrate] keeps, those each ask still
/// being answered uses, and those each keeper asked for and the allowance
/// had no room for.
///
/// 🗣️유저 12-10 (a-session-opens-at-most-eight-movies-Q2 = 1 「넘는 것은
/// 비표시 + 경고, 래스터라이즈는 유저가」): only the movies the allowance has
/// room for open; a row of one past it stands blank, warned.
class _Room {
  _Room({
    required int Function() allowance,
    required int Function(_Movie movie) costOf,
    required ChangeSink changes,
  }) : _allowance = allowance,
       _costOf = costOf,
       _changes = changes;

  /// What the open movies may cost together ([MovieCelHydrator]'s).
  final int Function() _allowance;
  final int Function(_Movie movie) _costOf;

  /// Told when the movies past the allowance change — the rail's warning.
  final ChangeSink _changes;

  /// The movies each keeper keeps open: those of the cut it asked for last.
  final Map<Object, Set<_Movie>> _keptBy = {};

  /// The movies an ask still being answered is using, and the keeper of
  /// each such ask (null for an ask for none). An open still on its way is
  /// always one's: only an ask opens.
  final Map<_Movie, List<Object?>> _asking = {};

  /// The movies each keeper asked for last that the allowance had no room
  /// for ([isPast]).
  final Map<Object, Set<_Movie>> _refusedBy = {};

  /// Of [asked], in its order, the movies the allowance has room for —
  /// [keeps]' to keep, the rest refused it — each used by this ask till it
  /// is [answered].
  Set<_Movie> ask(Set<_Movie> asked, Object? keeps) {
    final movies = _fitting(asked, keeps);
    if (keeps != null) {
      _keptBy[keeps] = movies;
      _refuse(keeps, asked.difference(movies));
    }
    for (final movie in movies) {
      (_asking[movie] ??= []).add(keeps);
    }
    return movies;
  }

  /// [keeps]' ask for [movies] is answered: it uses them no more.
  void answered(Set<_Movie> movies, Object? keeps) {
    for (final movie in movies) {
      final asks = _asking[movie]!..remove(keeps);
      if (asks.isEmpty) {
        _asking.remove(movie);
      }
    }
  }

  /// [keeper] keeps and is refused nothing any more; whether it kept any.
  bool letGo(Object keeper) {
    _refuse(keeper, const {});
    return _keptBy.remove(keeper) != null;
  }

  /// Whether a keeper asked for [movie] and had no room for it, and no
  /// keeper keeps it.
  bool isPast(_Movie movie) =>
      _refusedBy.values.any((movies) => movies.contains(movie)) &&
      !_keptBy.values.any((movies) => movies.contains(movie));

  /// Whether a keeper keeps [movie] or an ask being answered uses it.
  bool holds(_Movie movie) =>
      _asking.containsKey(movie) ||
      _keptBy.values.any((movies) => movies.contains(movie));

  /// [keeper]'s movies past the allowance are [movies] now — told to
  /// whoever draws the warning when that changes it.
  void _refuse(Object keeper, Set<_Movie> movies) {
    final before = _refusedBy[keeper] ?? const <_Movie>{};
    if (before.length == movies.length && before.containsAll(movies)) {
      return;
    }
    if (movies.isEmpty) {
      _refusedBy.remove(keeper);
    } else {
      _refusedBy[keeper] = movies;
    }
    _changes.notifyChanged();
  }

  /// Of [asked], in its order, the movies the allowance has room for beside
  /// what the other keepers keep and their asks being answered use — those
  /// are open already, and a movie of theirs this ask shares costs it
  /// nothing more.
  ///
  /// ⛔An ask of [keeps]' own still being answered is not another's: what
  /// it opened that this ask has no room for is let go when it is
  /// answered. Counted as another's, it kept every movie it had opened
  /// from the allowance that had just moved (measured: a row hidden and
  /// the allowance lowered while its ask still decoded).
  Set<_Movie> _fitting(Set<_Movie> asked, Object? keeps) {
    final others = {
      for (final MapEntry(key: keeper, value: movies) in _keptBy.entries)
        if (keeper != keeps) ...movies,
      for (final MapEntry(key: movie, value: asks) in _asking.entries)
        if (asks.any((keeper) => keeper == null || keeper != keeps)) movie,
    };
    var spent = 0;
    for (final movie in others) {
      spent += _costOf(movie);
    }
    final room = _allowance();
    final fitting = <_Movie>{};
    for (final movie in asked) {
      if (others.contains(movie)) {
        fitting.add(movie);
        continue;
      }
      final cost = _costOf(movie);
      if (spent + cost <= room) {
        spent += cost;
        fitting.add(movie);
      }
    }
    return fitting;
  }
}
