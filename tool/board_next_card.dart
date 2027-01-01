// The card a session that waits on nothing but tests, or on nothing, is
// shown — what the
// board's server answers the hook `tool/session_hooks/next_card.sh` with.
//
// 🗣️유저 2027-01-01, sessions-pull-their-own-next-work-Q2 「훅 넣자」: 「돌고
// 있는 것이 시험뿐이고 제 칸에 할 카드가 있으면, 차례를 끝내기 전에 그 카드
// 하나를 보여 주고 한 번 더 일하게 합니다」. The rule had been said to every
// session the night before, and that day three of them stood 23 to 47
// minutes waiting on a test line.
//
// ⛔IT CHOOSES NOTHING BUT WHICH CARD IS SEEN. What the work is worth, the
// session knows; so the order is one short law and no scores.
import 'board_model.dart';

/// How many cards a session has in the making before it is shown no new one
/// (the card's own rule, 관제 2027-01-01: 「만드는 중인 것이 셋을 넘지
/// 않는다」).
const kInTheMaking = 3;

/// The 담당 never shown a card: the control tower hands work out, and waits
/// on tests that are everybody's (관제 2027-01-01).
const kShownNoCard = <String>{'관제'};

/// What is put in front of [owner]'s session — the card's id on the first
/// line, and the words after it — or empty when there is nothing to show.
/// [shown] are the cards this session was shown before: each is shown once,
/// whatever became of it. [atRest] is a session nothing runs for.
///
/// A card is [owner]'s to move on when it is not ended and either the user
/// spoke last on it, or it stands in 할 일 or 진행 중 with no question open
/// (the law the tower's `idle_cards` list goes by). First what the user
/// spoke on, then what is in the making, then what is yet to begin; of each,
/// the one nobody wrote on for the longest. With [kInTheMaking] of them in
/// the making, none that is yet to begin.
String nextCardText(
  Iterable<BoardCard> cards,
  String owner, {
  Set<String> shown = const {},
  bool atRest = false,
}) {
  final name = owner.trim();
  if (name.isEmpty || kShownNoCard.contains(name)) return '';
  final spoken = <BoardCard>[];
  final making = <BoardCard>[];
  final waiting = <BoardCard>[];
  for (final card in cards) {
    if (card.foldedInto != null || card.kind != 'item') continue;
    if (ownerOf(card) != name) continue;
    final status = statusOf(card);
    if (hasEnded(status)) continue;
    if (userSpokeLast(card)) {
      spoken.add(card);
    } else if (!turnOf(card).user) {
      if (status == BoardStatus.doing) making.add(card);
      if (status == BoardStatus.todo) waiting.add(card);
    }
  }
  final full = making.length >= kInTheMaking;
  for (final group in [spoken, making, if (!full) waiting]) {
    final fresh = [
      for (final card in group)
        if (!shown.contains(card.id)) card,
    ]..sort((a, b) => _lastWord(a).compareTo(_lastWord(b)));
    if (fresh.isEmpty) continue;
    return _told(
      fresh.first,
      name,
      spoken: identical(group, spoken),
      atRest: atRest,
      making: full && identical(group, making) ? making.length : null,
    );
  }
  return '';
}

/// When something was last written on [card].
String _lastWord(BoardCard card) => card.log.isEmpty ? '' : card.log.last.ts;

String _told(
  BoardCard card,
  String owner, {
  required bool spoken,
  required bool atRest,
  required int? making,
}) => [
  card.id,
  atRest
      ? '🧭 돌고 있는 일이 없습니다. 이어서 할 「$owner」 의 카드 하나:'
      : '🧭 돌고 있는 것이 시험뿐입니다. 기다리는 동안 할 「$owner」 의 '
            '카드 하나:',
  '  「${card.title}」',
  '  ${card.id} · '
      '${spoken ? '유저가 마지막에 말함' : kStatusName[statusOf(card)]}',
  if (making != null)
    '「진행 중」 이 $making장입니다. 새 카드를 시작하지 말고 하던 것을 '
        '끝내세요.',
  '새로 짓기만 일이 아닙니다: 레인을 옮기기 · 빨강 고치기 · 재현 · 읽기도 '
      '일입니다.',
  '할 수 있으면 지금 시작하고, 할 것이 없으면 까닭을 한 줄 적고 쉬면 '
      '됩니다. 이 카드는 이 세션에 다시 보이지 않습니다.',
].join('\n');
