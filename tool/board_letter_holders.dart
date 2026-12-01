// WHICH SESSION A 담당'S LETTERS GO TO — one, the one that registered the
// name last.
//
// 🚨card two-sessions-answer-to-one-owner-name (관제 2026-11-30, 메인PC 검증's
// report): a letter is marked read by the NAME that took it, and nothing
// said which session that was. 메인PC 검증 and 서피스11 검증 had both
// registered 「검증/서피스」, and the letters the brush left for the
// Surface were taken — and marked read — by the main PC's hook first: the
// Surface's session never saw them. A 담당 is one session (`board_me`:
// 「which 담당 a session answers to」); two answering to one name was a
// state nothing refused. Reading the marks by machine instead was weighed
// and refused (보드/인프라, that card, 12-01 07:50): one letter would then
// reach two sessions and move both, and a machine's new session would be
// handed every old letter of its name again.
//
// So the server keeps, beside the records, who holds each name: the
// session, its machine, and when it registered the name. A hook asks for a
// name's letters with those (session_letters.sh): a session that registered
// later than the holder takes the name over — a session that follows
// another under one 담당 does exactly that — and one that registered
// earlier is told, at the start of its turn, that the name is another
// session's now, and takes nothing. Two sessions that both say one name
// learn it at their next turn, not never.
//
// 🆕THE NAME'S LETTERS START WHEN THE NAME DOES (검증/메인PC, 12-01 07:55):
// registering a new name was handed every letter ever left for 「모두」 —
// twenty-one, from October — since none of them was marked read by a name
// that did not exist yet. A letter to everyone from before the name was
// first registered is not that name's. A letter left for the name itself
// is, whenever it was left: a request made before the names were split
// must not be lost to the split.
import 'dart:io';

/// What a hook knows of the session it asks for: its id, the machine it
/// runs on, and when it registered its 담당 (`board_me` writes the name
/// file — its time is the registration's).
typedef LetterAsker = ({
  String session,
  String machine,
  DateTime registered,
});

/// Who holds a 담당's name: the session that registered it last, its
/// machine, when — and [since], the first registration of the name by
/// anyone, from which the letters to everyone are the name's.
typedef NameHolder = ({
  String session,
  String machine,
  DateTime registered,
  DateTime since,
});

/// The asker a hook's request names (`session`, `machine`, and `registered`
/// in seconds since 1970, as `stat -c %Y` says a file's time), or null for
/// a request that does not say all three — a hook from before this asked.
LetterAsker? letterAskerOf(Map<String, String> asked) {
  final session = asked['session']?.trim() ?? '';
  final seconds = int.tryParse(asked['registered']?.trim() ?? '');
  if (session.isEmpty || seconds == null || seconds <= 0) return null;
  final machine = asked['machine']?.trim() ?? '';
  return (
    session: session,
    machine: machine.isEmpty ? '?' : machine,
    registered: DateTime.fromMillisecondsSinceEpoch(seconds * 1000),
  );
}

/// Where the holders are kept: beside the records, on the machine that
/// holds the board — written only by its server, the one hand that marks
/// letters read.
File letterHoldersFile(File records) =>
    File('${records.parent.path}/.letter-holders');

/// The holder of every name kept beside [records]. A line that does not
/// read as one is skipped: a name nobody holds is taken by the next asker.
Map<String, NameHolder> readLetterHolders(File records) {
  final file = letterHoldersFile(records);
  if (!file.existsSync()) return {};
  final holders = <String, NameHolder>{};
  for (final line in file.readAsLinesSync()) {
    final fields = line.split('\t');
    if (fields.length != 5) continue;
    final registered = DateTime.tryParse(fields[3]);
    final since = DateTime.tryParse(fields[4]);
    if (fields[0].isEmpty || registered == null || since == null) continue;
    holders[fields[0]] = (
      session: fields[1],
      machine: fields[2],
      registered: registered,
      since: since,
    );
  }
  return holders;
}

/// Keeps [holders] beside [records], one name a line.
void writeLetterHolders(File records, Map<String, NameHolder> holders) {
  final names = holders.keys.toList()..sort();
  letterHoldersFile(records).writeAsStringSync([
    for (final name in names)
      [
        name,
        holders[name]!.session,
        holders[name]!.machine,
        holders[name]!.registered.toIso8601String(),
        holders[name]!.since.toIso8601String(),
      ].join('\t'),
  ].map((line) => '$line\n').join());
}

/// What [asker] is to a name [held] as it is: its holder now — the same
/// one, or itself — or, when another session registered the name later,
/// null.
///
/// ⚠️An asker that registered at the very moment the holder did is not
/// later: the holder keeps the name rather than two sessions trading it
/// turn by turn.
NameHolder? holderFor(NameHolder? held, LetterAsker asker) {
  if (held == null) {
    return (
      session: asker.session,
      machine: asker.machine,
      registered: asker.registered,
      since: asker.registered,
    );
  }
  if (held.session != asker.session &&
      !asker.registered.isAfter(held.registered)) {
    return null;
  }
  return (
    session: asker.session,
    machine: asker.machine,
    registered: asker.registered,
    since: asker.registered.isBefore(held.since)
        ? asker.registered
        : held.since,
  );
}

/// What a session that asked for [name]'s letters is told when [holder]
/// holds it: it took none, and how to take the name if it is that 담당.
String heldByAnotherText(String name, NameHolder holder) {
  final at = holder.registered.toIso8601String();
  final when = at.length >= 16
      ? at.substring(5, 16).replaceFirst('T', ' ')
      : at;
  return '📨⚠️ 「$name」 앞 전달을 이 세션은 가져가지 않았습니다 — 그 이름은 '
      '$when 에 다른 세션(기계 ${holder.machine})이 등록해 지금 그쪽이 '
      '받습니다. 한 담당은 한 세션이 받습니다.\n'
      '이 세션이 그 담당이면 다시 등록하면 이쪽이 받습니다: '
      'bash tool/run.sh board_me $name — 아니면 이 세션의 담당 이름을 따로 '
      '등록하세요.';
}
