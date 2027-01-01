// Append records to the board, stamped by the clock.
//
// 🚨★★★I DO NOT GET TO TYPE `ts`. That is the whole tool.
//
// ⛔A stamp I write by hand is a value I have to compute correctly every
// time, and the record of me doing it is: 39 invented stamps on 2026-08-31
// (02·03·04·06·09·11·12·14시 while the clock read 01:36), and twice more the
// same day AFTER the gate existed to catch it — I read the clock in one
// command and wrote a later time in the next. The gate caught both. A rule
// that has to be obeyed 41 times is not a rule, it is a missing mechanism.
//
// ⚠️`ts` is the STORY'S ORDER now, not a date on a panel. A stamp in the
// future reorders somebody else's work around a time that never was: 유저
// ticked `C-t11` at 01:34 and the card did not leave, because a 실기 확인 I
// stamped 14:10 sorted after their tick and stayed the last 대분류.
//
// Usage:
//   bash tool/run.sh board_say <board.jsonl> <lines.jsonl>
//   bash tool/run.sh board_say <http://host:4321> <lines.jsonl>
//
// 🆕The second form (유저 2026-10-07, card
// the-board-is-one-server-for-both-machines) is for a machine that holds no
// records file: the lines go to the server of the one that does, which runs
// [sayToRecords] on them — the same refusals, the same clock, the same file.
//
// Each line of <lines.jsonl> is one record WITHOUT `ts`. They are appended in
// order, each a millisecond after the last, so the story keeps the order they
// were written in.
//
// 🆕A LINE LEFT FOR ANOTHER SESSION names that session's 담당 in `to`
// (「모두」 for every one): `{"id":"<card>","to":"타임라인/콘티","note":…}`.
// It is an ordinary line of that card, shown to the session it names at the
// start and the end of its turn, and signed here with the 담당 THIS session
// registered (`bash tool/run.sh board_me <담당>`). See [BoardLog.to].
//
// 🆕A LINE THAT ENDS A CARD says what became of each answer the user gave its
// questions, in `built` ([builtRefusal]):
//   {"id":"<card>","at":"완료","note":…,"built":{"Q1":"b6cf1ed83d",
//    "Q2":"[[the-card-that-took-it-over]]","Q3":"그대로","Q4":"밖: 사이트"}}
// It may be said on any earlier line of the card.
//
// ⛔It refuses rather than writes: an unknown field, an unknown `kind`, a
// missing `id`, or a `ts` of your own. Refusing costs one message; a bad line
// in an append-only file cannot be taken back.
import 'dart:convert';
import 'dart:io';

import 'board_door.dart';
import 'board_letter_holders.dart';
import 'board_model.dart';

/// Why this run cannot happen, or null if it can.
///
/// ⚠️SEPARATE FROM [main] so a test can see it — the same reason
/// `boardCheckRefusal` is a function. A refusal that only exists as an early
/// `return` is a refusal no test can assert on.
String? boardSayRefusal(List<String> args, {bool Function(String)? exists}) {
  final there = exists ?? (p) => File(p).existsSync();
  if (args.length != 2) {
    return 'board_say: 인자는 두 개입니다 — <board.jsonl> <lines.jsonl> '
        '(${args.length}개 받음: ${args.join(' ')})';
  }
  if (args.first.trim().isEmpty) {
    return 'board_say: 보드 자리가 비었습니다 — 첫 인자는 board.jsonl 의 '
        '경로이거나 보드 서버의 주소(http://…)입니다.';
  }
  // A server is asked, not looked for on this disk.
  final files = boardPlaceOf(args.first, environment: const {}) is BoardServer
      ? args.skip(1)
      : args;
  for (final p in files) {
    if (!there(p)) return 'board_say: 파일이 없습니다 — $p';
  }
  return null;
}

/// What is wrong with one record, or null if it can be appended.
///
/// ⚠️Reads [kReadFields] and [kKinds] — the same sets the board itself reads
/// by, so this cannot drift into accepting something the board would drop.
String? recordRefusal(Map<String, dynamic> json, int lineNo) {
  final kind = '${json['kind'] ?? ''}';
  if (json.containsKey('ts')) {
    return '$lineNo번째 줄: `ts` 를 직접 쓰지 마세요 — 이 도구가 시계를 '
        '읽어서 찍습니다. 지어낸 시각이 이야기의 순서를 망가뜨립니다.';
  }
  final state = '${json['state'] ?? ''}';
  if (state.isNotEmpty && !kWrittenStates.contains(state)) {
    return '$lineNo번째 줄: `state` 「$state」 를 손으로 쓰지 마세요 — 칸은 '
        '이야기에서 계산됩니다. 카드를 옮기려면 `at` 에 대분류를 적으세요'
        '(손으로 쓰는 state 는 끝을 뜻하는 ${kWrittenStates.join(' · ')} 뿐).';
  }
  if (kind != 'meta' && '${json['id'] ?? ''}'.trim().isEmpty) {
    return '$lineNo번째 줄: `id` 가 없습니다 — 보드는 id 없는 줄을 '
        '건너뜁니다(meta 는 예외).';
  }
  if (kind.isNotEmpty && !kKinds.contains(kind)) {
    return '$lineNo번째 줄: 모르는 kind 「$kind」 — 아는 것: '
        '${kKinds.join(' · ')}';
  }
  // ⛔meta carries whatever its note needs and is not read by this file
  // alone — `board_gate.sh` greps `landedSince` straight out of it.
  if (kind == 'meta') return null;
  // 🚨A LAW IS ITS `care` AND NOTHING ELSE (law-notes-are-invisible, 실측
  // 2026-09-17). 「작업전 확인」 draws a law card's LAST `care` line and no
  // other field, so a law written as a `note` reached no screen at all —
  // timeline 8 lines, panel 7, structure 5, media 3 and rendering 1 were
  // found buried that way.
  if (kind == 'law' && json.containsKey('note')) {
    return '$lineNo번째 줄: 법 카드의 `note` 는 어디에도 안 나옵니다 — '
        '「작업전 확인」은 그 법 카드의 마지막 `care` 한 줄만 그립니다. 법은 '
        '`care` 에, 직전 `care` 전문에 덧붙인 누적본으로 쓰세요.';
  }
  for (final k in json.keys) {
    if (kReadFields.contains(k)) continue;
    return '$lineNo번째 줄: 「$k」 는 아무도 안 읽습니다 — 읽는 키: '
        '${kReadFields.join(' · ')}';
  }
  for (final MapEntry(key: field, :value) in json.entries) {
    if (shapeWanted(field, value) case final wanted?) {
      return '$lineNo번째 줄: `$field` 에는 $wanted 만 적습니다 — '
          '${jsonEncode(value)} 은 보드가 못 읽습니다.';
    }
  }
  return letterRefusal(json, lineNo);
}

