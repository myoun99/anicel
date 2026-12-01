import 'package:anicel/src/core/read_each_once.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:flutter_test/flutter_test.dart';

/// Card a-cut-holds-four-thousand-objects-on-the-dart-heap (2026-11-30):
/// one read of a file holds one object for each equal value it meets
/// ([OneRead], [theOne]).
void main() {
  // An id of its own each time it is asked for: no two share an object.
  FrameId drawing() => FrameId(String.fromCharCodes('a-drawing'.codeUnits));

  test('a value asked for outside a read is itself', () {
    final first = theOne(drawing());
    final second = theOne(drawing());

    expect(first, second);
    expect(identical(first, second), isFalse);
  });

  test('a read answers the first of its equals, across every reading of '
      'it, and another read holds its own', () {
    final read = OneRead();
    final first = read.reading(() => theOne(drawing()));
    final again = read.reading(() => (theOne(drawing()), theOne(drawing())));

    expect(identical(again.$1, first), isTrue);
    expect(identical(again.$2, first), isTrue);
    expect(
      identical(OneRead().reading(() => theOne(drawing())), first),
      isFalse,
    );
  });

  test('two kinds of id written the same are each their own', () {
    final read = OneRead();
    final row = read.reading(() => theOne(const LayerId('same')));
    final cel = read.reading(() => theOne(const FrameId('same')));

    expect(row, isA<LayerId>());
    expect(cel, isA<FrameId>());
  });

  test('a read begun inside another ends back in the one around it, and a '
      'read that threw is over', () {
    final outer = OneRead();
    final first = outer.reading(() => theOne(drawing()));

    final after = outer.reading(() {
      final inner = OneRead().reading(() => theOne(drawing()));
      expect(identical(inner, first), isFalse);
      return theOne(drawing());
    });
    expect(identical(after, first), isTrue);

    expect(
      () => outer.reading<void>(() => throw StateError('torn')),
      throwsStateError,
    );
    expect(identical(theOne(drawing()), first), isFalse);
  });
}
