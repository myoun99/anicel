import 'dart:ffi';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

/// A native scratch buffer that remembers how big it is.
///
/// ⛔THE POINTER AND ITS LENGTH MOVE TOGETHER, and that is the whole
/// point. The engine kept nineteen pairs of fields that had to be updated
/// in step, and its `_ensureUint8` returned only the pointer — so every
/// caller carried `if (len < need) len = need;` of its own. A caller that
/// forgets re-allocates on every call while reporting the old size; one
/// that updates the length without the pointer hands the C a buffer
/// smaller than it was told, which is a native crash, not an exception.
///
/// ⚠️[allocate] is written per field because `calloc<T>()` needs the size
/// at compile time — a generic allocation is not something FFI can do.
///
/// 🚨IT GOES WITH ITS ISOLATE. 「One for the isolate」 is what a field of
/// these is, and a worker is an isolate that ends with its job: what it had
/// grown stayed behind it, held by nobody — up to a megabyte for each
/// carried medium a worker read, a sound's room for each one conformed
/// (저장 2026-12-27).
class NativeScratch<T extends NativeType> implements Finalizable {
  NativeScratch(this.allocate, {this.bytesPerElement = 1}) {
    _all.add(this);
  }

  /// Allocates [count] elements. Always `(n) => calloc<Something>(n)`.
  final Pointer<T> Function(int count) allocate;

  /// Bytes one element takes — `sizeOf<T>()`, written per field for the
  /// reason [allocate] is. ⚠️A scratch of wider elements says so, or the
  /// census reads it short.
  final int bytesPerElement;

  /// Every scratch this isolate has. They live as long as it does, so
  /// keeping them here costs nothing.
  static final List<NativeScratch<NativeType>> _all = [];

  static final NativeFinalizer _leftBehind = NativeFinalizer(
    calloc.nativeFree,
  );

  /// Bytes every scratch holds right now, for the memory census.
  ///
  /// 🚨C-ipad-crash (2026-09-11): grow-only buffers sized by the largest
  /// call so far — a pasteboard-wide transform leaves its whole output in
  /// one — and counted by nobody.
  static int get liveBytes {
    var bytes = 0;
    for (final scratch in _all) {
      bytes += scratch._length * scratch.bytesPerElement;
    }
    return bytes;
  }

  /// Releases every scratch; each regrows on its next call. Safe at any
  /// moment Dart runs, because no engine call suspends — the engine has no
  /// `await`, so no scratch pointer is ever held across one.
  static void releaseAll() {
    for (final scratch in _all) {
      scratch.release();
    }
  }

  Pointer<T> _pointer = nullptr;
  int _length = 0;

  /// The buffer, grown to hold [count] elements when it has to be.
  ///
  /// ⚠️GROWS ONLY. A smaller ask keeps the buffer it has: this is scratch
  /// reused across calls, and shrinking would trade an allocation for
  /// nothing.
  Pointer<T> ensure(int count) {
    if (_length >= count) {
      return _pointer;
    }
    release();
    _take(allocate(count), count);
    return _pointer;
  }

  void _take(Pointer<T> pointer, int count) {
    _pointer = pointer;
    _length = count;
    _leftBehind.attach(this, pointer.cast(), detach: this);
  }

  /// The buffer as it stands — `nullptr` before the first [ensure].
  Pointer<T> get pointer => _pointer;

  /// How many elements it holds.
  int get length => _length;

  /// Grows to [count] elements, CARRYING the first [keep] of them across.
  ///
  /// ⛔[ensure] throws the old bytes away, which is right for scratch that
  /// is refilled every call. A buffer being grown MID-USE — a stack the
  /// fill is still walking — has to keep what it holds, and [copy] is how
  /// the caller says which elements those are.
  Pointer<T> grow(
    int count, {
    required int keep,
    required void Function(Pointer<T> from, Pointer<T> to, int elements) copy,
  }) {
    if (_length >= count) {
      return _pointer;
    }
    final grown = allocate(count);
    if (keep > 0 && _pointer != nullptr) {
      copy(_pointer, grown, keep);
    }
    release();
    _take(grown, count);
    return _pointer;
  }

  void release() {
    if (_pointer != nullptr) {
      _leftBehind.detach(this);
      calloc.free(_pointer);
      _pointer = nullptr;
      _length = 0;
    }
  }
}

/// [bytes] copied into native memory for the length of ONE call: [body]
/// gets the pointer, and the block is freed whatever [body] does. The
/// copy-in scope every FFI door that takes a Dart byte list needs (a
/// decode, a compress, a decompress, a video frame, a JPEG input) — it
/// was written out at each of them, and two of them disagreed on the
/// allocator with no reason on the disagreeing side.
///
/// malloc, not calloc: the copy below overwrites every byte — the
/// calloc memset doubled an 8000² fill stamp's 256MB upload traffic.
///
/// ⛔Uint8 only. `malloc<T>()` needs the element type at compile time, so
/// a version generic over it cannot be written in Dart (the same limit
/// [NativeScratch.allocate] states); the Float, Int16 and Double copies
/// stay where they are until one of those types has three sites.
R withNativeBytes<R>(Uint8List bytes, R Function(Pointer<Uint8> data) body) {
  final data = malloc<Uint8>(bytes.length);
  try {
    data.asTypedList(bytes.length).setAll(0, bytes);
    return body(data);
  } finally {
    malloc.free(data);
  }
}