/// What is wrong with the SHAPE of a letter's line or of a reader's mark, or
/// null — for a line that is neither, null unless it borrows their words.
///
/// 유저 2026-10-07 (the-board-is-one-server-for-both-machines-Q2): one
/// session's word to another is a line of a card that names a 담당 in `to`
/// ([BoardLog.to]). ⚠️Everything a reader will need is asked for HERE, when
/// the line is written: a letter with no writer cannot be told from its
/// reader's own notes, one with no words reaches a session as an empty
/// notice, and a line that is half a letter is delivered to nobody while
/// looking sent.
String? letterRefusal(Map<String, dynamic> json, int lineNo) {
  String said(String key) => '${json[key] ?? ''}'.trim();
  if (said('at') == kReadMark) {
    if (said('ref').isEmpty || said('from').isEmpty) {
      return '$lineNo번째 줄: 「$kReadMark」 은 어느 전달을(`ref` = 그 '
          '전달의 ts) 누가(`from` = 읽은 담당) 읽었는지입니다 — 둘 다 '
          '있어야 합니다.';
    }
    const ofAMark = {'kind', 'id', 'at', 'ref', 'from'};
    for (final key in json.keys) {
      if (ofAMark.contains(key)) continue;
      return '$lineNo번째 줄: 「$kReadMark」 줄은 표식입니다 — 「$key」 는 '
          '실을 수 없습니다. 읽고 나서 할 말은 따로 한 줄로 적으세요.';
    }
    return null;
  }
  final to = said('to');
  if (to.isEmpty) {
    if (json.containsKey('to')) {
      return '$lineNo번째 줄: `to` 가 비었습니다 — 받는 담당의 이름이나 '
          '「$kEveryone」 를 적으세요.';
    }
    if (json.containsKey('from')) {
      return '$lineNo번째 줄: `from` 은 전달(`to`)과 「$kReadMark」 에만 '
          '씁니다 — 혼자서는 아무도 안 읽습니다.';
    }
    return null;
  }
  // A question is folded into the card that asked it, and what is written
  // on the question's own id is drawn nowhere in that card's story.
  final asked = kQName.firstMatch(said('id'));
  if (asked != null) {
    return '$lineNo번째 줄: 전달은 질문(「${said('id')}」)이 아니라 그 질문을 '
        '낸 카드(「${asked.group(1)}」)에 적습니다 — 질문에 적은 줄은 카드를 '
        '펼쳐도 보이지 않습니다.';
  }
  final from = said('from');
  if (from.isEmpty) {
    return '$lineNo번째 줄: 전달에 보낸 담당(`from`)이 없습니다 — 세션이 '
        '담당 이름을 등록해 두면 이 도구가 채웁니다: '
        'bash tool/run.sh board_me <담당>';
  }
  if (from == to) {
    return '$lineNo번째 줄: 「$to」 가 자기 앞으로 보내는 전달입니다 — 자기 '
        '카드에는 `to` 없이 그냥 적으면 됩니다.';
  }
  if (said('note').isEmpty) {
    return '$lineNo번째 줄: 전달에는 글(`note`)이 있어야 합니다 — 빈 '
        '전달은 받는 세션에 빈 알림으로 뜹니다.';
  }
  return null;
}

/// What is wrong with a reader's mark AGAINST THE BOARD it would go onto, or
/// null. [letters] is every letter there is: card id → the letter's stamp →
/// the letter.
///
/// ⚠️A mark that names nothing would be accepted by the fold in silence —
/// it marks nothing — and the session that wrote it would believe the letter
/// answered. So the three ways a mark can miss are said when it is written.
String? readMarkRefusal(
  Map<String, dynamic> json,
  int lineNo,
  Map<String, Map<String, BoardLog>> letters,
) {
  if ('${json['at'] ?? ''}'.trim() != kReadMark) return null;
  final id = '${json['id'] ?? ''}';
  final ref = '${json['ref'] ?? ''}';
  final reader = '${json['from'] ?? ''}'.trim();
  final letter = letters[id]?[ref];
  if (letter == null) {
    return '$lineNo번째 줄: 「$id」 에 ts 가 $ref 인 전달이 없습니다.';
  }
  final readAt = letter.readBy[reader];
  if (readAt != null) {
    return '$lineNo번째 줄: 「$reader」 는 이 전달을 이미 읽었습니다($readAt).';
  }
  if (!letterWaitsFor(letter, reader)) {
    return '$lineNo번째 줄: 이 전달은 「${letter.from}」 이 「${letter.to}」 '
        '앞으로 남긴 것입니다 — 「$reader」 가 읽음으로 표시할 수 없습니다.';
  }
  return null;
}

