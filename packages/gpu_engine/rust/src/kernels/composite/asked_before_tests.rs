//! What is kept of the passes plans ask for, and made again of it
//! (asked_before.rs).

use super::asked_before::{AskedBefore, Step, read, write};
use super::passes::{Next, Passes};
use super::{Compiled, Composite, DEPTH};
use crate::kernels::shared::ResampleModes;
use std::path::PathBuf;

const PLAIN: Compiled = Compiled {
    surface: None,
    modes: ResampleModes::ALL,
    levels: 1,
    masked: false,
    windowed: false,
    normal: true,
    outlined: false,
    matted: false,
    still: false,
    pages: 1,
    variant: 0,
};

fn of_pages(pages: usize) -> Compiled {
    Compiled { pages, ..PLAIN }
}

/// A list of its own, made of `made_of`, its file read as `said` — and what
/// is to be made of it.
fn list(made_of: u64, said: &str) -> (AskedBefore, Vec<Compiled>) {
    let mut list = AskedBefore::kept_in(PathBuf::from("passes"), made_of, Some("bgra8unorm"), 16);
    assert!(list.has_to_do());
    assert_eq!(list.next(), Some(Step::Recall(PathBuf::from("passes"))));
    let again = list.recalled(said);
    (list, again)
}

/// What `list` writes now, if anything, and then nothing more.
fn writes(list: &mut AskedBefore) -> Option<String> {
    let written = list.next().map(|step| match step {
        Step::Write(_, said) => said,
        Step::Recall(_) => panic!("read twice"),
    });
    assert_eq!(list.next(), None);
    assert!(!list.has_to_do());
    written
}

/// What a run made of `made_of` that asked for `passes` wrote.
fn a_run_before(made_of: u64, passes: &[Compiled]) -> String {
    let (mut before, _) = list(made_of, "");
    passes.iter().for_each(|&pass| before.asks(pass));
    writes(&mut before).expect("written")
}

/// The passes a run made of others than wrote `said` makes at its rest.
fn made_again_of(said: &str) -> Vec<Compiled> {
    list(999, said).1
}

#[test]
fn a_pass_is_kept_by_all_that_names_it() {
    let shown = Compiled { surface: Some("bgra8unorm"), ..PLAIN };
    let each = [
        PLAIN,
        shown,
        Compiled { modes: ResampleModes::default(), ..PLAIN },
        Compiled { modes: ResampleModes::CAMERA, ..PLAIN },
        Compiled { levels: DEPTH, ..PLAIN },
        Compiled { masked: true, ..PLAIN },
        Compiled { windowed: true, ..PLAIN },
        Compiled { normal: false, ..PLAIN },
        Compiled { outlined: true, ..PLAIN },
        Compiled { matted: true, ..PLAIN },
        Compiled { still: true, ..PLAIN },
        of_pages(16),
    ];
    let mut again = made_again_of(&a_run_before(1, &each));
    again.reverse();
    assert_eq!(again, each);
}

#[test]
fn a_run_made_of_the_same_makes_nothing_and_writes_nothing() {
    let (mut same, again) = list(1, &a_run_before(1, &[of_pages(1), of_pages(2)]));
    assert_eq!((again, writes(&mut same)), (vec![], None));
}

#[test]
fn a_run_made_of_others_makes_each_once_the_latest_first_then_says_so() {
    let said = a_run_before(1, &[of_pages(1), of_pages(3), of_pages(7)]);
    let (mut next, again) = list(2, &said);
    assert_eq!(again, [of_pages(7), of_pages(3), of_pages(1)]);
    assert!(next.has_to_do());
    let written = writes(&mut next).expect("written");
    assert_ne!(written, said);
    assert_eq!(list(2, &written).1, [], "the run after makes nothing");
    assert_eq!(made_again_of(&written).len(), 3, "and one made of others yet, them all");
}

