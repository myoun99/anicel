/// [name] with the zeros that stand before each of its numbers taken off —
/// `0001` reads `1`, `0010` reads `10`, `A001` reads `A1` — every number
/// keeping its last digit, so a name that IS zero stays `0`.
///
/// 🗣️I-206 (유저 2026-12-09): 「동작은 이름에서 0이 들어가는걸 없앰.
/// 0001이면 1로 만드는식. 0010은 10이됨. 즉 실제 숫자 앞의 0만 제거」 — the
/// zeros before the actual number; a lone 0 is the number itself.
String withoutLeadingZeros(String name) => name.replaceAllMapped(
  _number,
  (number) => number[0]!.replaceFirst(_zerosBefore, ''),
);

final RegExp _number = RegExp(r'\d+');

/// The zeros a number starts with, short of its last digit.
final RegExp _zerosBefore = RegExp(r'^0+(?=\d)');