/// What is wrong with a `ref` that names no entry of its card, or null.
/// [cards] is the board the line would go onto, by id.
///
/// 🚨THE GATE SAYS THIS TOO LATE (관제 2026-12-20). On 12-19 one line
/// carried a card's name in `ref` and another a lane's; both were written,
/// and `board_check` named them at the end of every session's turn — where
/// no new line can take them back.
String? refToNothingRefusal(
  Map<String, dynamic> json,
  int lineNo,
  Map<String, BoardCard> cards,
) {
  final ref = '${json['ref'] ?? ''}';
  if (ref.isEmpty || json['kind'] == 'meta') return null;
  final id = '${json['id'] ?? ''}';
  final card = cards[id];
  final stamps = card == null ? const <String>[] : stampsOf(card).toList();
  if (stamps.contains(ref)) return null;
  final last = stamps.skip(stamps.length > 3 ? stamps.length - 3 : 0);
  final there = last.isEmpty
      ? '이 카드에는 아직 줄이 없습니다'
      : '이 카드의 마지막 줄들: ${last.join(' · ')}';
  return '$lineNo번째 줄: `ref` 「$ref」 가 가리키는 줄이 「$id」 에 '
      '없습니다.\n'
      '  `ref` 는 같은 카드에 이미 있는 줄 하나의 `ts` 입니다 — $there.\n'
      '  ⇒ 다른 카드 · 레인 · 커밋을 가리키는 말이면 `ref` 없이 `note` 에 '
      '적으세요. 한 번 적힌 줄은 덧붙여서 못 지웁니다.';
}

/// What is wrong with the column this line names, or null: an `at` that
/// stands a card nowhere, or a new card that names none — [placed] are the
/// cards another line of the batch names one for.
///
/// 🚨THE GATE SAYS THIS TOO LATE, as of `ref` above: an `at` the board does
/// not know moves nothing, in silence, and `board_check` tells every session
/// of it at the end of its turn, where the line cannot be taken back
/// (2026-12-21 「진행」 for 「진행 중」; 01-01 「다음」 and 「대기」).
String? columnRefusal(
  Map<String, dynamic> json,
  int lineNo,
  Map<String, BoardCard> cards, {
  Set<String> placed = const {},
}) {
  final kind = '${json['kind'] ?? ''}';
  if (kind == 'meta' || kind == 'law') return null;
  final at = '${json['at'] ?? ''}'.trim();
  final columns = {
    for (final word in kStatusWord.values) word,
    '순서 대기', '나중에', '질문',
  }.join(' · ');
  if (at.isEmpty) {
    final id = '${json['id']}';
    if (kind != 'item' || cards.containsKey(id) || placed.contains(id)) {
      return null;
    }
    return '$lineNo번째 줄: 새 카드 「$id」 에 칸(`at`)이 없습니다 — '
        '안 적으면 착수할 일인 척 앉습니다. 칸: $columns';
  }
  if (kSection.containsKey(at) || kSubStage.contains(at) || at == kReadMark) {
    return null;
  }
  return '$lineNo번째 줄: 「$at」 라는 칸은 없습니다 — 카드가 아무 데로도 안 '
      '갑니다. 칸: $columns';
}

/// A clock time with its minutes left out (「13:1x」) — as a warning, or
/// null: it is a time nobody read, and the line gets the real one anyway.
String? guessedTimeWarning(Map<String, dynamic> json) {
  final guessed = RegExp(
    r'\b\d{1,2}:\d?[xX]\b',
  ).firstMatch('${json['note'] ?? ''}');
  if (guessed == null) return null;
  return '⚠️「${guessed[0]}」 는 어림한 시각입니다 — 줄에는 도구가 시각을 '
      '찍습니다. 시각이 뜻이 있으면 `date` 로 읽은 것을 적으세요.';
}

/// Every letter of [cards], by the card and the stamp a mark names it with.
Map<String, Map<String, BoardLog>> lettersByStamp(List<BoardCard> cards) {
  final found = <String, Map<String, BoardLog>>{};
  for (final letter in lettersOf(cards)) {
    (found[letter.card.id] ??= {})[letter.entry.ts] = letter.entry;
  }
  return found;
}

/// A letter left for a name no card on the board is held by — as a warning,
/// or null. ⚠️A warning and not a refusal: a session on a machine that has
/// just joined answers to a 담당 before any card names it, and its first
/// letter has to get through. What it catches is the spelling: a letter to
/// 「타임라인」 waits for a session that calls itself 「타임라인/콘티」 for
/// ever.
String? unknownReaderWarning(Map<String, dynamic> json, Set<String> holders) {
  final to = '${json['to'] ?? ''}'.trim();
  if (to.isEmpty || to == kEveryone || holders.contains(to)) return null;
  if (holders.isEmpty) return null;
  final known = holders.toList()..sort();
  return '⚠️「$to」 는 지금 보드의 어느 카드도 맡고 있지 않은 이름입니다 — '
      '받는 담당의 이름이 맞는지 보세요(카드를 맡은 담당: '
      '${known.join(' · ')}).';
}

/// The 담당 that hold a card still open — the names a letter is usually for.
Set<String> cardHolders(List<BoardCard> cards) {
  final ended = endedCards(cards);
  return {
    for (final card in cards)
      if (card.owner.isNotEmpty && !ended.containsKey(card.id)) card.owner,
  };
}

/// [lines] with [sender] written into every letter and every reader's mark
/// that names no writer — the tool signs for the session, so a letter cannot
/// be sent unsigned by forgetting a field.
///
/// ⚠️A line that already says who wrote it is left as it is, and so is a
/// line that is not JSON: the append refuses that one by its number, and a
/// signer that swallowed it would hide which line it was.
List<String> signedBy(String? sender, List<String> lines) {
  if (sender == null) return lines;
  return [
    for (final raw in lines) _signed(raw, sender),
  ];
}

String _signed(String raw, String sender) {
  Map<String, dynamic> json;
  try {
    json = jsonDecode(raw.trim()) as Map<String, dynamic>;
  } on Object catch (_) {
    return raw;
  }
  String said(String key) => '${json[key] ?? ''}'.trim();
  final needsAWriter = said('to').isNotEmpty || said('at') == kReadMark;
  if (!needsAWriter || said('from').isNotEmpty) return raw;
  return jsonEncode({...json, 'from': sender});
}

