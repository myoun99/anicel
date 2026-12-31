import 'dart:math' as math;

import 'glyph_shape.dart';

typedef _At = math.Point<double>;

/// A drawing's marks as an SVG of it holds them: paths, circles, ellipses and
/// rounded rectangles on a grid of 24, filled or drawn along with a round
/// pen, and groups that move, turn or scale them. Whatever else an SVG can
/// say stops it — nothing is left out in silence.
///
/// A mark of class `cut` is taken out of what is under it.
class SvgDrawing {
  SvgDrawing.of(String svg, {double scale = 1, double pens = 1}) {
    if (!svg.contains('viewBox="0 0 24 24"')) {
      throw const FormatException('drawn on another grid');
    }
    final turns = [_Turn.about(const _At(12, 12), scale)];
    for (final tag in RegExp(r'<(/?)(\w+)([^>]*?)(/?)>').allMatches(svg)) {
      final said = {
        for (final each in RegExp(r'([\w-]+)="([^"]*)"').allMatches(tag[3]!))
          each[1]!: each[2]!,
      };
      switch ((tag[1], tag[2])) {
        case (_, 'svg'):
          break;
        case ('/', 'g'):
          turns.removeLast();
        case (_, 'g'):
          turns.add(turns.last.then(_Turn.said(said.remove('transform')!)));
          _nothingLeft(said);
        case (_, final shape):
          _mark(shape!, said, turns.last, pens);
      }
    }
  }

  /// The marks in the order they are laid, each with how much of the ink it
  /// takes.
  final List<({Mark mark, double ink, bool cuts})> marks = [];

  void _mark(
    String shape,
    Map<String, String> said,
    _Turn turn,
    double pens,
  ) {
    double number(String name) => double.parse(said.remove(name) ?? '0');
    final ink = double.parse(said.remove('opacity') ?? '1');
    final cuts = said.remove('class') == 'cut';
    final fill = said.remove('fill');
    final evenOdd = said.remove('fill-rule') == 'evenodd';
    final stroke = said.remove('stroke');
    final cap = said.remove('stroke-linecap');
    said.remove('stroke-linejoin');
    final wide = said.remove('stroke-width');
    final dashes = [
      for (final part in (said.remove('stroke-dasharray') ?? '').split(' '))
        if (part.isNotEmpty) double.parse(part),
    ];
    final (lines, closed) = switch (shape) {
      'path' => _Path(said.remove('d')!).read(),
      'circle' => _oval(number('cx'), number('cy'), number('r'), null, said),
      'ellipse' => _oval(number('cx'), number('cy'), number('rx'), 'ry', said),
      'rect' => _box(
        number('x'),
        number('y'),
        number('width'),
        number('height'),
        number('rx'),
      ),
      _ => throw FormatException('no such mark: $shape'),
    };
    _nothingLeft(said);
    List<List<_At>> turned(List<List<_At>> lines) => [
      for (final line in lines) [for (final at in line) turn.of(at)],
    ];
    if (fill == 'currentColor') {
      marks.add((
        mark: Mark.filled(turned(lines), evenOdd: evenOdd),
        ink: ink,
        cuts: false,
      ));
    }
    if (stroke != null) {
      if (!closed && cap != 'round') {
        throw const FormatException('a pen is round');
      }
      marks.add((
        mark: Mark.stroked(
          turned(dashes.isEmpty ? lines : _dashed(lines, dashes)),
          double.parse(wide!) * pens * turn.scale,
        ),
        ink: ink,
        cuts: cuts,
      ));
    }
  }

  static void _nothingLeft(Map<String, String> said) {
    if (said.isNotEmpty) {
      throw FormatException('not read: ${said.keys}');
    }
  }

  static (List<List<_At>>, bool) _oval(
    double x,
    double y,
    double across,
    String? down,
    Map<String, String> said,
  ) {
    final tall = down == null ? across : double.parse(said.remove(down)!);
    return (
      [
        [
          for (var i = 0; i <= 96; i += 1)
            _At(
              x + across * math.cos(i * math.pi / 48),
              y + tall * math.sin(i * math.pi / 48),
            ),
        ],
      ],
      true,
    );
  }

  static (List<List<_At>>, bool) _box(
    double x,
    double y,
    double wide,
    double tall,
    double round,
  ) => _Path(
    'M${x + round} ${y}h${wide - 2 * round}'
    'a$round $round 0 0 1 $round $round'
    'v${tall - 2 * round}a$round $round 0 0 1 ${-round} $round'
    'h${2 * round - wide}a$round $round 0 0 1 ${-round} ${-round}'
    'v${2 * round - tall}a$round $round 0 0 1 $round ${-round}z',
  ).read();

  static List<List<_At>> _dashed(List<List<_At>> lines, List<double> dashes) {
    final laid = <List<_At>>[];
    for (final line in lines) {
      var which = 0;
      var left = dashes.first;
      var dash = [line.first];
      for (var i = 1; i < line.length; i += 1) {
        var from = line[i - 1];
        while (from.distanceTo(line[i]) > left) {
          from += (line[i] - from) * (left / from.distanceTo(line[i]));
          if (which.isEven) {
            laid.add(dash..add(from));
          }
          which += 1;
          left = dashes[which % dashes.length];
          dash = [from];
        }
        left -= from.distanceTo(line[i]);
        dash.add(line[i]);
      }
      if (which.isEven) {
        laid.add(dash);
      }
    }
    return laid;
  }
}

