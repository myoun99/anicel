/// Where a value stands in a JSON text: from its first character to the one
/// past its last.
typedef JsonSpan = ({int start, int end});

/// A JSON [text] read by its characters — for a file another program wrote
/// that is to be added to and otherwise left as it is, to the character:
/// decoded and encoded again, its spacing, its escapes and the spelling of
/// its numbers would be ours.
///
/// ⚠️[text] is JSON ([jsonDecode] took it): nothing here says otherwise of
/// one that is not.
final class JsonText {
  const JsonText(this.text);

  final String text;

  static const String _space = ' \t\r\n';

  /// The value that stands at or after [at].
  JsonSpan valueFrom(int at) {
    final start = _pastSpace(at);
    return (start: start, end: _endOf(start));
  }

  /// The members of the [object], by their keys.
  Map<String, JsonSpan> membersOf(
    JsonSpan object, {
    required String Function(String key) decode,
  }) {
    final members = <String, JsonSpan>{};
    var at = _pastSpace(object.start + 1);
    while (text[at] != '}') {
      final key = valueFrom(at);
      final value = valueFrom(_pastSpace(key.end) + 1);
      members[decode(text.substring(key.start, key.end))] = value;
      at = _pastComma(value.end);
    }
    return members;
  }

  /// The elements of the [list], in order.
  List<JsonSpan> elementsOf(JsonSpan list) {
    final elements = <JsonSpan>[];
    var at = _pastSpace(list.start + 1);
    while (text[at] != ']') {
      final element = valueFrom(at);
      elements.add(element);
      at = _pastComma(element.end);
    }
    return elements;
  }

  /// What put in at one place makes [more] the last elements of the [list]:
  /// each parted from the one before it as its last is from what stands
  /// before that.
  ({int at, String text}) lastIn(JsonSpan list, Iterable<String> more) {
    final elements = elementsOf(list);
    if (elements.isEmpty) {
      return (at: list.start + 1, text: more.join(','));
    }
    final last = elements.last;
    final before = elements.length < 2
        ? list.start + 1
        : _pastSpace(elements[elements.length - 2].end) + 1;
    final apart = ',${text.substring(before, last.start)}';
    return (
      at: last.end,
      text: [for (final element in more) '$apart$element'].join(),
    );
  }

  int _pastSpace(int at) {
    while (at < text.length && _space.contains(text[at])) {
      at += 1;
    }
    return at;
  }

  int _pastComma(int at) {
    final next = _pastSpace(at);
    return text[next] == ',' ? _pastSpace(next + 1) : next;
  }

  int _endOf(int start) => switch (text[start]) {
    '"' => _endOfString(start),
    '{' || '[' => _endOfNest(start),
    _ => _endOfWord(start),
  };

  int _endOfString(int start) {
    var at = start + 1;
    while (text[at] != '"') {
      at += text[at] == r'\' ? 2 : 1;
    }
    return at + 1;
  }

  int _endOfNest(int start) {
    var depth = 0;
    var at = start;
    do {
      final here = text[at];
      if (here == '"') {
        at = _endOfString(at);
        continue;
      }
      depth += switch (here) {
        '{' || '[' => 1,
        '}' || ']' => -1,
        _ => 0,
      };
      at += 1;
    } while (depth > 0);
    return at;
  }

  /// A number, or one of the words.
  int _endOfWord(int start) {
    var at = start;
    while (at < text.length &&
        !_space.contains(text[at]) &&
        !',]}'.contains(text[at])) {
      at += 1;
    }
    return at;
  }
}