/// What is wrong with writing this record onto a card that ALREADY EXISTS,
/// or null if there is nothing wrong.
///
/// 🚨★★★A CARD THAT HAS ENDED DOES NOT TAKE A NEW SUBJECT.
///
/// ⛔I did this twice in one hour on 2026-09-01, and both times the words
/// landed somewhere nobody could see:
/// · `board-exe-goes-stale` had finished at 03:20 and carried an explicit
///   `state:"archived"`, which the story cannot overturn. Three lines about
///   #1434 went onto an invisible card.
/// · `memory-usage-panel-Q1` was a question from 08-28 that 유저 HAD ALREADY
///   ANSWERED. My new question merged onto an answered card, so it never
///   reached 답할 것 — 유저 found it: 「메모리는 질문으로 안올라와있어」.
///   ⚠️And the answer had been there all along, so the question was never
///   needed.
///
/// ⚠️AMENDING an ended card is legitimate — a correction, a pointer to where
/// the subject moved. That is what `정정` is for, and saying it is the whole
/// difference between 「I know this card is finished」 and 「I did not look」.
/// ⛔So this is not an escape hatch bolted on: it is the one word that makes
/// the intent explicit, and the refusal names it.
String? endedCardRefusal(
  Map<String, dynamic> json,
  int lineNo,
  Map<String, String> endedWhy,
) {
  final id = '${json['id'] ?? ''}';
  final why = endedWhy[id];
  if (why == null) return null;
  final at = '${json['at'] ?? ''}'.trim();
  if (at == '정정') return null;
  // ⛔A READER'S MARK IS NOT A WORD ON THE CARD. It brings no subject and
  // draws nothing: it says that a letter which is already there was read —
  // and a letter outlives its card's work. 2026-10-08, the 캔버스 베이스 패널
  // session on the second machine: the control session's landing letter on
  // F-272 was still unread when the card went to 완료; the mark for it was
  // refused HERE, and since a refusal writes nothing at all, the eleven
  // marks beside it in the hook's batch were not written either — the same
  // twelve letters came back at every turn. (Whether the mark names a real
  // letter, left for this reader, is [readMarkRefusal]'s to say.)
  if (at == kReadMark) return null;
  return '$lineNo번째 줄: 「$id」 는 이미 끝난 카드입니다 ($why).\n'
      '  거기 적은 말은 화면에 안 뜹니다 — 끝난 카드는 보드가 안 그립니다.\n'
      '  ⇒ 새 주제면 **새 id** 를 쓰세요. 정말 이 카드를 고치는 것이면 '
      '`"at":"정정"` 을 붙이세요.';
}

/// The questions waiting on an answer, by id → title: a card that asks
/// ([cardAsks]), already carries its options, and has not ended
/// ([endedCards] — an answered question has).
Map<String, String> standingQuestions(
  List<BoardCard> cards,
  Map<String, String> ended,
) =>
    {
      for (final c in cards)
        if (cardAsks(c) && c.options.isNotEmpty && !ended.containsKey(c.id))
          c.id: c.title,
    };

/// The next question number free beside [id]: `X-Q3` → `X-Q<highest + 1>`
/// among [ids], every `X-Q<n>` counted.
String nextQuestionId(String id, Iterable<String> ids) {
  final base = id.replaceFirst(RegExp(r'-Q\d+$'), '');
  final numbered = RegExp('^${RegExp.escape(base)}-Q(\\d+)\$');
  var top = 0;
  for (final other in ids) {
    final n = int.parse(numbered.firstMatch(other)?.group(1) ?? '0');
    if (n > top) top = n;
  }
  return '$base-Q${top + 1}';
}

/// What is wrong with raising a question where one already waits, or null.
///
/// 🚨A QUESTION WAITING ON THE USER IS NOT WRITTEN OVER (2026-12-14). Two
/// sessions numbered a question on release-train-after-launch the same:
/// mine (-Q5, 00:54, how to check the Linux build) and 관제's an hour later
/// (-Q5, 01:06, whether to hold build 1110). The second line merged onto
/// the first — one card, the later title and options — so the user saw
/// one question and answered it, and the other was gone without a word.
/// 관제 found it and raised it again as -Q6.
/// ⚠️What counts is a line that brings OPTIONS: that is what raises a
/// question. A line that only adds a field, or fills in a question
/// written before its options, raises nothing. ⚠️Changing the question on
/// purpose is legitimate — `정정` says so, as on an ended card.
String? standingQuestionRefusal(
  Map<String, dynamic> json,
  int lineNo,
  Map<String, String> standing,
  Iterable<String> ids,
) {
  final options = json['options'];
  if (options is! List || options.isEmpty) return null;
  final id = '${json['id'] ?? ''}';
  final title = standing[id];
  if (title == null) return null;
  if ('${json['at'] ?? ''}'.trim() == '정정') return null;
  return '$lineNo번째 줄: 「$id」 에는 답을 기다리는 질문이 이미 서 있습니다'
      '(「$title」).\n'
      '  그 위에 선택지를 쓰면 앞 질문이 사라집니다 — 유저 화면엔 뒤 질문 하나만 '
      '남습니다.\n'
      '  ⇒ 새 질문이면 **${nextQuestionId(id, ids)}** 를 쓰세요. 이 질문을 '
      '고치는 것이면 `"at":"정정"` 을 붙이세요.';
}

/// The cards that claim a PR — [prsQuotedInProse] asks nothing of those.
Set<String> claimingCards(List<BoardCard> cards) => {
      for (final c in cards)
        if (c.prs.isNotEmpty) c.id,
    };

/// The card a raw line claims a PR for, or null.
String? _claimedBy(String raw) {
  try {
    final json = jsonDecode(raw.trim());
    return json is Map && json['pr'] != null ? '${json['id']}' : null;
  } on Object {
    return null;
  }
}

