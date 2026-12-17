/// The instruction attached to one EXPOSURE — the block, not the drawing:
/// what a direction row's span SAYS (the vocabulary mark, its writing and
/// the sheet's A → B values), apart from where it sits and how long it
/// holds, which are the block's own start and length.
///
/// 🚨R27 (유저 2026-09-12, Q1): 「**블록 = 스팬, 스팬마다 제 그림 한 장**」.
/// A direction row's block IS its span, so the span lives where the block
/// lives — beside `ExposureMemo`, and for the same reason that one moved off
/// the picture: data the block owns rides every move, copy, paste and link
/// with no re-indexing anywhere.
///
/// ⛔THE SPAN DOES NOT POINT AT ITS CEL. That was the first design (09-16),
/// and the user's own follow-up closed it: 「링크는 해도되게 해서 법을 최대한
/// 통일하되 이름을 안보이게, 수정못하게」 (2026-09-12). A link is one cel
/// shown by two blocks, and a block has no identity of its own — so a span
/// holding a cel id could not say which of the two it followed, and pairing
/// them by order swaps the two instructions the moment a move reorders the
/// linked blocks. Owned by the block, each keeps its own.
/// ↩️…and since I-72-direction-link (유저 2026-10-08: 「시작이름,끝이름,지시
/// 세개 같으면 같은 링크로서」) the linked blocks say the same: what a block
/// says names its drawing (`linkNameOfWriting`), and an edit of one says it
/// on every block of the drawing. Still kept on each block, so a move, a
/// copy and a paste carry it as they did.
///
/// ⚠️NO LENGTH HERE, on purpose: a span's length is its block's. Two fields
/// answering one question drift; `InstructionEvent.of` is the one place the
/// two meet.
///
/// ↩️It carried a free memo too, whose one use was the line a new span wrote
/// into the timesheet's memo band — a behaviour deleted, remnants and all
/// (I-72, 유저 2026-10-05). A file that still holds one is read without it.
class ExposureInstruction {
  const ExposureInstruction({
    required this.instructionId,
    this.text,
    this.valueA,
    this.valueB,
    this.strength,
  });

  /// See `InstructionEvent.instructionId`.
  final String? instructionId;

  /// See `InstructionEvent.text`.
  final String? text;

  /// See `InstructionEvent.valueA`.
  final String? valueA;

  /// See `InstructionEvent.valueB`.
  final String? valueB;

  /// See `InstructionEvent.strength`.
  final InstructionStrength? strength;

  /// What this says with neither end named — what a block copied as a
  /// drawing of its own says (Q1's note: 「시작이름 끝이름만 없음으로
  /// 태어나게」), its strength with it; null when nothing is left.
  ExposureInstruction? get unnamed => instructionId == null && text == null
      ? null
      : ExposureInstruction(
          instructionId: instructionId,
          text: text,
          strength: strength,
        );

  /// The keys a span writes beside its length — ONE spelling of them, which
  /// `InstructionEvent.toJson` spreads too.
  Map<String, dynamic> toJson() => {
    if (instructionId != null) 'instructionId': instructionId,
    if (text != null) 'text': text,
    if (valueA != null) 'valueA': valueA,
    if (valueB != null) 'valueB': valueB,
    if (strength != null) 'strength': strength!.name,
  };

  factory ExposureInstruction.fromJson(Map<String, dynamic> json) =>
      ExposureInstruction(
        instructionId: json['instructionId'] as String?,
        text: json['text'] as String?,
        valueA: json['valueA'] as String?,
        valueB: json['valueB'] as String?,
        strength: InstructionStrength.values.asNameMap()[json['strength']],
      );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ExposureInstruction &&
          other.instructionId == instructionId &&
          other.text == text &&
          other.valueA == valueA &&
          other.valueB == valueB &&
          other.strength == strength;

  @override
  int get hashCode =>
      Object.hash(instructionId, text, valueA, valueB, strength);

  @override
  String toString() =>
      'ExposureInstruction($instructionId, text: $text, '
      'valueA: $valueA, valueB: $valueB, strength: $strength)';
}

/// How strongly an effect is laid — weak, medium or strong — on the terms
/// that take one ([instructionTermsWithStrength]).
///
/// 🗣️I-225 (유저 2026-12-14): 「그리고 세기도 추가. 지시 정하면 해당하는
/// 지시는 세기 항목 생겨서 약/중/강 고를수있게」.
enum InstructionStrength { weak, medium, strong }

/// The word a strength is written as where a block's words print — handed
/// in already in the NOTATION language by whoever prints (⛔a model keeps
/// no words per language: `TimesheetWords`).
typedef StrengthWords = String Function(InstructionStrength strength);

/// The terms a block's strength is picked for — the standard vocabulary's
/// effects, by id, so a vocabulary a project saved before Blur still has
/// three of them.
///
/// 🗣️I-225-Q2 (유저 2026-12-15): 「효과 계열(Blur · DF · FOG · S.I)」.
const instructionTermsWithStrength = {'si', 'df', 'fog', 'blur'};
