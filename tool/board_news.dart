// What's new in a version, as a draft the user reads on the board and
// publishes with one press (유저 2026-12-20, card
// the-news-shows-pictures-and-a-draft-the-user-publishes: 「게시전 초안
// 어디서 볼수있으면 좋은데 … 그상태에서 게시만 누르면 그대로 올라가는느낌」).
//
// The board is where only the user looks: the site and its repository are
// public, so a hidden page of the site would be nobody's secret. The page is
// drawn with the site's own `launch.js` and `style.css`, read from the
// clone the site is published from, so a draft looks as it will.
//
//   <board folder>/news/.site                       the clone's path, a line
//   <board folder>/news/<version>/<stamp>/<language>/whats_new.md, *.png
//   <board folder>/news/<version>/published         the stamp the user chose
//
// 🚨A DRAFT IS NEVER WRITTEN OVER. Each one is a folder of its own, and the
// press names the folder that was on the screen: what goes up is what the
// user read, whatever was put after it while they were reading.
//
//   bash tool/run.sh board_news <board.jsonl> <version> <folder>…
//
// puts a draft there from folders that hold `<language>/whats_new.md` and
// the pictures it names; a file in a later folder stands for the earlier's.
import 'dart:convert';
import 'dart:io';

import 'board_model.dart';

/// The app's languages, as the site names their folders (AppLanguage.name),
/// the board's own first: it is the one the user reads the draft in.
const kNewsLanguages = ['ko', 'ja', 'en', 'fr', 'zhHans'];

/// The files of the site the page is drawn with, and no others of it.
const kNewsSiteFiles = ['style.css', 'launch.js', 'picture-view.js'];

const _text = 'whats_new.md';
final _version = RegExp(r'^\d+\.\d+\.\d+$');
final _stamp = RegExp(r'^\d{8}-\d{6}$');
final _picture = RegExp(r'^[a-z0-9-]+\.(png|webp|jpg)$');

/// The line of a text that shows a picture: `![what it shows](name.png)`,
/// alone on it — as the site's `launch.js` reads it.
final kNewsPictureLine = RegExp(r'^\s*!\[[^\]]*\]\(([^)]*)\)\s*$');

/// The folder the drafts are in, beside [records].
Directory newsDirOf(File records) =>
    Directory('${records.parent.path}/news'.replaceAll('\\', '/'));

/// The card a version's news is told on.
String newsCardOf(String version) =>
    'whats-new-for-${version.replaceAll('.', '-')}';

/// A version's drafts: [draft] is the newest, [published] the one the user
/// chose, null till they do.
typedef NewsVersion = ({String version, String draft, String? published});

/// Every version that has a draft, the newest version first.
List<NewsVersion> newsVersions(Directory news) {
  if (!news.existsSync()) return const [];
  final out = <NewsVersion>[];
  for (final version in _namesIn(news, _version)) {
    final drafts = _namesIn(Directory('${news.path}/$version'), _stamp)..sort();
    if (drafts.isEmpty) continue;
    final chosen = File('${news.path}/$version/published');
    out.add((
      version: version,
      draft: drafts.last,
      published: chosen.existsSync() ? chosen.readAsStringSync().trim() : null,
    ));
  }
  List<int> parts(NewsVersion v) => v.version.split('.').map(int.parse).toList();
  return out..sort((a, b) {
    final (left, right) = (parts(a), parts(b));
    for (var i = 0; i < left.length; i++) {
      if (left[i] != right[i]) return right[i].compareTo(left[i]);
    }
    return 0;
  });
}

List<String> _namesIn(Directory dir, RegExp named) => [
  for (final entry in dir.listSync().whereType<Directory>())
    if (entry.uri.pathSegments.lastWhere((s) => s.isNotEmpty) case final name
        when named.hasMatch(name))
      name,
];