/// The card a raw line names a column for, or null.
String? _placedBy(String raw) {
  try {
    final json = jsonDecode(raw.trim());
    return json is Map && json['at'] != null ? '${json['id']}' : null;
  } on Object {
    return null;
  }
}

/// The card a raw line is of, or null.
String? _idOf(String raw) {
  try {
    final json = jsonDecode(raw.trim());
    return json is Map && json['id'] is String ? json['id'] as String : null;
  } on Object {
    return null;
  }
}

/// Why this line may not name a PR in prose, or null if it may — the
/// gate's 「PR을 본문에만 적은 카드」 asked before the line exists, of the card
/// the line would make, by the same [prsQuotedInProse]. [claimed] are the
/// cards that claim a PR already ([claimingCards]).
String? quotedPrRefusal(
  Map<String, dynamic> json,
  int lineNo,
  Set<String> claimed,
) {
  if (json['kind'] == 'meta' || claimed.contains('${json['id']}')) {
    return null;
  }
  for (final card in cardsOfALine(json)) {
    for (final entry in prsQuotedInProse(card)) {
      final quoted = kPrInProse.firstMatch(entry.text)![0];
      return '$lineNo번째 줄: 본문에 PR 을 번호(「$quoted」)로 적었습니다 — '
          '`pr` 필드 없이 적힌 PR 번호는 게이트가 「PR을 본문에만 적은 '
          '카드」로 모든 세션의 Stop 을 막고, 줄은 덧붙여서 고칠 수 없습니다. '
          '이 카드가 낸 PR 이면 `pr` 필드에, 옛 PR 의 인용이면 머지 sha 로, '
          'PR 이 아닌 번호면 `#` 없이 적으세요.';
    }
  }
  return null;
}

/// The one word of `built` for an answer that leaves nothing to build: 「as
/// it is」, a permission, a measurement that was taken.
const kNothingToBuild = '그대로';

/// How a `built` names what was done outside this repository.
const kBuiltElsewhere = '밖:';

/// What is wrong with [word], said of what became of an answer, or null: a
/// commit, a card that took it over (`[[id]]`, one of [ids]), both — a part
/// built and the rest handed on —, [kNothingToBuild], or `밖: …`.
///
/// ⚠️That the commit is on master is not asked: the board's server runs this
/// for the other machine, and no `git` runs inside a request there
/// (board_server's `_git`).
String? _builtWordWrong(String word, Set<String> ids) {
  final said = word.trim();
  if (said == kNothingToBuild) return null;
  if (said.startsWith(kBuiltElsewhere)) {
    return said.length > kBuiltElsewhere.length ? null : '무엇인지가 없습니다';
  }
  if (said.isEmpty) return '비어 있습니다';
  for (final part in said.split(RegExp(r'[\s,·]+'))) {
    if (RegExp(r'^[0-9a-f]{8,40}$').hasMatch(part)) continue;
    final card = RegExp(r'^\[\[(.+)\]\]$').firstMatch(part)?.group(1);
    if (card == null) return '「$part」 는 커밋도 카드도 아닙니다';
    if (!ids.contains(card)) return '「$card」 라는 카드가 없습니다';
  }
  return null;
}

/// Whether this line ends [card]: 완료, or an 🤖AI 검증완료 on a card that
/// stands in 검증 — which is its 완료 (board_model's `_aiVerdictMoves`).
bool _endsTheCard(Map<String, dynamic> json, BoardCard card) {
  final at = '${json['at'] ?? ''}'.trim();
  if (isPlaceWord(at)) return at == kStatusWord[BoardStatus.done];
  if ('${json['to'] ?? ''}'.trim().isNotEmpty) return false;
  final said = BoardLog('', at, '${json['note'] ?? ''}'.trim());
  return kSection[lastSection(card)] == 'hands' &&
      const {'done', 'evidence'}.contains(aiVerdictIn(said));
}

/// The answers of [owed] as a person reads them: each key, what was asked
/// and what the user said.
String _answersRead(List<BoardCard> owed) => [
  for (final q in owed)
    '  · ${answerKey(q)} 「${q.title}」 → 「${q.answer}」'
        '${q.answerNote.isEmpty ? '' : ' — ${q.answerNote}'}',
].join('\n');

const _howBuiltIsSaid =
    '  ⇒ 이 줄에 `built` 로 적으세요: {"Q1":"b6cf1ed83d"} 지은 커밋 · '
    '{"Q2":"[[카드-id]]"} 이어받은 카드(일부만 지었으면 커밋과 함께) · '
    '{"Q3":"$kNothingToBuild"} 지을 것이 없는 답 · '
    '{"Q4":"$kBuiltElsewhere 사이트"} 리포 밖에서 한 일.';

/// What is wrong with what this line says became of its card's answers, or
/// null — and, of a line that ends the card, which answers it says nothing
/// of ([answersNotCounted]). [ids] are the cards there are, those of the
/// batch with them; [told] what the batch's lines have said so far.
String? builtRefusal(
  Map<String, dynamic> json,
  int lineNo,
  Map<String, BoardCard> cards, {
  required Set<String> ids,
  required Map<String, String> told,
}) {
  final id = '${json['id'] ?? ''}';
  final card = cards[id];
  final built = json['built'];
  if (built is Map) {
    final asked = {
      for (final q in cards.values)
        if (cardAsks(q) && asksOf(q).$1 == id) answerKey(q),
    };
    for (final MapEntry(:key, :value) in built.entries) {
      if (!asked.contains(key)) {
        return '$lineNo번째 줄: `built` 의 「$key」 는 「$id」 가 물은 질문이 '
            '아닙니다${asked.isEmpty ? '' : ' — 물은 것: ${asked.join(' · ')}'}.';
      }
      if (_builtWordWrong('$value', ids) case final wrong?) {
        return '$lineNo번째 줄: `built` 의 $key — $wrong.\n$_howBuiltIsSaid';
      }
    }
  }
  if (card == null || !_endsTheCard(json, card)) return null;
  final owed = answersNotCounted(card, cards.values, told: told);
  if (owed.isEmpty) return null;
  return '$lineNo번째 줄: 「$id」 를 끝내는데, 어떻게 되었는지 안 적힌 답이 '
      '있습니다:\n${_answersRead(owed)}\n$_howBuiltIsSaid';
}

