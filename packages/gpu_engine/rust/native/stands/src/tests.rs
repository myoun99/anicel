use crate::watch::{LONG, LOOKS, POSTS, ROOM, ROUNDS, Stand, tell};
use crate::*;
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::sync::{Arc, Mutex, MutexGuard, PoisonError};
use std::time::{Duration, Instant};

#[test]
fn each_look_of_a_stand_is_due_once_and_a_new_stand_has_its_own() {
    let mut stand = Stand::default();
    let ms = |ms: u64| ms * 1000;
    // Asked about first: nothing was before it.
    assert!(!stand.is_over(7));
    assert!(!stand.is_due(ms(199)));
    // A turn before it was a stand: over, and nothing to tell.
    assert!(!stand.is_over(8));
    assert!(stand.is_due(ms(200)));
    assert!(!stand.is_due(ms(210)));
    assert!(!stand.is_over(8));
    assert!(stand.is_due(ms(700)));
    // Two passed while the watcher itself had no turn: one look for both.
    assert!(stand.is_due(ms(9000)));
    assert!(!stand.is_due(ms(20_000)));
    assert!(stand.is_over(0));
    assert!(!stand.is_over(9));
    assert!(!stand.is_due(ms(20)));
    assert!(stand.is_due(ms(230)));
}

#[test]
fn a_stand_is_seen_early_once_and_only_its_own() {
    let ms = |ms: u64| ms * 1000;
    let mut stand = Stand::default();
    stand.is_over(7);
    assert!(!stand.is_early(ms(99)));
    assert!(stand.is_early(ms(100)));
    assert!(!stand.is_early(ms(120)), "seen already");
    // It had its turn: what was seen is nobody's stand, and not the next's.
    assert!(!stand.is_over(8));
    assert!(!stand.takes_early());
    assert!(stand.is_early(ms(199)));
    assert!(stand.is_due(ms(200)));
    assert!(stand.takes_early());
    assert!(!stand.takes_early(), "told once");
    assert!(!stand.is_early(ms(150)), "looked at already");
    // The watcher had no turn itself till a look was due.
    stand.is_over(9);
    assert!(!stand.is_early(ms(200)));
}

// ⚠️THE MACHINE DECIDES WHEN A THREAD HAS ITS TURN, NOT THE TEST (card
// the-stand-watchers-own-timed-tests-go-red-on-a-busy-machine, 2026-12-28:
// a thread that asked for 20 ms stood 425 and 904). A stand it made of a
// test's own thread is a stand, and is told. So what is held here is held
// to what the clock said meanwhile, and what is waited for is the watcher's
// turn, never a time it is thought to come in.

/// The posts are the process's own: one test at a time stands at them, and
/// begins with nothing told and nothing on its way.
fn alone() -> MutexGuard<'static, ()> {
    static ALONE: Mutex<()> = Mutex::new(());
    let alone = ALONE.lock().unwrap_or_else(PoisonError::into_inner);
    // The first has the watcher begin.
    beat(true);
    settled();
    alone
}

/// Waits till the watcher has asked about every thread as it is now.
fn till_asked() {
    let from = ROUNDS.load(Ordering::Acquire);
    // The one under way may have asked already.
    while ROUNDS.load(Ordering::Acquire) < from + 2 {
        stand_for(5);
    }
}

/// The hand is off the app and every job is done: all that was told of
/// what stood till then.
fn settled() -> String {
    let mut told = beat(false).unwrap_or_default();
    while POSTS.iter().any(|post| post.since.load(Ordering::Relaxed) != 0) {
        stand_for(5);
    }
    till_asked();
    told.extend(beat(false));
    told
}

#[inline(never)]
fn stand_for(ms: u64) {
    std::thread::sleep(Duration::from_millis(ms));
}

/// Gives no turn for `ms` at the least, and the watcher has seen that.
#[inline(never)]
fn stand_seen(ms: u64) {
    stand_for(ms);
    till_asked();
}

/// `turns` turns of the app at the least, a hand on it, and the watcher
/// has asked after them: what was told meanwhile, and no less than the
/// longest it went without one.
fn turns(turns: usize) -> (String, Duration) {
    let (mut told, mut longest, mut last) = (String::new(), Duration::ZERO, Instant::now());
    let mut turn = |more| {
        let from = Instant::now();
        told.extend(beat(more));
        longest = longest.max(last.elapsed());
        last = from;
    };
    let mut asked = u64::MAX;
    for had in 1.. {
        turn(true);
        if had == turns {
            asked = ROUNDS.load(Ordering::Acquire);
        }
        if ROUNDS.load(Ordering::Acquire) >= asked.saturating_add(2) {
            break;
        }
        stand_for(20);
    }
    turn(false);
    (told, longest)
}

