import 'dart:io';

/// Whether [a] and [b] name the same file — the one answer to 「is this the
/// project file」, whoever asks: the held handle (`OpenProjectFile`), a
/// save's refs and its readers, a Save As telling itself from a save, the
/// swap that repoints refs.
///
/// 🚨★★★**FIVE SPELLINGS OF ONE QUESTION, AND THEY DISAGREED ABOUT CASE**
/// (audit 09-25): the handle compared the strings whole, three compared
/// them with the separators made one, and the save's own test folded case
/// too. The same file picked in another case for a Save As let the readers
/// go and kept the session's own handle, and the rename stayed refused.
///
/// A backslash is a separator where the platform says so — Windows — and a
/// letter of the name everywhere else, so there a name spelled with one is
/// another file. 🪦「The separators never matter」 was the first line here,
/// and on Linux CI a save onto the bound file spelled with backslashes was
/// judged a save of that file while it wrote another one (d607dba65 pinned
/// the test to Windows; this is the product half). [backslashSeparates] is
/// the platform's answer, passed only by a test asking the other one.
///
/// Letters that differ only in case name one file where the volume folds
/// case (Windows, most Macs) and two where it does not (Android, iOS,
/// Linux) — so for those the file system answers
/// ([FileSystemEntity.identicalSync]), and a name that is not there is not
/// the same file.
bool namesTheSameFile(String a, String b, {bool? backslashSeparates}) {
  // Every cel read asks this of the held file — the same string, nearly
  // always: answered before anything is built.
  if (a == b) {
    return true;
  }
  final separates = backslashSeparates ?? Platform.isWindows;
  final left = separates ? a.replaceAll(r'\', '/') : a;
  final right = separates ? b.replaceAll(r'\', '/') : b;
  if (left == right) {
    return true;
  }
  if (left.toLowerCase() != right.toLowerCase()) {
    return false;
  }
  try {
    return FileSystemEntity.identicalSync(a, b);
  } on FileSystemException {
    return false;
  }
}

/// Whether a file written at [target] is written over [original]'s bytes:
/// the two name one file ([namesTheSameFile]), or lead to one through a
/// link, whatever either is called.
///
/// Asked before anything is opened to be written — opening it empties it.
/// ⛔Where the disk will not say, this throws: a guess would write over an
/// original, or say of a file that did not come out that it did.
bool writesOver(String target, {required String original}) {
  if (namesTheSameFile(target, original)) {
    return true;
  }
  return File(target).existsSync() &&
      File(original).existsSync() &&
      FileSystemEntity.identicalSync(_ledTo(target), _ledTo(original));
}

/// What stands at a place a medium is to be written ([standsAt]).
enum StandsThere {
  /// No file.
  nothing,

  /// The very file the medium is read from: it is there already, and
  /// writing it would empty what is to be read.
  itself,

  /// Another file, which the writing replaces.
  another,
}

/// What stands at [target], where what is read from [original] is to be
/// written — null for what is read from no file of its own (a stretch of the
/// project's).
///
/// 🚨**ONE JUDGEMENT, FOR WHO ASKS AND FOR WHO WRITES.** ↩️Pool files taken
/// into a folder were asked about against the path the pool names, and
/// written against the file their bytes are read from. A file the project
/// carries has two: put back where it had come from, it 「lay there already」
/// to the asking and was 「another file」 to the writing, so what the user had
/// since made of it was replaced with nothing said (검증 2026-12-31, card
/// a-pool-file-is-taken-out-as-it-is). [original] is what IS read, whoever
/// asks.
StandsThere standsAt(String target, {required String? original}) {
  if (original != null && writesOver(target, original: original)) {
    return StandsThere.itself;
  }
  return File(target).existsSync()
      ? StandsThere.another
      : StandsThere.nothing;
}

/// Where [path] leads, its links followed — [path] itself on a volume that
/// does not say.
String _ledTo(String path) {
  try {
    return File(path).resolveSymbolicLinksSync();
  } on FileSystemException {
    return path;
  }
}