/// Tells whoever sends a card to 검증 which of its answers are not counted
/// yet, or null: who built it knows, and who ends it may be another session.
String? uncountedAnswersWarning(
  Map<String, dynamic> json,
  Map<String, BoardCard> cards,
  Map<String, String> told,
) {
  final card = cards['${json['id'] ?? ''}'];
  if (card == null || kSection['${json['at'] ?? ''}'.trim()] != 'hands') {
    return null;
  }
  final owed = answersNotCounted(card, cards.values, told: told);
  if (owed.isEmpty) return null;
  return '「${card.id}」 의 답이 어떻게 되었는지 안 적혀 있습니다 — 적기 전엔 '
      '완료로 못 갑니다:\n${_answersRead(owed)}\n$_howBuiltIsSaid';
}

/// The cards that stand in 기록.
Set<String> recordCards(List<BoardCard> cards) => {
      for (final c in cards)
        if (statusOf(c) == BoardStatus.records) c.id,
    };

/// What is wrong with writing this record onto a card filed in 기록, or null
/// if there is nothing wrong.
///
/// 🚨A RECORD CARD IS NOT MOVED BY A WORD OF WORK. 유저 2026-10-18,
/// record-cards-get-their-own-place-Q1: 「기록 카드엔 칸 말을 쓰기 전에
/// 막는다」. Sessions write 하는 중 on their roadmaps out of habit — the seven
/// cards that went to 기록 held 73 such lines — and by the fold's own law the
/// last place word wins, so the next one would carry the card back into the
/// columns of work.
/// ⚠️Refused HERE rather than excepted in the fold, by the user's choice: the
/// fold keeps 「the last place word wins」, and a move from the board
/// (`/move`) does not come through this writer at all.
/// ⚠️What passes is everything that does not move the card: 기록 itself, an
/// ending (완료 · 취소), a 소분류 and a line with no `at`.
String? recordCardRefusal(
  Map<String, dynamic> json,
  int lineNo,
  Set<String> records,
) {
  final id = '${json['id'] ?? ''}';
  if (!records.contains(id)) return null;
  final at = '${json['at'] ?? ''}'.trim();
  if (!isPlaceWord(at)) return null;
  final section = kSection[at];
  if (section == 'records' || section == 'archived') return null;
  return '$lineNo번째 줄: 「$id」 는 기록 칸의 카드입니다 — 「$at」 을 '
      '적으면 일의 칸으로 옮겨 갑니다.\n'
      '  ⇒ 기록 카드에는 `at` 없이 `note` 로 적으세요(작업 기록 같은 '
      '소분류 · 완료 · 취소는 됩니다). 일로 되돌리는 것은 보드에서 옮깁니다.';
}

/// What a new law `care` would LOSE, as a warning — or null when it loses
/// nothing it can be measured to lose.
///
/// 🚨「작업전 확인」 keeps only a law card's LAST `care`, so a `care` written
/// as just the new law silently drops every law before it — rendering and
/// brush lost theirs that way on 2026-09-16·17 and were rebuilt by hand.
/// ⚠️A warning, not a refusal: a law can be retired, and a shorter
/// accumulated text is then exactly right. The two numbers say how much
/// went, so the writer can tell which of the two happened.
String? shrinkingCareWarning(
  Map<String, dynamic> json,
  Map<String, String> lawCare,
) {
  final care = json['care'];
  if (json['kind'] != 'law' || care is! String) return null;
  final id = '${json['id'] ?? ''}';
  final before = lawCare[id];
  if (before == null || care.length >= before.length) return null;
  return '⚠️「$id」의 care 가 직전보다 짧습니다(${before.length}자 → '
      '${care.length}자). 「작업전 확인」에는 이 줄만 남습니다 — 이전 법을 '
      '빠뜨린 것이 아닌지 보세요.';
}

/// Every law card's current `care` — what [shrinkingCareWarning] measures a
/// new one against.
Map<String, String> lawCares(List<BoardCard> cards) => {
  for (final c in cards)
    if (c.kind == 'law' && c.care.isNotEmpty) c.id: c.care,
};

