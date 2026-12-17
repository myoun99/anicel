import 'dart:convert';

import '../models/import/import_warning.dart';

/// A library's file as its head names it: the [key] its kind is named
/// under, the format this build reads up to ([readable]), and what each
/// fault of the head is refused with — text that is no JSON object
/// ([unreadable]), a head naming no format under [key] ([notOurs]), and a
/// format past [readable], which this build cannot guess at ([newer]'s
/// words, its version and [readable] put in).
typedef AnicelFileKind = ({
  String key,
  int readable,
  ImportWarning unreadable,
  ImportWarning notOurs,
  ({String key, String template}) newer,
});

/// THE HEAD EVERY FILE OF AN ANICEL LIBRARY OPENS WITH — a brush pack, a
/// company paper, an fx preset: a JSON object that names its [kind] under
/// its key, the value the format it was written in. Read here for every
/// one: the object, or [refuse] with what the kind says of the fault.
///
/// ↩️Each reader read it on its own — the brush pack's, the paper's, and
/// the fx preset's the third (I-224, 2026-12-17): one by the rule of three.
Map<String, dynamic> readAnicelFileHead(
  String source,
  AnicelFileKind kind, {
  required Never Function(ImportWarning reason) refuse,
}) {
  final Object? decoded;
  try {
    decoded = jsonDecode(source);
  } on FormatException {
    refuse(kind.unreadable);
  }
  if (decoded is! Map<String, dynamic>) {
    refuse(kind.unreadable);
  }
  final version = decoded[kind.key];
  if (version is! int) {
    refuse(kind.notOurs);
  }
  if (version > kind.readable) {
    refuse(
      ImportWarning(kind.newer.key, kind.newer.template, {
        'version': '$version',
        'readable': '${kind.readable}',
      }),
    );
  }
  return decoded;
}