/// Where a group puts what is in it: scaled alike both ways and turned, then
/// moved.
class _Turn {
  const _Turn(this._a, this._b, this._dx, this._dy);

  _Turn.about(_At centre, double scale, [double turned = 0])
    : this._from(
        scale * math.cos(turned),
        scale * math.sin(turned),
        centre,
      );

  _Turn._from(double a, double b, _At centre)
    : this(
        a,
        b,
        centre.x - a * centre.x + b * centre.y,
        centre.y - b * centre.x - a * centre.y,
      );

  factory _Turn.said(String said) {
    var turn = const _Turn(1, 0, 0, 0);
    for (final each in RegExp(r'(\w+)\(([^)]*)\)').allMatches(said)) {
      final by = [
        for (final part in each[2]!.split(RegExp('[ ,]+'))) double.parse(part),
      ];
      turn = turn.then(switch ((each[1], by)) {
        ('translate', [final dx, final dy]) => _Turn(1, 0, dx, dy),
        ('scale', [final scale]) => _Turn(scale, 0, 0, 0),
        ('rotate', [final turned, final x, final y]) => _Turn.about(
          _At(x, y),
          1,
          turned * math.pi / 180,
        ),
        _ => throw FormatException('no such turn: ${each[0]}'),
      });
    }
    return turn;
  }

  final double _a;
  final double _b;
  final double _dx;
  final double _dy;

  double get scale => math.sqrt(_a * _a + _b * _b);

  _At of(_At at) =>
      _At(_a * at.x - _b * at.y + _dx, _b * at.x + _a * at.y + _dy);

  /// [inner] first, and then this.
  _Turn then(_Turn inner) {
    final moved = of(_At(inner._dx, inner._dy));
    return _Turn(
      _a * inner._a - _b * inner._b,
      _b * inner._a + _a * inner._b,
      moved.x,
      moved.y,
    );
  }
}

/// An SVG path, flattened.
class _Path {
  _Path(String said)
    : _words = [
        for (final word in RegExp(
          r'[A-Za-z]|[-+]?(?:\d+\.?\d*|\.\d+)(?:e[-+]?\d+)?',
        ).allMatches(said))
          word[0]!,
      ];

  final List<String> _words;
  var _next = 0;

  double _number() => double.parse(_words[_next++]);

  /// The lines, and whether every one of them closes.
  (List<List<_At>>, bool) read() {
    final lines = <List<_At>>[];
    var closed = true;
    var line = <_At>[];
    var open = false;
    var verb = '';
    var pulled = const _At(0.0, 0.0);
    void done({required bool closes}) {
      if (open) {
        lines.add(closes ? [...line, line.first] : line);
        closed = closed && closes;
      }
      open = false;
    }

    while (_next < _words.length) {
      if (RegExp('[A-Za-z]').hasMatch(_words[_next])) {
        verb = _words[_next++];
      }
      final at = line.isEmpty ? const _At(0.0, 0.0) : line.last;
      final from = verb == verb.toLowerCase() ? at : const _At(0.0, 0.0);
      _At point() => _At(from.x + _number(), from.y + _number());
      switch (verb.toLowerCase()) {
        case 'm':
          final to = point();
          done(closes: false);
          line = [to];
          open = true;
          verb = verb == 'm' ? 'l' : 'L';
        case 'z':
          final start = line.first;
          done(closes: true);
          line = [start];
        case 'l':
          line.add(point());
        case 'h':
          line.add(_At(from.x + _number(), at.y));
        case 'v':
          line.add(_At(at.x, from.y + _number()));
        case 'c' || 's':
          // The one that goes on smoothly leaves as the last came in.
          final a = verb.toLowerCase() == 'c' ? point() : at + (at - pulled);
          final b = pulled = point();
          final to = point();
          for (var i = 1; i <= 24; i += 1) {
            final t = i / 24;
            final s = 1 - t;
            line.add(
              at * (s * s * s) +
                  a * (3 * s * s * t) +
                  b * (3 * s * t * t) +
                  to * (t * t * t),
            );
          }
        case 'a':
          final round = _number();
          if (_number() != round || _number() != 0) {
            throw const FormatException('an arc of a path is a circle\'s');
          }
          final large = _number() == 1;
          final clockwise = _number() == 1;
          line.addAll(_arc(at, point(), round, large, clockwise));
        default:
          throw FormatException('no such step: $verb');
      }
    }
    done(closes: false);
    return (lines, closed);
  }

  static List<_At> _arc(
    _At from,
    _At to,
    double round,
    bool large,
    bool clockwise,
  ) {
    final half = (to - from) * 0.5;
    final reach = half.magnitude;
    // One too small for the way is the half circle over it, as SVG has it.
    final circle = math.max(round, reach);
    final off = math.sqrt(circle * circle - reach * reach);
    final side = (large == clockwise ? -1 : 1) * (reach == 0 ? 0 : off / reach);
    final centre = from + half + _At(-half.y * side, half.x * side);
    final start = math.atan2(from.y - centre.y, from.x - centre.x);
    var turn = math.atan2(to.y - centre.y, to.x - centre.x) - start;
    if (clockwise && turn < 0) {
      turn += 2 * math.pi;
    } else if (!clockwise && turn > 0) {
      turn -= 2 * math.pi;
    }
    return [
      for (var i = 1; i < 24; i += 1)
        _At(
          centre.x + circle * math.cos(start + turn * i / 24),
          centre.y + circle * math.sin(start + turn * i / 24),
        ),
      to,
    ];
  }
}
