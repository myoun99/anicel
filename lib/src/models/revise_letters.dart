import 'package:flutter/foundation.dart' show mapEquals;

import 'layer_process.dart';

/// The letters a picture's file name says whose correction it is by: `e` of
/// `A1e`. ONE table, read both ways — a name that comes in by it wears the
/// label ([read]), and a cel of a row in the label goes out under it ([of]).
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
  /// between two wears (`A1a`).
  static const standard = ReviseLetters({
    LayerRevise.direction: 'e',
    LayerRevise.animationDirector: 's',
    LayerRevise.chiefAnimationDirector: 'ss',
    LayerRevise.director: 'k',
    LayerRevise.chiefDirector: 'kk',
    LayerRevise.actionAnimationDirector: 'ask',
    LayerRevise.inbetweenCheck: 'dk',
    LayerRevise.cellCheck: 'ck',
  });

  final Map<LayerRevise, String> _letters;

  /// This table with [own] letters in place of its — a work's
  /// (`LabelWords.letters`).
  ReviseLetters over(Map<LayerRevise, String> own) =>
      own.isEmpty ? this : ReviseLetters({..._letters, ...own});

  /// This table with [letters] nobody's — where they are the next cel's of
  /// the ones slipped in (`lettersAmong`).
  ReviseLetters without(String letters) => ReviseLetters({
    for (final MapEntry(key: revise, value: own) in _letters.entries)
      if (own.toLowerCase() != letters.toLowerCase()) revise: own,
  });

  /// What a cel [revise] drew wears after its number — nothing where nobody
  /// corrected it.
  String of(LayerRevise? revise) => _letters[revise] ?? '';

  /// Whose correction [letters], lower-cased, say a picture is, or null
  /// where they say nobody's.
  LayerRevise? read(String letters) {
    for (final MapEntry(key: revise, value: own) in _letters.entries) {
      if (own.toLowerCase() == letters) {
        return revise;
      }
    }
    return null;
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ReviseLetters && mapEquals(other._letters, _letters);

  @override
  int get hashCode => Object.hashAllUnordered([
    for (final MapEntry(:key, :value) in _letters.entries)
      Object.hash(key, value),
  ]);
}
