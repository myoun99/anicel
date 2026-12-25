import 'dart:ffi';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;

import '../../models/bitmap_tile.dart' show oneWordOf;
import '../../native/qa_cel_compressor.dart';
import '../../native/qa_cel_unpress.dart';
import 'anicel_payload_codec.dart';
import 'zstd_payload.dart';

/// Bytes in a native block, by its address — which crosses from the isolate
/// that filled it to the one that frees it, where a [Pointer] would not.
typedef BlockAt = ({int address, int length});

/// A cel's payload too large to be decompressed whole, for a reader that
/// goes from its start to its end: its bytes come a stretch at a time into
/// one buffer, and a tile is copied out of it — or, where it is one colour,
/// is the one list of that colour ([tile]).
///
/// 🚨WHAT IS HELD IS WHAT WAS DRAWN, NOT WHAT THE PAYLOAD HOLDS. A cel
/// poured past its paper is hundreds of megabytes, nearly all of it tiles of
/// one colour, which no reader keeps a byte of (`oneWordOf`). 🔬A cel of
/// 1,225 MB, 140 of its 19,600 tiles drawn on, asked for 1,230 MB more to be
/// laid for a look (the Surface, 2026-12-26, card
/// `opening-one-big-picture-asks-for-twice-its-size`).
final class PayloadStretches {
  PayloadStretches._(this._unpress);

  /// [payload] read so, or null where it is to be decompressed whole
  /// (`readAnicelPayload`, `takeAnicelPayload`): one of [whole] bytes at the
  /// most, one deflate wrote, and one the engine does not read so.
  static PayloadStretches? of(int codec, Uint8List payload) {
    if (codec != anicelCodecZstd ||
        (QaCelCompressor.sizeOf(payload) ?? 0) <= whole) {
      return null;
    }
    final unpress = QaCelUnpress.open(payload);
    return unpress == null ? null : PayloadStretches._(unpress);
  }

  /// The most a payload holds that is decompressed whole, and the buffer a
  /// larger one comes into.
  ///
  /// 🔬So that a cel drawn all over costs no more time than it did: read a
  /// stretch at a time, each of its tiles is copied once more, and 187 MB of
  /// them take a quarter longer. A frame of 4K is 31 MB, and stays whole;
  /// poured, 500 MB take half the time (the Surface, 2026-12-26).
  @visibleForTesting
  static int whole = 32 << 20;

  /// 🧪How many blocks these hold — not given back, nor taken
  /// ([takeBlocks]) —, on this isolate.
  @visibleForTesting
  static int debugBlocks = 0;

  final QaCelUnpress _unpress;

  /// The buffer, [bytes] of it, filled as far as [have].
  Pointer<Uint8> _buffer = nullptr;
  Uint8List get bytes => _bytes;
  Uint8List _bytes = Uint8List(0);
  int get have => _have;
  int _have = 0;

  /// What tiles are copied into, one after another: the last as far as
  /// [_packed].
  final List<({Pointer<Uint8> block, int length})> _packs = [];
  int _packed = 0;
  static const int _pack = 4 << 20;

  /// Where each tile's bytes lie, and the one list of each colour — by the
  /// word every pixel of it is, a cel's tiles being of one size.
  final Map<Uint8List, int> _lies = Map.identity();
  final Map<int, Uint8List> _ofOneColour = {};

  /// Goes on, [bytes] being read as far as [read]: where in [bytes] — which
  /// may be another list after this — what is not read yet begins now, with
  /// [count] bytes of it there.
  int more(int read, int count) {
    if (count - (_have - read) > _unpress.left) {
      throw const FormatException('A cel cut short in its stream.');
    }
    return _fill(read, count);
  }

  int _fill(int read, int count) {
    final room = _unpress.roomFor(count);
    if (room > _bytes.length) {
      _widen(math.max(room, whole));
    }
    final at = _unpress.fill(
      _buffer,
      _bytes.length,
      read: read,
      have: _have,
    );
    if (at == null) {
      throw zstdThatDoesNotDecode('payload');
    }
    _have = at.have;
    return at.read;
  }

  void _widen(int room) {
    final wider = _aBlock(room);
    final bytes = wider.asTypedList(room)..setRange(0, _have, _bytes);
    _giveBackBuffer();
    _buffer = wider;
    _bytes = bytes;
  }

  /// The tile whose [length] bytes begin at [at] of [bytes]: a list that
  /// stays as long as this does.
  Uint8List tile(int at, int length) {
    final lies = Uint8List.sublistView(_bytes, at, at + length);
    final word = oneWordOf(lies);
    return word == null ? _kept(lies) : _ofOneColour[word] ??= _kept(lies);
  }

  Uint8List _kept(Uint8List lies) {
    if (_packs.isEmpty || _packs.last.length - _packed < lies.length) {
      final length = math.max(_pack, lies.length);
      _packs.add((block: _aBlock(length), length: length));
      _packed = 0;
    }
    final to = _packs.last.block + _packed;
    _packed += lies.length;
    final tile = to.asTypedList(lies.length)..setAll(0, lies);
    _lies[tile] = to.address;
    return tile;
  }

  /// Where the bytes of [tile] lie, or null where it is not one of this
  /// one's — the very list ([PayloadStretches.tile]).
  int? addressOf(Uint8List tile) => _lies[tile];

  /// Reads what is left to the frame's end, which is to be the payload's:
  /// the reader has what it came for. The buffer goes back; the tiles stay.
  ///
  /// ⚠️A payload decompressed whole is refused where any of it does not
  /// decode, so one read so is.
  void end() {
    while (_unpress.left > 0) {
      _fill(_have, 0);
    }
    if (!_unpress.close()) {
      throw zstdThatDoesNotDecode('payload');
    }
    _giveBackBuffer();
  }

  /// The blocks the tiles lie in, the taker's to free: [letGo] gives none
  /// of them back after.
  List<BlockAt> takeBlocks() {
    final taken = [
      for (final (:block, :length) in _packs)
        (address: block.address, length: length),
    ];
    debugBlocks -= _packs.length;
    _packs.clear();
    return taken;
  }

  /// Gives back all that is held still, [end]ed or not. No tile is read
  /// after.
  ///
  /// 🧪In a debug build a tile kept past it reads [spoiledPayloadByte], as
  /// one of a payload decompressed whole does (`readAnicelPayload`).
  void letGo() {
    _unpress.close();
    _giveBackBuffer();
    for (final (:block, :length) in _packs) {
      assert(spoilPayload(block.asTypedList(length)));
      _giveBack(block);
    }
    _packs.clear();
  }

  void _giveBackBuffer() {
    if (_buffer != nullptr) {
      _giveBack(_buffer);
      _buffer = nullptr;
    }
  }

  static Pointer<Uint8> _aBlock(int length) {
    final block = malloc<Uint8>(length);
    debugBlocks += 1;
    return block;
  }

  static void _giveBack(Pointer<Uint8> block) {
    malloc.free(block);
    debugBlocks -= 1;
  }
}
