import 'dart:math' as math;

/// Puts what gave it back where it stood when it did.
typedef TakesBack = void Function();

/// A stroke's dice: what [_source] throws, thrown again the same once the
/// stroke is taken back to where it marked ([mark]) — so what is laid in the
/// place of what was shown ahead is thrown as that was
/// (`BrushStrokeDabs.ahead`), and a stroke that shows nothing ahead throws
/// what it always did.
class DiceThrownAgain implements math.Random {
  DiceThrownAgain(int seed) : _source = math.Random(seed);

  final math.Random _source;

  /// What has been thrown since the mark, and how many of them the stroke
  /// has read again.
  final List<double> _thrown = [];
  int _read = 0;

  /// Whether it has ever been marked: a stroke that shows nothing ahead
  /// keeps no throw.
  bool _marked = false;

  TakesBack mark() {
    _thrown.removeRange(0, _read);
    _read = 0;
    _marked = true;
    return () => _read = 0;
  }

  @override
  double nextDouble() {
    if (_read < _thrown.length) {
      return _thrown[_read++];
    }
    final thrown = _source.nextDouble();
    if (_marked) {
      _thrown.add(thrown);
      _read += 1;
    }
    return thrown;
  }

  @override
  int nextInt(int max) => (nextDouble() * max).floor();

  @override
  bool nextBool() => nextInt(2) == 0;
}
