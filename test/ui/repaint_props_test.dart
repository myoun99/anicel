// A PAINTER NAMES ITS INPUTS ONCE. `props` is the comparison, so a field
// that changes repaints and a rebuilt-but-equal painter does not — and a
// field that must compare by identity says so in `props`, where the one
// `shouldRepaint` below cannot silently deep-compare it instead.
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show SemanticsProperties;
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/ui/repaint_props.dart';
import 'package:anicel/src/ui/timeline/memo_token.dart';

class _ValuePainter extends CustomPainter with RepaintOnProps {
  const _ValuePainter({required this.color, required this.width});

  final Color color;
  final double width;

  @override
  Object get props => (color, width);

  @override
  void paint(Canvas canvas, Size size) {}
}

class _IdentityPainter extends CustomPainter with RepaintOnProps {
  const _IdentityPainter(this.surface);

  final List<int> surface;

  @override
  Object get props => (ByIdentity(surface),);

  @override
  void paint(Canvas canvas, Size size) {}
}

class _ListPainter extends CustomPainter with RepaintOnProps {
  const _ListPainter(this.corners);

  final List<Offset> corners;

  @override
  Object get props => (ByList(corners),);

  @override
  void paint(Canvas canvas, Size size) {}
}

/// Counts how often its inputs are read.
class _CountedPainter extends CustomPainter with RepaintOnProps {
  _CountedPainter(this.width, this.asked);

  final double width;
  final List<double> asked;

  @override
  Object get props {
    asked.add(width);
    return (width,);
  }

  @override
  SemanticsBuilderCallback get semanticsBuilder =>
      (size) => [
        CustomPainterSemantics(
          rect: Offset.zero & size,
          properties: SemanticsProperties(
            label: '$width',
            textDirection: TextDirection.ltr,
          ),
        ),
      ];

  @override
  void paint(Canvas canvas, Size size) {}
}

void main() {
  group('a painter built anew', () {
    Future<List<double>> askedAsBuiltAnew(WidgetTester tester) async {
      final asked = <double>[];
      Future<void> pump(double width) => tester.pumpWidget(
        CustomPaint(
          size: const Size(10, 10),
          painter: _CountedPainter(width, asked),
        ),
      );
      await pump(1);
      asked.clear();
      await pump(2);
      return asked;
    }

    testWidgets('🚨with no semantics made is compared once', (tester) async {
      expect(await askedAsBuiltAnew(tester), [1, 2]);
    }, semanticsEnabled: false);

    testWidgets('🚨with them made, what it says is said anew', (tester) async {
      final asked = await askedAsBuiltAnew(tester);
      expect(asked, [1, 2, 1, 2], reason: 'asked for its paint, and for that');
      expect(find.semantics.byLabel('2.0'), findsOne);
      expect(find.semantics.byLabel('1.0'), findsNothing);
    });
  });

  group('RepaintOnProps', () {
    test('a changed field repaints', () {
      const old = _ValuePainter(color: Color(0xFF000000), width: 1);
      expect(
        const _ValuePainter(
          color: Color(0xFFFFFFFF),
          width: 1,
        ).shouldRepaint(old),
        isTrue,
      );
      expect(
        const _ValuePainter(
          color: Color(0xFF000000),
          width: 2,
        ).shouldRepaint(old),
        isTrue,
      );
    });

    test('an equal but distinct painter does not repaint', () {
      // Built from a runtime value, so the two are DISTINCT objects: a
      // const literal would be canonicalised into one and prove nothing.
      final width = 1 + DateTime.now().second * 0.0;
      final old = _ValuePainter(color: const Color(0xFF102030), width: width);
      final rebuilt = _ValuePainter(
        color: const Color(0xFF102030),
        width: width,
      );
      expect(identical(old, rebuilt), isFalse);
      expect(rebuilt.shouldRepaint(old), isFalse);
    });

    test('an identity-compared field repaints for an equal-by-value one', () {
      // THE LAW `ByIdentity` EXISTS FOR: these two lists are equal element
      // for element, and the painter still repaints, because the field was
      // declared to compare by identity (its `==` would cost more than the
      // repaint it saves).
      final first = <int>[1, 2, 3];
      final second = <int>[1, 2, 3];
      expect(
        _IdentityPainter(first).shouldRepaint(_IdentityPainter(first)),
        isFalse,
      );
      expect(
        _IdentityPainter(second).shouldRepaint(_IdentityPainter(first)),
        isTrue,
      );
    });

    test('a list-compared field ignores a rebuilt list with equal items', () {
      const a = Offset(1, 2);
      const b = Offset(3, 4);
      // Fresh lists each call — a const list would be the same object.
      List<Offset> corners() => <Offset>[a, b];
      expect(
        _ListPainter(corners()).shouldRepaint(_ListPainter(corners())),
        isFalse,
      );
      expect(
        _ListPainter(corners()..removeLast()).shouldRepaint(
          _ListPainter(corners()),
        ),
        isTrue,
      );
    });
  });

  group('ByList / ByMap', () {
    test('ByList compares element-wise and in order', () {
      expect(const ByList([1, 2, 3]), const ByList([1, 2, 3]));
      expect(
        const ByList([1, 2, 3]).hashCode,
        const ByList([1, 2, 3]).hashCode,
      );
      expect(const ByList([1, 2, 3]), isNot(const ByList([3, 2, 1])));
      expect(const ByList([1, 2]), isNot(const ByList([1, 2, 3])));
    });

    test('ByMap compares keys and values, not identity', () {
      expect(const ByMap({'a': 1, 'b': 2}), const ByMap({'b': 2, 'a': 1}));
      expect(
        const ByMap({'a': 1, 'b': 2}).hashCode,
        const ByMap({'b': 2, 'a': 1}).hashCode,
      );
      expect(const ByMap({'a': 1}), isNot(const ByMap({'a': 2})));
    });
  });
}
