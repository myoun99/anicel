import 'package:anicel/src/services/command.dart';
import 'package:anicel/src/services/history_manager.dart';
import 'package:flutter_test/flutter_test.dart';

/// 「These writes are one step」 has ONE answer, [oneStepOf]: nothing when
/// there are none, the command itself when there is one, a composite when
/// there are several (one-step-of-many-commands, 2026-09-29 — sixteen sites
/// had written that fold out by hand, and a dozen more wrapped even a lone
/// write). The composite's constructor is private to that answer, so no
/// site can write a copy of it; these pin the answer itself.
class _Write implements Command {
  _Write(this.log, this.name);

  final List<String> log;
  final String name;

  @override
  String get description => name;

  @override
  void execute() => log.add('do $name');

  @override
  void undo() => log.add('undo $name');
}

/// One that throws where it is taken, or taken back.
class _Refuses extends _Write {
  _Refuses(super.log, super.name, {this.undone = false});

  final bool undone;

  @override
  void execute() => undone ? super.execute() : throw StateError(name);

  @override
  void undo() => undone ? throw StateError(name) : super.undo();
}

/// One that has put its before away till it is taken back.
class _Parked extends _Write implements ParkableCommand {
  _Parked(super.log, super.name);

  @override
  Future<bool> parkPayload() async => true;

  @override
  void dropPayload() => log.add('drop $name');
}

void main() {
  test('no writes are no step — nothing runs, nothing is filed, nobody '
      'is told', () {
    final history = HistoryManager();
    var heard = 0;
    history.addListener(() => heard += 1);

    history.executeAsOneStep('nothing', const []);
    history.runAsOneStep('nothing either', () {});

    expect(oneStepOf('nothing', const []), isNull);
    expect(history.undoCount, 0);
    expect(heard, 0);
  });

  test('one write is filed as itself, not wrapped', () {
    final log = <String>[];
    final only = _Write(log, 'a');

    expect(identical(oneStepOf('one', [only]), only), isTrue);

    final history = HistoryManager()..executeAsOneStep('one', [only]);
    expect(log, ['do a']);
    expect(history.undoCount, 1);
    history.undo();
    expect(log, ['do a', 'undo a']);
  });

  test('🚨a write that throws takes back the ones before it, last first, and '
      'nothing is filed', () {
    final log = <String>[];
    final history = HistoryManager();
    expect(
      () => history.executeAsOneStep('four', [
        _Write(log, 'a'),
        _Write(log, 'b'),
        _Refuses(log, 'c'),
        _Write(log, 'd'),
      ]),
      throwsStateError,
    );
    expect(log, ['do a', 'do b', 'undo b', 'undo a']);
    expect(history.undoCount, 0);
  });

  test('and an undo that throws has the step stand as it was', () {
    final log = <String>[];
    final step = oneStepOf('three', [
      _Write(log, 'a'),
      _Refuses(log, 'b', undone: true),
      _Write(log, 'c'),
    ])!..execute();
    log.clear();
    expect(step.undo, throwsStateError);
    expect(log, ['undo c', 'do c']);
  });

  test('several writes run in order and come back as ONE undo, in '
      'reverse', () {
    final log = <String>[];
    final history = HistoryManager()
      ..executeAsOneStep('two', [_Write(log, 'a'), _Write(log, 'b')]);

    expect(log, ['do a', 'do b']);
    expect(history.undoCount, 1);
    history.undo();
    expect(log, ['do a', 'do b', 'undo b', 'undo a']);
    expect(history.undoCount, 0);
  });

  // 🐛2026-12-22 (상담): a sheet that could not be laid had renamed its cut.
  test('🚨a body that throws did nothing: what it had done is undone in '
      'reverse, nothing is filed, and its caller is told what it threw', () {
    final log = <String>[];
    final history = HistoryManager()..execute(_Write(log, 'before'));
    log.clear();
    var heard = 0;
    history.addListener(() => heard += 1);
    final thrown = StateError('no room');

    expect(
      () => history.runAsOneStep('three', () {
        history
          ..execute(_Write(log, 'a'))
          ..runAsOneStep('one of them', () => history.execute(_Parked(log, 'b')));
        throw thrown;
      }),
      throwsA(same(thrown)),
    );
    expect(log, ['do a', 'do b', 'undo b', 'undo a', 'drop b']);
    expect((history.undoCount, history.canRedo, heard), (1, false, 0));

    expect(
      () => history.runAsOneStep('none', () => throw thrown),
      throwsA(same(thrown)),
    );
    // And the next is a step of its own.
    history.runAsOneStep('next', () => history.execute(_Write(log, 'c')));
    expect(history.undoCount, 2);
    history.undo();
    expect(log.last, 'undo c');
  });

  test('a grouped body is filed by the same answer', () {
    final log = <String>[];
    final history = HistoryManager();

    history.runAsOneStep('two', () {
      history
        ..execute(_Write(log, 'a'))
        ..execute(_Write(log, 'b'));
    });

    expect(history.undoCount, 1);
    history.undo();
    expect(log, ['do a', 'do b', 'undo b', 'undo a']);
  });
}