/// The bytes to append, or the reason there are none — NEVER both.
///
/// 🚨★★★THE SHAPE IS THE INVARIANT. 「a bad line writes nothing」 is not a
/// rule anyone has to follow here: a refusal hands back no bytes, so the
/// caller has nothing to write even if it wanted to. ⛔The alternative — write
/// as you go and stop on the first bad line — leaves half an append in a file
/// that cannot take it back.
///
/// ⚠️`now` is an argument so a test can pin it. The CLOCK is read once, in
/// [main], and nowhere else.
({String? refusal, String? bytes, List<String> warnings}) boardSayAppend(
  List<String> lines,
  DateTime now, {
  Map<String, String> ended = const {},
  Set<String> inRecords = const {},
  Map<String, String> lawCare = const {},
  Map<String, Map<String, BoardLog>> letters = const {},
  Set<String> holders = const {},
  Set<String> claimed = const {},
  Map<String, String> standing = const {},
  Map<String, BoardCard> cards = const {},
}) {
  final records = <Map<String, dynamic>>[];
  final warnings = <String>[];
  // A batch that writes one law twice is measured against its own last line.
  final cares = {...lawCare};
  // ⚠️A PR claimed anywhere in the batch counts — the gate reads the card
  // after all of it is written, whichever line came first.
  final placed = {for (final raw in lines) ?_placedBy(raw)};
  final toSomeone = <String>{};
  final claimedAfter = {
    ...claimed,
    for (final raw in lines) ?_claimedBy(raw),
  };
  final ids = {...cards.keys, for (final raw in lines) ?_idOf(raw)};
  final built = <String, Map<String, String>>{};
  var lineNo = 0;
  for (final raw in lines) {
    lineNo++;
    final t = raw.trim();
    if (t.isEmpty) continue;
    Map<String, dynamic> json;
    try {
      json = jsonDecode(t) as Map<String, dynamic>;
    } on Object catch (e) {
      return (
        refusal: '$lineNo번째 줄이 JSON 이 아닙니다 — $e',
        bytes: null,
        warnings: const <String>[],
      );
    }
    final told = built.putIfAbsent('${json['id']}', () => {});
    if (json['built'] case final Map<String, dynamic> said) {
      told.addAll({for (final e in said.entries) e.key: '${e.value}'});
    }
    final why = recordRefusal(json, lineNo) ??
        endedCardRefusal(json, lineNo, ended) ??
        standingQuestionRefusal(json, lineNo, standing, cards.keys) ??
        recordCardRefusal(json, lineNo, inRecords) ??
        columnRefusal(json, lineNo, cards, placed: placed) ??
        readMarkRefusal(json, lineNo, letters) ??
        refToNothingRefusal(json, lineNo, cards) ??
        quotedPrRefusal(json, lineNo, claimedAfter) ??
        builtRefusal(json, lineNo, cards, ids: ids, told: told);
    if (why != null) {
      return (refusal: why, bytes: null, warnings: const <String>[]);
    }
    if (shrinkingCareWarning(json, cares) case final warning?) {
      warnings.add('$lineNo번째 줄: $warning');
    }
    if (unknownReaderWarning(json, holders) case final warning?) {
      warnings.add('$lineNo번째 줄: $warning');
    }
    if ('${json['to'] ?? ''}'.trim() case final to when to.isNotEmpty) {
      toSomeone.add(to);
    }
    if (guessedTimeWarning(json) case final warning?) {
      warnings.add('$lineNo번째 줄: $warning');
    }
    if (uncountedAnswersWarning(json, cards, told) case final warning?) {
      warnings.add('$lineNo번째 줄: $warning');
    }
    if (json['kind'] == 'law' && json['care'] is String) {
      cares['${json['id']}'] = json['care'] as String;
    }
    records.add(json);
  }
  if (records.isEmpty) {
    return (
      refusal: '적을 줄이 없습니다.',
      bytes: null,
      warnings: const <String>[],
    );
  }

  if (toSomeone.isNotEmpty) {
    // 2026-12-31: a session waited 47 minutes for an answer that stood on
    // its card, and the one that had written it took it for read.
    warnings.add('📨「${toSomeone.join('」 · 「')}」 이 쉬고 있으면 이 줄로는 '
        '안 깹니다 — 그 세션의 다음 턴에 보입니다. 지금 읽어야 하면 '
        'SendMessage 도 보내세요.');
  }

  // Each record a millisecond after the last, so the story keeps the order
  // they were written in and no two collide.
  final out = StringBuffer();
  for (var i = 0; i < records.length; i++) {
    final r = records[i];
    r['ts'] = now.add(Duration(milliseconds: i)).toIso8601String();
    out.writeln(jsonEncode(r));
  }
  return (refusal: null, bytes: out.toString(), warnings: warnings);
}

/// What became of one telling: how many lines went onto the records and at
/// what time, or why none did.
typedef BoardSaid = ({
  String? refusal,
  int lines,
  String at,
  List<String> warnings,
});

/// Tells [lines] to [records], stamped [now] — refused whole or written
/// whole.
///
/// ⚠️ONE FUNCTION FOR BOTH ROADS. `board_say` runs it when it is pointed at
/// the records file, and the server runs it when a tool on another machine
/// posts the same lines to `/say`. What a card refuses, what a law warns
/// about and whose clock stamps the line cannot differ between the two,
/// because there is nothing else to run.
BoardSaid sayToRecords(File records, List<String> lines, DateTime now) {
  final cards = readBoard(records);
  final ended = endedCards(cards);
  final result = boardSayAppend(
    lines,
    now,
    ended: ended,
    standing: standingQuestions(cards, ended),
    cards: {for (final c in cards) c.id: c},
    inRecords: recordCards(cards),
    lawCare: lawCares(cards),
    letters: lettersByStamp(cards),
    holders: cardHolders(cards),
    claimed: claimingCards(cards),
  );
  final bytes = result.bytes;
  if (bytes == null) {
    return (
      refusal: result.refusal,
      lines: 0,
      at: now.toIso8601String(),
      warnings: const <String>[],
    );
  }
  records.writeAsStringSync(bytes, mode: FileMode.append);
  return (
    refusal: null,
    lines: '\n'.allMatches(bytes).length,
    at: now.toIso8601String(),
    warnings: result.warnings,
  );
}

