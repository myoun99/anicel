// How a ratchet of test/architecture says that what it counts got better —
// its ceiling is above the count, a line of its ledger has nothing under it
// — in a line the landing's gate reads, and lowers the one or takes out the
// other by itself (tool/mend_ratchets.dart).
//
// 관제 2027-01-02: two gates of that day, twenty minutes each, were thrown
// away for 「164 → 163, lower the ceiling」 and 「take it off the ledger」.
import 'dart:convert';

const _mark = '🔻better ';

/// A count of [file] that went from [from] to [to]: the ledger's for [item],
/// or the file's one ceiling where [item] is null. 0 is no line any more.
typedef Better = ({String file, String? item, int from, int to});

String betterLine(Better better) =>
    '$_mark${jsonEncode([better.file, better.item, better.from, better.to])}';

/// What [log] says got better, each once.
Set<Better> betterIn(String log) => {
  for (final line in const LineSplitter().convert(log))
    if (line.indexOf(_mark) case final at when at >= 0)
      if (jsonDecode(line.substring(at + _mark.length)) case [
        final String file,
        final String? item,
        final int from,
        final int to,
      ])
        (file: file, item: item, from: from, to: to),
};

/// The test of test/architecture that [trace] passes through, as its path in
/// the repository — null for one from anywhere else.
String? ratchetIn(StackTrace trace) =>
    _ratchet.firstMatch('$trace'.replaceAll(r'\', '/'))?[0];

final _ratchet = RegExp(r'test/architecture/[\w/]+_test\.dart');
