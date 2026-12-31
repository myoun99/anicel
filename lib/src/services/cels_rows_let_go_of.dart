import '../models/cut.dart';
import '../models/frame.dart';
import '../models/layer.dart';
import '../models/project.dart';

/// The cels a row of [before] held and that row — by its id, in its cut or
/// on its track — holds no more in [after]: each as the row last held it. A
/// row gone let go of all of its own.
///
/// Asked of every write, so what both share by identity is passed over: the
/// tracks no write reached, then their cuts, then the rows.
Iterable<Frame> celsRowsLetGoOf(Project before, Project after) sync* {
  if (identical(before, after)) {
    return;
  }
  final tracks = _Told(after.tracksOfEveryTimeline.toList(), (it) => it.id);
  for (final (at, was) in before.tracksOfEveryTimeline.indexed) {
    final now = tracks.of(was.id, at);
    if (identical(was, now)) {
      continue;
    }
    yield* _goneFrom(was.seLayers, now?.seLayers ?? const []);
    if (identical(was.cuts, now?.cuts)) {
      continue;
    }
    final cuts = _Told(now?.cuts ?? const <Cut>[], (it) => it.id);
    for (final (at, cut) in was.cuts.indexed) {
      final stands = cuts.of(cut.id, at);
      if (!identical(cut, stands)) {
        yield* _goneFrom(cut.layers, stands?.layers ?? const []);
      }
    }
  }
}

Iterable<Frame> _goneFrom(List<Layer> before, List<Layer> after) sync* {
  if (identical(before, after)) {
    return;
  }
  final rows = _Told(after, (it) => it.id);
  for (final (at, was) in before.indexed) {
    final frames = rows.of(was.id, at)?.frames ?? const <Frame>[];
    if (identical(was.frames, frames)) {
      continue;
    }
    final held = {for (final cel in frames) cel.id};
    yield* was.frames.where((cel) => !held.contains(cel.id));
  }
}

/// [_all] by their ids — looked for first where each stood before, which is
/// where a write leaves all but a few.
final class _Told<I, T> {
  _Told(this._all, this._idOf);

  final List<T> _all;
  final I Function(T item) _idOf;

  late final Map<I, T> _byId = {for (final item in _all) _idOf(item): item};

  T? of(I id, int at) => at < _all.length && _idOf(_all[at]) == id
      ? _all[at]
      : _byId[id];
}
