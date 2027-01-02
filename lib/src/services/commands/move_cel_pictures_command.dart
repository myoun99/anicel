import '../../models/brush_frame_key.dart';
import '../brush_frame_editing_coordinator.dart';
import '../brush_frame_store.dart' show CelsLaid, CopiedPicture;
import '../cache_invalidation_executor.dart';
import '../cels_ahead.dart' show CelsReadFirst;
import '../command.dart';

/// A picture with what is told of it, and the cel it is hung on.
typedef _Hung = ({CopiedPicture picture, BrushFrameKey to});

/// Moves PICTURES among cels — the pixels, the letters laid in them with
/// them — and never the cels: ids, names, exposures and links stay where
/// they are.
///
/// 🗣️F-330 (유저 2026-10-10): 「같은 위치에 대한 행이동은 타임라인을 바꾸는게
/// 아니고 서로의 그림을 바꾸는거라 가능해도될듯」 — and I-98 (10-14):
/// 「내부 그림만 바꿔치기 하는 느낌. 프레임 이름은 그 위에 붙는 라벨」. A
/// name is the cel's, so a move that moves no cel cannot lose one — the
/// warning that came with F-330 (「이름이 사라진다던가 하는 버그」).
///
/// [moves] trade, they do not copy: every cel that gives its picture takes
/// one — a swap is `[(a, b), (b, a)]`, a rigid hop of two rows over a third
/// is the turn `[(a, b), (b, c), (c, a)]`. Every picture is read before any
/// is written, so the order of [moves] says nothing.
///
/// ⛔Not `RekeyBrushFramesCommand`: its pairs must be disjoint, and a trade
/// is the overlapping chain it refuses (a → b with b → a would lose a
/// picture). This writes through the one undo primitive
/// ([BrushFrameEditingCoordinator.restoreSurfaceSnapshot]) — references,
/// not copies.
///
/// Undo runs the moves backwards. Each key is resolved to its canonical cel
/// first — a 겸용 row is a window onto its group's cel — and a move from a
/// cel to itself, or of a cel an earlier move already gave, does nothing.
/// ⛔Two pictures for one cel are no trade (`everyCelGivesOnce`): refused
/// before any is written, for the one under would be nowhere.
///
/// 🚨A cel that takes a picture and gives none — the layer one cel holds
/// and the other had deleted — may keep one no row shows, the deletion's to
/// undo: that one steps aside for the picture hung there, and the undo has
/// it back ([CelsLaid]). ↩️It was written over, and the layer came back
/// with the other cel's picture on it.
///
/// A band's move is what writes one ([CarriedByTheBand]).
class MoveCelPicturesCommand
    implements Command, CarriedByTheBand, ChangesOnlyPictures {
  MoveCelPicturesCommand({
    required this.coordinator,
    required this.moves,
    this.cacheInvalidationSink,
  });

  final BrushFrameEditingCoordinator coordinator;
  final List<(BrushFrameKey from, BrushFrameKey to)> moves;
  final CacheInvalidationSink? cacheInvalidationSink;

  @override
  String get description => 'Move pictures';

  /// What the cels that take a picture and give none held.
  CelsLaid? _over;

  @override
  void execute() {
    final store = coordinator.frameStore;
    final taken = _taken(moves);
    final giving = {
      for (final (from, _) in _given(moves)) store.canonicalKeyOf(from),
    };
    _over = store.setAside([
      for (final (picture: _, :to) in taken)
        if (!giving.contains(store.canonicalKeyOf(to))) to,
    ]);
    _hang(taken);
  }

  @override
  void undo() {
    _hang(_taken(_back));
    _over?.takeBack();
  }

  List<(BrushFrameKey from, BrushFrameKey to)> get _back => [
    for (final (from, to) in moves) (to, from),
  ];

  /// Every picture the trade takes read, and every cel it hangs one on
  /// asked whether it may be written, before any is hung.
  @override
  void readCelsFirst(CelsReadFirst cels, {required bool undo}) {
    final given = _given(undo ? _back : moves);
    for (final (from, _) in given) {
      cels.read(from, () => coordinator.currentSurfaceOf(from));
    }
    for (final (_, to) in given) {
      coordinator.refuseAWriteTo(to);
      cels.wrote(to);
    }
  }

  /// Every cel a picture is hung on, each way: a redo's [moves] and an
  /// undo's, the same moves backwards.
  @override
  void visitCels(void Function(BrushFrameKey cel) visit) {
    for (final (from, to) in moves) {
      visit(from);
      visit(to);
    }
  }

  /// The pictures [hangs] trade, each read and its cel asked whether it may
  /// be written, before any cel changes.
  List<_Hung> _taken(List<(BrushFrameKey from, BrushFrameKey to)> hangs) {
    final store = coordinator.frameStore;
    final given = _given(hangs);
    final taking = <BrushFrameKey>{};
    for (final (_, to) in given) {
      if (!taking.add(store.canonicalKeyOf(to))) {
        throw StateError('Two pictures for the one cel $to.');
      }
      coordinator.refuseAWriteTo(to);
    }
    return [
      for (final (from, to) in given)
        (
          // Read first: a read is what tells of a picture.
          picture: (
            surface: coordinator.currentSurfaceOf(from),
            notAsSaved: store.isNotAsSaved(from),
          ),
          to: to,
        ),
    ];
  }

  /// ↩️What is told of a picture stayed on the cel it left: the good one
  /// hung there was told not to be what was saved, and the other no more.
  void _hang(List<_Hung> taken) {
    final store = coordinator.frameStore;
    for (final (:picture, :to) in taken) {
      coordinator.restoreSurfaceSnapshot(
        to,
        picture.surface,
        cacheInvalidationSink: cacheInvalidationSink,
      );
      picture.notAsSaved ? store.tellNotAsSaved(to) : store.settleAsItIs(to);
    }
  }

  /// [hangs] as the trade takes them: each cel's picture given once, and
  /// never to the cel it is.
  List<(BrushFrameKey from, BrushFrameKey to)> _given(
    List<(BrushFrameKey from, BrushFrameKey to)> hangs,
  ) {
    final store = coordinator.frameStore;
    final given = <BrushFrameKey>{};
    return [
      for (final (from, to) in hangs)
        if (store.canonicalKeyOf(from) case final cel
            when cel != store.canonicalKeyOf(to) && given.add(cel))
          (from, to),
    ];
  }
}
