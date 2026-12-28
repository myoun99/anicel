import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../helpers/lane_script.dart';

/// 유저 2026-10-07: 「작업을 노트북이 해줫으면 한단거지」, and on how its
/// branches reach this machine: 「브랜치는 깃 랩 미러로하고」 (cards
/// work-runs-on-the-surface-too, a-lane-arrives-from-another-machine). A
/// clone that names itself (`git config anicel.machine …`) is an AWAY
/// machine: it cuts lanes, sends them, and lands nothing; the machine that
/// holds the trunk receives them and lands them through every gate.
///
/// ⚠️These pin WHERE the script asks and refuses — the suite spawns no
/// process (tests_do_not_race_the_code_test). What it DOES was run by hand
/// that day in scratch repositories (a bare mirror, a trunk clone, an away
/// clone; stand-in `flutter` and `dart`): an away lane is cut under the
/// machine's name · `land` refuses there · a backup copy is not an offer ·
/// `send` refuses a lane that is not on top of the trunk and offers one that
/// is (↩️2026-10-08: it offers the lane as it stands, with the stamp of its
/// gates — the trunk's machine rebases where it must and measures ONCE;
/// run by hand again that day, `a_land_takes_only_what_its_gates_measured`
/// says how) · the trunk's machine lists, receives and lands it, and offer
/// and copy
/// leave the mirror · the away `sync` lets go of the landed lane, keeps one
/// that grew since it was sent, and refuses a master that holds a commit of
/// its own · neither machine pushes the other's lanes · an offer that left
/// without landing keeps its lane · a lane the trunk rebased is still known
/// to have landed. Two faults were found that way and a third by reading,
/// before any machine used it; all three are pinned below by name.
void main() {
  final lane = LaneScript(File('tool/lane.sh').readAsStringSync());
  int at(List<String> code, String text) =>
      code.indexWhere((line) => line.contains(text));

  group('nothing lands on an away machine', () {
    test('🚨`land` refuses there before it touches anything', () {
      final land = lane.codeOf('cmd_land');
      final refuses = at(land, 'away && die');
      expect(refuses, isNot(-1));
      expect(
        [
          for (final line in land.take(refuses))
            if (line.contains('git ') || line.contains('flutter ')) line,
        ],
        isEmpty,
        reason: 'no git and no gate comes before the refusal',
      );
      expect(refuses, lessThan(at(land, r'rebase "$TRUNK"')));
    });

    test('🚨it never pushes master: the push of the trunk returns first', () {
      final push = lane.codeOf('mirror_trunk');
      final returns = at(push, 'away && return 0');
      expect(returns, isNot(-1));
      expect(returns, lessThan(at(push, 'push')));
      expect(returns, lessThan(at(push, 'mirroring')), reason: 'nor says so');
    });
  });

  group('the trunk\'s machine never takes master from the mirror', () {
    test('🚨master is fetched in ONE function, and that one refuses on the '
        'trunk\'s machine before anything else', () {
      expect(lane.functions, contains('cmd_sync'), reason: 'LIVENESS');
      final fetchers = [
        for (final function in lane.functions)
          if (lane
              .codeOf(function)
              .any((l) => l.contains('fetch') && l.contains(r'"$TRUNK"')))
            function,
      ];
      expect(fetchers, ['cmd_sync']);

      final sync = lane.codeOf('cmd_sync');
      final refuses = at(sync, 'away || die');
      expect(refuses, isNot(-1));
      expect(
        [
          for (final line in sync.take(refuses))
            if (line.contains('git ')) line,
        ],
        isEmpty,
      );
    });

    test('🚨`receive` takes the ONE lane that was offered — into a lane of '
        'that name, and nothing else comes with it', () {
      final receive = lane.codeOf('cmd_receive');
      final fetches = [
        for (final line in receive)
          if (line.contains('fetch') || line.contains('refs/heads/')) line,
      ].join(' ');
      expect(
        fetches,
        contains(r'"refs/heads/sent/$name:refs/heads/work/$name"'),
      );
      expect(receive.join('\n'), isNot(contains(r'"$TRUNK"')));
      expect(at(receive, 'away && die'), isNot(-1));
      expect(at(receive, 'away && die'), lessThan(at(receive, 'fetch')));
    });

    test('🚨`receive` clears whatever stamp that name had here BEFORE it '
        'takes the one that was sent — a lane that arrives without one '
        'arrives unmeasured', () {
      final receive = lane.codeOf('cmd_receive');
      final offer = at(
        receive,
        r'"refs/heads/sent/$name:refs/heads/work/$name"',
      );
      final cleared = at(receive, r'update-ref -d "$(gate_ref "$name")"');
      final taken = at(
        receive,
        r'"+refs/heads/gated/$name:$(gate_ref "$name")"',
      );
      expect([offer, cleared, taken], everyElement(isNot(-1)));
      expect(offer, lessThan(cleared));
      expect(cleared, lessThan(taken));
      expect(taken, lessThan(at(receive, 'worktree add')));
      expect(
        receive[taken],
        contains('|| true'),
        reason: 'a lane sent without a stamp is still received',
      );
    });
  });

  group('sync', () {
    test('🚨a master that is AHEAD of the trunk is refused before the merge '
        '— the merge itself calls that 「already up to date」 (found running '
        'it, 2026-10-07)', () {
      final sync = lane.codeOf('cmd_sync');
      final asked = at(sync, r'merge-base --is-ancestor "$TRUNK" FETCH_HEAD');
      final merged = at(sync, 'merge --ff-only FETCH_HEAD');
      expect(asked, isNot(-1));
      expect(merged, isNot(-1));
      expect(asked, lessThan(merged));
      expect(at(sync, 'fetch'), lessThan(asked));
    });

    test('it lets go of what landed, after the trunk is taken', () {
      final sync = lane.codeOf('cmd_sync');
      expect(
        at(sync, 'landed_lanes_leave'),
        greaterThan(at(sync, 'merge --ff-only FETCH_HEAD')),
      );
    });

    test('🚨the offers are asked BEFORE the trunk is fetched — a land that '
        'falls between the two is then a lane the fetched trunk holds, not '
        'one nobody took (card '
        'a-lane-landed-during-a-sync-is-kept-as-turned-down, 2026-10-08)', () {
      // 🧪Run by hand in scratch repositories that day, with a `git` that
      // finished the trunk's land inside the away sync: asked after the
      // fetch, a land landing between them left the lane 「turned down」
      // for good; asked before it, the lane was let go in that sync or the
      // next, whichever side of the asking the land fell.
      final sync = lane.codeOf('cmd_sync');
      final asked = at(sync, r'offers="$(offers_here)" && asked=1');
      final fetched = at(sync, r'fetch --quiet "$MIRROR" "$TRUNK"');
      expect([asked, fetched], everyElement(isNot(-1)));
      expect(asked, lessThan(fetched));
      expect(at(sync, 'away || die'), lessThan(asked));
      expect(
        sync.join('\n'),
        contains(r'[ -z "$asked" ] || landed_lanes_leave "$offers"'),
        reason: 'what it lets go of is judged by what was asked THEN',
      );
    });
  });

  group('a lane that landed leaves the machine that sent it', () {
    late final leave = lane.codeOf('landed_lanes_leave');

    test('🚨only on the mirror\'s own word: a mirror that cannot be asked '
        'drops nothing', () {
      final offers = lane.codeOf('offers_here').join('\n');
      expect(offers, contains('ls-remote'));
      expect(
        offers,
        contains(r'"refs/heads/sent/$MACHINE/*"'),
        reason: 'it asks after the OFFERS, and only this machine\'s',
      );
      expect(offers, contains('mirror_git ls-remote'));
      final sync = lane.codeOf('cmd_sync');
      expect(
        sync.join('\n'),
        contains(r'[ -z "$asked" ] || landed_lanes_leave "$offers"'),
        reason: 'unasked, nothing is looked at — let alone dropped',
      );
      expect(
        leave.join('\n'),
        isNot(contains('ls-remote')),
        reason: 'ONE asking, the one `sync` made before it took the trunk',
      );
      expect(leave.join('\n'), contains(r'local offers="$1"'));
    });

    test('🚨「the offer is gone」 is not 「it landed」: the trunk is asked '
        'first, and a lane it does not hold is KEPT — an offer also leaves '
        'by being taken back or turned down, and that lane\'s work is '
        'nowhere else (read 2026-10-07, before any machine used it)', () {
      final asked = at(leave, r'if ! trunk_holds "$sent"; then');
      final held = at(leave, 'elif');
      final drop = at(leave, 'cmd_drop');
      expect([asked, held, drop], everyElement(isNot(-1)));
      expect(asked, lessThan(held));
      expect(drop, greaterThan(held), reason: 'no drop where it is not held');
    });

    test('🚨…and 「the trunk does not hold it」 is not 「it was turned down」: '
        'such a lane stays ASKED ABOUT, and is told of once for the commit '
        'that was sent (card a-lane-landed-during-a-sync-is-kept-as-turned-'
        'down, 2026-10-08)', () {
      // ↩️Until that day this branch unset `sent` — 「the kept lane stops
      // being asked about」 — and a lane that had landed while the mirror's
      // trunk lagged was kept for ever, under a warning that sent its
      // author looking. 🧪Run by hand that day: the warning came once, the
      // next sync said nothing, and the sync after the trunk reached the
      // mirror let the lane go.
      final asked = at(leave, r'if ! trunk_holds "$sent"; then');
      final held = at(leave, 'elif');
      final unheld = leave.sublist(asked, held);
      expect(
        unheld.join('\n'),
        isNot(contains('config --unset')),
        reason: 'it is asked about again at the next sync',
      );
      final told = unheld.indexWhere(
        (l) => l.contains(r'config --get "branch.$ref.unheld"'),
      );
      expect(told, isNot(-1));
      expect(unheld[told], contains(r'= "$sent" ]'));
      expect(unheld[told + 1].trim(), '&& continue');
      final noted = unheld.indexWhere(
        (l) => l.contains(r'config "branch.$ref.unheld" "$sent"'),
      );
      final said = unheld.indexWhere((l) => l.contains('echo'));
      expect(noted, greaterThan(told + 1));
      expect(said, greaterThan(noted), reason: 'said after it is noted');
    });

    test('🚨whether the trunk holds a lane is asked by PATCH — `land` '
        'rebases, so what landed carries other hashes than what was sent',
        () {
      final holds = lane.codeOf('trunk_holds').join('\n');
      expect(holds, contains(r'cherry "$TRUNK" "$1"'));
      expect(holds, contains("! printf '%s\\n' \"\$missing\" | grep -q '^+'"));
      expect(holds, contains('|| return 1'), reason: 'unasked is not held');
    });

    test('🚨a lane that grew since it was sent is KEPT: it is dropped only '
        'when its tip is still what was sent', () {
      final same = at(leave, r'rev-parse "$ref")" = "$sent"');
      final drop = at(leave, 'cmd_drop');
      final other = leave.indexWhere((line) => line.trim() == 'else');
      expect([same, other], everyElement(isNot(-1)));
      expect(leave[same], contains('elif'));
      expect(drop, inExclusiveRange(same, other));
      expect(
        leave.sublist(other).join('\n'),
        contains('config --unset'),
        reason: 'the kept lane stops being asked about, and says why',
      );
    });

    test('🚨its WORKTREE is asked before it is let go: a lane whose commits '
        'landed is kept while it holds work nobody committed — through the '
        'check a land asks, new files and all', () {
      // 2026-10-08, the second machine: a session kept working in a lane it
      // had sent, uncommitted; the lane landed, ANOTHER session's `open` ran
      // this, and two files went with the worktree — the tip only says no
      // COMMIT was added (card
      // a-landed-lane-is-dropped-with-its-uncommitted-work).
      final same = at(leave, r'rev-parse "$ref")" = "$sent"');
      final where = at(leave, r'p="$(lane_path "$name")"');
      final asked = at(
        leave,
        r'if [ -f "$p/.git" ] && ! lane_is_clean "$p"; then',
      );
      final drop = at(leave, 'cmd_drop');
      expect([same, where, asked, drop], everyElement(isNot(-1)));
      expect(where, inExclusiveRange(same, asked));
      expect(asked, lessThan(drop));
      final kept = leave.sublist(asked, drop);
      expect(
        kept.any((line) => line.trim() == 'continue'),
        isTrue,
        reason: 'a lane that holds something is passed over, not dropped',
      );
      expect(
        kept.join('\n'),
        isNot(contains('config --unset')),
        reason: 'and it stays asked about — clean, it is let go at the next '
            'sync; committed, it is 「has commits since」',
      );
    });

    test('a lane that was never sent is not asked about at all', () {
      final sent = at(leave, r'config --get "branch.$ref.sent"');
      expect(sent, isNot(-1));
      expect(leave[sent], contains('|| continue'));
      expect(sent, lessThan(at(leave, 'cmd_drop')));
    });
  });

  group('send', () {
    late final send = lane.codeOf('cmd_send');

    test('🚨what is offered is the lane as it stands: clean, then the push '
        '— it takes no trunk and asks for no place on it', () {
      // ↩️Until 2026-10-08 a lane had to sit on top of the trunk as the
      // mirror had it at that moment, and `send` took the trunk first to
      // ask (「what is offered is what was measured」). The trunk moves
      // some thirty times a day, so the author rebased and measured again
      // just to be allowed to send — and the trunk's machine did both once
      // more. 유저 2026-10-08, as the 관제 session wrote it down: 「다
      // 권하는대로 하자. 낭비없애자고」 (card a-sent-lane-is-gated-once).
      final clean = at(send, r'lane_is_clean "$p" || die');
      final pushed = at(send, 'push --quiet');
      expect([clean, pushed], everyElement(isNot(-1)));
      expect(clean, lessThan(pushed));
      final all = send.join('\n');
      expect(all, isNot(contains('cmd_sync')));
      expect(all, isNot(contains('merge-base')));
      expect(all, isNot(contains(r'"$TRUNK"')));
      expect(
        all,
        isNot(contains('rebase "')),
        reason: 'nor does it rebase for the author — the lane is rebased '
            'where it lands, as every lane is',
      );
    });

    test('🚨the stamp of its gates travels with the offer only when it '
        'names the very commit offered — and a stamp of an earlier one '
        'leaves the mirror', () {
      final stamped = at(send, 'local stamped=');
      expect(stamped, isNot(-1));
      expect(send[stamped], contains(r'[ "$(gated_at "$name")" = "$head" ]'));
      final pushed = at(send, 'push --quiet');
      expect(stamped, lessThan(pushed));
      final offer = send.sublist(pushed).join('\n');
      expect(
        offer,
        contains(
          r'${stamped:+"+$(gate_ref "$name"):refs/heads/gated/$name"}',
        ),
      );
      final unstamped = at(send, r'[ -n "$stamped" ] || mirror_git');
      expect(unstamped, greaterThan(pushed));
      expect(
        send.sublist(unstamped, unstamped + 2).join('\n'),
        contains(r'--delete "gated/$name"'),
      );
    });

    test('🚨it writes the OFFER — sent/…, never the copy — and notes what '
        'was offered', () {
      final all = send.join('\n');
      expect(
        all,
        contains(r'"+refs/heads/work/$name:refs/heads/sent/$name"'),
      );
      expect(all, isNot(contains(r':refs/heads/work/$name"')));
      expect(
        at(send, r'config "branch.work/$name.sent"'),
        greaterThan(at(send, 'push --quiet')),
      );
      expect(at(send, 'away || die'), lessThan(at(send, 'push --quiet')));
    });
  });

  group('a copy is not an offer', () {
    test('🚨`incoming` reads the offers and never the copies (a backup of a '
        'half-done lane looked like one waiting to land — found running it, '
        '2026-10-07)', () {
      final incoming = lane.codeOf('cmd_incoming').join('\n');
      expect(incoming, contains("'refs/heads/sent/*/*'"));
      expect(incoming, isNot(contains('refs/heads/work/*')));
    });

    test('🚨each machine backs up its own lanes and nobody else\'s', () {
      final backup = lane.codeOf('cmd_backup');
      final all = backup.join('\n');
      final awayPush = at(
        backup,
        r'"+refs/heads/work/$MACHINE/*:refs/heads/work/$MACHINE/*"',
      );
      final awayDone = backup.indexWhere(
        (line) => line.trim() == 'return 0',
        awayPush,
      );
      final homeList = at(backup, "'refs/heads/work/*')");
      expect([awayPush, awayDone, homeList], everyElement(isNot(-1)));
      expect(awayDone, lessThan(homeList), reason: 'away never reaches it');
      expect(
        all,
        isNot(contains("'+refs/heads/work/*:refs/heads/work/*'")),
        reason: 'a `*` in a push refspec crosses the slash and would push '
            'the lanes this machine only received',
      );
      expect(all, isNot(contains('refs/heads/sent/')), reason: 'nor offers');
    });

    test('🚨an away backup takes the trunk before it copies — whether a '
        'lane landed is asked of THIS machine\'s master, which has to be the '
        'trunk\'s first', () {
      final backup = lane.codeOf('cmd_backup');
      final synced = at(backup, '(cmd_sync) || true');
      expect(synced, isNot(-1));
      expect(
        synced,
        lessThan(at(backup, r'"+refs/heads/work/$MACHINE/*:')),
      );
      expect(
        backup.join('\n'),
        isNot(contains('landed_lanes_leave')),
        reason: 'the sweep runs inside sync, after the trunk is taken — a '
            'second call here would ask a stale master',
      );
    });

    test('🚨an offer is taken back from the machine that made it, and only '
        'the offer goes', () {
      final unsend = lane.codeOf('cmd_unsend');
      final all = unsend.join('\n');
      expect(at(unsend, 'away || die'), isNot(-1));
      expect(at(unsend, 'away || die'), lessThan(at(unsend, 'push')));
      expect(all, contains(r'--delete "sent/$name"'));
      expect(
        all,
        contains(r'--delete "gated/$name"'),
        reason: 'the stamp that went with the offer leaves with it',
      );
      expect(all, isNot(contains('"work/')), reason: 'the lane stays');
      expect(
        all,
        isNot(contains('update-ref')),
        reason: 'and so does this machine\'s own stamp',
      );
      expect(all, isNot(contains('cmd_drop')));
      expect(
        at(unsend, r'config --unset "branch.work/$name.sent"'),
        greaterThan(at(unsend, '--delete')),
        reason: 'and it stops being asked about',
      );
    });

    test('🚨a landed lane leaves the mirror — its offer, its stamp and its '
        'copy — after the merge, and without asking for a login', () {
      final command = lane.codeOf('cmd_land');
      expect(
        at(command, r'lanes_landed "$name"'),
        greaterThan(at(command, 'merge --ff-only')),
        reason: 'what follows the merge is the one function a bundle runs '
            'too (A BUNDLE)',
      );
      final land = lane.codeOf('lanes_landed');
      final mirrored = land.indexWhere((line) => line.trim() == 'mirror_trunk');
      expect(mirrored, isNot(-1));
      expect(
        at(land, r'TO_CLEAR+=("$@")'),
        greaterThan(mirrored),
        reason: '🚨the trunk reaches the mirror BEFORE the offer leaves it: '
            'the machine that sent the lane reads a gone offer as 「look in '
            'the trunk」, and the trunk it looks in is the mirror\'s (card '
            'a-lane-landed-during-a-sync-is-kept-as-turned-down)',
      );
      final clears = lane.codeOf('clear_the_landed');
      final gone = at(clears, r'branch -d "work/$name"');
      expect(gone, isNot(-1));
      expect(
        at(clears, r'mirror_lets_go_of_what_landed "${TO_CLEAR[@]}"'),
        greaterThan(gone),
      );
      final leave = lane.codeOf('mirror_lets_go_of_what_landed');
      expect(
        at(
          leave,
          r'asked+=("refs/heads/sent/$name" "refs/heads/gated/$name" '
          r'"refs/heads/work/$name")',
        ),
        isNot(-1),
        reason: 'the offer, its stamp and its copy',
      );
      final held = at(leave, r'if trunk_holds "$at"; then');
      expect(held, isNot(-1));
      expect(
        [leave[held + 1].trim(), leave[held + 2].trim(), leave[held + 3].trim()],
        [
          r'leases+=("--force-with-lease=$ref:$at")',
          r'goes+=("${ref#refs/heads/}")',
          'else',
        ],
        reason: '🚨only what the trunk holds goes, and only at the commit '
            'asked about: one sent again while the land waited stays for '
            'the next receive (card '
            'a-landing-drops-an-offer-sent-again-while-it-waited)',
      );
      final deleted = [
        for (final line in leave)
          if (line.contains('--delete')) line.trim(),
      ];
      expect(deleted, [
        r'|| mirror_git push --quiet "$MIRROR" "${leases[@]}" --delete '
            r'"${goes[@]}" \',
      ]);
    });
  });

  group('one lane, wherever it was cut', () {
    // ↩️Nor had any an engine copy of its own, while `furnish` copied the
    // trunk's C engine in — till the C went (2026-11-13).
    test('🚨`open`, `receive` and `furnish` ready a worktree through one '
        'function — none has a pub get of its own', () {
      for (final function in ['cmd_open', 'cmd_receive', 'cmd_furnish']) {
        final code = lane.codeOf(function).join('\n');
        expect(code, contains(r'furnish "$p"'), reason: function);
        expect(code, isNot(contains('pub get')), reason: function);
      }
      final furnish = lane.codeOf('furnish').join('\n');
      expect(furnish, contains(r'resolve_offline "$p"'));
      expect(
        lane.codeOf('resolve_offline').join('\n'),
        contains('flutter pub get --offline'),
      );
    });

    test('a lane\'s directory never nests: the slash of another machine\'s '
        'lane becomes a dash', () {
      expect(
        lane.text,
        contains(r'lane_path() { echo "$LANES/lane-${1//\//-}"; }'),
      );
    });

    test('🚨a name names one lane of one machine: no climbing out, no '
        'second slash, and an away machine\'s lanes are its own', () {
      final named = lane.codeOf('lane_named').join('\n');
      expect(named, contains('*..*'));
      expect(named, contains('*/*/*'));
      expect(named, contains(r'*) name="$MACHINE/$name" ;;'));
      expect(named, contains(r'"$MACHINE"/*) ;;'));
    });
  });

  test('🚨every command the script answers to is in the usage it prints', () {
    final commands = [
      for (final m in RegExp(
        r'^  ([a-z]+)\) shift; cmd_',
        multiLine: true,
      ).allMatches(lane.text))
        m.group(1)!,
    ];
    expect(commands, containsAll(['open', 'land', 'send', 'receive']));
    final printed = RegExp(r"sed -n '2,(\d+)p'").firstMatch(lane.text);
    expect(printed, isNotNull, reason: 'LIVENESS — the fallback prints lines');
    final usage = lane.text
        .split('\n')
        .sublist(1, int.parse(printed!.group(1)!))
        .join('\n');
    for (final command in commands) {
      expect(
        usage,
        contains(
          RegExp('^#   bash tool/lane\\.sh $command\\b', multiLine: true),
        ),
        reason: command,
      );
    }
  });
}