/// Makes the draft [body] names — `{version, draft}`, as the page drew it —
/// the one that goes up, and gives the line that says so on the version's
/// card. Null where there is no such draft.
Map<String, dynamic>? publishNews(
  Directory news,
  Map<String, dynamic> body,
  String now,
) {
  final (version, draft) = ('${body['version']}', '${body['draft']}');
  if (!_isDraft(news, version, draft)) return null;
  File('${news.path}/$version/published').writeAsStringSync('$draft\n');
  return {
    'kind': 'item',
    'id': newsCardOf(version),
    'at': '유저',
    'said': '「게시」 — $version 의 「새 기능」을 이 글과 그림 그대로',
    'note': '초안 news/$version/$draft',
    'ts': now,
  };
}

/// What the user wrote under the draft [body] names, as a line of the
/// version's card: the words, and which draft and language they were reading.
Map<String, dynamic>? newsWords(
  Directory news,
  Map<String, dynamic> body,
  String now,
) {
  final (version, draft) = ('${body['version']}', '${body['draft']}');
  final words = '${body['words'] ?? ''}'.trim();
  if (words.isEmpty || !_isDraft(news, version, draft)) return null;
  return {
    'kind': 'item',
    'id': newsCardOf(version),
    'at': '유저',
    'said': words,
    'note': '초안 news/$version/$draft · 보던 말 ${body['language']}',
    'ts': now,
  };
}

bool _isDraft(Directory news, String version, String draft) =>
    _version.hasMatch(version) &&
    _stamp.hasMatch(draft) &&
    Directory('${news.path}/$version/$draft').existsSync();

/// The file a `/news/…` address names, or null: the few files of the site,
/// and a draft's own texts and pictures. ⚠️Every part is asked for by the
/// shape it has, so no address climbs out of the two folders.
File? newsFileOf(Directory news, String path) {
  final file = switch (path.split('/').skip(2).toList()) {
    ['site', final name] when kNewsSiteFiles.contains(name) =>
      _siteFile(news, name),
    ['draft', final version, final stamp, final language, final name]
        when _version.hasMatch(version) &&
            _stamp.hasMatch(stamp) &&
            kNewsLanguages.contains(language) &&
            (name == _text || _picture.hasMatch(name)) =>
      File('${news.path}/$version/$stamp/$language/$name'),
    _ => null,
  };
  return file != null && file.existsSync() ? file : null;
}

File? _siteFile(Directory news, String name) {
  final where = File('${news.path}/.site');
  if (!where.existsSync()) return null;
  return File('${where.readAsStringSync().trim()}/$name');
}

/// Answers a GET under `/news`.
Future<void> answerNews(HttpRequest req, Directory news) async {
  final path = req.uri.path;
  req.response.headers.set('Cache-Control', 'no-store');
  if (path == '/news') {
    req.response
      ..headers.contentType = ContentType.html
      ..write(newsPage(newsVersions(news)));
  } else if (newsFileOf(news, path) case final file?) {
    req.response.headers.contentType = _typeOf(file.path);
    await req.response.addStream(file.openRead());
  } else {
    req.response.statusCode = HttpStatus.notFound;
  }
  await req.response.close();
}

ContentType _typeOf(String path) => switch (path.split('.').last) {
  'js' => ContentType('text', 'javascript', charset: 'utf-8'),
  'css' => ContentType('text', 'css', charset: 'utf-8'),
  'md' => ContentType('text', 'markdown', charset: 'utf-8'),
  'jpg' => ContentType('image', 'jpeg'),
  final kind => ContentType('image', kind),
};

