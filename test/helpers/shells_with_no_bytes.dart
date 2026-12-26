import 'dart:ffi';
import 'dart:typed_data';

import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/services/cel_shells.dart';

/// A keeper whose shells hold no bytes here: each tile of one reads what the
/// engine holds of it while [slots] says it does, else its cel's kept bytes
/// again — and says whether the engine holds a whole shell by [whole]. It
/// makes none of a cel while [holds] says the engine holds no tile of it,
/// but of one laid there ([lay]) while [takes] says it has room.
final class ShellsWithNoBytes implements CelShells {
  final made = <BitmapSurface>[];
  bool whole = true;
  bool slots = true;
  bool holds = true;
  int readsOfASlot = 0;
  int readsOfTheKept = 0;

  /// What each shell asked for tells as the engine first lets go of a
  /// slot of it ([CelShells.shellOf]'s `lost`).
  final losts = <void Function()>[];

  int get reads => readsOfASlot + readsOfTheKept;

  /// What was laid on the engine, each with the cel it was laid as.
  final laid = <({BitmapSurface surface, Object cel})>[];

  /// Whether the engine has room for what is laid on it.
  bool takes = true;

  /// How many times a rest was asked for.
  int restsAsked = 0;

  final _taken = Set<BitmapSurface>.identity();

  @override
  void lay(BitmapSurface surface, {required Object cel}) {
    laid.add((surface: surface, cel: cel));
    if (takes) {
      _taken.add(surface);
    }
  }

  /// What was laid ahead of a frame that shows it, each with its cel.
  final laidAhead = <({BitmapSurface surface, Object cel})>[];

  @override
  void layAhead(BitmapSurface surface, {required Object cel}) =>
      laidAhead.add((surface: surface, cel: cel));

  @override
  void restBeforeLong() => restsAsked += 1;

  @override
  BitmapSurface? shellOf(
    BitmapSurface surface, {
    required BitmapSurface Function() readAgain,
    required void Function() lost,
  }) {
    losts.add(lost);
    if (!holds && !_taken.contains(surface)) {
      return null;
    }
    // As the ledger says it (`EngineTileLedger.shellOf`): a shell's tile
    // stays as it is — it reads what it was made to read —, one the engine
    // alone holds is made a shell in place, and a cel of shells' tiles
    // alone is its own shell.
    final alone = [
      for (final MapEntry(key: at, value: tile) in surface.tiles.entries)
        if (tile.isOnlyOnEngine) (at: at, tile: tile),
    ];
    for (final (:at, :tile) in alone) {
      tile.keepsItsPixelsBesides(
        _Held(this, null, () => readAgain().tiles[at]!),
      );
    }
    if (alone.isEmpty &&
        surface.tiles.values.every((tile) => tile.isOnEngine)) {
      return surface.tiles.isEmpty ? null : surface;
    }
    final shell = surface.copyWith(
      tiles: {
        for (final MapEntry(key: at, value: tile) in surface.tiles.entries)
          at: tile.isOnEngine
              ? tile
              : BitmapTile.onEngine(
                  size: tile.size,
                  on: _Held(this, tile.pixels, () => readAgain().tiles[at]!),
                  hasInk: tile.hasInk,
                ),
      },
    );
    made.add(shell);
    return shell;
  }

  // As the ledger says it: a tile whose bytes are here was never the
  // engine's to let go of.
  @override
  bool isWhole(BitmapSurface shell) =>
      whole || shell.tiles.values.every((tile) => !tile.isOnEngine);

  // As the ledger says it (`EngineTileLedger.readWhatWasLetGo`): each tile
  // kept besides read where the engine holds no slot of it.
  @override
  void readWhatWasLetGo(BitmapSurface surface) {
    if (slots) {
      return;
    }
    for (final tile in surface.tiles.values) {
      if (tile.isOnEngine && !tile.hasItsBytesHere) {
        tile.readPixels((_, _) {});
      }
    }
  }

  /// What each looks said it stands on ([CelShells.standsOn]), in order.
  final stands = <({Object looks, Iterable<BitmapTile> Function() tiles})>[];

  @override
  void standsOn(Object looks, Iterable<BitmapTile> Function() tiles) =>
      stands.add((looks: looks, tiles: tiles));

  /// How many blocks each look's thaw had stored as a shell's tiles
  /// ([CelShells.shellsOfLaid]).
  final storedLaid = <int>[];

  /// Whether a look's thaw is stored as a shell's tiles
  /// ([CelShells.shellsOfLaid]) — not unless a test says so: one adopted
  /// is a look's where the engine has no room, the shell made at its let
  /// go ([shellOf]) the one that test looks at.
  bool storesLaid = false;

  /// How many times a look's thaw was handed over to be stored
  /// ([CelShells.shellsOfLaid]).
  int laidHandedOver = 0;

  /// The surfaces whose tiles' ink the engine was asked, ahead
  /// ([CelShells.tellInkOf]).
  final List<BitmapSurface> inkAsked = [];

  @override
  void tellInkOf(BitmapSurface surface) => inkAsked.add(surface);

  /// As the ledger says it (`EngineTileLedger.storesLaidOf`): of any size
  /// a test has the engine store, and room made or not.
  @override
  bool storesLaidOf(int tileSize) => storesLaid;

  // As the ledger says it (`EngineTileLedger.shellsOfLaid`): each tile's
  // bytes are copied to the engine and told to its `copied` once the copy
  // has read them — here, at once —, and none is stored where the engine
  // has no room.
  @override
  Map<int, BitmapTile> shellsOfLaid(
    LaidBlocks laid, {
    required Object cel,
    required BitmapSurface Function() readAgain,
    required void Function() lost,
  }) {
    laidHandedOver += 1;
    losts.add(lost);
    if (!storesLaid || !takes) {
      return const {};
    }
    final (:tileSize, tiles: blocks, copied: _) = laid;
    final bytes = BitmapTile.bytesFor(tileSize);
    final stored = {
      for (final (:at, :address, :hasInk) in blocks)
        address: BitmapTile.onEngine(
          size: tileSize,
          on: _Held(
            this,
            Uint8List.fromList(
              Pointer<Uint8>.fromAddress(address).asTypedList(bytes),
            ),
            () => readAgain().tiles[at]!,
          ),
          hasInk: hasInk,
        ),
    };
    laid.copied([...stored.keys]);
    storedLaid.add(stored.length);
    return stored;
  }
}

/// What reads a tile of [ShellsWithNoBytes]'s shells. A tile made a shell
/// in place had no bytes here to hold as the engine's ([_onTheEngine]
/// null): while [ShellsWithNoBytes.slots] says the engine holds it, it
/// gives what its cel keeps — the same pixels, its cel kept as it is.
final class _Held implements TilePixelsKeptBesides {
  _Held(this._engine, this._onTheEngine, this._kept);

  final ShellsWithNoBytes _engine;
  final Uint8List? _onTheEngine;
  final BitmapTile Function() _kept;

  @override
  void readInto(BitmapTile tile, Pointer<Uint8> into) {
    final bytes = into.asTypedList(BitmapTile.bytesFor(tile.size));
    final onTheEngine = _onTheEngine;
    if (_engine.slots && onTheEngine != null) {
      _engine.readsOfASlot += 1;
      bytes.setAll(0, onTheEngine);
    } else if (_engine.slots) {
      _engine.readsOfASlot += 1;
      _kept().readPixels((_, view) => bytes.setAll(0, view));
    } else {
      _engine.readsOfTheKept += 1;
      _kept().readPixels((_, view) => bytes.setAll(0, view));
    }
  }
}
