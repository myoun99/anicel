// THE BOARD'S DOOR — where the server listens, whom it lets in, and how a
// tool on another machine reaches it.
//
// 유저 2026-10-07 (card the-board-is-one-server-for-both-machines; 답 「집
// 네트워크에서 보드 서버를 연다」, 「서피스는 집에서만 쓸거야. 컴은 랜선
// 서피스들은 같은 모뎀?에서 흘러오는 와이파이」): a second machine does the
// work on another account, so no session message reaches it, and it holds no
// copy of the records. The board stays ONE file on ONE machine, and the
// server is the way in — for reading it, and for writing to it.
//
// ⛔OPEN AND UNLOCKED IS NOT A STATE THIS FILE CAN SPELL. Until this change
// the server had no authentication at all, which was sound only because it
// listened on loopback. A door to the network exists as a value only together
// with its secret ([LanDoor]), and [doorAsked] makes one only from a secret
// long enough to be one — so there is no order of flags, edits or restarts
// in which the board listens beyond this machine without asking who is
// there.
import 'dart:convert';
import 'dart:io';

/// Where the board listens.
sealed class BoardDoor {
  const BoardDoor();
}

/// This machine only — how the board was served from its first day.
final class LoopbackDoor extends BoardDoor {
  const LoopbackDoor();
}

/// The home network. Whoever is not this machine shows [secret] with every
/// request.
final class LanDoor extends BoardDoor {
  const LanDoor(this.secret);

  final String secret;
}

/// A secret shorter than this is a word, not a secret: 32 hex digits are 128
/// bits, past guessing on a network that lets four machines in.
const kDoorSecretLength = 32;

/// The cookie a browser keeps the secret in once it has shown it.
const kDoorCookie = 'board';

/// The door a launch asked for.
///
/// ⚠️A launch that asks for the network and cannot be given it gets the
/// LOOPBACK door and a [complaint] — never no board. The machine the board
/// lives on goes on working, and what stays shut is the part that needed the
/// secret: failing closed for the network and open for this machine.
({BoardDoor door, String? complaint}) doorAsked(
  String? openTo,
  String? secretFile, {
  String? Function(String path)? read,
}) {
  if (openTo == null) return (door: const LoopbackDoor(), complaint: null);
  if (openTo != 'lan') {
    return (
      door: const LoopbackDoor(),
      complaint: '--open-to 는 lan 하나만 압니다(받은 것: $openTo) — '
          '이 기계에서만 엽니다.',
    );
  }
  final readFile = read ??
      (path) {
        final file = File(path);
        return file.existsSync() ? file.readAsStringSync() : null;
      };
  final secret = secretFile == null ? null : readFile(secretFile)?.trim();
  if (secret == null || secret.length < kDoorSecretLength) {
    return (
      door: const LoopbackDoor(),
      complaint: '--open-to lan 은 --token-file 의 비밀값이 있어야 합니다'
          '($kDoorSecretLength자 이상 — ${secretFile ?? '경로 없음'}) — '
          '이 기계에서만 엽니다.',
    );
  }
  return (door: LanDoor(secret), complaint: null);
}

/// The addresses a server behind [door] listens on: every interface of this
/// machine for the network door, loopback alone for the other — the first is
/// the door, the rest only this machine's other spelling of itself.
///
/// 🧪IPv6 LOOPBACK TOO (10-19, card the-board-answers-from-memory): this
/// machine resolves `localhost` to `::1` first, and nothing listened there,
/// so a browser waited on it 300ms before it tried `127.0.0.1` — 309ms of
/// connecting before a 58ms answer, on every new connection, and the page
/// polls nothing, so a submit after two quiet minutes opened one.
/// ⛔Not every IPv6 interface for the network door: the home network was let
/// in over IPv4 (유저 10-07), and `::1` reaches no other machine.
List<InternetAddress> doorListensOn(BoardDoor door) => switch (door) {
  LoopbackDoor() => [
    InternetAddress.loopbackIPv4,
    InternetAddress.loopbackIPv6,
  ],
  LanDoor() => [InternetAddress.anyIPv4, InternetAddress.loopbackIPv6],
};

/// The one value a header says — or, when it was sent more than once with
/// different values, what no page and no tool says, so it is refused rather
/// than guessed at.
///
/// 🚨`HttpHeaders.value` THROWS when a header arrives twice. The door read
/// `Origin` and `Sec-Fetch-Site` with it before it looked at anything else,
/// so a request that repeated one never reached a 401 or a 403: it fell into
/// the loop's catch-all and the phone was told only 「500」 (유저 2026-10-09,
/// from the phone, with the right secret typed). A proxy or a VPN on the way
/// is enough to repeat a header, and none of them is the secret's fault.
///
/// The same value twice is one value. Different values are joined — a string
/// that equals no address and no `same-origin`, so [asksFromTheBoardItself]
/// says no to it and the door answers 403, which the page can name.
String? oneValueOf(List<String>? values) {
  if (values == null || values.isEmpty) return null;
  final distinct = values.toSet();
  return distinct.length == 1 ? distinct.single : values.join(', ');
}