#[test]
fn a_pass_a_plan_asked_for_meanwhile_is_not_made_again() {
    let said = a_run_before(1, &[of_pages(1), of_pages(3), of_pages(7)]);
    // Before the file was read, and after.
    let mut early = AskedBefore::kept_in(PathBuf::from("passes"), 2, None, 16);
    early.asks(of_pages(3));
    assert!(matches!(early.next(), Some(Step::Recall(_))));
    assert_eq!(early.recalled(&said), [of_pages(7), of_pages(1)]);
    early.asks(of_pages(1));
    let kept = made_again_of(&writes(&mut early).expect("written"));
    assert_eq!(kept, [of_pages(1), of_pages(3), of_pages(7)], "the latest asked for, the latest kept");
}

// A run that bound each count of pages, or by an adapter that binds more,
// named passes no plan asks for here: each is made as what one is asked for
// in its place, once, where the latest that comes to it was.
#[test]
fn a_pass_of_other_pages_is_made_again_as_its_step() {
    let said = a_run_before(1, &[3, 5, 1, 7, 4, 13, 20].map(of_pages));
    assert_eq!(made_again_of(&said), [16, 15, 7, 1, 3].map(of_pages));
    let mut early = AskedBefore::kept_in(PathBuf::from("passes"), 2, None, 6);
    early.asks(of_pages(3));
    assert!(matches!(early.next(), Some(Step::Recall(_))));
    assert_eq!(early.recalled(&said), [6, 1].map(of_pages), "to the widest here, and none asked for already");
}

#[test]
fn the_longest_unasked_go_past_sixty_four() {
    // Told apart by their switches: a line is no more than names one.
    let of = |nth: usize| Compiled {
        masked: nth & 1 > 0,
        windowed: nth & 2 > 0,
        normal: nth & 4 > 0,
        outlined: nth & 8 > 0,
        matted: nth & 16 > 0,
        still: nth & 32 > 0,
        levels: 1 + (nth >> 6),
        ..PLAIN
    };
    let passes: Vec<_> = (1..=70).map(of).collect();
    let again = made_again_of(&a_run_before(1, &passes));
    assert_eq!(again.len(), 64);
    assert_eq!((again[0], again[63]), (of(70), of(7)));
}

// What names no pass this run asks for is passed by: a line cut short,
// another build's, another adapter's surface, a variant of a measurement's.
#[test]
fn what_names_no_pass_of_this_run_is_passed_by() {
    let good = a_run_before(1, &[of_pages(3)]);
    let [head, made_of, pass] = good.lines().collect::<Vec<_>>()[..] else { panic!("{good}") };
    // Each the good one but for a word.
    let words: Vec<&str> = pass.split(' ').collect();
    assert_eq!((words[0], &words[2..]), ("tiles", &["1", "001000", "3"][..]));
    let but = |at: usize, word: &str| {
        let mut words = words.clone();
        words[at] = word;
        words.join(" ")
    };
    for bad in [
        words[..4].join(" "),
        format!("{pass} 7"),
        but(2, "0"),
        but(2, "9"),
        but(3, "0010000"),
        but(4, "0"),
        but(1, "ff"),
        but(1, "z"),
        but(0, "rgba16float"),
        but(0, "rgba8unorm"),
        but(0, "no surface"),
        String::new(),
    ] {
        let said = format!("{head}\n{made_of}\n{bad}\n{pass}\n");
        assert_eq!(made_again_of(&said), [of_pages(3)], "{bad:?}");
    }
    for bad in ["", "\n", head, &format!("another\n{made_of}\n{pass}"), &format!("{head}\nxyz\n{pass}")] {
        let (mut other, again) = list(2, bad);
        assert_eq!((again, writes(&mut other)), (vec![], None), "{bad:?}");
    }
    let (mut measured, _) = list(1, "");
    measured.asks(Compiled { variant: 3, ..PLAIN });
    assert_eq!(writes(&mut measured), None);
}

// The list's file is read and written once nothing is left to make: what a
// plan asked for, and what was asked behind, are made sooner by a disk's wait.
#[test]
fn the_list_waits_for_the_passes_to_be_made() {
    let passes = Passes::default();
    passes.remember(AskedBefore::kept_in(PathBuf::from("passes"), 1, None, 16));
    passes.asked_behind(of_pages(3));
    let next = |rests: bool| passes.next(|| rests);
    assert!(next(false).is_none(), "a hand at work");
    assert!(matches!(next(true), Some(Next::Make(pass)) if pass == of_pages(3)));
    let _ = passes.asked(of_pages(2));
    assert!(matches!(next(true), Some(Next::Make(pass)) if pass == of_pages(2)));
}

