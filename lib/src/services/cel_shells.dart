import '../models/bitmap_surface.dart';
import '../models/bitmap_tile.dart';
import '../models/tile_coord.dart';

/// What keeps a cel's tiles on the engine once a look lets go of its
/// pixels here — the engine's tile ledger (card
/// `let-go-cels-keep-their-gpu-tiles`): the next look at the same kept
/// bytes is handed the tiles the engine still holds, where it thawed them
/// from the file again and put every one back on the engine.
abstract interface class CelShells {
  /// Lays on the engine those of [surface]'s tiles that hold bytes of
  /// their own here and have no slot there yet, on pages of [cel]'s (the
  /// name a painter gives its cel, `BrushFrameKey.cel`) — what a rest
  /// does of a hot cel that is kept, before it is made its shell
  /// ([shellOf]): one thawed here that no screen has laid has every byte
  /// here and no tile there. As many as the engine has room for as it
  /// stands; one left out stays as it is.
  void lay(BitmapSurface surface, {required Object cel});

  /// Lays on the engine what [lay] would of [surface], ahead of a frame
  /// that is about to show it: room is made for it as that frame's own
  /// asking makes it, so the frame finds it there.
  void layAhead(BitmapSurface surface, {required Object cel});

  /// A shell of [surface] — its tiles, each holding the slot on the engine
  /// its own held and no bytes here (`TilePixelsKeptBesides`) — or null
  /// where the engine holds none of them. A tile of it whose slot the
  /// engine lets go reads its pixels from [readAgain]: the cel's kept bytes,
  /// as the look read them.
  ///
  /// [lost] is told once, as the engine first lets go of a slot a tile of
  /// the shell holds — a full pool's, its tile collected, the engine let
  /// go —: whoever keeps the shell for the next look lets it go then, not
  /// when it is asked for next ([isWhole]).
  BitmapSurface? shellOf(
    BitmapSurface surface, {
    required BitmapSurface Function() readAgain,
    required void Function() lost,
  });

  /// Whether every tile of [shell] still has its slot on the engine: a full
  /// pool lets a shell's slots go as freely as any whose bytes are here.
  bool isWhole(BitmapSurface shell);

  /// What [surface]'s tiles read in place of the slots the engine let go
  /// of ([shellOf]'s `readAgain`, its cel's kept bytes), read again now —
  /// thrown as that read throws where they would not read this moment
  /// (`CelUnreadableNow`). Nothing read where every slot stands
  /// ([isWhole]).
  ///
  /// 🚨What an edit asks of the picture it stands on before it begins
  /// (`BrushFrameStore.whyItWouldNotReadNow`): its stroke reads those
  /// tiles, and one read mid-stroke threw out of it — the stroke gone with
  /// no word (검증/서피스 12-18 16:24, the run's room held: 「손 안 댄
  /// 쪽에 그으면 획만 사라지고」).
  void readWhatWasLetGo(BitmapSurface surface);

  /// Has the engine say where those of [surface]'s tiles that it holds hold
  /// ink ([BitmapTile.inkBounds]), where they do not know — with no wait:
  /// each knows it once the engine has said, and one asked before then is
  /// found as it always was.
  ///
  /// 🗣️관제 2026-11-12 (the UI never waits for the GPU; card
  /// the-ui-isolate-still-waits-for-the-gpu-in-places, the ink box): asked
  /// as a use takes up what a look left on the engine, whose thaw asked no
  /// box (`LaidSpan`).
  void tellInkOf(BitmapSurface surface);

  /// Has the engine's tiles come to rest before long, where no rest is
  /// asked for already: bytes came here that a rest lets go of, and
  /// nothing stored on the engine since would bring one.
  void restBeforeLong();

  /// [looks] stands on what [tiles] answers whenever the engine makes
  /// room — their slots kept — and on nothing it said before; held by
  /// [looks] alone, so one that is gone stands on nothing
  /// (`TilesStoodOn`).
  void standsOn(Object looks, Iterable<BitmapTile> Function() tiles);

  /// [laid] — a cel's tiles a worker laid, each a tile's bytes at an
  /// address ([LaidBlocks]) — stored on the engine on pages of [cel]'s as
  /// the tiles of a shell ([shellOf]: [readAgain] and [lost] as there),
  /// room made as a screen's store makes it; [laid]'s `copied` told the
  /// addresses of those stored once the engine's copy has read them — the
  /// bytes are their owner's again, to give back. Answers the tile each
  /// stored became, by its address: bytes left out are still the asker's,
  /// to adopt — every one where there is no engine, or the engine stores no
  /// tile of their size.
  ///
  /// ↩️The engine gave each block back itself while every one was a block
  /// of its own: a look's are spans of the bytes its cel was inflated into
  /// now (`LaidSpan`), which none but their owner knows the end of.
  Map<int, BitmapTile> shellsOfLaid(
    LaidBlocks laid, {
    required Object cel,
    required BitmapSurface Function() readAgain,
    required void Function() lost,
  });

  /// Whether [shellsOfLaid] stores a laid cel's tiles of [tileSize] — none
  /// where there is no engine, or it stores no tile of that size: the one
  /// answer it gives itself, asked before a cel is laid.
  ///
  /// 🔬Asked so a look's thaw is laid where the engine reads it only where
  /// it will (`BrushFrameStore._layThawedAsAShell`): one it does not store
  /// is adopted, and bytes laid in place are copied by the isolate that
  /// adopts them. The Surface, a copy of S5_BA v41 opened (캔버스 베이스
  /// 2026-12-04): seven looks ran before the engine's ledger was opened,
  /// all 267 of their tiles left out, and adopting each look took 1.78 to
  /// 2.03 ms of the UI thread where it had taken 0.26.
  bool storesLaidOf(int tileSize);
}

/// A tile a worker laid ([CelShells.shellsOfLaid]): where it lies, the
/// address of the native bytes it is — a block of their own, or where they
/// lie in a cel's inflated bytes —, and whether they show anything — asked
/// by whoever laid them.
typedef LaidBlockAt = ({TileCoord at, int address, bool hasInk});

/// The tiles a worker laid of a cel ([CelShells.shellsOfLaid]) held in
/// native bytes, each of [tileSize], and who takes those bytes back:
/// [copied], told the addresses the engine's copy has read.
///
/// ⚠️The bytes and their owner travel as one, so no store can hand them
/// back to another than the one who laid them.
typedef LaidBlocks = ({
  int tileSize,
  List<LaidBlockAt> tiles,
  void Function(List<int> addresses) copied,
});
