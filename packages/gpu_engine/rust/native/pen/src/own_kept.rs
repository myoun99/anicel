//! THE FORMS OF THE TABLETS' OWN REPORTS (own_reports.rs), KEPT FROM RUN TO
//! RUN: a run's first stroke goes by its tablet's reports, and not its first
//! after as long as a form takes to find.
//!
//! 🔬유저's own minute on their Cintiq (2026-12-27 00:18): turned to anew, the
//! first fifteen strokes went by the driver's words, for the nine seconds till
//! the form was found, and every one of the thirteen after it by the reports —
//! the line 6.4 ms nearer the pen at the eye (검증/메인PC).
//!
//! What is kept is which bits of a report say the pen, and what the driver
//! makes of them: nothing of what was drawn, nor on which screen.
//!
//! ⚠️KEPT, AND NOT BELIEVED: its user may have set the pen otherwise since. It
//! is held to what the driver says as one just found is, let go of where the
//! two part, and looked for anew (`Way::ended`) — and the one found then takes
//! its place here.

use std::path::{Path, PathBuf};
use std::str::{FromStr, SplitWhitespace};
use std::sync::{Mutex, PoisonError};

use crate::own_reports::{Curve, Field, Form, Hard, Made, Mean};

/// What makes a tablet's reports another's or not: who made it, which of
/// theirs it is and of which version, and the collection — page and usage —
/// the reports are of.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(crate) struct Make {
    pub(crate) vendor: u32,
    pub(crate) product: u32,
    pub(crate) version: u32,
    pub(crate) page: u16,
    pub(crate) usage: u16,
}

/// A form, and the reports it is of: a tablet's, those of a number, so long.
#[derive(Clone, Debug, PartialEq)]
pub(crate) struct Kept {
    pub(crate) make: Make,
    pub(crate) id: u8,
    pub(crate) long: usize,
    pub(crate) form: Form,
}

/// The file's first line: what it is, and which layout follows.
const HEAD: &str = "anicel pen forms 1";

/// How many are kept, the one found longest ago going first: more tablets
/// than anyone has beside one another.
const MOST: usize = 8;

/// The file they are kept in; none till the app names one.
static FILE: Mutex<Option<PathBuf>> = Mutex::new(None);

/// Keeps them in `file` from here on — in none, nowhere.
pub(crate) fn keep_in(file: Option<PathBuf>) {
    *FILE.lock().unwrap_or_else(PoisonError::into_inner) = file;
}

/// Those kept, the one found last the last.
pub(crate) fn kept() -> Vec<Kept> {
    let file = FILE.lock().unwrap_or_else(PoisonError::into_inner);
    file.as_deref().map(read).unwrap_or_default()
}

/// Keeps `found` in place of what was kept of the same reports.
pub(crate) fn keep(found: Kept) {
    // Held till it is written: two found at once are both kept.
    let file = FILE.lock().unwrap_or_else(PoisonError::into_inner);
    let Some(file) = file.as_deref() else { return };
    let mut every = read(file);
    every.retain(|kept| (kept.make, kept.id, kept.long) != (found.make, found.id, found.long));
    every.push(found);
    every.drain(..every.len().saturating_sub(MOST));
    // One not kept is found again by the next run, as by this.
    let _ = write(file, &every);
}

fn read(file: &Path) -> Vec<Kept> {
    let said = std::fs::read_to_string(file).unwrap_or_default();
    let mut lines = said.lines();
    if lines.next() != Some(HEAD) {
        return Vec::new();
    }
    lines.filter_map(Kept::of).collect()
}

/// Whole or not at all: a run that ends as it writes leaves what was there.
fn write(file: &Path, every: &[Kept]) -> std::io::Result<()> {
    if let Some(folder) = file.parent() {
        std::fs::create_dir_all(folder)?;
    }
    let lines: Vec<String> = every.iter().map(Kept::said).collect();
    let beside = file.with_extension("new");
    std::fs::write(&beside, format!("{HEAD}\n{}\n", lines.join("\n")))?;
    std::fs::rename(&beside, file)
}

impl Kept {
    /// As a line of the file: its numbers one after another.
    fn said(&self) -> String {
        let Make { vendor, product, version, page, usage } = self.make;
        let Form { across, down, pressure, curve, tip } = &self.form;
        let field = |of: Field| format!("{} {}", of.from, of.bits);
        let mean = |of: Mean| format!("{} {}", of.of, of.past);
        // `{:?}` of a number is read back as that number.
        let made = |of: &Made| format!("{} {} {:?}", field(of.field), mean(of.mean), of.per);
        let mut said = vec![
            format!("{vendor} {product} {version} {page} {usage} {} {}", self.id, self.long),
            made(across),
            made(down),
            format!("{} {}", field(pressure.field), mean(pressure.mean)),
            field(*tip),
        ];
        said.extend(curve.0.iter().map(|(x, y)| format!("{x:?} {y:?}")));
        said.join(" ")
    }

    /// The one a `line` of the file says; None where it says none that could
    /// have been found.
    fn of(line: &str) -> Option<Self> {
        let mut words = Words(line.split_whitespace());
        let make = Make {
            vendor: words.next()?,
            product: words.next()?,
            version: words.next()?,
            page: words.next()?,
            usage: words.next()?,
        };
        let (id, long) = (words.next()?, words.next()?);
        let across = Made { field: words.field(long)?, mean: words.mean()?, per: words.number()? };
        let down = Made { field: words.field(long)?, mean: words.mean()?, per: words.number()? };
        let pressure = Hard { field: words.field(long)?, mean: words.mean()? };
        let tip = words.field(long)?;
        let mut line = Vec::new();
        while words.0.clone().next().is_some() {
            line.push((words.number()?, words.number()?));
        }
        let curve = Curve::of(line)?;
        Some(Self { make, id, long, form: Form { across, down, pressure, curve, tip } })
    }
}

/// A line's words, read one after another.
struct Words<'line>(SplitWhitespace<'line>);

impl Words<'_> {
    fn next<T: FromStr>(&mut self) -> Option<T> {
        self.0.next()?.parse().ok()
    }

    fn number(&mut self) -> Option<f64> {
        self.next().filter(|number: &f64| number.is_finite())
    }

    /// A run of bits of a report `long` bytes long.
    fn field(&mut self, long: usize) -> Option<Field> {
        let (from, bits) = (self.next::<usize>()?, self.next::<usize>()?);
        let past = from.checked_add(bits)?;
        ((1..=48).contains(&bits) && past <= long.checked_mul(8)?).then_some(Field { from, bits })
    }

    fn mean(&mut self) -> Option<Mean> {
        let mean = Mean { of: self.next()?, past: self.next()? };
        Mean::all().find(|any| *any == mean)
    }
}
