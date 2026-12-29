//! The forms of tablets' own reports kept from run to run (own_kept.rs), in a
//! file of each test's own.

use std::path::PathBuf;
use std::sync::{Mutex, MutexGuard, PoisonError};

use super::own_reports::FORM;
use crate::own_kept::{Kept, Make, keep, keep_in, kept};
use crate::own_reports::{Curve, Form};

/// A file nobody else keeps in, gone with it — the process keeps in one at a
/// time.
pub(super) struct KeptIn {
    pub(super) file: PathBuf,
    _alone: MutexGuard<'static, ()>,
}

impl KeptIn {
    pub(super) fn new(name: &str) -> Self {
        static ALONE: Mutex<()> = Mutex::new(());
        let alone = ALONE.lock().unwrap_or_else(PoisonError::into_inner);
        let folder = std::env::temp_dir().join(format!("anicel-pen-{name}-{}", std::process::id()));
        // The folder is the app's to make too.
        let file = folder.join("kept").join("pen-forms.txt");
        keep_in(Some(file.clone()));
        Self { file, _alone: alone }
    }

    fn says(&self) -> String {
        std::fs::read_to_string(&self.file).expect("written")
    }
}

impl Drop for KeptIn {
    fn drop(&mut self) {
        keep_in(None);
        let folder = self.file.parent().and_then(|kept| kept.parent()).expect("its own");
        let _ = std::fs::remove_dir_all(folder);
    }
}

/// A maker nobody has, for no tablet of this machine's to be taken for it.
pub(super) const CINTIQ_S: Make = Make { vendor: 0x1_056A, product: 0x03FD, version: 0x0110, page: 0xFF0D, usage: 1 };

pub(super) fn found(id: u8, form: Form) -> Kept {
    Kept { make: CINTIQ_S, id, long: 16, form }
}

#[test]
fn a_form_kept_is_the_one_found_to_the_last_bit() {
    let here = KeptIn::new("whole");
    assert_eq!(kept(), [], "nothing yet");
    // One no number of which is a round one.
    let mut odd = FORM.clone();
    (odd.across.per, odd.curve) = (-0.1 / 3.0, Curve::of(vec![(0.1, 1e-17), (0.1 + 0.2, 1.0 / 3.0)]).expect("a line"));
    let other = Kept { make: Make { product: 0x0390, ..CINTIQ_S }, id: 2, long: 64, form: odd };
    keep(found(16, FORM.clone()));
    keep(other.clone());
    assert_eq!(kept(), [found(16, FORM.clone()), other]);
    assert!(!here.file.with_extension("new").exists());
}

#[test]
fn a_form_found_takes_the_place_of_the_one_of_the_same_reports() {
    let _here = KeptIn::new("same");
    let mut anew = FORM.clone();
    anew.across.per *= 2.0;
    keep(found(16, FORM.clone()));
    keep(found(17, FORM.clone()));
    keep(found(16, anew.clone()));
    assert_eq!(kept(), [found(17, FORM.clone()), found(16, anew.clone())]);
    // Another tablet's, or as many bytes more, are other reports of the number.
    let another = Kept { make: Make { product: 0x0390, ..CINTIQ_S }, ..found(16, FORM.clone()) };
    let longer = Kept { long: 17, ..found(16, FORM.clone()) };
    keep(another.clone());
    keep(longer.clone());
    assert_eq!(kept(), [found(17, FORM.clone()), found(16, anew), another, longer]);
    // And so many at the most, the one found longest ago going first.
    (20..28).for_each(|id| keep(found(id, FORM.clone())));
    assert_eq!(kept().iter().map(|kept| kept.id).collect::<Vec<_>>(), (20..28).collect::<Vec<_>>());
}

// 🚨What a file says is believed of nothing that could not have been found:
// a report is read by it from the first stroke on.
#[test]
fn a_line_that_says_no_form_is_none() {
    let here = KeptIn::new("bad");
    keep(found(16, FORM.clone()));
    let whole = here.says();
    let words: Vec<&str> = whole.lines().nth(1).expect("a line").split(' ').collect();
    let with = |nth: usize, word: &str| {
        let mut words = words.clone();
        words[nth] = word;
        words.join(" ")
    };
    let head = whole.lines().next().expect("a head");
    let read = |line: &str| {
        std::fs::write(&here.file, format!("{head}\n{line}\n")).expect("written");
        kept().len()
    };
    assert_eq!(read(&words.join(" ")), 1, "premise: as it was");
    // How long; across: from, bits, of, past, per; the tip's bits; the curve.
    let bad = [
        (6, "4"), (6, "18446744073709551615"), (7, "18446744073709551615"), (8, "0"), (8, "49"), (9, "0"), (9, "9"), (10, "8"),
        (11, "NaN"), (11, "inf"), (11, "x"), (22, "0"), (23, "1e9"), (24, "2.0"),
    ];
    for (nth, word) in bad {
        assert_eq!(read(&with(nth, word)), 0, "{nth}: {word}");
    }
    assert_eq!(read(&words[..words.len() - 1].join(" ")), 0, "cut in a point");
    assert_eq!(read(&words[..25].join(" ")), 0, "a line of one point");
    let of = |points: usize| {
        let points: Vec<String> = (0..points).map(|nth| format!("{nth} 0.5")).collect();
        read(&[words[..23].join(" "), points.join(" ")].join(" "))
    };
    assert_eq!([of(2), of(1_000)], [1, 0], "of more points than any is made of");
    assert_eq!(read(""), 0);
    std::fs::write(&here.file, whole.replace(head, "anicel pen forms 0")).expect("written");
    assert_eq!(kept(), [], "another layout's");
}

#[test]
fn nothing_is_kept_where_no_file_is_named() {
    let here = KeptIn::new("none");
    keep_in(None);
    keep(found(16, FORM.clone()));
    assert_eq!(kept(), []);
    assert!(!here.file.exists());
}

// The app names it before it turns to the reports: the tablets are looked for
// as it does, and what is kept of them with them.
#[test]
fn the_app_names_the_file_before_it_turns_to_the_reports() {
    let dart = include_str!("../../../../../../../lib/src/native/qa_pen_points.dart");
    let turns = dart.split_once("static set byReports(bool on) {").expect("it turns").1;
    let named = turns.find("_keepForms(penFormsFile());").expect("named");
    assert!(named < turns.find("_goByReports(on ? 1 : 0);").expect("turned to"));
}

#[test]
fn the_app_names_the_file() {
    let here = KeptIn::new("named");
    keep_in(None);
    let named = here.file.to_str().expect("a path of letters");
    // SAFETY: the name, as long as it is.
    unsafe { crate::qa_pen_points_keep_forms_in(named.as_ptr(), named.len()) };
    keep(found(16, FORM.clone()));
    assert_eq!(kept().len(), 1);
    // SAFETY: none.
    unsafe { crate::qa_pen_points_keep_forms_in(std::ptr::null(), 0) };
    assert_eq!(kept(), []);
}