/// Whether a write is asked by a tool or by the board's own page — and not
/// by a page of some OTHER site, open in a browser that can reach the board.
///
/// 🚨A browser sends a simple POST across sites without asking anybody, and
/// from the machine the board is on it arrives as that machine's own
/// request: no secret is asked of it. Until 2026-10-07 the server answered
/// it like any other (🧪measured that day: a POST naming
/// `Origin: https://example.com` got 200), so any page open in the browser
/// of that machine could have written records — it could not read the
/// answer, and did not need to.
///
/// A browser says where a request comes from, and a tool says nothing:
///  · [fetchSite] (`Sec-Fetch-Site`) — `same-origin` is the board's page,
///    `none` is the person at the address bar. Anything else is another
///    site, a neighbour on another port of this host included.
///  · [origin] — when the browser sent no `Sec-Fetch-Site`, this has to be
///    the very address the request was made to ([host]).
///  · neither — not a browser's cross-site request. `curl`, `board_say`.
bool asksFromTheBoardItself({
  required String? fetchSite,
  required String? origin,
  required String? host,
}) {
  if (fetchSite != null) {
    return fetchSite == 'same-origin' || fetchSite == 'none';
  }
  if (origin == null) return true;
  return host != null &&
      (origin == 'http://$host' || origin == 'https://$host');
}

/// Whether a request may come in.
///
/// This machine always may — it is the one the records file is on, and a
/// process here can read that file without asking anyone. Everybody else
/// comes through a [LanDoor], showing its secret.
bool doorAdmits(
  BoardDoor door, {
  required bool fromThisMachine,
  required String? shown,
}) {
  if (fromThisMachine) return true;
  return switch (door) {
    LoopbackDoor() => false,
    LanDoor(:final secret) => shown != null && sameSecret(shown, secret),
  };
}

/// [a] == [b], taking as long for a near miss as for a far one.
bool sameSecret(String a, String b) {
  final x = utf8.encode(a);
  final y = utf8.encode(b);
  var differs = x.length ^ y.length;
  for (var i = 0; i < y.length; i++) {
    differs |= (i < x.length ? x[i] : 0) ^ y[i];
  }
  return differs == 0;
}

/// The secret a request shows: a tool sends it as a bearer, a browser as the
/// cookie the server gave it.
String? secretShown(HttpRequest request) {
  final bearer = oneValueOf(request.headers[HttpHeaders.authorizationHeader]);
  if (bearer != null && bearer.startsWith('Bearer ')) {
    return bearer.substring('Bearer '.length).trim();
  }
  for (final cookie in request.cookies) {
    if (cookie.name == kDoorCookie) return cookie.value;
  }
  return null;
}

/// The cookie that lets a browser back in for a year without typing again.
///
/// 🗣️`Lax`, not `Strict` (2026-10-09, from the phone — an iPhone's Chrome):
/// the door was shown to a browser that held the key, and its next POST
/// carried that key. That is what a `Strict` cookie does to a page opened from
/// another app or a link: it stays home for that navigation and goes with the
/// page's own requests after it. ⚠️This is the reading that fits, not one
/// that was seen — the door now notes whether a cookie came with the request
/// it turned away. What `Lax` gives up is small: a page of another site that
/// sends the browser here by a link gets the board's READ-ONLY pages, as
/// itself, and cannot read them; every write is a POST, and `Lax` withholds
/// the cookie from a cross-site POST just as `Strict` did (and the server
/// refuses it besides — [asksFromTheBoardItself]).
Cookie doorCookie(String secret) => Cookie(kDoorCookie, secret)
  ..httpOnly = true
  ..path = '/'
  ..sameSite = SameSite.lax
  ..maxAge = 60 * 60 * 24 * 365;

/// [text] with the door's secret taken out of it.
///
/// 🚨An exception's message carries the text it choked on: the failure log's
/// first line on 2026-10-09 held the secret itself, because a JSON parser
/// was handed the body of `/enter` and quoted it back. A log that exists to
/// be read, and sent to whoever helps, must not be a second place the key
/// lives.
String withoutSecret(BoardDoor door, String text) => switch (door) {
  LoopbackDoor() => text,
  LanDoor(:final secret) => text.replaceAll(secret, '<secret>'),
};

// ─────────────────────────────────────────── the other side of the door

/// What a tool was pointed at: this machine's records file, or the server of
/// the machine that holds it.
sealed class BoardPlace {
  const BoardPlace();
}

final class BoardFile extends BoardPlace {
  const BoardFile(this.path);

  final String path;
}

final class BoardServer extends BoardPlace {
  const BoardServer(this.base, {this.secret});

  final Uri base;