/// `who`'s stand in `told`: how long it was, and the lines of its first
/// look — what the process holds, then the thread that stood.
fn of<'a>(told: &'a str, who: &str) -> (u64, &'a str, &'a str) {
    let lines: Vec<&str> = told.lines().collect();
    let length = lines.iter().find_map(|line| {
        line.strip_prefix(&format!("{who} stood "))?.strip_suffix(" ms")?.parse().ok()
    });
    let look = lines.iter().position(|line| line.starts_with(&format!("{who} at ")));
    let look = look.unwrap_or_else(|| panic!("no look at {who}: {told}"));
    (length.unwrap_or_else(|| panic!("{who} not said over: {told}")), lines[look + 1], lines[look + 2])
}

#[inline(never)]
fn build_for(ms: u64) {
    let from = Instant::now();
    while from.elapsed() < Duration::from_millis(ms) {
        std::hint::black_box(from);
    }
}

/// A build is over by the first look, and what came after it is what that
/// one sees: the build was seen while it went on.
#[test]
fn what_stood_first_is_told_beside_what_a_look_finds() {
    let _alone = alone();
    let id = windows::this_thread();
    let innermost = |line: &str| {
        let at = line.strip_prefix(&format!("{id} [")).expect("the thread that stood");
        at.split_once("| ").expect("places").1.split(['+', ' ']).next().unwrap().to_owned()
    };
    // On a machine full of work the watcher may have its turn past the
    // build, or the build go on past the look: one round of these neither.
    let seen_at_work = (0..20).any(|_| {
        beat(true);
        build_for(170);
        stand_seen(400);
        let told = settled();
        let lines: Vec<&str> = told.lines().collect();
        let Some(early) = lines.iter().position(|line| line.starts_with("app seen at ")) else {
            return false;
        };
        let at = lines[early]["app seen at ".len()..].split(' ').next();
        let at: u64 = at.and_then(|ms| ms.parse().ok()).expect("when");
        assert!((100..200).contains(&at), "{told}");
        // Told before the look, and once.
        assert!(lines[early + 2].starts_with("app at "), "{told}");
        assert_eq!(told.matches("seen at").count(), 1, "{told}");
        // Asleep by the look, where the build had its time.
        innermost(lines[early + 4]) == "ntdll.dll"
            && innermost(lines[early + 1]).starts_with("stands-")
    });
    assert!(seen_at_work);
}

/// Late, and no stand: seen, and nobody is told — nor with the next.
#[test]
fn what_was_seen_of_a_turn_that_came_is_not_told() {
    let _alone = alone();
    let mut told = String::new();
    for _ in 0..8 {
        told.extend(beat(true));
        stand_for(120);
    }
    beat(true);
    stand_seen(400);
    told.push_str(&settled());
    // A round that took longer than it was to is a stand of its own.
    let (seen, stood) = (told.matches("app seen at ").count(), told.matches("app stood ").count());
    assert!(seen <= stood, "{told}");
}

