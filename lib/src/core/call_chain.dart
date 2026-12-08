/// The calls [trace] came down, nearest first, by their members' names —
/// what the debug window names a caller by, a profile build's too — the
/// ones of a library under [within] alone, where it is given.
List<String> callChainOf(StackTrace trace, {String? within}) => [
  for (final frame in trace.toString().split('\n'))
    if (within == null || frame.contains(within))
      if (RegExp(r'^#\d+\s+(.+?) \(').firstMatch(frame) case final named?)
        named.group(1)!.split('.').last,
];

/// [head], then [names] — each whole, one at least a row — in as many of
/// [rows] rows as they take, none wider than [width] but for a name that
/// is, each after the first begun [_goesOn]: a chain of calls as the debug
/// window writes it.
List<String> callChainRows(
  String head,
  Iterable<String> names, {
  required int width,
  required int rows,
}) {
  final written = <String>[];
  var row = head;
  var named = false;
  for (final name in names) {
    final more = named ? '$row < $name' : '$row$name';
    if (!named || more.length <= width) {
      row = more;
      named = true;
      continue;
    }
    written.add(row);
    if (written.length == rows) {
      return written;
    }
    row = '$_goesOn$name';
  }
  return [...written, row];
}

/// What a row of a chain after its first begins with ([callChainRows]).
const String _goesOn = '   < ';
