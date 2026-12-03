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

  /// Has the engine's tiles come to rest before long, where no rest is
  /// asked for already: bytes came here that a rest lets go of, and
  /// nothing stored on the engine since would bring one.
  void restBeforeLong();

  /// [looks] stands on what [tiles] answers whenever the engine makes
  /// room — their slots kept — and on nothing it said before; held by
  /// [looks] alone, so one that is gone stands on nothing
  /// (`TilesStoodOn`).
  void standsOn(Object looks, Iterable<BitmapTile> Function() tiles);

  /// [laid] — a cel's tiles a worker laid, each a native block of a
  /// tile's bytes ([LaidBlocks]) — stored on the engine on pages of
  /// [cel]'s as the tiles of a shell ([shellOf]: [readAgain] and [lost] as
  /// there), room made as a screen's store makes it; each block given
  /// back once the engine's copy has read it. Answers the tile each
  /// stored became, by its block's address: a block left out is still the
  /// asker's, to adopt — every one where there is no engine, or the
  /// engine stores no tile of their size.
  Map<int, BitmapTile> shellsOfLaid(
    LaidBlocks laid, {
    required Object cel,
    required BitmapSurface Function() readAgain,
    required void Function() lost,
  });
}

/// A tile a worker laid ([CelShells.shellsOfLaid]): where it lies, the
/// address of the native block holding its bytes, and whether they show
/// anything — asked by whoever laid them.
typedef LaidBlockAt = ({TileCoord at, int address, bool hasInk});

/// The tiles a worker laid of a cel ([CelShells.shellsOfLaid]) held in
/// blocks, each of [tileSize].
typedef LaidBlocks = ({int tileSize, List<LaidBlockAt> tiles});
