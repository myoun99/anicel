import 'dart:convert';

import '../models/import/import_warning.dart';

/// THE HEAD EVERY FILE OF AN ANICEL LIBRARY OPENS WITH — a brush pack, a
/// company paper, an fx preset: a JSON object that names its kind under
/// [kind], the value the format it was written in. Read here for every
/// one: the object, or [refuse] with why — [unreadable] where the text is
/// no JSON object, [notOurs] where it names no format under [kind], and a
/// format past [readable], which this build cannot guess at, as [newer]
/// words it.
///
/// ↩️Each reader read it on its own — the brush pack's, the paper's, and
/// the fx preset's the third (I-224, 2026-12-17): one by the rule of three.
Map<String, dynamic> readAnicelFileHead(
  String source, {
  required String kind,
  required int readable,
  required ImportWarning unreadable,
  required ImportWarning notOurs,
  required ({String key, String template}) newer,
  required Never Function(ImportWarning reason) refuse,
}) {
  final Object? decoded;
  try {
    decoded = jsonDecode(source);
  } on FormatException {
    refuse(unreadable);
  }
  if (decoded is! Map<String, dynamic>) {
    refuse(unreadable);
  }
  final version = decoded[kind];
  if (version is! int) {
    refuse(notOurs);
  }
  if (version > readable) {
    refuse(
      ImportWarning(newer.key, newer.template, {
        'version': '$version',
        'readable': '$readable',
      }),
    );
  }
  return decoded;
}