  /// Null when the tool was given none — which is right on the machine the
  /// server runs on, and a 401 anywhere else.
  final String? secret;
}

/// The variable that names the file a tool reads the door's secret from.
///
/// ⚠️The FILE's name, not the secret: an environment is printed, logged and
/// inherited, and a command line is written into a transcript.
const kDoorSecretFileVariable = 'ANICEL_BOARD_TOKEN_FILE';

/// [said] as a place: an address is a server, anything else a records file.
BoardPlace boardPlaceOf(
  String said, {
  Map<String, String>? environment,
  String? Function(String path)? read,
}) {
  if (!said.startsWith('http://') && !said.startsWith('https://')) {
    return BoardFile(said);
  }
  final readFile = read ??
      (path) {
        final file = File(path);
        return file.existsSync() ? file.readAsStringSync() : null;
      };
  final named = (environment ?? Platform.environment)[kDoorSecretFileVariable];
  final secret = named == null ? null : readFile(named)?.trim();
  return BoardServer(
    Uri.parse(said),
    secret: secret == null || secret.isEmpty ? null : secret,
  );
}

/// What the server answered. [status] 0 is 「nobody answered」 and [body]
/// then says why.
typedef BoardAnswer = ({int status, String body});

/// One request to the board's server, answered whole.
Future<BoardAnswer> askBoard(
  BoardServer server,
  String method,
  String pathAndQuery, {
  String? body,
}) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 5);
  try {
    final request = await client.openUrl(
      method,
      server.base.resolve(pathAndQuery),
    );
    final secret = server.secret;
    if (secret != null) {
      request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $secret');
    }
    if (body != null) {
      request.headers.contentType = ContentType(
        'text',
        'plain',
        charset: 'utf-8',
      );
      request.add(utf8.encode(body));
    }
    final response = await request.close();
    final text = await utf8.decoder.bind(response).join();
    return (status: response.statusCode, body: text);
  } on Object catch (e) {
    return (status: 0, body: '보드 서버에 닿지 못했습니다(${server.base}) — $e');
  } finally {
    client.close(force: true);
  }
}

/// The port a board's server listens on when it is given none.
const kBoardPort = 4321;

/// The question [boardCheckOf] asks a server about the records in [path],
/// with the PRs the asker knows to be open. ⚠️A route of its own, not a word
/// more on `/api/check`: a server built before it answers that there is no
/// such page, where `/api/check` would answer for whatever board it holds.
String checkOfFile(String path, {Set<int>? openPrs}) => Uri(
  path: '/api/check-of',
  queryParameters: {
    'records': path,
    if (openPrs != null) 'open': openPrs.join(' '),
  },
).toString();

/// What to tell the person when the server would not let a tool in.
String turnedAwayAdvice(BoardServer server) => server.secret == null
    ? '이 기계가 아닌 곳에서는 비밀값이 있어야 합니다 — '
          '$kDoorSecretFileVariable 가 비밀값 파일을 가리키게 하세요.'
    : '서버가 이 비밀값을 받지 않았습니다 — 본진의 값이 바뀌었는지 보세요.';

// ──────────────────────────────────────────────────── who is asking

/// The variable that names this machine's board folder: its flags, and on
/// the machine that holds the board, the records.
const kBoardFolderVariable = 'ANICEL_BOARD_FOLDER';

/// The variable Claude Code hands every command of a session: that
/// session's id. A hook is handed the same id in its payload.
const kSessionIdVariable = 'CLAUDE_CODE_SESSION_ID';

/// The folder, inside a machine's board folder, where each of its sessions
/// keeps the 담당 it answers to — one file a session, named by its id.
const kSessionNamesFolder = '.session-names';

/// Where THIS session's 담당 is kept, or null when the environment does not
/// say which machine folder or which session this is.
///
/// 유저 2026-10-07 (the-board-is-one-server-for-both-machines-Q2): a letter
/// is left for a 담당, and a session is shown the ones left for its own. Which
/// 담당 a session answers to is a fact of the machine it runs on — nothing
/// in a session's id says it, and two machines hold different sessions — so
/// it is kept with that machine's flags and never on the board.
String? sessionNameFile(Map<String, String> environment) {
  final folder = environment[kBoardFolderVariable]?.trim() ?? '';
  final session = environment[kSessionIdVariable]?.trim() ?? '';
  if (folder.isEmpty || session.isEmpty) return null;
  return '${folder.replaceAll('\\', '/')}/$kSessionNamesFolder/$session';
}

/// The 담당 this session registered (`tool/board_me.dart`), or null.
String? sessionNameOf(
  Map<String, String> environment, {
  String? Function(String path)? read,
}) {
  final path = sessionNameFile(environment);
  if (path == null) return null;
  final readFile = read ??
      (path) {
        final file = File(path);
        return file.existsSync() ? file.readAsStringSync() : null;
      };
  final name = readFile(path)?.trim() ?? '';
  return name.isEmpty ? null : name;
}
