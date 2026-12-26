//! The most, or the least, of a picture within so far of each pixel
//! (disc.wgsl): the words of the law, and its table.

pub(super) const DISC_WGSL: &str = include_str!("disc.wgsl");

/// The words of a disc: whether the most is wanted, and how many pixels its
/// table has.
const DISC_WORDS: usize = 2;

/// What its table has of a pixel: where it lies, and its part.
const PLACE_WORDS: usize = 2;

/// The most pixels one reads to put one.
const MOST_PLACES: usize = 128;

/// All the parts of a disc.
const PARTS: u64 = 1 << 16;

/// `words` as `disc.wgsl` runs them, and its table.
#[derive(Clone)]
pub(crate) struct Disc {
    pub(super) words: [u32; DISC_WORDS],
    pub(super) table: Vec<u32>,
}

impl Disc {
    /// How many pixels it reads to put one.
    pub(super) fn places(&self) -> u32 {
        self.words[1]
    }

    /// How far across and down the farthest of them lie.
    pub(super) fn reach(&self) -> [i32; 2] {
        let far = |way: usize| self.table.chunks_exact(PLACE_WORDS).map(|place| lies(place[0])[way].abs()).max();
        [0, 1].map(|way| far(way).unwrap_or(0))
    }
}

/// How far across and down a table's place lies.
fn lies(place: u32) -> [i32; 2] {
    [i32::from(place as i16), place as i32 >> 16]
}

/// `named` — whether the most is wanted, and the table — as `disc.wgsl` may
/// run it; `None` where it has no pixel or more than a pass reads, or its
/// parts are not all there is.
pub(crate) fn disc_words(named: &[u32]) -> Option<Disc> {
    let (&grows, table) = named.split_first()?;
    let places = table.chunks_exact(PLACE_WORDS);
    let parts: u64 = places.clone().map(|place| u64::from(place[1])).sum();
    let whole = places.remainder().is_empty() && (1..=MOST_PLACES).contains(&places.len()) && parts == PARTS;
    (grows < 2 && whole).then(|| Disc { words: [grows, places.len() as u32], table: table.to_vec() })
}
