/// [name] with its full-width letters, digits and signs — a Japanese
/// keyboard's `Ａ１` — in the width a program writes them in, `A1`. For
/// comparing only: a name is kept as it is written.
String halfWidthOf(String name) => String.fromCharCodes([
  for (final unit in name.codeUnits)
    switch (unit) {
      0x3000 => 0x20,
      >= 0xFF01 && <= 0xFF5E => unit - 0xFEE0,
      _ => unit,
    },
]);

/// Whether [name] and [other] call one row: the same word, in capitals or
/// not and in either width.
///
/// 🗣️(판단 = 관제 2026-12-22) 「행 이름은 글자 그대로 같은 것 먼저, 없으면
/// 대소문자 · 전각을 가리지 않고 견준다」 — of 199 동화 columns in the
/// studios' own files 100 are called in small letters, and the pictures of
/// every one in capitals (검증/서피스).
bool sameRowName(String name, String other) =>
    nameAsCompared(name) == nameAsCompared(other);

/// [name] as [sameRowName] tells it from another.
String nameAsCompared(String name) => halfWidthOf(name).trim().toLowerCase();