#[test]
fn a_file_is_written_whole_and_one_that_is_not_there_says_nothing() {
    // 🚨Nobody made the folder: nothing does on Metal.
    let folder = oracle::TempFile::at("gpu_engine_asked_before_file");
    let file = folder.path().join("passes.txt");
    assert_eq!(read(&file), "");
    write(&file, "one\n");
    write(&file, "two\n");
    assert_eq!(read(&file), "two\n");
    assert_eq!(std::fs::read_dir(folder.path()).unwrap().count(), 1, "nothing beside it");
    write(&file.join("passes.txt"), "three");
    assert_eq!(read(&file), "two\n", "nowhere to go: a file, and no folder");
}

// 🚨On the engine: what a plan asked for is kept at the hand's rest; a run
// whose shaders are others makes it at its own first rest, before a plan
// asks; and a run whose shaders are the same makes nothing.
#[test]
fn a_run_of_other_shaders_makes_at_rest_what_the_run_before_asked_for() {
    let folder = oracle::TempFile::at("gpu_engine_asked_before");
    std::fs::create_dir_all(folder.path()).unwrap();
    let file = folder.path().join("composite-passes.txt");
    let engine = crate::testing::an_engine_of_its_own();
    let run = || {
        let composite = Composite::new(&engine).expect("compile the composite");
        composite.remembers_in(folder.path(), &engine, None);
        composite
    };
    let rests = |composite: &Composite| {
        engine.apart.rests(&engine);
        composite.settle();
        composite.passes.asked_for()
    };
    let own = Compiled { modes: ResampleModes::default(), pages: 3, ..PLAIN };

    let first = run();
    let _ = first.pass(&engine, own, ResampleModes::default());
    first.settle();
    assert!(!file.exists(), "a hand at work");
    rests(&first);
    let kept = read(&file);
    assert_eq!(made_again_of(&kept), [own], "the one a plan asked for, none asked behind");
    // One made behind, then a plan's.
    let wider = Compiled { pages: 7, ..own };
    assert!(first.passes.made(wider).is_some(), "⛔premise");
    let _ = first.pass(&engine, wider, ResampleModes::default());
    first.settle();
    rests(&first);
    let kept = read(&file);
    assert_eq!(made_again_of(&kept), [wider, own]);
    // Asked for again, as every frame does: nothing to write.
    std::fs::remove_file(&file).unwrap();
    let _ = first.pass(&engine, own, ResampleModes::default());
    rests(&first);
    assert!(!file.exists(), "written where nothing is new");
    write(&file, &kept);
    drop(first);

    let same = run();
    assert_eq!(rests(&same), [], "made of the same shaders");
    assert_eq!(read(&file), kept);
    drop(same);

    let made_of = kept.lines().nth(1).unwrap();
    write(&file, &kept.replace(made_of, "0000000000000001"));
    let other = run();
    engine.apart.works();
    assert_eq!(other.passes.asked_for(), [], "none before the hand rests");
    assert_eq!(rests(&other), [own, wider]);
    assert!([own, wider].iter().all(|&pass| other.passes.made(pass).is_some()));
    assert_eq!(other.passes.asked_by_plans(), [], "no plan's yet");
    assert_eq!(read(&file), kept, "this run's own shaders'");
}

// What a run's passes are made of is another number for another driver, and
// for another word of their shaders.
#[test]
fn what_a_pass_is_made_of_goes_by_its_shaders_and_its_driver() {
    let engine = crate::testing::an_engine_of_its_own();
    let composite = Composite::new(&engine).expect("compile the composite");
    let (reads, onto) = (&composite.pages, &composite.onto);
    let of = super::made_of(reads, onto, &["a", "1"]);
    assert_eq!(of, super::made_of(reads, onto, &["a", "1"]));
    assert_ne!(of, super::made_of(reads, onto, &["a", "2"]));
    assert_ne!(of, super::made_of(&reads.fewer(1), onto, &["a", "1"]), "fewer pages, another source");
}
