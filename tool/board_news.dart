// What's new in a version, as a draft: the texts and the pictures of one
// build, put together beside the board and never written over. The site's
// 「출시 예정」 is filled from one by its number (the site's put_next.mjs), so
// what went up can be named, and looked at again.
//
//   <board folder>/news/<version>/<stamp>/<language>/whats_new.md, *.png …
//
//   bash tool/run.sh board_news <board.jsonl> <version> <folder>…
//
// puts a draft there from folders that hold `<language>/whats_new.md` and
// the pictures it names; a file in a later folder stands for the earlier's.
// A `name.mp4` is named as a picture is, and comes with the `name.webp` it
// shows till it is played (a-version-is-introduced-by-a-short-film).
//
// ↩️The board showed a draft too, with a press that published it, for a day
// (2026-12-20). The user: 「페이지는 다시 말하지만 알아서 올려도된다니까 …
// 이제 보드의 업데이트 페이지는 없애도되고」.
import 'dart:convert';
import 'dart:io';

import 'board_model.dart';

/// The app's languages, as the site names their folders (AppLanguage.name).
const kNewsLanguages = ['ko', 'ja', 'en', 'fr', 'zhHans', 'zhHant'];

const _text = 'whats_new.md';
final _version = RegExp(r'^\d+\.\d+\.\d+$');
final _picture = RegExp(r'^[a-z0-9-]+\.(png|webp|jpg|mp4)$');

/// The line of a text that shows a picture: `![what it shows](name.png)`,
/// alone on it — as the site's `launch.js` reads it.
final _pictureLine = RegExp(r'^\s*!\[[^\]]*\]\(([^)]*)\)\s*$');

/// The folder the drafts are in, beside [records].
Directory newsDirOf(File records) =>
    Directory('${records.parent.path}/news'.replaceAll('\\', '/'));

/// The card a version's news is told on.
String _cardOf(String version) =>
    'whats-new-for-${version.replaceAll('.', '-')}';

/// Why [from] cannot be [version]'s draft, or null with the files it is made
/// of: where each goes under the draft's folder, and where it is now.
({String? refusal, Map<String, File> files}) _draftOf(
  String version,
  List<Directory> from,
) {
  ({String? refusal, Map<String, File> files}) no(String why) =>
      (refusal: 'board_news: $why', files: const {});
  if (!_version.hasMatch(version)) return no('판이 1.0.1 꼴이 아닙니다 — $version');
  File? find(String language, String name) => from.reversed
      .map((dir) => File('${dir.path}/$language/$name'))
      .where((f) => f.existsSync())
      .firstOrNull;
  final files = <String, File>{};
  for (final language in kNewsLanguages) {
    final text = find(language, _text);
    if (text == null) return no('$language/$_text 가 없습니다');
    files['$language/$_text'] = text;
    for (final line in const LineSplitter().convert(text.readAsStringSync())) {
      final name = _pictureLine.firstMatch(line)?[1];
      if (name == null) continue;
      if (!_picture.hasMatch(name)) return no('$language — 그림 이름이 아닙니다: $name');
      for (final part in [
        name,
        if (name.endsWith('.mp4')) name.replaceFirst('.mp4', '.webp'),
      ]) {
        final file = find(language, part);
        if (file == null) return no('$language/$part 그림이 없습니다');
        files['$language/$part'] = file;
      }
    }
  }
  return (refusal: null, files: files);
}

/// `20261220-081530`: the folder's name, which sorts as time does.
String _stampOf(DateTime now) {
  String two(int n) => '$n'.padLeft(2, '0');
  return '${now.year}${two(now.month)}${two(now.day)}-'
      '${two(now.hour)}${two(now.minute)}${two(now.second)}';
}

/// Puts [version]'s draft of [now] beside [records] and gives its folder, or
/// says why not. ⚠️Made under another name and then named: what goes up is
/// never half of one.
({String? refusal, String folder}) putNewsDraft(
  File records,
  String version,
  List<Directory> from,
  DateTime now,
) {
  final draft = _draftOf(version, from);
  if (draft.refusal != null) return (refusal: draft.refusal, folder: '');
  final card = _cardOf(version);
  if (!readBoard(records).any((c) => c.id == card)) {
    return (refusal: 'board_news: 보드에 카드 $card 가 없습니다', folder: '');
  }
  final folder = '${newsDirOf(records).path}/$version/${_stampOf(now)}';
  if (Directory(folder).existsSync()) {
    return (refusal: 'board_news: 그 초안이 벌써 있습니다 — $folder', folder: '');
  }
  for (final MapEntry(key: name, value: file) in draft.files.entries) {
    final to = File('$folder.making/$name')..parent.createSync(recursive: true);
    file.copySync(to.path);
  }
  Directory('$folder.making').renameSync(folder);
  return (refusal: null, folder: folder);
}

void main(List<String> args) {
  if (args.length < 3 || !File(args.first).existsSync()) {
    stderr.writeln('board_news: <board.jsonl> <version> <folder>… — '
        '받은 것: ${args.join(' ')}');
    exit(2);
  }
  final put = putNewsDraft(
    File(args.first),
    args[1],
    [for (final path in args.skip(2)) Directory(path)],
    DateTime.now(),
  );
  if (put.refusal case final refusal?) {
    stderr.writeln(refusal);
    exit(1);
  }
  stdout.writeln('board_news: ${put.folder}');
}