/// The page: the site's updates page with the board's bar under it.
///
/// ⚠️The bar is the board's and looks it — everything above it is what goes
/// up, nothing of it is.
String newsPage(List<NewsVersion> versions) {
  final data = jsonEncode([
    for (final v in versions)
      {'version': v.version, 'draft': v.draft, 'published': v.published},
  ]).replaceAll('</', r'<\/');
  const named = {
    'ko': '한국어',
    'ja': '日本語',
    'en': 'EN',
    'fr': 'FR',
    'zhHans': '中文',
  };
  final languages = [
    for (final language in kNewsLanguages)
      '<button type="button" data-set-lang="$language">'
          '${named[language]}</button>',
  ].join();
  return '<!doctype html><html lang="ko"><head><meta charset="utf-8">'
      '<meta name="viewport" content="width=device-width,initial-scale=1">'
      '<title>새 기능 초안 — Anicel 보드</title>'
      '<link rel="stylesheet" href="/news/site/style.css">'
      '<style>$_newsCss</style></head><body>'
      '<div class="wrap wide"><header class="site-head">'
      '<div class="brand"><a class="wordmark" href="/">← 보드</a></div>'
      '<div class="lang-switch" role="group">$languages</div></header>'
      '<main><section style="border-top:0"><div class="updates">'
      '<ul class="build-rail" id="rail"></ul>'
      '<div class="prose build-shown" id="shown"></div>'
      '</div></section></main></div>'
      '<form class="news-bar" id="bar">'
      '<textarea id="words" rows="2" placeholder="고칠 말"></textarea>'
      '<button type="submit">보내기</button>'
      '<button type="button" id="publish">게시</button>'
      '<p id="told" role="status"></p></form>'
      '<script id="versions" type="application/json">$data</script>'
      '<script src="/news/site/launch.js"></script>'
      '<script src="/news/site/picture-view.js"></script>'
      '<script>$_newsJs</script></body></html>';
}

const _newsCss = '''
body{padding-bottom:9rem}
.news-bar{position:fixed;left:0;right:0;bottom:0;display:flex;flex-wrap:wrap;
  gap:.5rem;align-items:stretch;padding:.75rem max(1rem,calc(50vw - 29rem));
  background:#14161a;color:#e6e8ec;font-size:.95rem;line-height:1.5}
.news-bar textarea{flex:1 1 16rem;min-width:0;resize:none;font:inherit;
  padding:.4rem .6rem;border:1px solid #3a3f4a;border-radius:6px;
  background:#1c1f25;color:inherit}
.news-bar button{font:inherit;padding:0 1.25rem;min-height:2.75rem;
  border:1px solid #3a3f4a;border-radius:6px;background:#1c1f25;
  color:inherit;cursor:pointer}
.news-bar #publish{background:#e6e8ec;color:#14161a;font-weight:600}
.news-bar button:disabled{background:#1c1f25;color:#7d8491;cursor:default}
.news-bar p{flex:1 0 100%;margin:0;min-height:1.5em;color:#b9bfca}
''';

