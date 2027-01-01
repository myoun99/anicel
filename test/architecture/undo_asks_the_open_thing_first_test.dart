import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../helpers/dart_sources.dart';
import '../helpers/source_body.dart';

/// 🚨★★★**UNDO ASKS WHAT IS OPEN BEFORE IT ASKS THE DOCUMENT.**
///
/// 🗣️유저 2026-09-20: 「**변형도구 사용시 변형에 대한 조작마다 언두로 기록**
/// 된단거야 … **확정하면 변형 하나로서의 언두만 작동**」. The polygon trace
/// had the same law first (유저 확정, 2026-08), and F-377 (유저 2026-10-17:
/// 「변형 상태는 모두 기본적으로 그걸 따르도록. 텍스트 변형이든 뭐든」) gave it
/// to an adjust on the canvas, a photo held on a sheet and a text held by
/// its box.
///
/// ⛔**THE BEHAVIOUR IS PINNED ELSEWHERE** — `test/ui/canvas/
/// ctrl_z_steps_inside_the_open_box_test.dart` presses the real key and the
/// real rail button on a real box. ⚠️This file is not that pin's
/// understudy: what it holds is the SHAPE, which is a rule about the NEXT
/// channel — and the next DOOR — to be added. The document undo is the
/// fallback, so it has to stay last and each open thing has to decide on its
/// own answer; and every door has to open [HistoryVerbs], or it skips all of
/// that (H42, 2026-09-24: the rail's ↶ ↷ did).
///
/// 🧪Both halves were measured: a mutation that wrote `if (false && …)` into
/// the undo survived the whole suite on 2026-09-22, and the first version
/// of THIS file — which read only the calls' positions — survived it too,
/// because a `false &&` leaves every position where it was.
void main() {
  const verbs = 'lib/src/ui/brush/history_verbs.dart';

  test('undo asks the adjust, the polygon, the box, the photo held and the '
      'text held, then the document', () {
    final source = File(verbs).readAsStringSync();
    final undo = sourceBodyOf(source, 'VoidCallback? _undoOfWhatIsOpen()');
    const adjust = 'session.canvasAdjust.canStepBack';
    // ↩️F-380: the trace is asked of every canvas's (`CanvasTraces`) — a
    // viewer keeps one of its own — where it was the window's channel's.
    const polygon = 'traces.open case final trace?';
    // The canvas's selection or a sheet's, whichever is in hand.
    const transform = 'hand.canUndoTransformStep';
    const photo = 'session.sheetPhotoHold.canStepBack';
    const text = 'text.canStepBack';
    _documentComesLast(source, 'undo');

    // ⚠️THE QUESTION IS THE WHOLE CONDITION, not a term inside one. ↩️This
    // pin read positions alone and a mutant that wrote `if (false && …)`
    // kept every position it was reading — it survived (2026-09-22).
    for (final question in const [adjust, polygon, transform, photo, text]) {
      expect(
        undo,
        matches(RegExp('if \\(${RegExp.escape(question)}\\) \\{')),
        reason: '$question decides on its own answer, ungated',
      );
    }
    expect(
      undo.indexOf(polygon),
      greaterThan(undo.indexOf(adjust)),
      reason:
          'an adjust (F-377) is a mode stepped into over whatever was open, '
          'asked first as 확정 asks it first',
    );
    expect(
      undo.indexOf(transform),
      greaterThan(undo.indexOf(polygon)),
      reason: 'the polygon is the newer thing on screen and keeps its place',
    );
  });

  test('redo is the same shape, and says so by asking the trace first', () {
    final source = File(verbs).readAsStringSync();
    final redo = sourceBodyOf(source, 'VoidCallback? _redoOfWhatIsOpen()');
    expect(
      redo,
      matches(RegExp(r'if \(traces\.toRedo case final trace\?\) \{')),
    );
    _documentComesLast(source, 'redo');
  });

  test('🚨every door opens the verb — nothing else undoes the document', () {
    // H42 (유저 2026-09-24): the rail's ↶ ↷ called the session's undo and
    // redo themselves, and skipped the polygon, the box and F-173 with it.
    final doors = {
      for (final file in dartFilesUnder('lib'))
        if (libPath(file) != verbs &&
            _documentHistory.hasMatch(file.readAsStringSync()))
          libPath(file),
    };
    expect(
      doors,
      isEmpty,
      reason: 'a door that reaches the session\'s undo or redo itself skips '
          'what HistoryVerbs asks first — open that verb instead',
    );
  });

  test('the scan sees a planted door, and not the verb\'s own names', () {
    // ⛔A WALL THAT FINDS NOTHING PROVES NOTHING until it has found
    // something.
    expect(_documentHistory.hasMatch('onPressed: session.undo,'), isTrue);
    expect(_documentHistory.hasMatch('_session.redo();'), isTrue);
    expect(_documentHistory.hasMatch('widget.session.undo()'), isTrue);
    expect(_documentHistory.hasMatch('_history.undo();'), isFalse);
    expect(_documentHistory.hasMatch('history.canUndo'), isFalse);
    expect(_documentHistory.hasMatch('session.canUndo'), isFalse);
  });
}

/// ⛔The document is LAST. Asked first it would land the session and undo
/// somebody else's edit while the user was still transforming — so [verb] is
/// what is open, and the document only where nothing is. ↩️One body asked all
/// of them, and this read where in it each stood.
void _documentComesLast(String source, String verb) {
  final can = 'can${verb[0].toUpperCase()}${verb.substring(1)}';
  expect(
    source.replaceAll(RegExp(r'\s+'), ' '),
    contains(
      'VoidCallback? _$verb() => _${verb}OfWhatIsOpen() ?? (session.$can ? ',
    ),
  );
  expect(
    sourceBodyOf(source, 'VoidCallback? _${verb}OfWhatIsOpen()'),
    isNot(contains('session.$can')),
  );
}

/// A reach for the session's own undo or redo.
final _documentHistory = RegExp(r'\b_?session\.(undo|redo)\b');