#[test]
fn an_app_that_gave_no_turn_is_told_where_it_stood() {
    let _alone = alone();
    let from = Instant::now();
    let stands = std::thread::Builder::new().name("a hand's".to_owned()).spawn(|| {
        assert_eq!(beat(true), None);
        stand_seen(1000);
        (settled(), windows::this_thread())
    });
    let (told, id) = stands.unwrap().join().unwrap();
    let most = from.elapsed().as_millis() as u64;
    let (stood, holds, stands) = of(&told, "app");
    assert!((1000..=most).contains(&stood), "{told}");
    assert!(holds.starts_with("faults "), "{told}");
    for said in ["working-set-mb", "private-mb", "free-mb", "commit-free-mb"] {
        let much = holds.split_once(&format!(" {said} ")).and_then(|(_, rest)| {
            let mb: u64 = rest.split(' ').next()?.parse().ok()?;
            Some(mb)
        });
        assert!(much.is_some_and(|mb| mb > 0), "{said}: {told}");
    }
    assert!(stands.starts_with(&format!("{id} [a hand's] cpu-ms ")), "{told}");
    assert!(stands.contains("| ntdll.dll+"), "{told}");
    assert!(stands.contains(" stands-"), "called from this test's own code: {told}");
    // What the look itself added, the app's first: no more than all of it.
    let stopped = told.lines().find_map(|line| line.strip_prefix("stopped-us its ")).expect("said");
    let us: Vec<u64> = stopped.split(' ').filter_map(|word| word.parse().ok()).collect();
    let &[its, all, longest] = us.as_slice() else { panic!("{stopped}") };
    assert!(0 < its && its <= longest && longest < all, "{stopped}");
    // Two looks fell in it, or more where it stood on — fewer where the
    // watcher had no turn between — and it tells itself in none.
    let due = LOOKS.iter().filter(|look| look.as_millis() as u64 <= stood).count();
    let looks = told.lines().filter(|line| line.starts_with("app at ")).count();
    assert!((1..=due).contains(&looks), "{told}");
    assert!(!told.contains("[stands]"), "{told}");
    assert!(!told.contains('\\') && !told.contains('/'), "a folder's name: {told}");
    // Told once.
    assert_eq!(beat(false), None);
}

/// What others have to say of the moment goes with a look's first line, and
/// one whose own things are gone is asked no more.
#[test]
fn a_look_says_what_else_there_is_to_say() {
    let _alone = alone();
    let left = Arc::new(AtomicU64::new(2));
    let one_less = {
        let left = left.clone();
        move || {
            let had = left.load(Ordering::Relaxed);
            left.store(had.checked_sub(1)?, Ordering::Relaxed);
            Some(format!("left {had}"))
        }
    };
    also(one_less);
    also(|| Some("and this".to_owned()));
    assert!(holds().ends_with(" left 2 and this\n"));
    beat(true);
    stand_seen(400);
    let told = settled();
    assert!(of(&told, "app").1.ends_with(" left 1 and this"), "{told}");
    assert!(!holds().contains(" left "));
    left.store(9, Ordering::Relaxed);
    assert!(!holds().contains(" left "), "asked again");
    watch::forget_what_else();
}

/// The engine's job stands and the app's thread does not.
#[test]
fn a_job_that_takes_long_is_told_while_the_app_has_its_turns() {
    let _alone = alone();
    let from = Instant::now();
    // It ends with this, however this test does: a job left over would be
    // the next test's.
    let (ends, ended) = std::sync::mpsc::channel::<()>();
    let works = std::thread::Builder::new().name("an engine's".to_owned()).spawn(move || {
        let _job = job();
        let _ = ended.recv();
    });
    while POSTS[1].since.load(Ordering::Relaxed) == 0 {
        stand_for(5);
    }
    let (mut told, longest) = turns(60);
    assert!(!told.contains("engine stood "), "told before it is over: {told}");
    assert!(longest >= LONG || told.is_empty(), "{longest:?}: {told}");
    drop(ends);
    works.unwrap().join().unwrap();
    told.push_str(&settled());
    let (stood, _, stands) = of(&told, "engine");
    assert!((1200..=from.elapsed().as_millis() as u64).contains(&stood), "{told}");
    assert!(stands.contains("[an engine's]"), "{told}");
}

/// No turn was due: a rest is no stand, however long, and nobody's hand
/// is on an app whose engine works for long.
#[test]
fn a_rest_is_not_told_nor_a_job_no_hand_waits_for() {
    let _alone = alone();
    {
        let _job = job();
        stand_seen(500);
    }
    assert_eq!(settled(), "");
    // And one that goes on having turns is none.
    let (mut told, longest) = turns(30);
    told.push_str(&settled());
    assert!(longest >= LONG || told.is_empty(), "{longest:?}: {told}");
}

/// More jobs than are watched: the rest go on, and a place left is taken
/// again.
#[test]
fn jobs_past_the_watched_go_unwatched() {
    let _alone = alone();
    let jobs: Vec<Job> = (0..POSTS.len() + 2).map(|_| job()).collect();
    assert_eq!(jobs.iter().filter(|job| job.0.is_some()).count(), POSTS.len() - 1);
    drop(jobs);
    assert!(job().0.is_some());
    assert!(POSTS.iter().all(|post| post.since.load(Ordering::Relaxed) == 0));
}

/// An app that takes none of it — its isolate gone — is not filled up.
#[test]
fn what_nobody_takes_stays_within_its_room() {
    let _alone = alone();
    for _ in 0..3 {
        tell(&"x".repeat(ROOM / 2), true);
    }
    assert_eq!(beat(false).map(|told| told.len()), Some(ROOM));
}