const _newsJs = r'''
const versions = JSON.parse(document.getElementById('versions').textContent);
const $ = (id) => document.getElementById(id);
const asked = new URLSearchParams(location.search).get('v');
const shown = versions.find((v) => v.version === asked) || versions[0];
const tagOf = (l) => (l === 'zhHans' ? 'zh-Hans' : l);
let language = 'ko';
const setLanguage = (l) => {
  language = l;
  document.documentElement.lang = tagOf(l);
  document.querySelectorAll('[data-set-lang]').forEach((b) =>
    b.setAttribute('aria-pressed', String(b.dataset.setLang === l)));
};
document.querySelectorAll('[data-set-lang]').forEach((b) =>
  b.addEventListener('click', () => setLanguage(b.dataset.setLang)));
setLanguage('ko');

const say = (text) => { $('told').textContent = text; };
const stampText = (s) => `${s.slice(4, 6)}-${s.slice(6, 8)} ${s.slice(9, 11)}:${s.slice(11, 13)}`;
const standing = () => {
  const up = shown && shown.published === shown.draft;
  $('publish').disabled = !shown || up;
  say(!shown ? '' : up
    ? `이 초안으로 게시하기로 정했습니다 (${stampText(shown.draft)} 초안)`
    : shown.published
    ? `${stampText(shown.draft)} 초안 — 앞서 게시로 정한 것은 ${stampText(shown.published)} 초안`
    : `${stampText(shown.draft)} 초안`);
};

$('rail').innerHTML = versions.map((v) =>
  `<li><a href="/news?v=${v.version}"${v === shown ? ' aria-current="page"' : ''}>` +
  `<b>${v.version}</b><small>${stampText(v.draft)}</small></a></li>`).join('');

const draw = async () => {
  if (!shown) { $('shown').innerHTML = '<p>초안이 없습니다.</p>'; return; }
  const kit = window.AnicelLaunch;
  if (!kit) { $('shown').innerHTML = '<p>사이트의 파일을 읽지 못했습니다 (news/.site).</p>'; return; }
  const at = (l) => `/news/draft/${shown.version}/${shown.draft}/${l}/`;
  const texts = await Promise.all(kit.LANGS.map((l) => kit.fetchText(`${at(l)}whats_new.md`)));
  $('shown').innerHTML = `<h2>${shown.version}</h2>` + kit.LANGS.map((l, i) =>
    `<div data-lang="${l}">${texts[i] ? kit.render(texts[i], at(l)) : ''}</div>`).join('');
  window.AnicelPictureView.watch('.build-shown .pictures img');
};

const post = async (path, body) => {
  try {
    const r = await fetch(path, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ version: shown.version, draft: shown.draft, ...body }),
    });
    if (r.ok) return true;
    say(`보드가 ${r.status} 로 답했습니다 — 적히지 않았습니다.`);
  } catch (_) { say('보드 서버에 닿지 못했습니다 — 적히지 않았습니다.'); }
  return false;
};
$('bar').addEventListener('submit', async (e) => {
  e.preventDefault();
  const words = $('words').value.trim();
  if (!shown || !words) return;
  if (await post('/news/words', { words, language })) {
    $('words').value = '';
    say('보냈습니다 — 고친 초안이 올라오면 여기에 보입니다.');
  }
});
$('publish').addEventListener('click', async () => {
  if ($('words').value.trim()) {
    say('고칠 말이 남아 있습니다 — 보내거나 지운 뒤에 게시할 수 있습니다.');
    return;
  }
  if (await post('/news/publish', {})) { shown.published = shown.draft; standing(); }
});
standing();
draw();
''';

/// Why [from] cannot be [version]'s draft, or null with the files it is made
/// of: where each goes under the draft's folder, and where it is now.
({String? refusal, Map<String, File> files}) newsDraftOf(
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
      final name = kNewsPictureLine.firstMatch(line)?[1];
      if (name == null) continue;
      if (!_picture.hasMatch(name)) return no('$language — 그림 이름이 아닙니다: $name');
      final picture = find(language, name);
      if (picture == null) return no('$language/$name 그림이 없습니다');
      files['$language/$name'] = picture;
    }
  }
  return (refusal: null, files: files);
}

/// `20261220-081530`: the folder's name, which sorts as time does.
String newsStamp(DateTime now) {
  String two(int n) => '$n'.padLeft(2, '0');
  return '${now.year}${two(now.month)}${two(now.day)}-'
      '${two(now.hour)}${two(now.minute)}${two(now.second)}';
}

/// Puts [version]'s draft of [now] beside [records] and gives its folder, or
/// says why not. ⚠️Made under another name and then named: the page never
/// finds half of one.
({String? refusal, String folder}) putNewsDraft(
  File records,
  String version,
  List<Directory> from,
  DateTime now,
) {
  final draft = newsDraftOf(version, from);
  if (draft.refusal != null) return (refusal: draft.refusal, folder: '');
  final card = newsCardOf(version);
  if (!readBoard(records).any((c) => c.id == card)) {
    return (refusal: 'board_news: 보드에 카드 $card 가 없습니다', folder: '');
  }
  final folder = '${newsDirOf(records).path}/$version/${newsStamp(now)}';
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
