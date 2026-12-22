import '../core/collection_equality.dart' show listsByKeyEqual;
import 'layer_process.dart';

/// The letters a picture's file name says whose correction it is by: `e` of
/// `A1e`. ONE table, read both ways — a name that comes in by it wears the
/// label ([read]), and a cel of a row in the label goes out under it ([of]).
///
/// A correction can have SEVERAL: a name that comes in by any of them is
/// its, and a cel goes out under the first. 🗣️a-correction-is-known-by-more-
/// than-one-suffix (유저 2026-12-22): 「작감으로 인식할 접미사같은거 만들어서
/// s를 접미사로 인식 그런거 하고싶어. sk일때도있으니까」. ↩️It had one.
///
/// 🗣️유저 2026-12-20: 「파일 접미사쪽에 공정라벨로 고를수있게 … 접미사
/// 공정라벨은 원본소재엔 안붙임. LO면 A1.png이고 Lo연출이면 A1e.png …
/// 동화도 시아게도 뒤에 안붙임. 동화검사는 붙이는식.」 A material has no
/// correction, so it has no letters here to ask for.
///
/// A VALUE: a work can have letters of its own (유저 2026-12-20: 「라벨마다
/// 축약어,접미사 설정가능」, card each-labels-short-form-and-suffix-are-set-
/// from-its-list), and these are what it starts with.
class ReviseLetters {
  const ReviseLetters(this._letters);

  /// What the trade writes — 🗣️rule N, 유저 2026-07-29: `e` · `s` · `ss` ·
  /// `k` — and 🗣️유저 2026-12-20: 「액션작감은 ask로」. ⚠️The other three are
  /// ours (제안 = 저장, 관제 2026-12-20: 「제안대로 갑니다」): no sample and no
  /// public rule has them. A chief's are the doubled ones, as `ss` is, so
  /// `kk`; and none is one letter of `a` to `d`, which a cel slipped in
  /// between two wears (`A1a`). `sk` beside `s` is 유저's of 2026-12-22 (above).
  static const standard = ReviseLetters({
    LayerRevise.direction: ['e'],
    LayerRevise.animationDirector: ['s', 'sk'],
    LayerRevise.chiefAnimationDirector: ['ss'],
    LayerRevise.director: ['k'],
    LayerRevise.chiefDirector: ['kk'],
    LayerRevise.actionAnimationDirector: ['ask'],
    LayerRevise.inbetweenCheck: ['dk'],
    LayerRevise.cellCheck: ['ck'],
  });

  final Map<LayerRevise, List<String>> _letters;

  /// This table with [own] letters in place of its — a work's
  /// (`LabelWords.letters`).
  ReviseLetters over(Map<LayerRevise, List<String>> own) =>
      own.isEmpty ? this : ReviseLetters({..._letters, ...own});

  /// This table with [letters] nobody's — where they are the next cel's of
  /// the ones slipped in (`lettersAmong`). Whose they were is still known by
  /// the others of its.
  ReviseLetters without(String letters) => ReviseLetters({
    for (final MapEntry(key: revise, value: own) in _letters.entries)
      revise: [
        for (final each in own)
          if (each.toLowerCase() != letters.toLowerCase()) each,
      ],
  });

  /// What a cel [revise] drew wears after its number — nothing where nobody
  /// corrected it.
  String of(LayerRevise? revise) => allOf(revise).firstOrNull ?? '';

  /// Every one [revise] is known by, the one its cels go out under first.
  List<String> allOf(LayerRevise? revise) => _letters[revise] ?? const [];

  /// Whose correction [letters], lower-cased, say a picture is, or null
  /// where they say nobody's.
  LayerRevise? read(String letters) {
    for (final MapEntry(key: revise, value: own) in _letters.entries) {
      if (own.any((each) => each.toLowerCase() == letters)) {
        return revise;
      }
    }
    return null;
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ReviseLetters && listsByKeyEqual(other._letters, _letters);

  @override
  int get hashCode => Object.hashAllUnordered([
    for (final MapEntry(:key, :value) in _letters.entries)
      Object.hash(key, Object.hashAll(value)),
  ]);
}
