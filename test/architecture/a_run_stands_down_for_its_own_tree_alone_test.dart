import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 🚨A CI RUN STANDS DOWN ONLY FOR A RUN THAT TESTED ALL OF ITS OWN TREE.
///
/// ci.yml's scope sets `again` where the same tree has passed, and every
/// job that tests then stands down and the run ends green. A master push
/// takes a pull request's answer (2026-11-17); a pull request takes a
/// DISPATCHED run's and no other's (card a-new-test-meets-linux-first-in-
/// the-bundle-pr, 2026-12-27) — one pull request's run may have stood some
/// jobs down for what differed from its own base, and a dispatched run
/// reads no diff, so it ran them all. The second half of that is pinned
/// here too: gave the scope a dispatched run a base, its green would answer
/// for jobs it never ran.
void main() {
  final file = File('.github/workflows/ci.yml');
  final scope = _between(
    file.readAsStringSync().replaceAll('\r\n', '\n'),
    '\n  scope:\n',
    '\n      # ⏱️WHAT EACH TEST FILE TOOK LAST TIME',
  );
  final what = _between(scope, '\n      - id: what\n', '\n      - id: again\n');
  final again = _between(scope, '\n      - id: again\n', null);

  test('each asks one other event, of the same tree', () {
    expect(again, contains('push) by=pull_request ;;'));
    expect(again, contains('pull_request) by=workflow_dispatch ;;'));
    expect(again, contains('*) by= ;;'));
    expect(again, contains(r'&event=$by&status=success&'));
    expect(
      again,
      contains(r'--verify -q "$c^{tree}" || true)" = "$tree" ]'),
    );
  });

  test('a dispatched run is told no base, and so runs every job', () {
    expect(what, contains('app=true\n'));
    expect(what, contains('base=""\n'));
    expect(
      RegExp(r'^ +base="\$\{\{ (.+) \}\}"$', multiLine: true)
          .allMatches(what)
          .map((m) => m[1]),
      ['github.event.pull_request.base.sha', 'github.event.before'],
    );
    expect(
      RegExp(r'github\.event_name \}\}" = "(\w+)"')
          .allMatches(what)
          .map((m) => m[1]),
      ['pull_request', 'push'],
    );
  });
}

String _between(String text, String from, String? to) {
  final start = text.indexOf(from);
  if (start < 0) throw StateError('not in ci.yml: $from');
  if (to == null) return text.substring(start);
  final end = text.indexOf(to, start);
  if (end < 0) throw StateError('not in ci.yml: $to');
  return text.substring(start, end);
}