/// The letters that wait for [reader], as the text a hook puts in front of
/// its session — and marked read by the same act. Empty when none wait.
///
/// ⚠️TAKEN, NOT PEEKED AT. A hook runs at the start and at the end of every
/// turn, so a letter that was only shown would be shown at each of them for
/// ever; and two steps — show, then mark — would be two requests a hook has
/// to get right in bash. The moment a letter is handed to the session it is
/// for IS the reading of it, and the mark is written by the very function
/// every other line of the board goes through ([sayToRecords]).
///
/// 🚨ONE NAME, ONE SESSION (board_letter_holders.dart says why): with an
/// [asker], the name's letters go only to the session that holds it — one
/// that registered the name earlier than its holder takes none and is told
/// so, at the start of a turn and never at its end ([atTheEnd]: a block
/// there would hold every turn of a session that has not yet re-registered)
/// — and a letter to everyone from before the name was first registered is
/// not the name's. A hook too old to say who it is ([asker] null) takes as
/// before, from the name's start where one is kept.
String takeLetters(
  File records,
  String reader,
  DateTime now, {
  LetterAsker? asker,
  bool atTheEnd = false,
}) {
  final name = reader.trim();
  if (name.isEmpty) return '';
  final holders = readLetterHolders(records);
  final held = holders[name];
  var since = held?.since;
  if (asker != null) {
    final holder = holderFor(held, asker);
    if (holder == null) return atTheEnd ? '' : heldByAnotherText(name, held!);
    if (holder != held) {
      writeLetterHolders(records, {...holders, name: holder});
    }
    since = holder.since;
  }
  final waiting = [
    for (final letter in lettersOf(readBoard(records)))
      if (letterWaitsFor(letter.entry, name) &&
          !_toEveryoneBefore(letter.entry, since))
        letter,
  ]..sort((a, b) => a.entry.ts.compareTo(b.entry.ts));
  if (waiting.isEmpty) return '';
  // ⚠️No `kind` on a mark: a line's kind is its CARD's kind, and a mark
  // must not turn a question into an item by passing over it.
  final marked = sayToRecords(records, [
    for (final letter in waiting)
      jsonEncode({
        'id': letter.card.id,
        'at': kReadMark,
        'ref': letter.entry.ts,
        'from': name,
      }),
  ], now);
  return lettersText(
    waiting,
    name,
    unmarked: marked.refusal,
    shotsDir: boardShotsDir(records),
  );
}

/// Whether [letter] was left for everyone before [since], the name's first
/// registration — not that name's letter.
bool _toEveryoneBefore(BoardLog letter, DateTime? since) =>
    since != null &&
    letter.to == kEveryone &&
    (DateTime.tryParse(letter.ts)?.isBefore(since) ?? false);

/// [letters] as a session reads them: who wrote each, on which card, when,
/// the words and the card's screenshots in [shotsDir] (the folder read once,
/// [shotNames]) — then how to answer.
String lettersText(
  List<BoardLetter> letters,
  String reader, {
  String? unmarked,
  String shotsDir = '',
}) {
  final out = StringBuffer()
    ..writeln('📨 보드에 「$reader」 앞으로 남은 전달 ${letters.length}건'
        '${unmarked == null ? ' — 읽음으로 표시했습니다.' : ''}');
  final shots = shotNames(shotsDir);
  for (final letter in letters) {
    final card = letter.card;
    final when = letter.entry.ts.length >= 16
        ? letter.entry.ts.substring(5, 16).replaceFirst('T', ' ')
        : letter.entry.ts;
    out
      ..writeln()
      ..writeln('━ ${letter.entry.from} → ${letter.entry.to} · 카드 ${card.id}'
          '${card.title.isEmpty ? '' : ' 「${card.title}」'} · $when')
      ..writeln(letter.entry.text);
    for (final line in shotLines(shotsOf(shots, card.id))) {
      out.writeln(line);
    }
  }
  out
    ..writeln()
    ..write('답은 그 카드에 `to` 를 적은 줄로 남깁니다: '
        '{"id":"<카드>","to":"<보낸 담당>","note":"…"}');
  if (unmarked != null) {
    out
      ..writeln()
      ..write('⚠️읽음 표시는 적지 못했습니다($unmarked) — 다음 턴에 다시 '
          '보입니다.');
  }
  return out.toString();
}

/// The same telling, asked of the server that holds the records.
///
/// A server that could not be reached, or that would not let this tool in,
/// is a refusal like any other: nothing was written, and the reason is said.
Future<BoardSaid> sayToServer(BoardServer server, List<String> lines) async {
  final answer = await askBoard(
    server,
    'POST',
    '/say',
    body: '${lines.join('\n')}\n',
  );
  BoardSaid refused(String why) =>
      (refusal: why, lines: 0, at: '', warnings: const <String>[]);
  if (answer.status == 0) return refused(answer.body);
  if (answer.status == HttpStatus.unauthorized) {
    return refused('보드 서버가 들여보내지 않았습니다(${server.base}) — '
        '${turnedAwayAdvice(server)}');
  }
  Map<String, dynamic> said;
  try {
    said = jsonDecode(answer.body) as Map<String, dynamic>;
  } on Object catch (_) {
    return refused('보드 서버의 대답을 읽지 못했습니다(${answer.status}) — '
        '이 도구와 서버의 판이 다를 수 있습니다.');
  }
  return (
    refusal: said['refusal'] as String? ??
        (answer.status == HttpStatus.ok
            ? null
            : '보드 서버가 ${answer.status} 로 답했습니다.'),
    lines: (said['lines'] as num?)?.toInt() ?? 0,
    at: '${said['at'] ?? ''}',
    warnings: [for (final w in (said['warnings'] as List?) ?? const []) '$w'],
  );
}

Future<void> main(List<String> args) async {
  final refusal = boardSayRefusal(args);
  if (refusal != null) {
    stderr.writeln(refusal);
    exit(2);
  }
  // A letter is signed with the 담당 this session registered — here, on the
  // machine the session runs on, which is the only place that knows it.
  final lines = signedBy(
    sessionNameOf(Platform.environment),
    File(args[1]).readAsLinesSync(),
  );
  final said = switch (boardPlaceOf(args[0])) {
    // 🚨THE CLOCK, ONCE, HERE — the only place this program asks what time
    // it is, and the only place it was ever possible to get wrong. (Through
    // a server it is the server's clock, read once there.)
    BoardFile(:final path) => sayToRecords(File(path), lines, DateTime.now()),
    final BoardServer server => await sayToServer(server, lines),
  };
  if (said.refusal != null) {
    stderr.writeln('board_say: ${said.refusal}');
    exit(2);
  }
  stdout.writeln('board_say: ${said.lines}줄 추가 (${said.at})');
  for (final warning in said.warnings) {
    stderr.writeln('board_say: $warning');
  }
}