/// Looks that fill the room leave the last word its place.
#[test]
fn how_long_it_stood_is_told_however_much_was_seen() {
    let _alone = alone();
    for _ in 0..ROOM / 64 + 1 {
        tell(&"x".repeat(64), false);
    }
    tell("app stood 1577 ms\n", true);
    let told = beat(false).expect("told");
    assert!(told.ends_with("xapp stood 1577 ms\n"), "{}", told.len());
    assert!((ROOM - 512..=ROOM).contains(&told.len()));
}

/// ⚠️What ended the app at its first halt (the crate's head) had passed
/// on a quiet program: so every thread here is at work while it is read
/// — taking memory and giving it back, starting, ending — and each goes
/// on.
#[test]
fn threads_at_work_are_read_and_go_on() {
    let _alone = alone();
    let ends = Arc::new(AtomicBool::new(false));
    let turns: Arc<Vec<AtomicU64>> = Arc::new((0..12).map(|_| AtomicU64::new(0)).collect());
    let threads: Vec<_> = (0..turns.len())
        .map(|n| {
            let (ends, turns) = (ends.clone(), turns.clone());
            std::thread::spawn(move || {
                let mut held = Vec::new();
                while !ends.load(Ordering::Relaxed) {
                    if n % 4 == 0 {
                        std::thread::spawn(|| std::hint::black_box(vec![1u8; 9000])).join().unwrap();
                    }
                    held.push(vec![n as u8; 100 + 977 * n]);
                    if held.len() > 40 {
                        held.clear();
                    }
                    turns[n].fetch_add(1, Ordering::Relaxed);
                }
            })
        })
        .collect();
    // More by hand: the proof this was landed on (the commit says how
    // many).
    let looks = std::env::var("STANDS_LOOKS").map_or(20, |said| said.parse().unwrap());
    for _ in 0..looks {
        let before: Vec<u64> = turns.iter().map(|turn| turn.load(Ordering::Relaxed)).collect();
        let mut lines = 0;
        windows::look(0, &mut |line| lines += line.lines().count());
        assert!(lines > turns.len());
        // Not one of them left stopped.
        for (turn, before) in turns.iter().zip(before) {
            while turn.load(Ordering::Relaxed) == before {
                std::thread::yield_now();
            }
        }
    }
    ends.store(true, Ordering::Relaxed);
    threads.into_iter().for_each(|thread| thread.join().unwrap());
}

#[test]
fn the_app_is_handed_what_fits() {
    let _alone = alone();
    let mut out = [7u8; 9];
    let mut beats = |more, room| {
        // SAFETY: `out` has the room said.
        let length = unsafe { qa_stands_beat(more, out.as_mut_ptr(), room) };
        (length, out)
    };
    assert_eq!(beats(1, 8), (0, [7; 9]));
    stand_seen(900);
    let told = std::iter::repeat_with(|| {
        stand_for(20);
        beats(1, 8)
    });
    let (length, out) = told.take(500).find(|(length, _)| *length != 0).expect("a stand told");
    assert_eq!((length, &out[..4], out[8]), (8, b"app ".as_slice(), 7));
    // SAFETY: no room at all.
    assert_eq!(unsafe { qa_stands_beat(0, std::ptr::null_mut(), 0) }, 0);
}

#[test]
fn the_cursor_is_told_where_the_system_has_it() {
    use ::windows::Win32::Foundation::POINT;
    use ::windows::Win32::UI::WindowsAndMessaging::GetCursorPos;
    // SAFETY: no room at all.
    assert_eq!(unsafe { qa_stands_cursor(std::ptr::null_mut()) }, 0);
    // A hand may be moving it: some one asking finds it at rest.
    let agrees = (0..500).any(|_| {
        let (mut says, mut place) = ([i32::MIN; 3], POINT::default());
        // SAFETY: room for three, and a local to write.
        let (said, has) =
            unsafe { (qa_stands_cursor(says.as_mut_ptr()), GetCursorPos(&mut place).is_ok()) };
        std::thread::sleep(Duration::from_millis(1));
        match said {
            0 => !has && says == [i32::MIN; 3],
            _ => says[..2] == [place.x, place.y] && (0..=2).contains(&says[2]),
        }
    });
    assert!(agrees);
}
